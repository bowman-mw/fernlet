import SwiftUI

/// The paper a Settings icon stands on in dark mode (owner, 2026-12-02: "fix the dark mode icons before the pr").
///
/// The pixel icons are drawn for light paper. On a dark slot a many-colour icon's dark outline all but
/// vanished: the tub read as a blue bar, the bell and the basket lost their edges. So in dark mode every
/// Settings icon stands on a light sage plaque and is drawn exactly as on light paper, a one-colour icon in the
/// design's ink (8:1 on the plaque) instead of the cream the ink token gives on dark paper.
public enum SettingsIconPlaque {
    /// The plaque: the look's light sage, a step dimmer so it does not glare on dark paper.
    public static let paper = WorldPalette.rgb(0xCDD6B8)
    /// The design's ink, for a one-colour icon on the plaque.
    public static let ink = WorldPalette.rgb(WorldSprite.ink)
}
