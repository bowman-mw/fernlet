import FernletCoachLink
import FernletCoachPairing
import FernletLook
import FernletUI
import SwiftUI

/// What a row says about one thing that came over.
struct CoachMeetItemWords {
    /// Mostly the plan's or recipe's own name, which is somebody else's text.
    let title: String
    let detail: String?
    /// Whether there is nothing left to do about it.
    let isDone: Bool
    /// How far it has come, while it comes. The row has a bar then, in place of the tick or the cross.
    let amount: CoachMeetAmount?

    init(title: String, detail: String?, isDone: Bool, amount: CoachMeetAmount? = nil) {
        (self.title, self.detail, self.isDone, self.amount) = (title, detail, isDone, amount)
    }

    /// - Parameters:
    ///   - coach: The coach's name in a sentence.
    ///   - isOver: Everything is here: a plan then says when it starts.
    ///   - changedDay: The day of the plan, when all there is to decide is a workout both changed.
    @MainActor init(_ item: CoachMeetingItem, coach: String, isOver: Bool, changedDay: Int? = nil) {
        let name = item.title ?? Self.name(of: item.kind)
        amount = nil
        switch item.reply {
        case .saved, .alreadyHad: (title, detail, isDone) = (name, Self.saved(item, isOver: isOver), true)
        case .waiting:
            title = changedDay.map(CoachMeetCopy.change) ?? name
            (detail, isDone) = (changedDay == nil ? CoachLinkCopy.needsDecision : CoachMeetCopy.youChanged, false)
        case .needsUpdate: (title, detail, isDone) = (name, CoachMeetCopy.needsUpdate, false)
        case .receivingOff: (title, detail, isDone) = (name, CoachLinkCopy.offTitle(coach), false)
        case .leftOut: (title, detail, isDone) = (name, String(localized: "Left out"), true)
        case .couldNotSave: (title, detail, isDone) = (name, CoachLinkCopy.savingFailed, false)
        case .noRoom where item.kind == .copy: (title, detail, isDone) = (name, CoachMeetCopy.waitingForRoom, false)
        case .cannotRead, .noRoom: (title, detail, isDone) = (name, CoachLinkCopy.nothingChanged, false)
        }
    }

    /// For one whose own name isn't known. A copy that can't be read has no day either.
    @MainActor private static func name(of kind: HandOverItem.Kind) -> String {
        switch kind {
        case .plan: String(localized: "Plan")
        case .recipe: String(localized: "Recipe")
        case .copy: CoachMeetCopy.copiesFromSessions
        }
    }

    @MainActor private static func saved(_ item: CoachMeetingItem, isOver: Bool) -> String? {
        guard item.kind == .plan else { return CoachMeetCopy.savedRecipe }
        guard isOver, let start = item.startDayKey else { return item.workoutCount.map(CoachLinkCopy.saved) }
        return item.workoutCount.map { CoachMeetCopy.startsWith(start, workouts: $0) } ?? CoachLinkCopy.starts(start)
    }
}

/// Everything of a hand-over: the plans and recipes, then the videos, then the copies. Nothing without any.
struct CoachMeetItemsSection: View {
    let things: CoachMeetThings
    let coach: String
    let moment: CoachMeetMoment
    /// The plan a person changed a day of, and the day's number.
    var changed: CoachMeetQuestion?

    var body: some View {
        let videos = CoachMeetVideoRow.rows(things.videos, coach: coach, moment: moment)
        if !things.items.isEmpty || !videos.isEmpty {
            FernletFramedSection(header: Text(verbatim: moment == .comingOver ? CoachMeetCopy.comingOver : CoachMeetCopy.whatYouHave)) {
                ForEach(things.items.filter { $0.kind != .copy }) { item in
                    let day = changed?.id == item.id ? changed?.changedDay : nil
                    CoachMeetItemRow(words: CoachMeetItemWords(item, coach: coach, isOver: moment != .comingOver, changedDay: day),
                                     sprite: day != nil ? CoachMeetSprites.pencil : item.kind == .plan ? WorldSprites.dumbbell : WorldSprites.bowl)
                }
                ForEach(videos) { CoachMeetItemRow(words: $0.words, sprite: WorldSprites.disposableCamera, tint: nil) }
                ForEach(things.items.filter { $0.kind == .copy }) { CoachMeetItemRow(words: words(of: $0), sprite: WorldSprites.flag, tint: nil) }
            }
        }
    }

    private func words(of item: CoachMeetingItem) -> CoachMeetItemWords {
        guard let copy = item.copy else { return CoachMeetItemWords(item, coach: coach, isOver: moment != .comingOver) }
        return CoachMeetItemWords(copy: copy, in: things, coach: coach, moment: moment)
    }
}

/// One row, with a tick or a cross, or with a bar while it comes.
struct CoachMeetItemRow: View {
    let words: CoachMeetItemWords
    let sprite: WorldSprite
    /// Nil for a sprite with colours of its own.
    var tint: Color? = CoachLinkPalette.icon

    var body: some View {
        if let amount = words.amount {
            VStack(alignment: .leading, spacing: 9) {
                line
                CoachMeetBar(part: amount.part)
            }
            .padding(.vertical, 11)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: words.title))
            .accessibilityValue(Text(verbatim: words.detail ?? ""))
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("coachMeet.item")
        } else {
            line
                .padding(.vertical, 11)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("coachMeet.item")
        }
    }

    private var line: some View {
        HStack(spacing: 14) {
            CoachMeetIcon(sprite: sprite, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: words.title).font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                if let detail = words.detail {
                    Text(verbatim: detail).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if words.amount == nil { CoachMeetBox(isDone: words.isDone) }
        }
    }
}

/// How far something has come. Decoration: the words over it say the same.
struct CoachMeetBar: View {
    /// From none to all, 0 to 1.
    let part: Double

    var body: some View {
        GeometryReader { place in
            Rectangle().fill(WorldPalette.moss).frame(width: place.size.width * part)
        }
        .frame(height: 12)
        .background(WorldPalette.paperLight)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(WorldPalette.ink, lineWidth: 2))
        .accessibilityHidden(true)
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
