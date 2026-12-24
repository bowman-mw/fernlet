// HouseholdHouseScene.swift
// Fernlet
//
// The pictures at the top of the household pages (the drawings' `scene`), from the app's own pixel art: the
// house's room (`WorldCompanionSceneKind.room`) with every person's companion standing inside, one's own
// as on the map and the others' in the look they share (`page`), and one's own companion in front of Sprout's
// house on the meadow (`nohh`, `nouwb`).
//
// The room always shows everyone who lives here: it never says who is home (spec section 1). One picture to
// VoiceOver. The companions breathe as on the map; Reduce Motion holds them still.

import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// The house, with everyone who lives here (`page`).
struct HouseholdHouseScene: View {
    /// Everyone who lives here, this person first.
    let people: [HouseholdPerson]
    /// The picture's height.
    static let height: CGFloat = 150

    var body: some View {
        GeometryReader { proxy in
            let cell = max(proxy.size.width / CGFloat(WorldCompanionScene.width),
                           proxy.size.height / CGFloat(WorldCompanionScene.height))
            ZStack(alignment: .bottom) {
                WorldCompanionSceneBackdrop(kind: .room)
                HStack(alignment: .bottom, spacing: people.count > 4 ? 0 : 6) {
                    ForEach(Array(people.enumerated()), id: \.offset) { _, person in
                        HouseholdCompanionSprite(look: person.look, isMe: person.isMe, scale: Self.pixelScale(people: people.count))
                    }
                }
                .padding(.bottom, cell * 1.5)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(height: Self.height)
        .householdPictureFrame(HouseholdPageCopy.housePicture)
    }

    /// Points per companion pixel: three for up to three people, two up to six, one and a half for eight, so
    /// eight companions fit 343 points.
    static func pixelScale(people: Int) -> CGFloat {
        people <= 3 ? 3 : (people <= 6 ? 2 : 1.5)
    }
}

/// Your companion in front of the house (`nohh`, `nouwb`): the meadow, Sprout's house and one's own companion
/// at its door.
struct HouseholdFrontScene: View {
    /// This person's companion look.
    let look: CompanionAppearance

    var body: some View {
        GeometryReader { proxy in
            let cell = max(proxy.size.width / CGFloat(WorldCompanionScene.width),
                           proxy.size.height / CGFloat(WorldCompanionScene.height))
            ZStack(alignment: .bottom) {
                WorldCompanionSceneBackdrop(kind: .meadow)
                HStack(alignment: .bottom, spacing: 4) {
                    WorldSpriteView(sprite: WorldPlaceSprites.house, scale: 6)
                    HouseholdCompanionSprite(look: look, isMe: true, scale: 3)
                }
                .padding(.bottom, cell * 1.5)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(height: 140)
        .householdPictureFrame(HouseholdPageCopy.frontOfHouse)
    }
}

extension View {
    /// A household picture's frame: rounded, the 2-point ink edge, one picture to VoiceOver named `label`.
    func householdPictureFrame(_ label: LocalizedStringResource) -> some View {
        let shape = RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius, style: .continuous)
        return clipShape(shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(label))
            .accessibilityAddTraits(.isImage)
    }
}
