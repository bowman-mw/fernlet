import FernletUI
import SwiftUI

/// A pixel icon that keeps its shape on dark paper (owner, 2026-12-19: "the five that are hard to see").
///
/// On light paper it is ``WorldSpriteView``. In dark mode the pen, the lock, the tub, the floss case and
/// the basket lose their dark brown outline to the paper (the pen loses its shape, the lock reads as a pink
/// square), so those five stand on the light sage plaque Settings' rows use (``SettingsIconPlaque``). Every
/// other sprite, and any sprite drawn in one `tint` picked for its own background, is drawn as it always was.
///
/// The plaque is drawn past the icon's frame, so a row is laid out the same in both modes. It belongs to the
/// icon and not to the tile behind it, because a `FernletIconTile` draws bare inside a card. Decorative to
/// VoiceOver, like every sprite.
public struct WorldPlaqueIcon: View {
    public let sprite: WorldSprite
    /// Points per sprite pixel (whole numbers keep the art crisp).
    public var scale: CGFloat = 2
    /// One colour for every pixel; nil keeps the sprite's own colours.
    public var tint: Color? = nil
    @Environment(\.colorScheme) private var colorScheme

    /// The sprite at `scale` points a pixel, in its own colours or in the one `tint`.
    public init(sprite: WorldSprite, scale: CGFloat = 2, tint: Color? = nil) {
        self.sprite = sprite
        self.scale = scale
        self.tint = tint
    }

    public var body: some View {
        let standsOnPlaque = Self.needsPlaque(sprite, tinted: tint != nil, dark: colorScheme == .dark)
        WorldSpriteView(sprite: sprite, scale: scale, tint: tint)
            .background {
                if standsOnPlaque {
                    RoundedRectangle(cornerRadius: 5).fill(SettingsIconPlaque.paper).padding(-3)
                }
            }
            .accessibilityHidden(true)
    }

    /// The sprites whose outline sinks into dark paper. The one list: a sprite added here gets the plaque
    /// wherever it is drawn through this view.
    public nonisolated static let hardToSee: [WorldSprite] = [
        WorldSprites.pen, WorldSprites.lock, WorldSprites.tub, WorldSprites.floss, WorldSprites.basket,
    ]

    /// Whether `sprite` stands on the plaque: one of ``hardToSee``, in dark mode, in its own colours.
    public nonisolated static func needsPlaque(_ sprite: WorldSprite, tinted: Bool = false, dark: Bool) -> Bool {
        dark && !tinted && hardToSee.contains(sprite)
    }
}
