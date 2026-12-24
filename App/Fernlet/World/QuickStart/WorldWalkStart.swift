// WorldWalkStart.swift
// Fernlet
//
// The question after Walk or run together (owner, 2026-12-17): a small card in the blue button card's place, with who is coming along
// (the household's pets, step 4b) and whether people may join (walks together, step 4c), and Start. Each part shows only where it has
// something to ask, and with nothing to ask the walk starts straight away, so the blue button's own card stays short.

import FernletDomainModel
import FernletLook
import FernletUI
import Foundation
import SwiftUI

/// A walk or run chosen on the blue button's card, waiting for its questions.
nonisolated struct WorldWalkStart: Equatable, Sendable {
    /// The choice, whose name heads the question.
    let option: WorldQuickStartOption
    /// What the recorder starts as.
    var kind = WorldWalkRecorder.Kind.walk
    /// Whether the pace decides between a walk and a run.
    var decidesByPace = false

    /// The walk `option` starts; nil for a choice that starts none.
    init?(_ option: WorldQuickStartOption) {
        self.option = option
        switch option {
        case .walkTogether, .loopFromDoor: decidesByPace = true
        case .walkSavedLine: break
        case .runSavedLine: kind = .run
        default: return nil
        }
    }
}

/// The question's card.
struct WorldWalkStartCard: View {
    let start: WorldWalkStart
    /// The household's pets to tick; nil without pets.
    let comingAlong: WorldWalkPetsPick?
    /// "Let people join"; nil where nobody could.
    let letJoin: HouseholdWalksSwitch?
    let onLetJoin: (Bool) -> Void
    let onStart: () -> Void
    let onClose: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // As the blue button's card: it grows with text size up to the first accessibility size, and scrolls when it outgrows the map.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
                .scrollBounceBehavior(.basedOnSize)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? 370 : 316, alignment: .leading)
        .background(WorldPalette.paper, in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(WorldPalette.ink, lineWidth: 3))
        .background {
            RoundedRectangle(cornerRadius: 13).fill(Color(.sRGB, red: 40 / 255, green: 20 / 255, blue: 8 / 255, opacity: 0.35)).offset(y: 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("world.walkStart")
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text(verbatim: WorldQuickStartCopy.title(start.option))
                    .font(WorldQuickStartType.heading)
                    .foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                FernletCloseButton(action: onClose)
            }
            if let comingAlong { WorldWalkPetsCardChips(pick: comingAlong) }
            if let letJoin { WorldWalkLetJoinRow(letJoin: letJoin, onToggle: onLetJoin) }
            WorldQuickStartGoButton(title: AddressedCopy.plain("Start"), action: onStart)
        }
        .padding(12)
    }
}
