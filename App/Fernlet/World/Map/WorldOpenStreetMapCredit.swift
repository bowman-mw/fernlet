import FernletLook
import FernletUI
import SwiftUI

/// The small "© OpenStreetMap" a map shows when it draws land and water from a shore pack (`WorldShoreBasic.pack` in the app, or the full `WorldShore.pack`), or a downloaded region's
/// land, water, rivers and roads (Docs/World-Shore-Pack.md, "Attribution"): the OSMF's attribution guideline puts the
/// credit on or beside the map, where nobody has to interact to see it, so Acknowledgments alone would not do. A tap hands the copyright page to Safari; the
/// app sends it nothing and holds no client for it (a "not fetched" row of `NoTrackingBoundaryTests.permittedDestinations`).
///
/// Plain small text with no chip (owner's option 4, 2026-11-19): on a map it sits in ``WorldMapCredits``, whose wash keeps
/// it legible; in Acknowledgments it sits on the page's paper. The credit's own words are a notice, so they stay as
/// written in every language; VoiceOver's label is translated.
struct WorldOpenStreetMapCredit: View {
    /// The page the OSMF asks a credit to link: it says the data is under the ODbL. A constant, checked by the host wall.
    static let copyrightURL = URL(string: "https://www.openstreetmap.org/copyright")
    /// The notice, as the OSMF's guideline words it. Never localized.
    static let notice = "© OpenStreetMap"

    var body: some View {
        if let url = Self.copyrightURL {
            Link(destination: url) {
                Text(verbatim: Self.notice)
                    .font(.fernlet(.labelSmall))
                    .foregroundStyle(WorldPalette.dim)
            }
            .accessibilityLabel(Text("Map data from OpenStreetMap", comment: "VoiceOver label of the small map credit; it opens OpenStreetMap's copyright page."))
            .accessibilityInputLabels([Text(verbatim: "OpenStreetMap")])
            .accessibilityIdentifier("world.map.credit.openStreetMap")
        }
    }
}
