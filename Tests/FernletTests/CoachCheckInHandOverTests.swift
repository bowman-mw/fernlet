import CryptoKit
@testable import Fernlet
@testable import FernletCoachPairing
import FernletDomainModel
import Foundation
import Testing

/// A looked-over check-in on its way: from made-up facts to what the coach's own key opens on the other device.
@MainActor
@Suite(.serialized, .coachMeetingOn) struct CoachCheckInHandOverTests {
    private typealias Rig = CoachMeetingRig

    /// A phone, a saved coach who has a key for check-ins or not, and one check-in for them.
    @MainActor private struct Bench {
        static let handedAt = Date(timeIntervalSince1970: 1_798_000_300)
        let rig: Rig, record: CoachRecord, handOver: CoachCheckInHandOver, draft: CoachCheckInDraft, key: ReceivingPrivateKey

        init(hasKey: Bool = true, _ handingTo: ((Rig, CoachRecord) throws -> CoachRecord)? = nil) throws {
            key = try CheckInSamples.receivingKey(1)
            rig = try Rig(coach: CoachDeviceDouble(standing: try Self.standing(1, hasKey ? key : nil)))
            let saved = try rig.save()
            record = try handingTo?(rig, saved) ?? saved
            draft = CoachCheckInDraft(try CheckInDraftSamples.facts(), CheckInDraftSamples.choices(), now: CheckInDraftSamples.now)
            handOver = CoachCheckInHandOver(draft, switches: CheckInDraftSamples.choices().toRemember, for: record, store: rig.store, now: { Self.handedAt })
        }

        static func standing(_ edition: UInt32, _ key: ReceivingPrivateKey?, coach: UInt8 = 1) throws -> CoachStanding {
            try #require(CoachStanding(coach: HandOverSamples.id(coach), edition: edition, receivingKey: key?.publicHalf.bytes, removedDevices: []))
        }

        var meeting: CoachMeeting { get throws { try rig.meeting } }
        var page: CoachCheckInHandOver.Page? { get throws { handOver.page(in: try rig.meeting) } }
        /// What the coach's device has of check-ins, opened with `key`.
        func opened(with key: ReceivingPrivateKey? = nil) throws -> [CheckInFile.Opened] {
            try rig.coach.checkIns.values.map { try CheckInFile.open($0, with: [key ?? self.key]) }
        }
        func memory() throws -> CoachCheckInMemory { try rig.book.checkIns(for: record.id) }

        /// Delivers so many messages, and follows the meeting after each, as the page does.
        func go(_ most: Int = 2_000) throws {
            handOver.follow(try meeting)
            for _ in 0..<most where !rig.radio.isQuiet {
                rig.radio.deliver(atMost: 1)
                handOver.follow(try meeting)
            }
        }

        /// Connected, with the first piece of it there and the rest on the line.
        func goPartOfTheWay() throws {
            try rig.meet()
            // The offer, the coach's yes and one piece.
            try go(3)
            let going = try #require(try meeting.checkIn)
            try #require(going.reply == nil && going.bytes > HandOverFile.pieceBytes && rig.coach.checkIns.isEmpty && !rig.radio.isQuiet)
        }
    }

    // MARK: All the way

    @Test("It goes once the coach is there, opens with their key, is what was looked over and is signed by this phone")
    func goes() throws {
        let bench = try Bench(), meeting = try bench.meeting
        bench.handOver.follow(meeting)
        #expect(try bench.page == nil && meeting.checkIn == nil, "nobody is connected")
        try bench.rig.meet()
        bench.handOver.follow(meeting)
        let going = try #require(meeting.checkIn)
        #expect(try bench.page == .handing(sent: 0, of: going.bytes))
        try bench.go()
        #expect(try bench.page == .handed(Bench.handedAt) && bench.handOver.handedAt == Bench.handedAt)
        let opened = try #require(try bench.opened().first), own = try #require(bench.rig.bench.keys.kept[bench.record.id])
        #expect(bench.rig.coach.checkIns.count == 1 && opened.id == going.id && opened.checkIn == bench.draft.checkIn)
        #expect(opened.sender == own.publicKey.rawRepresentation && opened.receivingKey == bench.key.publicHalf)
        // Looking on doesn't give it again.
        try bench.go()
        #expect(bench.rig.coach.checkIns.count == 1)
    }

    @Test("The list of what was sent knows the kinds and the day, and nothing of what was in it")
    func noted() throws {
        let bench = try Bench()
        #expect(try bench.memory() == CoachCheckInMemory())
        try bench.rig.meet()
        try bench.go()
        let id = try #require(bench.rig.coach.checkIns.keys.first), memory = try bench.memory()
        #expect(try memory.sent == [.init(id: id, at: Bench.handedAt, until: CheckInDraftSamples.day(13), parts: CheckInDraftSamples.everything.map(\.rawValue).sorted())])
        #expect(memory.lastSwitches == CheckInDraftSamples.everything.subtracting([.injuryNotes, .avoid]) && memory.done.isEmpty)
        let file = String(decoding: try JSONEncoder().encode(memory), as: UTF8.self)
        for value in ["Marker", "164237", "56789", "31577", "13119", "knee", "shoulder", "lunge", "minutes"] { #expect(!file.contains(value), "\(value) was kept") }
        #expect(try !String(contentsOf: bench.rig.bench.fileURL, encoding: .utf8).contains("Marker"))
    }

    @Test("Done closes the meeting, or goes on to what the coach handed over")
    func done() throws {
        for hasPlan in [false, true] {
            let bench = try Bench()
            if hasPlan { bench.rig.coach.give(try bench.rig.plan()) }
            try bench.rig.meet()
            try bench.go()
            #expect(try bench.page == .handed(Bench.handedAt) && !bench.handOver.isRead)
            #expect(try bench.handOver.read(in: bench.meeting) == hasPlan)
            #expect(try bench.page == nil && bench.handOver.isRead)
        }
    }

    // MARK: A connection that goes

    @Test("After a drop that mends itself it goes on")
    func drop() throws {
        let bench = try Bench()
        try bench.goPartOfTheWay()
        let id = try #require(try bench.meeting.checkIn?.id)
        bench.rig.radio.drop()
        try bench.go()
        #expect(try bench.page == .dropped)
        bench.rig.radio.comeBack()
        try bench.go()
        #expect(try bench.page == .handed(Bench.handedAt) && Array(bench.rig.coach.checkIns.keys) == [id])
        #expect(try bench.opened().map(\.checkIn) == [bench.draft.checkIn])
    }

    @Test("Lost for good, the very same file goes again at the next connection, from where it stopped")
    func again() throws {
        let bench = try Bench()
        try bench.goPartOfTheWay()
        let first = try #require(try bench.meeting.checkIn)
        bench.rig.radio.drop()
        bench.rig.radio.neverComesBack()
        try bench.go()
        #expect(try bench.page == .dropped && bench.memory().sent.isEmpty)
        bench.rig.coach.waitForKnownPhone()
        let said = bench.rig.radio.saidByPhone.count
        bench.handOver.tryAgain(in: try bench.meeting)
        try bench.go()
        #expect(try bench.page == .handed(Bench.handedAt) && Array(bench.rig.coach.checkIns.keys) == [first.id])
        // Another file under this id would have started over.
        #expect(bench.rig.radio.saidByPhone.dropFirst(said).reduce(0) { $0 + $1.count } < first.bytes)
        #expect(try bench.opened().map(\.checkIn) == [bench.draft.checkIn] && bench.memory().sent.map(\.id) == [first.id])
    }

    @Test("When the coach has a new key by then, it is locked again for that one, as another file")
    func newKey() throws {
        let bench = try Bench(), second = try CheckInSamples.receivingKey(2)
        try bench.goPartOfTheWay()
        let first = try #require(try bench.meeting.checkIn?.id)
        bench.rig.radio.drop()
        bench.rig.radio.neverComesBack()
        try bench.go()
        bench.rig.coach.standing = try Bench.standing(2, second)
        bench.rig.coach.waitForKnownPhone()
        bench.handOver.tryAgain(in: try bench.meeting)
        try bench.go()
        let opened = try bench.opened(with: second)
        #expect(opened.map(\.checkIn) == [bench.draft.checkIn] && opened.first?.id != first)
        #expect(throws: CheckInFile.Unopened.otherKey) { try bench.opened() }
    }

    // MARK: No key

    @Test("Without a key for check-ins on this phone it waits, and goes once the coach has one")
    func noKey() throws {
        let bench = try Bench(hasKey: false)
        try bench.rig.meet()
        try bench.go()
        #expect(try bench.page == .noKey && bench.meeting.checkIn == nil && bench.rig.coach.checkIns.isEmpty)
        bench.rig.coach.standing = try Bench.standing(2, bench.key)
        bench.handOver.tryAgain(in: try bench.meeting)
        try bench.go()
        #expect(try bench.page == nil, "the list is up")
        try bench.rig.meet()
        try bench.go()
        #expect(try bench.page == .handed(Bench.handedAt) && bench.opened().map(\.checkIn) == [bench.draft.checkIn])
    }

    @Test("When the coach's device waits for its own key, the same one goes with another try")
    func noKeyYet() throws {
        let bench = try Bench()
        bench.rig.coach.refusesCheckIns = .noKeyYet
        try bench.rig.meet()
        try bench.go()
        let id = try #require(try bench.meeting.checkIn?.id)
        #expect(try bench.page == .noKey && bench.handOver.handedAt == nil && bench.memory().sent.isEmpty)
        bench.rig.coach.refusesCheckIns = nil
        bench.handOver.tryAgain(in: try bench.meeting)
        try bench.go()
        #expect(try bench.page == .handed(Bench.handedAt) && Array(bench.rig.coach.checkIns.keys) == [id])
    }

    // MARK: Not taken

    @Test("Every other no is said, and nothing is noted", arguments: [HandOverFileReply.notWanted, .receivingOff, .noRoom, .couldNotSave, .cannotOpen, .notGenuine, .needsUpdate])
    func refused(_ reply: HandOverFileReply) throws {
        let bench = try Bench(), page = reply == .needsUpdate ? CoachCheckInHandOver.Page.coachIsOld : .notTaken
        bench.rig.coach.refusesCheckIns = reply
        try bench.rig.meet()
        try bench.go()
        #expect(try bench.page == page && bench.handOver.handedAt == nil && bench.memory() == CoachCheckInMemory())
    }

    @Test("Trying again after a no says it again when nothing changed: the page doesn't go away without a word",
          arguments: [HandOverFileReply.notWanted, .receivingOff, .noRoom, .couldNotSave, .cannotOpen, .notGenuine, .needsUpdate])
    func refusedAgain(_ reply: HandOverFileReply) throws {
        let bench = try Bench()
        bench.rig.coach.refusesCheckIns = reply
        try bench.rig.meet()
        try bench.go()
        let page = try bench.page
        bench.handOver.tryAgain(in: try bench.meeting)
        try bench.go()
        #expect(try page != nil && bench.page == page && bench.handOver.handedAt == nil)
    }

    @Test("After an answer that is final, another try really asks again")
    func takenAfterAll() throws {
        let bench = try Bench()
        bench.rig.coach.refusesCheckIns = .cannotOpen
        try bench.rig.meet()
        try bench.go()
        #expect(try bench.page == .notTaken)
        bench.rig.coach.refusesCheckIns = nil
        bench.handOver.tryAgain(in: try bench.meeting)
        try bench.go()
        #expect(try bench.page == .handed(Bench.handedAt) && bench.opened().map(\.checkIn) == [bench.draft.checkIn])
    }

    // MARK: Whose it is

    @Test("Another saved coach gets nothing of it")
    func anotherCoach() throws {
        let bench = try Bench { rig, _ in
            let riley = try rig.save("Riley", coachKey: .init())
            try rig.book.keep(try Bench.standing(1, CheckInSamples.receivingKey(3), coach: 2), for: riley.id)
            return riley
        }
        try bench.rig.meet()
        try bench.go()
        #expect(try bench.meeting.connectedCoachID == HandOverSamples.id(1) && bench.meeting.checkIn == nil && bench.page == nil)
        #expect(bench.rig.coach.checkIns.isEmpty && bench.handOver.handedAt == nil)
    }

    @Test("The same coach, paired again since, gets it, and it is noted with the pairing there is now")
    func pairedAgain() throws {
        let bench = try Bench { rig, saved in
            let old = try rig.save("Sam", coachKey: .init())
            try rig.book.keep(rig.coach.standing, for: old.id)
            let known = try rig.book.record(old.id)
            try rig.book.replace(with: try rig.book.takeOut(saved.id), standing: rig.coach.standing)
            return known
        }
        try bench.rig.meet()
        try bench.go()
        #expect(try bench.page == .handed(Bench.handedAt) && bench.opened().map(\.checkIn) == [bench.draft.checkIn])
        let now = try #require(try bench.rig.book.records().first)
        #expect(try now.id != bench.record.id && bench.rig.book.checkIns(for: now.id).sent.count == 1)
    }

    @Test("A coach who was removed gets nothing")
    func removed() throws {
        let bench = try Bench()
        try bench.rig.meet()
        try bench.rig.book.remove(bench.record.id)
        try bench.go()
        #expect(try bench.page == nil && bench.meeting.checkIn == nil && bench.rig.coach.checkIns.isEmpty)
    }

    @Test("When a decoy opens on the way, nothing whole reaches the coach, and nothing is shown or noted")
    func decoy() throws {
        let bench = try Bench(), meeting = try bench.meeting
        try bench.rig.meet()
        // Only the offer is there. What is on the line already can't be called back, so the coach's yes is still on its way.
        try bench.go(1)
        try #require(meeting.checkIn?.reply == nil && meeting.checkIn != nil && !bench.rig.radio.isQuiet)
        let said = bench.rig.radio.saidByPhone.reduce(0) { $0 + $1.count }
        bench.rig.store.duressSessionActive = true
        bench.handOver.follow(meeting)
        bench.rig.radio.deliver()
        bench.handOver.follow(meeting)
        #expect(bench.rig.coach.checkIns.isEmpty && bench.handOver.page(in: meeting) == nil && bench.handOver.handedAt == nil && meeting.checkIn == nil)
        bench.handOver.tryAgain(in: meeting)
        bench.rig.radio.deliver()
        #expect(bench.rig.coach.checkIns.isEmpty && bench.handOver.page(in: meeting) == nil)
        #expect(try bench.memory().sent.isEmpty)
        #expect(bench.rig.radio.saidByPhone.reduce(0) { $0 + $1.count } - said < 1_024, "a goodbye at most")
    }
}
