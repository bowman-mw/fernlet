@testable import Fernlet
import FernletCoachPairing
import Foundation
import Testing

/// Giving the connected coach a check-in: what whoever makes one can call, and what they see.
@MainActor
@Suite(.serialized, .coachMeetingOn) struct CoachGivesCheckInTests {
    private typealias Rig = CoachMeetingRig
    private let id = UUID(), bytes = CoachFileBench.bytes(6 * HandOverFile.pieceBytes + 11)

    private func rig() throws -> Rig {
        let rig = try Rig()
        try rig.save()
        #expect(try !rig.meeting.isGivingPossible && rig.meeting.connectedCoachID == nil && !rig.meeting.giveCheckIn(bytes, id: id))
        try rig.meet()
        return rig
    }

    @Test("It goes to the coach who is connected, and their answer is seen")
    func goes() throws {
        let rig = try rig(), meeting = try rig.meeting
        #expect(meeting.isGivingPossible && meeting.connectedCoachID == rig.coach.standing.coach)
        #expect(!meeting.giveCheckIn(Data(), id: id) && meeting.checkIn == nil)
        #expect(meeting.giveCheckIn(bytes, id: id))
        #expect(!meeting.isGivingPossible && !meeting.giveCheckIn(bytes, id: UUID()) && meeting.checkIn?.sent == 0 && meeting.checkIn?.reply == nil)
        rig.radio.deliver(atMost: 8)
        let part = try #require(meeting.checkIn?.sent)
        #expect((1..<bytes.count).contains(part))
        rig.radio.deliver()
        #expect(meeting.checkIn?.reply == .saved && meeting.checkIn?.sent == bytes.count && rig.coach.checkIns == [id: bytes])
        #expect(meeting.isGivingPossible && !meeting.giveCheckIn(bytes, id: id), "that one has had its last word")
        #expect(meeting.giveCheckIn(Data([1, 2]), id: UUID()))
        rig.radio.deliver()
        #expect(meeting.checkIn?.reply == .saved && rig.coach.checkIns.count == 2)
    }

    @Test("A connection that drops in the middle and comes back goes on")
    func drop() throws {
        let rig = try rig(), meeting = try rig.meeting
        #expect(meeting.giveCheckIn(bytes, id: id))
        rig.radio.deliver(atMost: 8)
        rig.radio.drop()
        #expect(meeting.connectedCoachID == nil && !meeting.isGivingPossible && meeting.checkIn?.reply == nil && meeting.checkIn != nil)
        rig.radio.comeBack()
        rig.radio.deliver()
        #expect(meeting.checkIn?.reply == .saved && rig.coach.checkIns == [id: bytes])
    }

    @Test("After no key yet the same one can be given again")
    func again() throws {
        let rig = try rig(), meeting = try rig.meeting
        rig.coach.refusesCheckIns = .noKeyYet
        #expect(meeting.giveCheckIn(bytes, id: id))
        rig.radio.deliver()
        #expect(meeting.checkIn?.reply == .noKeyYet && meeting.isGivingPossible)
        rig.coach.refusesCheckIns = nil
        #expect(meeting.giveCheckIn(bytes, id: id) && meeting.checkIn?.reply == nil)
        rig.radio.deliver()
        #expect(meeting.checkIn?.reply == .saved && rig.coach.checkIns == [id: bytes])
    }

    @Test("When the meeting ends in the middle, nothing of it is left here", arguments: ["lost", "stop", "decoy"])
    func ends(_ how: String) throws {
        let rig = try rig(), meeting = try rig.meeting
        #expect(meeting.giveCheckIn(bytes, id: id))
        rig.radio.deliver(atMost: 8)
        switch how {
        case "lost":
            rig.radio.drop()
            rig.radio.neverComesBack()
        case "stop": meeting.stop()
        default: rig.store.duressSessionActive = true
        }
        #expect(meeting.checkIn == nil && !meeting.isGivingPossible && !meeting.giveCheckIn(bytes, id: id))
        rig.radio.deliver()
        #expect(rig.coach.checkIns.isEmpty)
    }
}
