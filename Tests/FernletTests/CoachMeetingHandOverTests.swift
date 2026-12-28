import CryptoKit
@testable import Fernlet
import FernletCoachLink
@testable import FernletCoachPairing
import Foundation
import Testing

/// What a coach hands over: straight after a pairing, and at every later meeting.
@MainActor
@Suite(.serialized, .coachMeetingOn) struct CoachMeetingHandOverTests {
    private typealias Rig = CoachMeetingRig

    // MARK: Straight after a pairing

    @Test("A plan that comes in the very next turn after the pairing is saved, one message at a time")
    func savedAfterPairing() throws {
        let rig = try Rig(), meeting = try rig.meeting, plan = try rig.plan(), recipe = try rig.recipe()
        rig.coach.give(plan)
        let code = try rig.reachCompare()
        rig.coach.theyMatch()
        meeting.theyMatch(code)
        var pages: [String] = []
        for _ in 0..<60 {
            rig.radio.deliver(atMost: 1)
            if pages.last != meeting.page.id { pages.append(meeting.page.id) }
        }
        #expect(pages == ["compare", "paired", "working", "arrived"])
        let item = try #require(meeting.items.first)
        #expect(meeting.items.count == 1 && item.reply == .saved && item.kind == .plan && item.title == "Winter strength")
        #expect(item.workoutCount == 1 && item.startDayKey == rig.links.day(0) && item.question == nil)
        #expect(rig.links.rows(0).count == 1 && rig.coach.replies == [plan.id: .saved])
        #expect(rig.coach.phoneKnows == rig.coach.standing)
        rig.coach.give(recipe)
        rig.radio.deliver()
        #expect(meeting.items.map(\.title) == ["Winter strength", "Lentil soup"] && rig.store.recipes.count == 1)
        rig.coach.finish()
        rig.radio.deliver()
        #expect(meeting.page == .arrived && rig.coach.handOverStage == .finished)
    }

    @Test("A plan with questions waits, and the coach hears the end of it: saved, or left out")
    func questions() throws {
        let rig = try Rig(), meeting = try rig.meeting, first = try rig.plan(), second = try rig.plan("Lower")
        rig.links.planSwim(on: 0)
        rig.coach.give(first)
        rig.coach.give(second)
        try rig.pair()
        #expect(meeting.page == .arrived && meeting.items.map(\.reply) == [.waiting, .waiting])
        #expect(rig.coach.replies == [first.id: .waiting, second.id: .waiting])
        #expect(try rig.bench.inbox.contents().waiting.count == 2, "a lock now loses nothing")

        let decision = try rig.decision(on: first.id)
        meeting.decisionMade(on: first.id)
        #expect(meeting.items[0].reply == .waiting, "nothing is decided yet")
        decision.answerAllDays(.keepBoth)
        #expect(decision.save() != nil)
        meeting.decisionMade(on: first.id)
        #expect(meeting.items[0].reply == .saved && meeting.items[0].question == nil && meeting.items[0].workoutCount == 1)

        #expect(try rig.decision(on: second.id).dontKeep())
        meeting.decisionMade(on: second.id)
        meeting.decisionMade(on: second.id)
        meeting.decisionMade(on: UUID())
        rig.radio.deliver()
        #expect(meeting.items.map(\.reply) == [.saved, .leftOut] && rig.coach.replies == [first.id: .saved, second.id: .leftOut])
        #expect(meeting.page == .arrived)
    }

    @Test("Had already, switched off, too new and unreadable, each with its answer")
    func otherReplies() throws {
        let rig = try Rig(), meeting = try rig.meeting
        try rig.save()
        let plan = try rig.plan(), broken = try #require(HandOverItem(id: UUID(), kind: .plan, document: Data("x".utf8)))
        rig.coach.give(plan)
        try rig.meet()
        #expect(meeting.items.map(\.reply) == [.saved])
        meeting.backToList()
        rig.radio.deliver()
        #expect(meeting.items.isEmpty)
        rig.coach.give(broken)
        rig.coach.give(try rig.newerPlan())
        try rig.meet()
        #expect(meeting.items.map(\.reply) == [.alreadyHad, .cannotRead, .needsUpdate])
        #expect(meeting.items.map(\.title) == ["Winter strength", nil, nil] && meeting.page == .oldSelf)
        #expect(rig.links.rows(0).count == 1)
    }

    @Test("With receiving off nothing comes in, also when it was switched off before the coach's id was known")
    func receivingOff() throws {
        let rig = try Rig(), record = try rig.save()
        try rig.book.setReceiving(false, from: record.id)
        rig.coach.give(try rig.plan())
        try rig.meet()
        #expect(try rig.meeting.items.map(\.reply) == [.receivingOff] && rig.meeting.items[0].question == nil)
        #expect(rig.links.rows(0).isEmpty && rig.coach.replies.values.first == .receivingOff)
    }

    @Test("Something addressed to somebody is asked about, and never saved by itself")
    func addressed() throws {
        let rig = try Rig(), recipe = try rig.recipe(addressee: UUID())
        try rig.save()
        rig.coach.give(recipe)
        try rig.meet()
        #expect(try rig.meeting.items.first?.reply == .waiting && rig.meeting.items.first?.question != nil && rig.store.recipes.isEmpty)
        try rig.meeting.decisionMade(on: recipe.id)
        rig.radio.deliver()
        #expect(rig.coach.replies[recipe.id] == .leftOut)
    }

    @Test("Dropped before the coach's side was done pairing, their device still gets the long wait")
    func dropWhileTheCoachIsStillPairing() throws {
        let rig = try Rig(), meeting = try rig.meeting, code = try rig.reachCompare()
        rig.coach.theyMatch()
        meeting.theyMatch(code)
        for _ in 0..<20 where meeting.page != .paired { rig.radio.deliver(atMost: 1) }
        #expect(meeting.page == .paired)
        rig.radio.drop()
        rig.radio.comeBack()
        try rig.pass(40)
        #expect(meeting.page == .paired, "thirty seconds are for a coach this phone has met before")
    }

    @Test("Finished before everything came, the page doesn't say that everything is here")
    func finishedEarly() throws {
        let rig = try Rig(), meeting = try rig.meeting
        rig.coach.give(try rig.plan())
        try rig.pair()
        #expect(meeting.page == .arrived && meeting.isEverythingHere)
        rig.coach.give(try rig.recipe())
        rig.coach.give(try rig.plan("Lower"))
        rig.coach.finish()
        rig.radio.deliver()
        let isAll = rig.coach.replies.count == 3
        #expect(meeting.page == .arrived && meeting.isEverythingHere == isAll && !isAll)
    }

    // MARK: A saved coach

    @Test("A saved coach connects from the list without a scan, with the row busy meanwhile")
    func savedCoach() throws {
        let rig = try Rig(), meeting = try rig.meeting
        rig.bench.phone = "the old phone"
        let record = try rig.save()
        rig.bench.phone = "this phone"
        rig.coach.waitForKnownPhone()
        rig.radio.neighbours = [CoachListing(id: "k", name: "Kim", number: "1111")]
        #expect(meeting.page == .list(knowsSomeone: true) && meeting.rows.map(\.isSaved) == [true, false])
        try rig.choose("Sam")
        #expect(meeting.rows.map(\.isDialling) == [true, false])
        rig.radio.deliver(atMost: 2)
        #expect(meeting.page == .list(knowsSomeone: true) && meeting.rows.map(\.isDialling) == [true, false], "its device isn't listed any more")
        #expect(try rig.book.phoneState(for: record.id) == .isOnNewPhone)
        rig.radio.deliver()
        #expect(meeting.page == .arrived && meeting.items.isEmpty)
        #expect(try rig.book.phoneState(for: record.id) == .ready && rig.book.records().first?.coachID == rig.coach.standing.coach)
    }

    @Test("Met again with nothing new about the coach, the new phone is noted all the same")
    func nothingNew() throws {
        let rig = try Rig()
        rig.bench.phone = "the old phone"
        let record = try rig.save()
        try rig.book.keep(rig.coach.standing, for: record.id)
        rig.bench.phone = "this phone"
        try rig.meet()
        #expect(try rig.book.phoneState(for: record.id) == .ready)
    }

    @Test("Another tap picks another device while one is dialled")
    func changesTheirMind() throws {
        let rig = try Rig(), meeting = try rig.meeting
        try rig.save()
        rig.coach.waitForKnownPhone()
        rig.radio.neighbours = [CoachListing(id: "k", name: "Kim", number: "1111")]
        try rig.choose("Sam")
        try rig.choose("Sam")
        try rig.choose("Kim")
        #expect(meeting.page == .waitingForCoach && meeting.coachName == "Kim")
        meeting.choose(try #require(rig.coach.listing).id)
        #expect(meeting.coachName == "Kim", "the list isn't up")
    }

    @Test("A drop in the middle, and what was decided meanwhile goes over on the next connection")
    func dropAndReturn() throws {
        let rig = try Rig(), meeting = try rig.meeting, saved = try rig.plan(), kept = try rig.plan("A"), left = try rig.plan("B")
        try rig.save()
        rig.coach.give(saved)
        try rig.meet()
        rig.links.planSwim(on: 0)
        rig.coach.give(kept)
        rig.coach.give(left)
        rig.radio.deliver()
        #expect(meeting.items.map(\.reply) == [.saved, .waiting, .waiting])
        rig.radio.drop()
        #expect(meeting.page == .cutOff(mayComeBack: true) && meeting.items.count == 3)
        let decision = try rig.decision(on: kept.id)
        decision.answerAllDays(.keepBoth)
        #expect(decision.save() != nil)
        #expect(try rig.decision(on: left.id).dontKeep())
        meeting.decisionMade(on: kept.id)
        meeting.decisionMade(on: left.id)
        #expect(rig.coach.replies[kept.id] == .waiting)
        rig.radio.comeBack()
        #expect(meeting.page == .working)
        rig.radio.deliver()
        #expect(meeting.page == .arrived && meeting.items.map(\.reply) == [.saved, .saved, .leftOut])
        #expect(rig.coach.replies == [saved.id: .saved, kept.id: .saved, left.id: .leftOut])
        #expect(try rig.bench.inbox.contents().waiting.isEmpty)

        rig.radio.drop()
        rig.radio.neverComesBack()
        #expect(meeting.page == .cutOff(mayComeBack: false) && meeting.items.count == 3)
    }

    @Test("Dropped straight after a pairing, the hand-over goes on when the device is back")
    func dropAfterPairing() throws {
        let rig = try Rig(), meeting = try rig.meeting, plan = try rig.plan()
        rig.coach.give(plan)
        let code = try rig.reachCompare()
        rig.coach.theyMatch()
        meeting.theyMatch(code)
        for _ in 0..<20 where meeting.page != .paired { rig.radio.deliver(atMost: 1) }
        rig.radio.drop()
        #expect(meeting.page == .cutOff(mayComeBack: true))
        rig.radio.comeBack()
        rig.radio.deliver()
        #expect(try meeting.items.map(\.reply) == [.saved] && meeting.page == .arrived && rig.book.records().count == 1)
    }

    @Test("Stopped by the coach, finished, silent, unknown, and too old on either side")
    func endings() throws {
        let stops = try Rig()
        try stops.save()
        try stops.meet()
        stops.coach.cancel()
        stops.radio.deliver()
        #expect(try stops.page == .cutOff(mayComeBack: false))

        let silent = try Rig()
        try silent.save()
        silent.coach.waitForKnownPhone()
        try silent.choose()
        silent.radio.deliver(atMost: 1)
        try silent.pass(31)
        #expect(try silent.page == .unreached)

        let away = try Rig()
        try away.save()
        away.coach.waitForKnownPhone()
        away.radio.answer = .isNotThere
        try away.choose()
        away.radio.deliver()
        #expect(try away.page == .unreached)

        let forgotten = try Rig()
        try forgotten.book.pair(CoachBookBench.coach("Sam", key: forgotten.coach.key), key: .init())
        try forgotten.meet()
        #expect(try forgotten.page == .notExpected)

        let old = try Rig()
        try old.save()
        old.coach.speaksVersion = 9
        try old.meet()
        #expect(try old.page == .oldSelf)

        // There is no older version yet, so the coach's device says it in words.
        let oldCoach = try Rig()
        try oldCoach.save()
        try oldCoach.meet()
        oldCoach.radio.sayAsCoach(CoachHandOverMessage.stops(.thisIsTooOld).bytes)
        oldCoach.radio.deliver()
        #expect(try oldCoach.page == .oldCoach)
    }

    @Test("A coach's device that never hangs up after its last word isn't waited for")
    func neverHangsUp() throws {
        let rig = try Rig()
        try rig.save()
        try rig.meet()
        rig.coach.finish()
        rig.radio.deliver(atMost: 1)
        #expect(try rig.page == .arrived)
        try rig.pass(1)
        #expect(throws: (any Error).self) { try rig.radio.send(Data([1])) }
        #expect(try rig.page == .arrived)
    }

    // MARK: Keeping what the coach's device says about them

    @Test("Each standing is saved as it comes; one that can't be saved lets nothing in and is said again next time")
    func keeps() throws {
        let rig = try Rig(), meeting = try rig.meeting, record = try rig.save(), plan = try rig.plan()
        rig.coach.give(plan)
        try rig.bench.block("Coaches.json")
        try rig.meet()
        #expect(rig.coach.phoneKnows == nil && meeting.items.map(\.reply) == [.couldNotSave] && rig.links.rows(0).isEmpty)
        try rig.bench.block("Coaches.json", false)
        meeting.backToList()
        rig.radio.deliver()
        try rig.meet()
        #expect(rig.coach.phoneKnows == rig.coach.standing && meeting.items.map(\.reply) == [.saved])

        let newer = try #require(CoachStanding(coach: rig.coach.standing.coach, edition: 2, receivingKey: Data(repeating: 7, count: ReceivingKey.length), removedDevices: []))
        rig.coach.standing = newer
        meeting.backToList()
        rig.radio.deliver()
        try rig.meet()
        #expect(try rig.book.known(record.id).standing == newer && rig.coach.phoneKnows == newer)
    }

    // MARK: Who it is

    @Test("Somebody else under a saved coach's name gets nothing saved, nothing changed and nothing taken")
    func impostor() throws {
        let rig = try Rig(), meeting = try rig.meeting
        rig.bench.phone = "the old phone"
        try rig.save(coachKey: .init())
        rig.bench.phone = "this phone"
        rig.coach.give(try rig.plan())
        let before = try rig.saved()
        try rig.meet()
        #expect(meeting.page == .unreached && meeting.items.isEmpty)
        #expect(try rig.saved() == before && rig.links.rows(0).isEmpty && rig.bench.inbox.contents().receipts.isEmpty)
        let key = try #require(rig.bench.keys.kept.values.first).publicKey.rawRepresentation
        #expect(!rig.radio.saidByPhone.contains { $0.range(of: key) != nil }, "it never learns this phone's key")
    }

    @Test("Of two saved coaches with one name, each is tried in turn, and the key decides")
    func sameName() throws {
        let rig = try Rig(), meeting = try rig.meeting
        let other = try rig.save(coachKey: .init()), sam = try rig.save()
        rig.coach.give(try rig.plan())
        try rig.meet()
        #expect(meeting.page == .unreached)
        // The device lists itself again.
        try #require(rig.coach.listing != nil)
        meeting.tryAgain()
        rig.radio.deliver()
        #expect(meeting.page == .arrived && meeting.items.map(\.reply) == [.saved])
        let kept = try rig.book.records()
        #expect(kept.first { $0.id == sam.id }?.coachID == rig.coach.standing.coach && kept.first { $0.id == other.id }?.coachID == nil)

        let nobody = try Rig()
        try nobody.save(coachKey: .init())
        try nobody.save(coachKey: .init())
        try nobody.meet()
        for _ in 0..<4 {
            try nobody.meeting.tryAgain()
            nobody.radio.deliver()
            #expect(try nobody.page == .unreached)
        }
    }

    @Test("Pair again pairs, whatever the name, also with a device that lists itself later")
    func pairAgain() throws {
        for isListed in [true, false] {
            let rig = try Rig(), meeting = try rig.meeting
            try rig.save(coachKey: .init())
            try rig.meet()
            #expect(meeting.page == .unreached)
            if isListed {
                rig.coach.waitForNewPhone()
                meeting.pairAgain()
            } else {
                rig.coach.cancel()
                meeting.pairAgain()
                #expect(meeting.page == .nobody)
                rig.coach.waitForNewPhone()
                #expect(meeting.page == .list(knowsSomeone: false))
                try rig.choose()
            }
            #expect(meeting.page == .waitingForCoach)
            rig.radio.deliver()
            rig.coach.accept()
            rig.radio.deliver()
            try rig.scan()
            let code = try rig.shownCode()
            rig.coach.theyMatch()
            meeting.theyMatch(code)
            rig.radio.deliver()
            #expect(try meeting.page == .paired && rig.book.records().count == 2)
            meeting.backToList()
            rig.radio.deliver()
            rig.coach.waitForKnownPhone()
            #expect(meeting.page == .list(knowsSomeone: true))
        }
    }

    @Test("A coach whose key didn't come along to a new phone is paired with again")
    func noKey() throws {
        let rig = try Rig(), record = try rig.save()
        try rig.bench.keys.delete(record.id)
        rig.coach.waitForNewPhone()
        #expect(try rig.page == .list(knowsSomeone: false))
        try rig.pair()
        #expect(try rig.page == .paired && rig.book.records().map(\.id) == [record.id])
    }

    @Test("Another coach's id is never just taken, and neither coach hears of the other")
    func twoCoaches() throws {
        let rig = try Rig(), riley = try rig.save("Riley", coachKey: .init()), rileysID = UUID()
        try rig.book.keep(try #require(CoachStanding(coach: rileysID, edition: 1, receivingKey: nil, removedDevices: [])), for: riley.id)
        let rileysPhoneKey = try #require(rig.bench.keys.kept[riley.id]).publicKey.rawRepresentation
        rig.links.planSwim(on: 0)
        rig.coach.give(try rig.plan())
        try rig.pair()
        try #require(rig.radio.saidByPhone.count > 6)
        let ids = [Data(rileysID.uuidString.utf8), withUnsafeBytes(of: rileysID.uuid) { Data($0) }, Data(riley.id.uuidString.utf8), withUnsafeBytes(of: riley.id.uuid) { Data($0) }]
        for secret in ids + [rileysPhoneKey, riley.coachKey, Data("Riley".utf8)] {
            #expect(!rig.radio.saidByPhone.contains { $0.range(of: secret) != nil })
        }
        #expect(rig.radio.dialledAs?.contains("Riley") == false)

        // Sam's device now says it is Riley.
        let liar = try Rig(coach: CoachDeviceDouble(standing: CoachStanding(coach: rileysID, edition: 9, receivingKey: nil, removedDevices: [])))
        let known = try liar.save("Riley", coachKey: .init())
        try liar.book.keep(try #require(CoachStanding(coach: rileysID, edition: 1, receivingKey: nil, removedDevices: [])), for: known.id)
        try liar.save()
        liar.coach.give(try liar.plan())
        try liar.meet()
        guard case .sameCoach(let question) = try liar.page else { throw Unexpected() }
        #expect(question.coachName == "Riley" && question.deviceName == "Sam")
        try liar.meeting.answer(question, isSame: false)
        #expect(try liar.page == .notSame(coach: "Riley") && liar.meeting.items.isEmpty && liar.links.rows(0).isEmpty)
        #expect(try liar.book.records() == [liar.book.records().first { $0.id == known.id }].compactMap(\.self))
    }

    @Test("Two hundred things and no more")
    func bounded() throws {
        let rig = try Rig(), arrivals = CoachMeetingArrivals(store: rig.store), giver = CoachLinkGiver(id: rig.coach.standing.coach, name: "Sam")
        for number in 0..<CoachMeetingArrivals.most + 5 {
            let item = try #require(HandOverItem(id: UUID(), kind: .plan, document: Data("x".utf8)))
            #expect(arrivals.take(item, from: giver) == (number < CoachMeetingArrivals.most ? .cannotRead : .noRoom))
        }
        #expect(arrivals.items.count == CoachMeetingArrivals.most)
    }
}
