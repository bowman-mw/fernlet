import FernletCoachPairing
import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// Everything that is about to go, read from the check-in itself, and the button that hands it over.
struct CoachCheckInLookPage: View {
    let making: CoachCheckInMaking
    let coach: String
    let onHand: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        CoachCheckInFrame {
            if let facts = making.facts, let draft = making.handOver?.draft {
                header(facts)
                CoachLinkCard(spacing: 0) {
                    let rows = rows(draft.checkIn, facts)
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { CoachCheckInRule() }
                        CoachCheckInLookRow(row: row) { making.path.append($0) }
                    }
                }
                if let out = CoachCheckInCopy.notGoingIn(making.leftOut) { CoachMeetFoot(text: out) }
            }
        } footer: {
            CoachLinkButton(title: CoachCheckInCopy.handIt(coach), sprite: CoachCheckInSprites.lockOutline, identifier: "coachCheckIn.hand", action: onHand)
        }
        .fernletPushedPage(verbatim: CoachCheckInCopy.lookItOver)
        .accessibilityIdentifier("coachCheckIn.look")
    }

    private func header(_ facts: CoachCheckInFacts) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            CoachMeetBadge(name: making.coach.name, height: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: CoachCheckInCopy.toCoach(coach)).font(FernletFramedFont.bodyBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                Text(verbatim: CoachCheckInCopy.days(facts)).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(CoachCheckInCopy.change) { making.path = [] }
                .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                .accessibilityIdentifier("coachCheckIn.change")
        }
    }

    // MARK: The rows

    private func rows(_ checkIn: CheckIn, _ facts: CoachCheckInFacts) -> [CoachCheckInLookRow.Row] {
        var rows: [CoachCheckInLookRow.Row] = []
        func add(_ key: String, _ value: String?, opens place: CoachCheckInMaking.Place? = nil) {
            if let value { rows.append(.init(key: key, value: value, place: place)) }
        }
        add(String(localized: "Workouts"), checkIn.workouts.map(CoachCheckInCopy.workouts), opens: checkIn.workouts?.isEmpty == false ? .workouts : nil)
        let hasFoodPage = checkIn.food?.isEmpty == false || making.handOver?.draft.foodDaysLeftOut.isEmpty == false
        add(CoachCheckInCopy.foodLogs, checkIn.food.map(CoachCheckInCopy.food), opens: hasFoodPage ? .food : nil)
        add(String(localized: "Sleep"), checkIn.sleep.map { CoachCheckInCopy.sleep($0, fromHealth: facts.isSleepFromHealth) })
        add(String(localized: "Water"), checkIn.water.map(CoachCheckInCopy.water))
        add(String(localized: "Weight"), checkIn.weight?.amount.shownInCheckIn)
        add(CoachCheckInCopy.measurements, checkIn.measurements.map(CoachCheckInCopy.measured))
        add(String(localized: "Age"), checkIn.age?.formatted())
        add(String(localized: "Goal"), checkIn.goal)
        add(CoachCheckInCopy.avoid, checkIn.avoid.map { CoachCheckInCopy.sentence(of: $0.movements.map { MovementPattern(rawValue: $0)?.displayName ?? $0 }) })
        add(CoachCheckInCopy.injuryNotes, checkIn.injuryNotes.map(injuries))
        add(CoachCheckInCopy.yourNote, checkIn.note)
        add(CoachCheckInCopy.alsoSays, alsoSaid(checkIn))
        return rows
    }

    private func injuries(_ notes: CheckIn.InjuryNotes) -> String {
        let areas = notes.areas.map { CoachCheckInCopy.injury(BodyArea(rawValue: $0.area)?.displayName ?? $0.area, isSevere: $0.severity == .severe) }
        return (areas + [notes.note].compactMap(\.self)).joined(separator: "\n")
    }

    private func alsoSaid(_ checkIn: CheckIn) -> String? {
        let videos = checkIn.savedVideos ?? []
        var exercise: String?
        if videos.count == 1, let video = videos.first, let coachID = making.coach.coachID {
            exercise = CoachVideosInPlans.kept(from: coachID, in: making.store)[video]?.first?.nameInSentence
        }
        return CoachCheckInCopy.alsoSaid(plans: checkIn.savedPlans?.count ?? 0, videos: videos.count, video: exercise)
    }
}

/// One part of a check-in: what it is, what goes, and the way to all of it.
struct CoachCheckInLookRow: View {
    /// What a row says.
    struct Row: Identifiable {
        let key: String, value: String
        let place: CoachCheckInMaking.Place?
        var id: String { key }
    }

    let row: Row
    let onOpen: (CoachCheckInMaking.Place) -> Void
    @ScaledMetric(relativeTo: .subheadline) private var keyWidth: CGFloat = 98
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            layout {
                Text(verbatim: row.key).font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                    .frame(width: isLarge ? nil : keyWidth, alignment: .leading)
                Text(verbatim: row.value).font(FernletFramedFont.body).foregroundStyle(WorldPalette.bark).lineSpacing(2).fernletWrappingText()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            if let place = row.place {
                Button { onOpen(place) } label: {
                    Text(verbatim: CoachCheckInCopy.seeAll).font(FernletFramedFont.buttonSmall).foregroundStyle(WorldPalette.mossInk)
                        .frame(minWidth: 44, minHeight: 44, alignment: isLarge ? .leading : .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "\(CoachCheckInCopy.seeAll), \(row.key)"))
                .accessibilityIdentifier(place == .workouts ? "coachCheckIn.seeAll.workouts" : "coachCheckIn.seeAll.food")
            }
        }
        .padding(.vertical, row.place == nil ? 9 : 0)
    }
}
