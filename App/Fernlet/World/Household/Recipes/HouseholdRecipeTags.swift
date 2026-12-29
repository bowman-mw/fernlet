// HouseholdRecipeTags.swift
// Fernlet
//
// Whose a recipe is, as its tile, the hold card and its page say it (household step 2d, spec section 16): the person's
// companion and name, under the recipe's name. A recipe that is just the person's own has no tag, so what the others can
// see shows at a glance. The copies a leaver kept carry the name of who added each, with no companion's look.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The tag under a tile's name: a companion and a name, with how many versions people made.
nonisolated struct RecipeTileTag: Equatable, Sendable {
    /// The companion's look; `nil` draws Sprout's own.
    var look: CompanionAppearance?
    /// Whether it is the person holding this device.
    var isMe = false
    /// The name ("Rae", "You").
    let name: String
    /// How many versions others can see.
    var versions = 0
    /// What VoiceOver says after the recipe's name: "added by Rae".
    let spoken: String

    /// What the tag says: "Rae", or "Rae · 2 versions".
    var line: String {
        guard versions > 0 else { return name }
        // The number stays with its word when the line wraps under a narrow tile.
        return AddressedCopy.plain(HouseholdRecipeCopy.tileVersions(name, count: versions))
            .replacingOccurrences(of: "\(versions) ", with: "\(versions)\u{00A0}")
    }

    /// The spoken form, the versions with it.
    var spokenLine: String {
        guard versions > 0 else { return spoken }
        return spoken + ", " + AddressedCopy.plain(HouseholdRecipeCopy.spokenVersions(versions))
    }

    /// A tag with `name` for somebody's recipe.
    static func by(_ name: String, look: CompanionAppearance? = nil, versions: Int = 0) -> RecipeTileTag {
        RecipeTileTag(look: look, name: name, versions: versions, spoken: AddressedCopy.plain(HouseholdRecipeCopy.spokenBy(name)))
    }
}

nonisolated extension HouseholdRecipeBoard {
    /// The tag of the recipe a tile holds by `id`; `nil` for one that is just the person's.
    func tileTag(_ id: UUID) -> RecipeTileTag? {
        guard let person = tag(id) else { return copy(id)?.addedBy.map { RecipeTileTag.by($0) } }
        return tileTag(person, versions: versions(of: shown[id]?.key).count)
    }

    /// The tag of `person`.
    func tileTag(_ person: HouseholdAddedBy, versions: Int = 0) -> RecipeTileTag {
        guard person.isMe else { return .by(Self.name(person), look: looks[person.member], versions: versions) }
        return RecipeTileTag(look: looks[person.member], isMe: true, name: AddressedCopy.plain(HouseholdRecipeCopy.you), versions: versions,
                             spoken: AddressedCopy.plain(HouseholdRecipeCopy.spokenByYou))
    }
}

/// The tag on a tile and on the hold card: the companion beside the name, which wraps rather than cuts.
struct RecipeTileTagView: View {
    let tag: RecipeTileTag
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            HouseholdFace(look: tag.look, isMe: tag.isMe, scale: dynamicTypeSize.isAccessibilitySize ? 1.8 : 1.15)
                .accessibilityHidden(true)
            Text(verbatim: tag.line)
                .font(FernletFramedFont.rowDetail)
                .foregroundStyle(look?.dim ?? WorldPalette.dim)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The framed tag under the name on the recipe page and in the editor (`tag3`): "Added by Rae", "You", "Your version",
/// "From Rae's Turkey chili".
struct HouseholdRecipeChip: View {
    /// The companion's look.
    let face: CompanionAppearance?
    /// Whether it is the person holding this device.
    let isMe: Bool
    /// What it says.
    let text: Text
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        HStack(spacing: 6) {
            HouseholdFace(look: face, isMe: isMe, scale: 1.3).accessibilityHidden(true)
            text
                .font(FernletFramedFont.rowDetailBold)
                .foregroundStyle(look?.text ?? WorldPalette.bark)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(look?.raised ?? WorldPalette.paperLight, in: shape)
        .overlay(shape.strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .accessibilityElement(children: .combine)
    }
}
