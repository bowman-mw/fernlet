import FernletCoachLink
import FernletCoachPairing
import FernletLook
import FernletUI
import SwiftUI

/// What a row says about one thing that came over.
struct CoachMeetItemWords {
    /// The plan's or recipe's own name, which is somebody else's text.
    let title: String
    let detail: String?
    /// Whether there is nothing left to do about it.
    let isDone: Bool

    /// - Parameters:
    ///   - coach: The coach's name in a sentence.
    ///   - isOver: Everything is here: a plan then says when it starts.
    ///   - changedDay: The day of the plan, when all there is to decide is a workout both changed.
    @MainActor init(_ item: CoachMeetingItem, coach: String, isOver: Bool, changedDay: Int? = nil) {
        let name = item.title ?? (item.kind == .plan ? String(localized: "Plan") : String(localized: "Recipe"))
        switch item.reply {
        case .saved, .alreadyHad: (title, detail, isDone) = (name, Self.saved(item, isOver: isOver), true)
        case .waiting:
            title = changedDay.map(CoachMeetCopy.change) ?? name
            (detail, isDone) = (changedDay == nil ? CoachLinkCopy.needsDecision : CoachMeetCopy.youChanged, false)
        case .needsUpdate: (title, detail, isDone) = (name, CoachMeetCopy.needsUpdate, false)
        case .receivingOff: (title, detail, isDone) = (name, CoachLinkCopy.offTitle(coach), false)
        case .leftOut: (title, detail, isDone) = (name, String(localized: "Left out"), true)
        case .couldNotSave: (title, detail, isDone) = (name, CoachLinkCopy.savingFailed, false)
        case .cannotRead, .noRoom: (title, detail, isDone) = (name, CoachLinkCopy.nothingChanged, false)
        }
    }

    @MainActor private static func saved(_ item: CoachMeetingItem, isOver: Bool) -> String? {
        guard item.kind == .plan else { return CoachMeetCopy.savedRecipe }
        guard isOver, let start = item.startDayKey else { return item.workoutCount.map(CoachLinkCopy.saved) }
        return item.workoutCount.map { CoachMeetCopy.startsWith(start, workouts: $0) } ?? CoachLinkCopy.starts(start)
    }
}

/// The plans and recipes of a hand-over, a row each. Nothing without any.
struct CoachMeetItemsSection: View {
    let items: [CoachMeetingItem]
    let coach: String
    let isOver: Bool
    /// The plan a person changed a day of, and the day's number.
    var changed: CoachMeetQuestion?

    var body: some View {
        if !items.isEmpty {
            FernletFramedSection(header: Text(verbatim: isOver ? CoachMeetCopy.whatYouHave : CoachMeetCopy.comingOver)) {
                ForEach(items) { item in
                    let day = changed?.id == item.id ? changed?.changedDay : nil
                    row(CoachMeetItemWords(item, coach: coach, isOver: isOver, changedDay: day),
                        sprite: day != nil ? CoachMeetSprites.pencil : item.kind == .plan ? WorldSprites.dumbbell : WorldSprites.bowl)
                }
            }
        }
    }

    private func row(_ words: CoachMeetItemWords, sprite: WorldSprite) -> some View {
        HStack(spacing: 14) {
            WorldSpriteView(sprite: sprite, scale: 2, tint: CoachLinkPalette.icon).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: words.title).font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                if let detail = words.detail {
                    Text(verbatim: detail).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            CoachMeetBox(isDone: words.isDone)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("coachMeet.item")
    }
}

/// The first thing in a hand-over that the person has to decide, and what its button says.
struct CoachMeetQuestion: Identifiable {
    /// The thing's id.
    let id: UUID
    let arrival: CoachLinkArrival
    let url: URL
    /// The day of the plan, when a workout both changed is all there is to decide.
    let changedDay: Int?
    /// Whether the thing was on the waiting list. One that wasn't and still isn't may only have been closed.
    let wasWaiting: Bool
    let button: String

    /// Nil when nothing waits for the person.
    @MainActor init?(_ items: [CoachMeetingItem], store: FernletStore) {
        guard let item = items.first(where: { $0.question != nil }), let arrival = item.question else { return nil }
        (id, self.arrival) = (item.id, arrival)
        let waiting = CoachMeetQuestion.waiting(item.id, in: store)
        wasWaiting = waiting != nil
        switch arrival {
        case .plan(let link, let standing, let url):
            self.url = url
            let decision = CoachLinkDecision(link: link, standing: standing, url: url, store: store)
            let isOneChange = decision.changeQuestions.count == 1 && decision.exerciseQuestions.isEmpty && decision.dayQuestions.isEmpty && decision.blockers.isEmpty
            changedDay = isOneChange ? decision.changeQuestions.first?.record.slot.day : nil
            let left = waiting?.unansweredCount ?? 0
            button = changedDay.map(CoachMeetCopy.chooseAbout) ?? (left > 0 ? CoachLinkCopy.chooseThings(left) : CoachLinkAgainView.openPlan)
        case .recipe(_, _, let url): (self.url, changedDay, button) = (url, nil, CoachLinkAgainView.openRecipe)
        default: return nil
        }
    }

    /// Whether the person has decided, now that its pages have closed.
    @MainActor func isDecided(saidNo: Bool, store: FernletStore) -> Bool {
        guard let kept = CoachLinkReceiver.contents(of: store) else { return false }
        if saidNo || kept.receipts.contains(where: { $0.linkID == id }) { return true }
        return wasWaiting && !kept.waiting.contains { $0.linkID == id }
    }

    @MainActor private static func waiting(_ id: UUID, in store: FernletStore) -> CoachLinkWaiting? {
        CoachLinkReceiver.contents(of: store)?.waiting.first { $0.linkID == id }
    }
}
