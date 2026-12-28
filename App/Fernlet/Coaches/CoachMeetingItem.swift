import FernletCoachLink
import FernletCoachPairing
import FernletDomainModel
import FernletFoundation
import Foundation
import Observation

/// Something a coach handed over in this meeting, for a row of the pages.
struct CoachMeetingItem: Identifiable, CoachUnprinted {
    /// The document's id.
    let id: UUID
    let kind: HandOverItem.Kind
    /// Nil when it couldn't be read, or wasn't because plans and recipes from this coach are switched off.
    fileprivate(set) var title: String?
    /// What became of it here.
    fileprivate(set) var reply: HandOverReply
    /// The day a plan starts. Nil for a recipe.
    fileprivate(set) var startDayKey: String?
    /// How many workouts a plan has. Nil when that isn't known, and for a recipe.
    fileprivate(set) var workoutCount: Int?
    /// While the person has to decide: what ``CoachLinkPresenter/show(_:url:store:)`` opens the questions from.
    fileprivate(set) var question: CoachLinkArrival?

    /// What is in a copy that is here.
    fileprivate(set) var copy: CopyDocument?
    /// The coach's videos that a plan names.
    fileprivate(set) var videos: CoachVideoExercises = [:]

    fileprivate init(_ item: HandOverItem, reply: HandOverReply) {
        (id, kind, self.reply) = (item.id, item.kind, reply)
    }

    fileprivate mutating func show(_ arrival: CoachLinkArrival) {
        question = nil
        switch arrival {
        case .saved(let saved):
            note(saved.receipt)
            workoutCount = saved.workoutCount
        case .savedRecipe(let saved): note(saved.receipt)
        case .alreadyHave(let receipt): note(receipt)
        case .plan(let link, _, _), .recipe(let link, _, _):
            question = arrival
            switch link.content {
            case .plan(let plan): (title, workoutCount) = (plan.title, plan.days.reduce(0) { $0 + $1.sessions.count })
            case .recipe(let recipe): title = recipe.name
            }
        case .off, .broken, .needsUpdate, .expired, .receivingOff, .notSaved: break
        }
    }

    fileprivate mutating func note(_ receipt: CoachLinkReceipt) {
        (title, startDayKey) = (receipt.title, receipt.startDayKey)
        if !receipt.rows.isEmpty { workoutCount = receipt.rows.count }
    }
}

extension CoachLinkKind {
    /// The same two kinds, as the hand-over's rules call them. Nil for a copy, which is in no link.
    nonisolated init?(_ kind: HandOverItem.Kind) {
        switch kind {
        case .plan: self = .plan
        case .recipe: self = .recipe
        case .copy: return nil
        }
    }
}

/// What came in one meeting, and what became of each thing. The saving is ``CoachLinkReceiver``'s, and ``CoachFiles``' for a copy; nothing here is kept after the meeting.
@MainActor
@Observable
final class CoachMeetingArrivals {
    /// The most things of one meeting. A coach's device can't give more in one hand-over.
    nonisolated static let most = HandOverCoach.mostItems

    /// In the order they came.
    private(set) var items: [CoachMeetingItem] = []
    @ObservationIgnored private let store: FernletStore

    init(store: FernletStore) { self.store = store }

    /// Whether something needs a newer Fernlet.
    var needsUpdate: Bool { items.contains { $0.reply == .needsUpdate } }
    /// Whether the person still has to decide about something.
    var isWaiting: Bool { items.contains { $0.reply == .waiting } }

    /// What the coach's video `id` shows, if a plan that came in this meeting and wasn't refused names it.
    func exercises(for id: UUID) -> [CoachVideoExercise]? {
        items.lazy.filter { [.saved, .alreadyHad, .waiting].contains($0.reply) }.compactMap { $0.videos[id] }.first
    }

    /// Saves `item`, or puts it aside for the person to decide, and says what to answer the coach's device.
    ///
    /// - Parameter coach: Who hands it over. Nil when their id isn't saved here: then nothing is taken, because nobody could tell whether
    ///   the person switched this coach off.
    func take(_ item: HandOverItem, from coach: CoachLinkGiver?) -> HandOverReply {
        let place = items.firstIndex { $0.id == item.id }, earlier = place.map { items[$0].reply }
        // It comes again when the answer was lost with the connection. A no stays a no.
        if earlier == .leftOut { return .leftOut }
        guard place != nil || items.count < Self.most else { return .noRoom }
        guard let coach else { return put(CoachMeetingItem(item, reply: .couldNotSave), at: place) }
        guard let kind = CoachLinkKind(item.kind) else { return put(copy(item, from: coach.id, wasSaved: earlier == .saved), at: place) }
        let arrival = CoachLinkReceiver.take(item.document, kind: kind, id: item.id, from: coach,
                                             store: store, isDecoy: store.duressSessionActive)
        // Saved in this very meeting, the coach hears so.
        let wasSavedHere = arrival.handOverReply == .alreadyHad && (earlier == .saved || earlier == .waiting)
        var shown = CoachMeetingItem(item, reply: wasSavedHere ? .saved : arrival.handOverReply)
        shown.show(arrival)
        if case .plan = arrival { shown.startDayKey = waitingStart(of: item.id) }
        if kind == .plan { shown.videos = CoachVideosInPlans.named(in: item.document, id: item.id, from: coach.id) }
        return put(shown, at: place)
    }

    /// Keeps a copy. Its clips come later, as files.
    private func copy(_ item: HandOverItem, from coach: UUID, wasSaved: Bool) -> CoachMeetingItem {
        var shown = CoachMeetingItem(item, reply: .couldNotSave)
        do {
            guard try CoachLinkReceivingChoices(inbox: store.coachLinkInbox).isReceiving(from: coach) else {
                shown.reply = .receivingOff
                return shown
            }
            let document = try CopyDocument(item), wasHere = try store.coachFiles.keepCopy(item, from: coach)
            (shown.copy, shown.reply) = (document, wasHere && !wasSaved ? .alreadyHad : .saved)
        } catch CopyDocument.Unreadable.needsUpdate {
            shown.reply = .needsUpdate
        } catch CopyDocument.Unreadable.cannotRead {
            shown.reply = .cannotRead
        } catch CoachFileProblem.noRoom {
            shown.reply = .noRoom
        } catch {
            FernletAuditLog.log("coachMeeting.copy.notSaved")
        }
        return shown
    }

    /// Looks at what the person decided about the thing `id`, and gives back the last word on it. Nil when there is none: it still waits,
    /// nothing waited, or the inbox can't be read.
    func decided(_ id: UUID) -> HandOverReply? {
        guard let place = items.firstIndex(where: { $0.id == id }), items[place].reply == .waiting,
              let kept = CoachLinkReceiver.contents(of: store) else { return nil }
        if let receipt = kept.receipts.first(where: { $0.linkID == id && CoachLinkReceiver.isStillHere($0, in: store) }) {
            items[place].note(receipt)
            items[place].reply = .saved
        } else if let waiting = kept.waiting.first(where: { $0.linkID == id }) {
            items[place].startDayKey = waiting.startDayKey
            return nil
        } else {
            items[place].reply = .leftOut
        }
        items[place].question = nil
        return items[place].reply
    }

    /// Forgets the rows. What was saved, or waits in the inbox, stays there.
    func forget() { items = [] }

    private func put(_ item: CoachMeetingItem, at place: Int?) -> HandOverReply {
        if let place { items[place] = item } else { items.append(item) }
        return item.reply
    }

    private func waitingStart(of id: UUID) -> String? {
        CoachLinkReceiver.contents(of: store)?.waiting.first { $0.linkID == id }?.startDayKey
    }
}
