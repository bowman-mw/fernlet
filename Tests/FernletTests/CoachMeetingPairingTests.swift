import CryptoKit
@testable import Fernlet
import FernletCoachPairing
import Foundation
import ProximityKit
import Testing

/// Meeting a coach for the first time, with the real rules on both ends.
@MainActor
@Suite(.serialized, .coachMeetingOn) struct CoachMeetingPairingTests {
    private typealias Rig = CoachMeetingRig

    @Test("From nobody to paired, a page at a time")
    func wholeWay() throws {
        let rig = try Rig(), meeting = try rig.meeting
        #expect(meeting.page == .nobody && meeting.rows.isEmpty)
        rig.coach.waitForNewPhone()
        #expect(meeting.page == .list(knowsSomeone: false))
        let row = try #require(meeting.rows.first)
        #expect(row.name == "Sam" && row.number == "4821" && !row.isSaved && !row.isDialling)
        meeting.choose(row.id)
        #expect(meeting.page == .waitingForCoach && meeting.coachName == "Sam" && meeting.coachNumber == "4821")
        rig.radio.deliver()
        #expect(meeting.page == .waitingForCoach)
        rig.coach.accept()
        rig.radio.deliver()
        #expect(meeting.page == .scan(isChecking: false))
        meeting.scanned("https://example.com")
        #expect(meeting.page == .scan(isChecking: false), "something else than a coach's code changes nothing")
        meeting.scanned(try #require(rig.coach.codeText).text)
        #expect(meeting.page == .scan(isChecking: true))
        rig.radio.deliver()
        let code = try rig.shownCode()
        #expect(meeting.page == .compare(code, isWaiting: false))
        meeting.theyMatch(code)
        rig.radio.deliver()
        #expect(meeting.page == .compare(code, isWaiting: true))
        #expect(try rig.book.records().isEmpty && rig.bench.keys.kept.isEmpty, "one yes saves nothing")
        rig.coach.theyMatch()
        rig.radio.deliver(atMost: 1)
        #expect(meeting.page == .compare(code, isWaiting: true), "the digits stay until it is saved")
        rig.radio.deliver()
        #expect(meeting.page == .paired && meeting.items.isEmpty)
        let record = try #require(try rig.book.records().first)
        #expect(record.coachKey == rig.coach.key.publicKey.rawRepresentation && record.coachID == rig.coach.standing.coach)
        #expect(rig.coach.phones == [try #require(rig.bench.keys.kept[record.id]).publicKey.rawRepresentation])
        rig.coach.finish()
        rig.radio.deliver()
        #expect(meeting.page == .paired)
    }

    @Test("The code to compare is the rules' own, never the coach number, and a tap for other digits counts for nothing")
    func safetyCode() throws {
        let rig = try Rig(), code = try rig.reachCompare(), other = try Rig().reachCompare()
        #expect(code == rig.coach.safetyCode && code.digits.count == 6 && code.digits != rig.coach.number.digits)
        try #require(code != other)
        rig.coach.theyMatch()
        try rig.meeting.theyMatch(other)
        rig.radio.deliver()
        #expect(try rig.page == .compare(code, isWaiting: false) && rig.book.records().isEmpty)
    }

    @Test("Without both people's yes nothing is saved")
    func different() throws {
        for coachSays in [true, false] {
            let rig = try Rig(), code = try rig.reachCompare()
            if coachSays {
                try rig.meeting.theyMatch(code)
                rig.coach.theyAreDifferent()
            } else {
                rig.coach.theyMatch()
                rig.radio.deliver()
                try rig.meeting.theyAreDifferent()
                try rig.meeting.theyMatch(code)
            }
            rig.radio.deliver()
            #expect(try rig.page == .mismatch && rig.saved().isEmpty && rig.coach.phones.isEmpty)
        }
    }

    @Test("Somebody else's code is a mismatch")
    func wrongCode() throws {
        let rig = try Rig(), other = try Rig()
        try rig.reachScan()
        try other.reachScan()
        try rig.meeting.scanned(try #require(other.coach.codeText).text)
        rig.radio.deliver()
        #expect(try rig.page == .mismatch && rig.saved().isEmpty)
    }

    @Test("The coach says no, is busy, stops, or isn't there")
    func endings() throws {
        let no = try Rig()
        no.coach.waitForNewPhone()
        try no.choose()
        no.radio.deliver()
        no.coach.decline()
        no.radio.deliver()
        #expect(try no.page == .declined)
        try no.meeting.backToList()
        #expect(try no.page == .nobody && no.meeting.coachName == nil)

        for (answer, page) in [(CoachMeetingDouble.Answer.refuses, CoachMeetingPage.declined), (.isNotThere, .pairingStopped(mayComeBack: false))] {
            let rig = try Rig()
            rig.coach.waitForNewPhone()
            rig.radio.answer = answer
            try rig.choose()
            rig.radio.deliver()
            #expect(try rig.page == page)
            // The same device is still listed, so "Try again" dials it.
            try rig.meeting.tryAgain()
            #expect(try rig.page == .waitingForCoach)
        }

        let stops = try Rig()
        try stops.reachScan()
        stops.coach.cancel()
        stops.radio.deliver()
        #expect(try stops.page == .pairingStopped(mayComeBack: false))

        let old = try Rig(coach: CoachDeviceDouble(isWilling: true))
        old.coach.speaksVersion = 2
        old.coach.waitForNewPhone()
        try old.choose()
        old.radio.deliver()
        #expect(try old.page == .oldCoach)
    }

    @Test("A code that ran out: scanning goes on with a new one, each time it is asked for")
    func ranOut() throws {
        let rig = try Rig(), meeting = try rig.meeting
        try rig.reachScan()
        for _ in 0..<2 {
            let old = try #require(rig.coach.codeText).text
            rig.coach.letTimePass(.seconds(301))
            rig.radio.deliver()
            #expect(meeting.page == .codeExpired(canScanAgain: true))
            meeting.scanned(old)
            #expect(meeting.page == .codeExpired(canScanAgain: true), "the camera is not up")
            meeting.scanAgain()
            #expect(meeting.page == .scan(isChecking: false))
            // Read before the coach shows a new one.
            meeting.scanned(old)
            rig.radio.deliver()
            #expect(meeting.page == .codeExpired(canScanAgain: true))
            rig.coach.showNewCode()
            meeting.scanAgain()
        }
        try rig.scan()
        _ = try rig.shownCode()
    }

    @Test("A code this phone gave up on starts over from the list")
    func gaveUp() throws {
        let rig = try Rig(), meeting = try rig.meeting
        try rig.reachScan()
        meeting.scanned(try #require(rig.coach.codeText).text)
        try rig.pass(301)
        #expect(meeting.page == .codeExpired(canScanAgain: false))
        meeting.scanAgain()
        #expect(meeting.page == .nobody)
    }

    @Test("No camera, and then one")
    func camera() throws {
        let rig = try Rig(), meeting = try rig.meeting
        meeting.cameraRefused()
        #expect(meeting.page == .nobody)
        try rig.reachScan()
        meeting.cameraRefused()
        #expect(meeting.page == .cameraOff)
        meeting.scanAgain()
        #expect(meeting.page == .scan(isChecking: false))
        try rig.scan()
        _ = try rig.shownCode()
    }

    @Test("Cancel tells the coach, and the list is up again")
    func cancel() throws {
        let rig = try Rig()
        try rig.reachScan()
        try rig.meeting.backToList()
        rig.radio.deliver()
        #expect(try rig.page == .nobody && rig.coach.stage == .ended(.cancelled, by: .theOther))
    }

    @Test("Lost and found again, a pairing starts over with a new code, and the digits from before count for nothing")
    func dropAndReturn() throws {
        let rig = try Rig(), meeting = try rig.meeting, before = try rig.reachCompare()
        rig.coach.theyMatch()
        rig.radio.deliver()
        rig.radio.drop()
        #expect(meeting.page == .pairingStopped(mayComeBack: true))
        meeting.theyMatch(before)
        meeting.tryAgain()
        #expect(meeting.page == .pairingStopped(mayComeBack: true) && rig.radio.timesBecameActive == 1, "it is looked for already")
        rig.radio.comeBack()
        rig.radio.deliver()
        #expect(meeting.page == .waitingForCoach)
        rig.coach.accept()
        rig.radio.deliver()
        try rig.scan()
        let code = try rig.shownCode()
        #expect(code == rig.coach.safetyCode && code != before)
        rig.coach.theyMatch()
        meeting.theyMatch(code)
        rig.radio.deliver()
        #expect(try meeting.page == .paired && rig.book.records().count == 1)

        let gone = try Rig()
        try gone.reachScan()
        gone.radio.drop()
        gone.radio.neverComesBack()
        #expect(try gone.page == .pairingStopped(mayComeBack: false))
    }

    @Test("A pairing that can't be saved leaves neither record nor key, on either side")
    func notSaved() throws {
        let noKey = try Rig(), code = try noKey.reachCompare()
        noKey.bench.keys.failsToSave = true
        noKey.coach.theyMatch()
        try noKey.meeting.theyMatch(code)
        noKey.radio.deliver()
        #expect(try noKey.page == .notSaved && noKey.saved().isEmpty)
        #expect(noKey.coach.handOverStage != .connected(phone: noKey.coach.phones.first ?? Data(), allHandedOver: true))

        let noFile = try Rig()
        try noFile.save("Riley", coachKey: .init())
        let before = try noFile.saved(), second = try noFile.reachCompare()
        try noFile.bench.block("Coaches.json")
        noFile.coach.theyMatch()
        try noFile.meeting.theyMatch(second)
        noFile.radio.deliver()
        #expect(try noFile.page == .notSaved && noFile.saved() == before)
        try noFile.bench.block("Coaches.json", false)

        let coachFails = try Rig(), third = try coachFails.reachCompare()
        coachFails.coach.savesPhones = false
        coachFails.coach.theyMatch()
        try coachFails.meeting.theyMatch(third)
        coachFails.radio.deliver()
        #expect(try coachFails.page == .pairingStopped(mayComeBack: false) && coachFails.saved().isEmpty)
    }

    @Test("With 20 coaches a new device isn't dialled; without one of them it is")
    func full() throws {
        let rig = try Rig(), meeting = try rig.meeting
        for place in 1...CoachBook.maxCoaches { try rig.save("Dana \(place)", coachKey: .init()) }
        let before = try rig.saved()
        rig.coach.waitForNewPhone()
        try rig.choose("Sam")
        #expect(meeting.page == .coachesFull(isUntold: true) && meeting.coachName == "Sam" && !rig.radio.isHeld && rig.radio.dialledAs == nil)
        rig.radio.deliver()
        try rig.pass(600)
        #expect(try meeting.page == .coachesFull(isUntold: true) && rig.radio.saidByPhone.isEmpty && rig.saved() == before)
        try rig.book.remove(try #require(try rig.book.records().first).id)
        meeting.backToList()
        try rig.pair()
        #expect(try meeting.page == .paired && rig.book.records().count == CoachBook.maxCoaches)
    }

    @Test("With 20 coaches one of them can be met, and paired with again")
    func fullWithSaved() throws {
        let rig = try Rig(), meeting = try rig.meeting
        try rig.save()
        for place in 2...CoachBook.maxCoaches { try rig.save("Dana \(place)", coachKey: .init()) }
        try rig.meet()
        #expect(meeting.page != .coachesFull(isUntold: true) && rig.radio.dialledAs != nil)
        meeting.pairAgain()
        rig.radio.deliver()
        rig.coach.waitForNewPhone()
        if meeting.coachName == nil { try rig.choose("Sam") }
        rig.radio.deliver()
        #expect(meeting.page == .waitingForCoach)
        rig.coach.accept()
        rig.radio.deliver()
        try rig.scan()
        let code = try rig.shownCode()
        rig.coach.theyMatch()
        meeting.theyMatch(code)
        rig.radio.deliver()
        #expect(try meeting.page == .paired && rig.book.records().count == CoachBook.maxCoaches)
    }

    @Test("Another coach under a saved one's name is turned away once the phone knows their key, with nothing saved here")
    func fullWithNamesake() throws {
        let rig = try Rig(), meeting = try rig.meeting
        try rig.save("Sam", coachKey: .init())
        for place in 2...CoachBook.maxCoaches { try rig.save("Dana \(place)", coachKey: .init()) }
        let before = try rig.saved()
        rig.coach.waitForNewPhone()
        try rig.choose("Sam")
        rig.radio.deliver()
        meeting.pairAgain()
        rig.radio.deliver()
        rig.coach.waitForNewPhone()
        if meeting.coachName == nil { try rig.choose("Sam") }
        rig.radio.deliver()
        rig.coach.accept()
        rig.radio.deliver()
        try rig.scan()
        let code = try rig.shownCode()
        rig.coach.theyMatch()
        meeting.theyMatch(code)
        rig.radio.deliver()
        // The coach's device saves first, so the page doesn't say that nothing was shared.
        #expect(meeting.page == .coachesFull(isUntold: false))
        #expect(try rig.saved() == before)
    }

    @Test("Rows the rules refuse aren't shown, and the list is short")
    func rows() throws {
        let rig = try Rig(), meeting = try rig.meeting
        rig.radio.neighbours = [CoachListing(id: "a", name: "Sam\u{202E}", number: "1111"), CoachListing(id: "b", name: "Kim", number: "12345"), CoachListing(id: "c", name: "Dana", number: "1067")]
        #expect(meeting.rows.map(\.id) == ["c"])
        rig.radio.neighbours = (0..<300).map { CoachListing(id: "\($0)", name: "Coach \($0)", number: "1000") }
        #expect(meeting.rows.count == CoachMeeting.mostRows)
        meeting.choose("not there")
        #expect(meeting.page == .list(knowsSomeone: false))
    }

    @Test("A radio that has had too many joins broken off starts its list afresh")
    func tooManyJoins() throws {
        let rig = try Rig(), radio = FussyRadio()
        let meetingMade = CoachMeeting.make(store: rig.store, radio: { radio }, tickEvery: nil, background: rig.background)
        let meeting = try #require(meetingMade)
        radio.failure = .tooManyUnfinishedJoins
        meeting.choose("a")
        #expect(meeting.page == .list(knowsSomeone: false) && radio.looks == 2 && radio.stops == 1)
        radio.failure = .listingGone
        meeting.choose("a")
        #expect(meeting.page == .list(knowsSomeone: false) && radio.looks == 2)
        radio.failure = .radio("no")
        meeting.choose("a")
        #expect(meeting.page == .pairingStopped(mayComeBack: false))
    }

    /// A radio that dials nobody.
    @MainActor private final class FussyRadio: CoachMeetingRadio {
        let listings = [CoachListing(id: "a", name: "Sam", number: "4821")]
        var onEvent: ((CoachRadioEvent) -> Void)?
        var failure = ProximityHostedError.busy
        private(set) var looks = 0, stops = 0
        func look() { looks += 1 }
        func stopLooking() { stops += 1 }
        func dial(_ id: String, as name: String) throws { throw failure }
        func send(_ message: Data) {}
        func leave() {}
        func appBecameActive() {}
    }
}
