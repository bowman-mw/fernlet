import CryptoKit
@testable import FernletCoachPairing
import Foundation
import Testing
@testable import Fernlet

/// A coach the person has comes with a new key: the person says whether it is them, and until then nothing on the phone changes.
@MainActor
@Suite(.serialized, .coachMeetingOn) struct CoachMeetingQuestionTests {
    private typealias Rig = CoachMeetingRig

    /// Samuel was paired before, and now their device, listed as Sam, has another key.
    private struct Before {
        let rig: Rig, old: CoachRecord, saved: [String]
    }

    private func samuel(isReceiving: Bool = true) throws -> Before {
        let rig = try Rig(coach: CoachDeviceDouble(standing: HandOverSamples.standing(edition: 3, key: 7)))
        try rig.save("Riley", coachKey: .init())
        let old = try rig.save("Samuel", coachKey: .init())
        try rig.book.keep(HandOverSamples.standing(edition: 5), for: old.id)
        if !isReceiving { try rig.book.setReceiving(false, from: old.id) }
        return Before(rig: rig, old: try #require(try rig.book.records().last), saved: try rig.saved())
    }

    private func question(_ rig: Rig) throws -> CoachMeetingQuestion {
        guard case .sameCoach(let question) = try rig.page else { throw Unexpected() }
        return question
    }

    // MARK: The question

    @Test("Both names are shown, nothing new is saved or taken, and the coach's device waits as long as it takes")
    func asks() throws {
        let before = try samuel(), rig = before.rig
        rig.coach.give(try rig.plan())
        try rig.pair()
        #expect(try question(rig) == CoachMeetingQuestion(coachName: "Samuel", pairedAt: before.old.pairedAt, deviceName: "Sam"))
        for _ in 0..<20 {
            try rig.pass(60)
            rig.coach.letTimePass(.seconds(60))
            rig.radio.deliver()
        }
        #expect(try rig.saved() == before.saved && rig.meeting.items.isEmpty && rig.links.rows(0).isEmpty)
        guard case .phoneAsks = rig.coach.handOverStage else { Issue.record("the coach's device doesn't wait"); return }
    }

    @Test("Yes puts the new pairing in the place of the old one, and what waited comes over", arguments: [true, false])
    func yes(isReceiving: Bool) throws {
        let before = try samuel(isReceiving: isReceiving), rig = before.rig, old = before.old
        rig.coach.give(try rig.recipe())
        try rig.pair()
        try rig.meeting.answer(question(rig), isSame: true)
        rig.radio.deliver()
        let kept = try rig.book.records(), new = try #require(kept.last)
        #expect(kept.map(\.name) == ["Riley", "Sam"] && new.id != old.id && new.coachID == old.coachID)
        #expect(new.coachKey == rig.coach.key.publicKey.rawRepresentation && new.pairedAt > old.pairedAt)
        // An older edition than under the old key: the new key is a new beginning.
        #expect(new.standing?.value == rig.coach.standing && rig.coach.phoneKnows == rig.coach.standing)
        #expect(Set(rig.bench.keys.kept.keys) == Set(kept.map(\.id)))
        #expect(try rig.book.isReceiving(from: new.id) == isReceiving)
        #expect(try rig.meeting.items.map(\.reply) == [isReceiving ? .saved : .receivingOff] && rig.page == .arrived)
    }

    @Test("Yes with nothing to hand over says so, and the next meeting goes by the new key")
    func yesAndNothing() throws {
        let rig = try samuel().rig
        try rig.pair()
        try rig.meeting.answer(question(rig), isSame: true)
        #expect(try rig.page == .pairedAgain)
        rig.radio.deliver()
        #expect(try rig.page == .pairedAgain)
        rig.coach.finish()
        rig.radio.deliver()
        #expect(try rig.page == .pairedAgain)
        try rig.meeting.backToList()
        try rig.meet()
        #expect(try rig.page == .arrived && rig.book.records().count == 2)
    }

    /// Everything but a yes.
    enum Without: CaseIterable { case no, cancel, close, drop, gone, coachStops, coachFinishes }

    @Test("Without a yes everything stays as it was, and nothing came", arguments: Without.allCases)
    func without(_ way: Without) throws {
        let before = try samuel(), rig = before.rig, meeting = try rig.meeting
        rig.coach.give(try rig.plan())
        try rig.pair()
        let asked = try question(rig)
        switch way {
        case .no: meeting.answer(asked, isSame: false)
        case .cancel: meeting.backToList()
        case .close: meeting.stop()
        case .drop: rig.radio.drop()
        case .gone:
            rig.radio.drop()
            rig.radio.neverComesBack()
        case .coachStops: rig.coach.cancel()
        case .coachFinishes: rig.coach.finish()
        }
        rig.radio.deliver()
        if way == .drop { #expect(!rig.radio.isHeld, "nothing is left to wait for") }
        if [.no, .drop, .gone, .coachStops, .coachFinishes].contains(way) { #expect(meeting.page == .notSame(coach: "Samuel")) }
        // A yes that comes too late.
        meeting.answer(asked, isSame: true)
        rig.radio.deliver()
        #expect(try rig.saved() == before.saved && meeting.items.isEmpty && rig.links.rows(0).isEmpty)
        #expect(rig.coach.phoneKnows == nil)
    }

    @Test("The coach's device hears of a no")
    func coachHears() throws {
        let rig = try samuel().rig
        try rig.pair()
        try rig.meeting.answer(question(rig), isSame: false)
        rig.radio.deliver()
        #expect(rig.coach.handOverStage == .ended(.notKept, by: .theOther))
    }

    @Test("A tap for another question counts for nothing")
    func otherQuestion() throws {
        let before = try samuel(), rig = before.rig
        try rig.pair()
        let asked = try question(rig)
        try rig.meeting.answer(CoachMeetingQuestion(coachName: "Riley", pairedAt: asked.pairedAt, deviceName: "Sam"), isSame: true)
        #expect(try question(rig) == asked && rig.saved() == before.saved)
    }

    @Test("A yes in a decoy or behind the lock's stop changes nothing")
    func decoy() throws {
        let before = try samuel(), rig = before.rig
        try rig.pair()
        let asked = try question(rig)
        rig.store.duressSessionActive = true
        try rig.meeting.answer(asked, isSame: true)
        rig.store.duressSessionActive = false
        rig.radio.deliver()
        #expect(try rig.saved() == before.saved && rig.meeting.isStopped)
    }

    // MARK: Saving

    @Test("A yes that can't be saved leaves the old pairing whole", arguments: [true, false])
    func notSaved(isKeychain: Bool) throws {
        let before = try samuel(), rig = before.rig
        rig.coach.give(try rig.plan())
        try rig.pair()
        let asked = try question(rig)
        if isKeychain { rig.bench.keys.failsToSave = true } else { try rig.bench.block("Coaches.json") }
        try rig.meeting.answer(asked, isSame: true)
        rig.radio.deliver()
        if !isKeychain { try rig.bench.block("Coaches.json", false) }
        #expect(try rig.page == .notSame(coach: "Samuel") && rig.saved() == before.saved && rig.links.rows(0).isEmpty)
        #expect(rig.coach.handOverStage == .ended(.notKept, by: .theOther) && rig.coach.phoneKnows == nil)
    }

    @Test("A pairing that can't be taken out again isn't asked about, and stays a coach nothing is known of")
    func notTakenOut() throws {
        let before = try samuel(), rig = before.rig
        let new = try rig.save("Sam")
        rig.bench.keys.failsToDelete = true
        try rig.meet()
        #expect(try rig.page == .unreached && rig.book.records().map(\.coachID) == [nil, before.old.coachID, nil])
        #expect(try rig.book.records().last?.id == new.id)
    }

    @Test("Paired earlier without a hand-over, the question comes at the first one; what was switched off meanwhile stays off")
    func later() throws {
        let before = try samuel(), rig = before.rig
        try rig.book.setReceiving(false, from: rig.save("Sam").id)
        try rig.meet()
        #expect(try rig.saved() == before.saved)
        try rig.meeting.answer(question(rig), isSame: true)
        rig.radio.deliver()
        let new = try #require(try rig.book.records().last)
        #expect(try rig.book.records().count == 2 && new.name == "Sam" && !rig.book.isReceiving(from: new.id))
        #expect(try rig.page == .pairedAgain)
    }

    @Test("A drop after yes is an ordinary one: the pairing is saved and goes on")
    func dropAfterYes() throws {
        let rig = try samuel().rig
        rig.coach.give(try rig.plan())
        try rig.pair()
        try rig.meeting.answer(question(rig), isSame: true)
        rig.radio.drop()
        #expect(try rig.page == .cutOff(mayComeBack: true))
        rig.radio.comeBack()
        rig.radio.deliver()
        #expect(try rig.page == .arrived && rig.meeting.items.count == 1 && rig.book.records().count == 2)
    }
}
