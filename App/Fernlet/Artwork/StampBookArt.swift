import FernletLook
import SwiftUI
import FernletDomainModel

/// The Stamp book's pixel art (design `b2-milestones`, draft 2): each kind of care's medal art and disc
/// colour, each silly stat's card icon, and how art sits on a disc.
///
/// The discs keep their light colours in both appearances, like a stamp on a dark page, so art drawn on
/// one stays in the design's ink there: a one-colour ink sprite on a disc takes ink, never the page's
/// cream ink token (which would vanish on gold).
enum StampBookArt {
    /// The medal art and disc fill (`0xRRGGBB`) for a kind of care.
    static func keepsake(for kind: MilestoneEventKind) -> (sprite: WorldSprite, fill: UInt32) {
        switch kind {
        case .journal: (WorldSprites.diary, 0xC9BEDB)
        case .meal: (WorldSprites.onigiri, 0xE6B566)
        case .workout: (WorldSprites.shoe, 0x9FC58D)
        case .water: (WorldSprites.drop, 0xA9C6DA)
        case .breathing: (WorldSprites.breathe, 0xC6DDB8)
        case .worry: (WorldSprites.box, 0xE8CFA6)
        // Never drawn: the wipe's bookkeeping row is no keepsake (``MilestoneRowModel/rows(counts:worriesLetGo:giftCounts:)``).
        case .resetBoundary: (WorldSprites.stampMed, 0xE8CFA6)
        }
    }

    /// A silly stat's icon beside its title: the stamp's art, or the bathtub for the Bathtub Index (the
    /// duck is that stat's stamp).
    static func statIcon(for kind: SillyStatKind) -> WorldSprite {
        kind == .bathtubIndex ? WorldSprites.tub : WorldStampArt.sprite(for: kind)
    }

    /// The tint for `sprite` drawn on a light disc: ink for a one-colour ink sprite, its own colours otherwise.
    static func discTint(for sprite: WorldSprite) -> Color? {
        sprite.isMonoInk ? WorldPalette.rgb(WorldSprite.ink) : nil
    }

    /// The gold of an earned stamp's disc.
    static let stampGold: UInt32 = 0xF2D58A
    /// An unearned stamp's faded silhouette.
    static let silhouette: UInt32 = 0xC9BBA0
}
