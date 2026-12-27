import FernletFoundation
import Foundation

/// Where a session stands in a plan: its day's number and its place in that day.
nonisolated struct CoachLinkSlot: Codable, Hashable, Sendable {
    /// The plan day (`CoachPlanDay/dayIndex`).
    var day: Int
    /// The session's place in the day, from 0.
    var session: Int
}

/// What a receipt keeps of one planned workout a link wrote: enough to tell, when the same plan comes again,
/// whether the person changed it and whether the coach did. Identifiers and digests, never the workout.
nonisolated struct CoachLinkReceiptRow: Codable, Equatable, Sendable {
    /// The session it came from.
    var slot: CoachLinkSlot
    /// The planned workout's id.
    var rowID: UUID
    /// The day the coach's plan puts it on.
    var dayKey: String
    /// The digest of the planned workout as Fernlet wrote it (``CoachLinkFingerprint/row(_:)``).
    var written: String
    /// The digest of the coach's session last settled for this slot (``CoachLinkFingerprint/session(_:in:)``);
    /// empty when the coach's plan no longer has it.
    var sent: String
}

/// Which kind of thing a receipt is for. Stored: FROZEN.
nonisolated enum CoachLinkReceiptKind: String, Codable, Sendable {
    /// A workout plan.
    case plan
    /// A recipe.
    case recipe
}

/// A record the inbox keeps of one link.
nonisolated protocol CoachLinkRecord {
    /// The digest of the link's text.
    var digest: String { get }
    /// The link's own id.
    var linkID: UUID? { get }
}

extension CoachLinkRecord {
    /// Whether this is the record of the link with that digest or that id.
    nonisolated func isOf(digest: String, linkID: UUID?) -> Bool {
        self.digest == digest || (linkID != nil && self.linkID == linkID)
    }

    /// Whether both are records of one link.
    nonisolated func isOfSameLink(as other: some CoachLinkRecord) -> Bool {
        isOf(digest: other.digest, linkID: other.linkID)
    }
}

/// The record that a link was saved: the reason the same link twice changes nothing.
nonisolated struct CoachLinkReceipt: CoachLinkRecord, Codable, Equatable, Identifiable, Sendable {
    /// The link's digest.
    var id: String { digest }
    /// `CoachLinkReader.digest(_:)` of the link.
    var digest: String
    /// The link's own id (`CoachLink/id`). Two texts can hold one link, so the digest alone can miss it.
    var linkID: UUID?
    /// What it held.
    var kind: CoachLinkReceiptKind
    /// The plan's `planID`, or the id of the recipe in the recipe book.
    var contentID: UUID
    /// The plan's or recipe's name.
    var title: String
    /// The coach's id as the link gave it.
    var coachID: UUID?
    /// True when something vouched for that coach: they handed it over, or the link is really theirs. Nil when the
    /// link only claims their id, and for anything saved before this was kept.
    var isFromPairedCoach: Bool?
    /// The coach's name as the link gave it; empty when it gave none.
    var coachName: String
    /// When it was saved.
    var savedAt: Date
    /// The day the plan starts here; nil for a recipe.
    var startDayKey: String?
    /// The fixed start day the coach's plan asked for, if any.
    var sentStartDayKey: String?
    /// The days it put a workout on, in order. Empty for a recipe.
    var dayKeys: [String] = []
    /// Its planned workouts from today on. Only the newest receipt of a plan has any, and days gone by are
    /// dropped at each save, so 200 receipts stay small.
    var rows: [CoachLinkReceiptRow] = []
}

/// A plan the person will decide about later. It isn't saved anywhere else: this is the link itself, or the
/// document a coach handed over, with what they had answered.
nonisolated struct CoachLinkWaiting: CoachLinkRecord, Codable, Equatable, Identifiable, Sendable {
    /// The link's digest.
    var id: String { digest }
    /// `CoachLinkReader.digest(_:)` of the link.
    var digest: String
    /// The link's own id (`CoachLink/id`). Two texts can hold one link, so the digest alone can miss it.
    var linkID: UUID?
    /// The link. For something handed over only a stand-in (``CoachLinkReceiver/inPersonURL(_:id:)``).
    var url: URL
    /// When it was put aside. The link is read as of then, so it doesn't expire while it waits.
    var keptAt: Date
    /// The plan's name.
    var title: String
    /// The coach's name as the link gave it; empty when it gave none.
    var coachName: String
    /// The start day chosen so far.
    var startDayKey: String
    /// How many questions were still open.
    var unansweredCount: Int
    /// The answers given so far, by question id.
    var answers = CoachLinkAnswers()
    /// The plan itself when a coach handed it over in person; nil for a link, which holds it.
    var document: Data?
    /// The id of the coach who handed it over; nil for a link.
    var coachID: UUID?
}

/// The answers given to a plan's questions, by question id. A question's id changes with what it asks about,
/// so an answer can never settle a question the person has not seen.
nonisolated struct CoachLinkAnswers: Codable, Equatable, Sendable {
    /// Answers about flagged exercises.
    var exercises: [String: CoachLinkExerciseAnswer] = [:]
    /// Answers about days that already have a workout.
    var days: [String: CoachLinkDayAnswer] = [:]
    /// Answers about workouts both sides changed.
    var changes: [String: CoachLinkChangeAnswer] = [:]
}

/// Everything ``CoachLinkInbox`` keeps, in one file.
nonisolated struct CoachLinkInboxContents: Codable, Equatable, Sendable {
    /// Plans to decide about later, newest first.
    var waiting: [CoachLinkWaiting] = []
    /// What was saved, newest first.
    var receipts: [CoachLinkReceipt] = []
    /// The coaches whose plans and recipes are switched off, by id and never by name.
    var receivingOff: [UUID] = []
}
