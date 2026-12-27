import CryptoKit
@testable import Fernlet
import FernletCoachPairing
import FernletDomainModel
import FernletLock
import Foundation
import Testing

/// When there is no meeting, and what ends one.
@MainActor
@Suite(.serialized, .coachMeetingOn) struct CoachMeetingStopTests {
    private typealias Rig = CoachMeetingRig

    @Test("None while the feature is off, in a decoy, during a wipe, or below the radios' age, and then no radio is made")
    func door() throws {
        let rig = try Rig()
        func isMade() -> Bool {
            var made = false
            let meeting = CoachMeeting.make(store: rig.store, radio: { made = true; return rig.radio }, tickEvery: nil, background: rig.background)
            meeting?.stop()
            #expect(made == (meeting != nil))
            return made
        }
        #expect(isMade())
        CoachMeetingFeature.$testOverride.withValue(false) { #expect(!isMade()) }
        rig.store.duressSessionActive = true
        #expect(!isMade())
        rig.store.duressSessionActive = false
        #expect(isMade())
        rig.store.ageAssurance.applyDetermination(lowerBound: 5, upperBound: 9, provenance: .guardianDeclared)
        #expect(!isMade())
    }

    @Test("A decoy's start and a lock end it at once, with a goodbye, and nothing that comes later does anything")
    func ends() throws {
        for end in ["decoy", "lock", "stop"] {
            let rig = try Rig(), meeting = try rig.meeting, plan = try rig.plan(), record = try rig.save()
            rig.links.planSwim(on: 0)
            rig.coach.give(plan)
            try rig.meet()
            #expect(meeting.items.count == 1)
            let sent = rig.radio.saidByPhone.count, before = try rig.saved()
            switch end {
            case "decoy": rig.store.duressSessionActive = true
            case "lock": rig.store.lockState = .locked(cooldownDeadline: nil)
            default: meeting.stop()
            }
            #expect(meeting.isStopped && meeting.page == .nobody && meeting.items.isEmpty && meeting.rows.isEmpty && meeting.coachName == nil)
            #expect(!rig.radio.isLooking && rig.radio.onEvent == nil && rig.store.coachMeeting == nil)
            #expect(rig.radio.saidByPhone.count == sent + 1, "the goodbye, and nothing else")
            rig.radio.sayAsCoach(Data([1, 2, 3]))
            rig.radio.deliver()
            #expect(rig.coach.handOverStage == .ended(.cancelled, by: .theOther))
            meeting.tick()
            meeting.decisionMade(on: plan.id)
            meeting.tryAgain()
            meeting.pairAgain()
            meeting.backToList()
            meeting.appBecameActive()
            meeting.appWentToBackground()
            meeting.stop()
            rig.coach.waitForNewPhone()
            #expect(meeting.rows.isEmpty && !rig.radio.isLooking && rig.radio.saidByPhone.count == sent + 1 && rig.background.begun == 0)
            #expect(try rig.saved() == before && rig.book.records().map(\.id) == [record.id])
            #expect(try rig.bench.inbox.contents().waiting.count == 1, "what waits for a decision stays")
        }
    }

    @Test("The end of a decoy ends one too, and a lock that was there already does not")
    func otherEdges() throws {
        let rig = try Rig()
        rig.store.lockState = .locked(cooldownDeadline: nil)
        let meeting = try rig.meeting
        rig.store.lockState = .locked(cooldownDeadline: nil)
        #expect(!meeting.isStopped)
        rig.store.duressSessionActive = false
        #expect(!meeting.isStopped)
        rig.store.lockState = .notConfigured
        #expect(!meeting.isStopped)
        rig.store.duressSessionActive = true
        #expect(meeting.isStopped)
    }

    @Test("Delete everything ends it and takes the coaches")
    func wipe() async throws {
        let rig = try Rig(), meeting = try rig.meeting
        try rig.save()
        try rig.meet()
        _ = await rig.store.deleteAllData(includingHealthKitSamples: false)
        #expect(try meeting.isStopped && rig.saved().isEmpty && !rig.radio.isLooking)
    }

    @Test("Where a meeting isn't allowed any more, the next thing that happens ends it instead of being done")
    func lateGuard() throws {
        for step in 0..<4 {
            let rig = try Rig(), meeting = try rig.meeting, code = try rig.reachCompare()
            rig.coach.theyMatch()
            CoachMeetingFeature.$testOverride.withValue(false) {
                switch step {
                case 0: meeting.theyMatch(code)
                case 1: meeting.tick()
                case 2: meeting.decisionMade(on: UUID())
                default: rig.radio.deliver()
                }
                #expect(meeting.isStopped)
                rig.radio.deliver()
            }
            #expect(try rig.saved().isEmpty && rig.coach.phones.isEmpty)
        }
    }

    @Test("Behind other apps it goes on until iOS says that the time is up")
    func background() throws {
        let rig = try Rig(), meeting = try rig.meeting, tasks = Grace()
        meeting.appWentToBackground()
        meeting.appWentToBackground()
        #expect(rig.background.begun == 1 && !rig.background.open.isEmpty)
        meeting.appBecameActive()
        #expect(rig.background.open.isEmpty && !meeting.isStopped && rig.radio.timesBecameActive == 1)

        let otherMade = CoachMeeting.make(store: rig.store, radio: { rig.radio }, tickEvery: nil, background: tasks)
        let other = try #require(otherMade)
        #expect(meeting.isStopped, "there is one at a time")
        other.appWentToBackground()
        #expect(!other.isStopped)
        tasks.expire?()
        #expect(other.isStopped && tasks.ended == [7])

        tasks.token = 0
        let thirdMade = CoachMeeting.make(store: rig.store, radio: { rig.radio }, tickEvery: nil, background: tasks)
        let third = try #require(thirdMade)
        third.appWentToBackground()
        #expect(third.isStopped, "iOS gives no time")
    }

    /// Time from iOS that ends when the test says so.
    @MainActor private final class Grace: SealedBackupBackgroundTaskAsserting {
        var token = 7, expire: (@MainActor () -> Void)?, ended: [Int] = []
        func begin(_ name: String, onExpiry: @escaping @MainActor () -> Void) -> Int {
            expire = onExpiry
            return token
        }
        func end(_ token: Int) { ended.append(token) }
    }

    @Test("Printed or dumped, nothing shows a name, a number, a code or an id")
    func unprinted() throws {
        let rig = try Rig(), meeting = try rig.meeting, record = try rig.save("Samira", coachKey: .init())
        rig.coach.waitForNewPhone()
        let row = try #require(meeting.rows.first)
        rig.coach.give(try rig.plan())
        let code = try rig.reachCompare(), page = meeting.page
        rig.coach.theyMatch()
        meeting.theyMatch(code)
        rig.radio.deliver()
        let item = try #require(meeting.items.first), listing = CoachListing(id: "x", name: "Sam", number: "4821")
        var dumped = ""
        for thing in [meeting, row, page, item, listing, record] as [Any] {
            dump(thing, to: &dumped)
            dumped += "\(thing) \(String(reflecting: thing))\n"
        }
        for secret in ["Sam", "4821", code.digits, item.id.uuidString, record.id.uuidString, "Winter"] { #expect(!dumped.contains(secret)) }
    }

    @Test("The ticks come by themselves, and stop with the attempt")
    func ticks() async throws {
        let rig = try Rig()
        try rig.save()
        rig.coach.waitForKnownPhone()
        let meetingMade = CoachMeeting.make(store: rig.store, radio: { rig.radio }, now: { rig.clock }, tickEvery: .milliseconds(1), background: rig.background)
        let meeting = try #require(meetingMade)
        meeting.choose(try #require(meeting.rows.first).id)
        rig.radio.deliver(atMost: 1)
        rig.clock += .seconds(31)
        // Turns, not seconds: a busy machine may take long over each.
        for _ in 0..<5_000 where meeting.page != .unreached { try await Task.sleep(for: .milliseconds(2)) }
        #expect(meeting.page == .unreached)
    }
}
