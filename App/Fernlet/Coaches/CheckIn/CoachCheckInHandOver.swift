import FernletCoachPairing
import FernletFoundation
import Foundation
import Observation

/// One check-in that was looked over, on its way to the coach it was made for.
///
/// It outlives a meeting: after a lost connection the same file goes again, under the same id. It is locked only once that coach's device is
/// connected and proved, because their key can come with that very connection. Nothing of it is written anywhere, but for the line in the list
/// of what was sent.
@MainActor
@Observable
final class CoachCheckInHandOver: CoachUnprinted {
    /// The page that stands in for the meeting's own.
    enum Page: Equatable {
        case handing(sent: Int, of: Int)
        case handed(Date)
        case dropped
        /// The coach has no key for check-ins yet, on their device or as far as this phone has heard.
        case noKey
        /// Their device didn't take it, for another reason.
        case notTaken
        case coachIsOld
    }

    /// The coach's record when it was made. Paired again since, the coach has another one with the same own id.
    private let coach: CoachRecord
    let draft: CoachCheckInDraft
    private let switches: Set<CheckIn.Part>
    private let store: FernletStore
    private let now: () -> Date
    private var file: (id: UUID, key: ReceivingKey, bytes: Data)?
    /// When the coach's device said that it has it.
    private(set) var handedAt: Date?
    /// "Done" on the page that says so. What the coach handed over in the same meeting comes after it.
    private(set) var isRead = false
    private var hasNoKey = false
    /// This phone couldn't make the file.
    private var hasFailed = false
    /// It was given in this meeting, and "Try again" wasn't tapped since.
    private var isGiven = false

    init(_ draft: CoachCheckInDraft, switches: Set<CheckIn.Part>, for coach: CoachRecord, store: FernletStore, now: @escaping () -> Date = { Date() }) {
        (self.draft, self.switches, self.coach, self.store, self.now) = (draft, switches, coach, store, now)
    }

    /// Nil while the meeting's own page is right: until the coach is connected, with another coach, and after it was handed over and read.
    func page(in meeting: CoachMeeting) -> Page? {
        if let handedAt { return isRead ? nil : .handed(handedAt) }
        guard isWithCoach(meeting) else { return nil }
        if case .cutOff = meeting.page { return .dropped }
        switch meeting.page {
        case .working, .arrived, .noRoom, .oldSelf, .paired, .pairedAgain: break
        default: return nil
        }
        if hasNoKey { return .noKey }
        if hasFailed { return .notTaken }
        guard isGiven else { return nil }
        // The coach's device ended the meeting before it answered.
        guard let going = meeting.checkIn else { return .dropped }
        switch going.reply {
        case nil: return .handing(sent: going.sent, of: going.bytes)
        case .saved, .alreadyHad: return .handing(sent: going.bytes, of: going.bytes)
        case .noKeyYet: return .noKey
        case .needsUpdate: return .coachIsOld
        default: return .notTaken
        }
    }

    /// To be called whenever something about the meeting changed: gives the check-in once its coach is there, and hears the answer.
    func follow(_ meeting: CoachMeeting) {
        guard handedAt == nil, store.mayShowCoaches else { return }
        if isGiven, let going = meeting.checkIn, going.id == file?.id, let reply = going.reply {
            if reply == .saved || reply == .alreadyHad { noteHanded() }
            return
        }
        // After a connection that came back by itself it is still going.
        guard meeting.isGivingPossible, !hasFailed, isWithCoach(meeting) else { return }
        give(in: meeting)
    }

    /// "Try again" and "Connect again".
    func tryAgain(in meeting: CoachMeeting) {
        // After an answer that is final, the meeting takes no file under the same id. It goes as another one, so that the coach's device is asked again.
        if let going = meeting.checkIn, going.id == file?.id, let reply = going.reply, !reply.canBeTriedAgain { file = nil }
        (isGiven, hasFailed) = (false, false)
        if hasNoKey || !meeting.isGivingPossible {
            hasNoKey = false
            meeting.tryAgain()
        } else {
            give(in: meeting)
        }
    }

    /// "Done". Whether the meeting has a page of its own to go on with.
    func read(in meeting: CoachMeeting) -> Bool {
        isRead = true
        return !meeting.items.isEmpty || !meeting.files.files.isEmpty
    }

    /// The record of the same coach now. Nil when they were removed.
    private var record: CoachRecord? {
        do {
            return try store.coachBook.records().first { $0.id == coach.id || $0.coachID != nil && $0.coachID == coach.coachID }
        } catch {
            FernletAuditLog.log("coachCheckIn.record.unreadable")
            return nil
        }
    }

    private func isWithCoach(_ meeting: CoachMeeting) -> Bool {
        guard let with = meeting.coachID else { return false }
        return record?.coachID == with
    }

    private func give(in meeting: CoachMeeting) {
        guard let record else { return }
        do {
            guard let key = try store.coachBook.receivingKey(for: record.id) else {
                hasNoKey = true
                return
            }
            guard case .found(let own) = store.coachBook.key(for: record.id) else { return }
            hasNoKey = false
            if file?.key != key {
                let id = UUID()
                file = (id, key, try draft.locked(id: id, signedBy: PhoneLastingKey(own), for: key))
            }
            guard let file else { return }
            isGiven = meeting.giveCheckIn(file.bytes, id: file.id) || isGiven
        } catch {
            hasFailed = true
            FernletAuditLog.log("coachCheckIn.notMade")
        }
    }

    private func noteHanded() {
        let at = now()
        handedAt = at
        defer { file = nil }
        guard let file, let record else { return }
        do {
            try store.coachBook.noteSent(draft.checkIn, id: file.id, at: at, switches: switches, to: record.id)
        } catch {
            FernletAuditLog.log("coachCheckIn.sent.notNoted")
        }
    }
}
