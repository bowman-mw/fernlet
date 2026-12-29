import FernletLook
import FernletUI
import SwiftUI

/// Fernlet's own map credits on one line, "© OpenStreetMap · adsb.lol" (owner's option 4, 2026-11-19): OpenStreetMap
/// while the map draws `WorldShore.pack`'s land and water, adsb.lol while live planes are on (both ODbL). Each name is
/// its own link, to the page its source asks a credit to link, and its own VoiceOver element; the dot between them is
/// silent. With only live planes, the adsb.lol credit stands alone in full ("© adsb.lol contributors").
///
/// Small text on ``WorldMapCreditWash`` instead of a chip, so it stays legible (WCAG AA) over fog and map alike. Apple's
/// own "Maps Legal" is MapKit's and is placed apart (``WorldMapStack``); this never covers it. The notices are never
/// localized.
struct WorldMapCredits: View {
    /// Whether the map draws OpenStreetMap's land and water.
    let openStreetMap: Bool
    /// Whether live planes from adsb.lol are on.
    let livePlanes: Bool

    /// How far in from the right edge the line sits on a full-screen map: clear of the screen's rounded corner in the
    /// strip under Home's item bar.
    static let trailingInset: CGFloat = 30

    var body: some View {
        HStack(spacing: 0) {
            if openStreetMap { WorldOpenStreetMapCredit() }
            if openStreetMap && livePlanes {
                Text(verbatim: " · ")
                    .font(.fernlet(.labelSmall))
                    .foregroundStyle(WorldPalette.dim)
                    .accessibilityHidden(true)
            }
            if livePlanes {
                LiveAircraftCredit(notice: openStreetMap ? LiveAircraftCopy.creditAfterOpenStreetMap : LiveAircraftCopy.credit)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .background { WorldMapCreditWash() }
    }
}

/// The wash under ``WorldMapCredits``: solid ``WorldPalette/mapWash`` behind the letters, so every pixel of them keeps
/// its contrast, feathering out to nothing a few points past them, so it reads as part of the map rather than a chip.
/// Decoration to VoiceOver.
struct WorldMapCreditWash: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(WorldPalette.mapWash)
                .padding(.horizontal, -6)
                .padding(.vertical, -3)
                .blur(radius: 3)
            Rectangle()
                .fill(WorldPalette.mapWash)
                .padding(.horizontal, -1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
