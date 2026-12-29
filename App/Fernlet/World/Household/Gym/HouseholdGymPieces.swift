// HouseholdGymPieces.swift
// Fernlet
//
// The home gym outside the equipment page (step 3d): the household's card under Add a location (`h5`), its name on a saved place
// (`h4`), the Suggest sheet's place (`h9`), the question about today's plan (`h10`) and the note after leaving (`h18`). With no
// household, with the home gym off here and in a decoy none of it is there.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// "Maple Street's home gym", first among the presets: drawn as they are.
struct HouseholdGymPresetCard: View {
    let board: HouseholdGymBoard
    let action: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                WorldSpriteView(sprite: YourSpacesSprites.house, scale: 3)
                    .frame(width: 40, height: 40)
                    .padding(.bottom, 4)
                Text(HouseholdGymCopy.card(board.household))
                    .font(.custom(FernletFontName.frauncesSemiBold, size: 17, relativeTo: .headline))
                    .foregroundStyle(look?.text ?? WorldPalette.bark)
                    .fernletWrappingText()
                Text(HouseholdGymCopy.cardLine(board.list.thingCount))
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(look?.dim ?? WorldPalette.dim)
                    .fernletWrappingText()
            }
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .padding(EdgeInsets(top: 12, leading: 12, bottom: 10, trailing: 12))
            .background(look?.raised ?? WorldPalette.paperLight, in: shape)
            .overlay(shape.strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: 2))
            .background { shape.fill(look?.shadow ?? WorldPalette.ink.opacity(0.22)).offset(y: 3) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("household.gym.card")
    }
}

/// The small house and the household's name, under a place's own name.
struct HouseholdGymNameLine: View {
    let household: String
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        HStack(alignment: .center, spacing: 5) {
            WorldSpriteView(sprite: YourSpacesSprites.house, scale: 1.3)
                .accessibilityHidden(true)
            Text(verbatim: household)
                .font(FernletFramedFont.rowDetail)
                .foregroundStyle(look?.dim ?? WorldPalette.dim)
                .fernletWrappingText()
        }
    }
}

/// The Suggest sheet's place while it is the household's: the pin in its tile, the place, "9 items · Maple Street" and Change.
struct HouseholdGymSpaceRow: View {
    /// The place, as its name is drawn.
    let place: String
    /// How many pieces of equipment the household's list has.
    let count: Int
    let household: String
    let change: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
            HStack(spacing: 12) {
                FernletIconTile(size: 42) { WorldSpriteView(sprite: WorldSprites.pin, scale: 2) }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: place)
                        .font(FernletFramedFont.rowTitleBold)
                        .foregroundStyle(look?.text ?? WorldPalette.bark)
                        .fernletWrappingText()
                    Self.detail(count, household: household)
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(look?.dim ?? WorldPalette.dim)
                        .fernletWrappingText()
                }
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 8)
            Button("Change", action: change)
                .font(FernletFramedFont.sheetControl)
                .foregroundStyle(look?.link ?? Color.moss)
                .buttonStyle(.plain)
                .fixedSize()
                .fernletTapTarget()
                .accessibilityIdentifier("workout.space.change")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .modifier(MoveInsetCardFrame(cornerRadius: 12))
    }

    /// "9 items · Maple Street"
    static func detail(_ count: Int, household: String) -> Text {
        Text("\(Text("\(count) items")) · \(Text(verbatim: household))")
    }
}

/// "The weight bench isn't in the home gym now": today's plan stays as it is until the person says otherwise. Nothing at all
/// without a question.
struct HouseholdGymPlanCard: View {
    let household: HouseholdState

    var body: some View {
        if household.gym.isOn, let question = household.gym.question {
            let lines = HouseholdGymWording.question(question.gone, isStillThere: question.isStillThere)
            HouseholdNoticeCard(sprite: MealTypeSprite.dumbbell, title: Text(verbatim: lines.title), detail: lines.detail.map { Text(verbatim: $0) }, buttons: {
                HouseholdNoticeButtons(stacks: true) {
                    HouseholdSmallButton(title: Text(HouseholdGymCopy.updatePlan), kind: .primary) { household.gymActions.updatePlan() }
                        .accessibilityIdentifier("household.gym.plan.update")
                    HouseholdSmallButton(title: Text(HouseholdGymCopy.keepPlan)) { household.gymActions.keepPlan() }
                        .accessibilityIdentifier("household.gym.plan.keep")
                }
            })
            .accessibilityIdentifier("household.gym.plan")
        }
    }
}

/// "Home setup uses your own list again", on Your spaces after leaving, until it is closed or the place is gone.
struct HouseholdGymLeftCard: View {
    let household: HouseholdState
    /// The saved places, as the sheet has them.
    let places: [WorkoutLocation]

    var body: some View {
        if let note = household.gym.left, let place = places.first(where: { $0.id == note.place }) {
            let lines = HouseholdGymWording.left(note, place: place.displayedName)
            HouseholdNoticeCard(sprite: YourSpacesSprites.house, title: Text(verbatim: lines.title), detail: lines.detail.map { Text(verbatim: $0) },
                                onClose: { household.gymActions.closeLeft() })
                .accessibilityIdentifier("household.gym.left")
        }
    }
}
