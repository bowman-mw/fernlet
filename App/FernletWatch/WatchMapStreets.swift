import MapKit
import SwiftUI

/// Apple's muted street map under the forest, always north up: the watch app's one file that uses MapKit. It takes no
/// touch and no Crown (pick F) and shows no names of businesses. Apple's "Legal" stays in sight, as MapKit's terms ask:
/// above the plate along the bottom, with the forest cut away over it (``WatchCreditClearance``).
///
/// The watch fetches the streets itself, from Apple. What it shows is set by ``WatchMapCamera``, the measure everything over
/// it is drawn by. watchOS draws the streets on dark ground only: neither a light colour scheme nor a map style changes it.
struct WatchStreetsView: View {
    let camera: WatchMapCamera
    /// Where MapKit puts "Legal".
    let credit: WatchMapCredit
    @State private var position = MapCameraPosition.automatic

    var body: some View {
        Map(position: $position, interactionModes: [])
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
            .mapControlVisibility(.hidden)
            .safeAreaPadding(EdgeInsets(top: 0, leading: credit.lead, bottom: credit.foot, trailing: 0))
            .onChange(of: Shown(camera: camera, credit: credit), initial: true) { position = .rect(Self.rect(of: $1)) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// What the map is placed by.
    private struct Shown: Hashable {
        let camera: WatchMapCamera
        let credit: WatchMapCredit
    }

    /// The camera's screen, less the edges MapKit fits nothing into, on MapKit's flat map of the world, which is the hexes'
    /// own.
    private static func rect(of shown: Shown) -> MKMapRect {
        let world = MKMapSize.world.width, camera = shown.camera, credit = shown.credit
        return MKMapRect(x: (camera.minX + credit.lead / camera.perUnit) * world, y: camera.minY * world,
                         width: (camera.width - credit.lead) / camera.perUnit * world, height: (camera.height - credit.foot) / camera.perUnit * world)
    }
}

/// Where Apple's "Legal" stands: MapKit keeps it in the bottom left corner of what these two leave of the screen, in points.
struct WatchMapCredit: Hashable {
    /// How much of the bottom a plate covers.
    var foot = 0.0
    /// How far in from the left edge.
    var lead = 0.0
    /// How wide watchOS writes it, with a little to spare: "Aviso legal" in Spanish, "Rechtl. Informationen" in German,
    /// "Mentions légales" in French.
    static let words: Double = switch Bundle.main.preferredLocalizations.first?.prefix(2) {
    case "es": 53
    case "de": 100
    case "fr": 80
    default: 30
    }
    /// The room the words take, with the edges' own.
    static let room = words + 13
}

/// A mask that is whole but for a small soft hole over Apple's "Legal", so the forest never covers it, as on the iPhone
/// (`WorldMapCreditClearance`).
struct WatchCreditClearance: View {
    let credit: WatchMapCredit
    /// Whether Apple's map is there to have a credit.
    let isOn: Bool
    /// Where watchOS draws the words, from the lead and up from the foot, in points.
    private static let word = CGRect(x: 9, y: 6, width: WatchMapCredit.words, height: 17)

    var body: some View {
        GeometryReader { room in
            Path { path in
                // Past the edges, so the soft rim never thins the forest along the screen's sides.
                path.addRect(CGRect(origin: .zero, size: room.size).insetBy(dx: -8, dy: -8))
                if isOn {
                    path.addRoundedRect(in: CGRect(x: credit.lead + Self.word.minX, y: room.size.height - credit.foot - Self.word.maxY,
                                                   width: Self.word.width, height: Self.word.height),
                                        cornerSize: CGSize(width: 6, height: 6))
                }
            }
            .fill(style: FillStyle(eoFill: true))
            .blur(radius: isOn ? 1.5 : 0)
        }
    }
}
