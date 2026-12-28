import FernletCoachLink
import FernletCoachPairing
import FernletDomainModel
import Foundation
import Observation

/// Something a coach handed over in this meeting, for a row of the pages.
struct CoachMeetingItem: Identifiable, CoachUnprinted {
    /// The document's id.
    let id: UUID
    let kind: CoachLinkKind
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

    fileprivate init(_ item: HandOverItem, _ kind: CoachLinkKind, reply: HandOverReply) {
        (id, self.kind, self.reply) = (item.id, kind, reply)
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

/// What came in one meeting, and what became of each thing. The saving is ``CoachLinkReceiver``'s; nothing here is kept after the meeting.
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

    /// Saves `item`, or puts it aside for the person to decide, and says what to answer the coach's device.
    ///
    /// - Parameter coach: Who hands it over. Nil when their id isn't saved here: then nothing is taken, because nobody could tell whether
    ///   the person switched this coach off.
    func take(_ item: HandOverItem, from coach: CoachLinkGiver?) -> HandOverReply {
        // A copy has no place to go to in this Fernlet yet.
        guard let kind = CoachLinkKind(item.kind) else { return .needsUpdate }
        let place = items.firstIndex { $0.id == item.id }, earlier = place.map { items[$0].reply }
        // It comes again when the answer was lost with the connection. A no stays a no.
        if earlier == .leftOut { return .leftOut }
        guard place != nil || items.count < Self.most else { return .noRoom }
        guard let coach else { return put(CoachMeetingItem(item, kind, reply: .couldNotSave), at: place) }
        let arrival = CoachLinkReceiver.take(item.document, kind: kind, id: item.id, from: coach,
                                             store: store, isDecoy: store.duressSessionActive)
        // Saved in this very meeting, the coach hears so.
        let wasSavedHere = arrival.handOverReply == .alreadyHad && (earlier == .saved || earlier == .waiting)
        var shown = CoachMeetingItem(item, kind, reply: wasSavedHere ? .saved : arrival.handOverReply)
        shown.show(arrival)
        if case .plan = arrival { shown.startDayKey = waitingStart(of: item.id) }
        return put(shown, at: place)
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
