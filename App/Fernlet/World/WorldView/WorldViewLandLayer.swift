import CoreGraphics
import FernletUI
import SwiftUI
import WorldMapStore

/// The peaks and park names on Your world (heights build plan, step 7): a small drawn mountain on each peak, its name on
/// a cream plate under it once the map is close enough, and a park's name in wide capitals. They take no touch and lie
/// under the cities, which stay the only things to tap.
///
/// The mountains are one drawing. Only the names on screen are views, so a pan moves a few plates.
///
/// To VoiceOver each peak on screen is one element, "Longs Peak, mountain", and each park name one, "Hixon Forest, park";
/// at City, where the mountains have no plates, each mountain says its name.
struct WorldViewLandLayer: View {
    let camera: WorldViewCamera
    /// The plan for the zoom on screen.
    let plan: WorldViewLandPlan
    /// The park the middle of the map is in, when it has a name.
    let centrePark: WorldViewLandMark?
    /// The host's chips, which a park name moved onto the screen keeps clear of.
    let insets: EdgeInsets

    var body: some View {
        let shown = WorldViewLandShown(plan: plan, camera: camera, centrePark: centrePark, insets: insets)
        ZStack(alignment: .topLeading) {
            mountains(shown.peaks)
            if WorldViewLandPlan.showsNames(at: plan.step) {
                ForEach(shown.peaks) { peak in
                    peakPlate(peak.mark.name)
                        .worldMapPinned(at: CGPoint(x: peak.point.x, y: peak.point.y + WorldViewLandMarks.peakPlateDrop), .top)
                }
            }
            ForEach(shown.parks) { park in
                parkPlate(park.mark.name).worldMapPinned(at: park.point, .center)
            }
        }
        .frame(width: camera.size.width, height: camera.size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    /// Every mountain on screen, in one drawing, which speaks for them only while they have no plates.
    private func mountains(_ peaks: [WorldViewLandShown.Placed]) -> some View {
        let drawing = Canvas(rendersAsynchronously: false) { context, _ in
            // Bounded: WorldViewLandPlan.maxOnScreen.
            for peak in peaks {
                guard let art = WorldViewMountainArt.images[peak.mark.variant] else { continue }
                context.draw(Image(decorative: art, scale: WorldViewMountainArt.scale),
                             at: CGPoint(x: peak.point.x, y: peak.point.y + WorldViewMountainArt.foot), anchor: .bottom)
            }
        }
        .frame(width: camera.size.width, height: camera.size.height)
        return Group {
            if WorldViewLandPlan.showsNames(at: plan.step) {
                drawing.accessibilityHidden(true)
            } else {
                drawing.accessibilityChildren {
                    ZStack(alignment: .topLeading) {
                        ForEach(peaks) { peak in
                            Rectangle()
                                .frame(width: WorldViewLandMarks.mountain.width, height: WorldViewLandMarks.mountain.height)
                                .accessibilityElement()
                                .accessibilityLabel(Text(verbatim: WorldViewCopy.peakSpoken(peak.mark.name)))
                                .worldMapPinned(at: peak.point, .bottom)
                        }
                    }
                    .frame(width: camera.size.width, height: camera.size.height, alignment: .topLeading)
                }
            }
        }
    }

    /// A peak's name on its plate, as a city's.
    private func peakPlate(_ name: String) -> some View {
        Text(verbatim: WorldViewLandMarks.cut(name, to: WorldViewLandMarks.maxLetters.peak))
            .font(.custom(FernletFontName.dmSansBold, size: 12, relativeTo: .caption))
            .lineLimit(1)
            .fixedSize()
            // Map art: it grows with Larger Text up to xxxLarge, then stays, so the plates don't bury the map.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .worldAtlasChip(cornerRadius: 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: WorldViewCopy.peakSpoken(name)))
    }

    /// A park's name: capitals with wide spacing, so it reads as the name of an area, never of a place or a peak.
    private func parkPlate(_ name: String) -> some View {
        Text(verbatim: WorldViewLandMarks.parkLines(name).joined(separator: "\n"))
            .font(.custom(FernletFontName.dmSansBold, size: 12, relativeTo: .caption))
            .tracking(1.2)
            .textCase(.uppercase)
            .multilineTextAlignment(.center)
            .fixedSize()
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .worldAtlasChip(cornerRadius: 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: WorldViewCopy.parkSpoken(name)))
    }
}

/// Which of a plan's marks one screen shows, and where (pure, so the tests drive it).
///
/// When the middle of the map is in a park whose name stands off screen, the name comes to the nearest clear edge, as the
/// approved pictures have it; the peaks it would cover give way.
nonisolated struct WorldViewLandShown {
    /// One mark with where its place is on screen; a park's is its plate's middle.
    struct Placed: Identifiable {
        let mark: WorldViewLandMark
        let point: CGPoint

        /// The mark's own.
        var id: String { mark.id }
    }

    /// The peaks.
    private(set) var peaks: [Placed] = []
    /// The park names.
    private(set) var parks: [Placed] = []

    /// What `camera` shows of `plan`. Bounded: ``WorldViewLandPlan/maxOnScreen`` marks of a kind.
    init(plan: WorldViewLandPlan, camera: WorldViewCamera, centrePark: WorldViewLandMark?, insets: EdgeInsets) {
        let screen = CGRect(origin: .zero, size: camera.size)
        let named = WorldViewLandPlan.showsNames(at: plan.step)
        for mark in plan.marks(on: camera) {
            let point = camera.screenPoint(x: mark.x, y: mark.y)
            switch mark.kind {
            case .park:
                guard WorldViewLandMarks.parkRect(mark.name, at: point, drop: mark.drop).intersects(screen) else { continue }
                parks.append(Placed(mark: mark, point: CGPoint(x: point.x, y: point.y + mark.drop)))
            case .peak:
                guard WorldViewLandMarks.peakRect(mark.name, at: point, named: named).intersects(screen) else { continue }
                peaks.append(Placed(mark: mark, point: point))
            }
        }
        guard named, let centrePark, !parks.contains(where: { $0.id == centrePark.id }) else { return }
        let point = Self.held(centrePark, on: camera, insets: insets)
        let plate = WorldViewLandMarks.parkRect(centrePark.name, at: point, drop: 0)
        parks.removeAll { WorldViewLandMarks.parkRect($0.mark.name, at: $0.point, drop: 0).intersects(plate) }
        parks.append(Placed(mark: centrePark, point: point))
        peaks.removeAll { WorldViewLandMarks.peakRect($0.mark.name, at: $0.point, named: true).intersects(plate) }
    }

    /// Where the name of the park round the middle stands: at its label, held inside the screen and clear of the chips.
    private static func held(_ mark: WorldViewLandMark, on camera: WorldViewCamera, insets: EdgeInsets) -> CGPoint {
        let point = camera.screenPoint(x: mark.x, y: mark.y), size = WorldViewLandMarks.parkRect(mark.name, at: .zero, drop: 0).size
        let left = size.width / 2 + 10, right = max(camera.size.width - left, left)
        let top = insets.top + 56 + size.height / 2, bottom = max(camera.size.height - 120, top)
        return CGPoint(x: min(max(point.x, left), right), y: min(max(point.y, top), bottom))
    }
}

/// The drawn mountains of Your world: Home's own (``TerrainArt/peak(width:height:variant:)``) at two points a square, with
/// the pale rim the approved pictures gave them, so they hold on rock, on snow and at night.
nonisolated enum WorldViewMountainArt {
    /// Pixels to a point.
    static let scale: CGFloat = 3
    /// How far below the peak's place the picture's bottom edge stands, in points: the art's foot 2 and its rim 2.
    static let foot: CGFloat = 4
    /// The mountain's size in squares.
    private static let squares = (width: 11, height: 8)
    /// A square's side in pixels.
    private static let pixels = 6

    /// The mountains, by variant.
    static let images: [Int: CGImage] = Dictionary(uniqueKeysWithValues: (0..<WorldViewLandMarks.variants).compactMap { variant in
        image(variant, squares: squares, pixels: pixels).map { (variant, $0) }
    })

    /// How far below a peak's place Home's picture stands: its rim.
    static let homeFoot: CGFloat = 3
    /// Home's larger mountains (step 9), three points a square, by variant: by day, and darker with a dark rim at night.
    private static let homeImages: [Bool: [Int: CGImage]] = Dictionary(uniqueKeysWithValues: [false, true].map { dark in
        (dark, Dictionary(uniqueKeysWithValues: (0..<WorldViewLandMarks.variants).compactMap { variant in
            image(variant, squares: (15, 11), pixels: 9, rim: dark ? 0x3A2E22 : 0xFFF6E2, light: dark ? 0.82 : 1).map { (variant, $0) }
        }))
    })

    /// Home's mountain `variant`.
    static func home(_ variant: Int, dark: Bool) -> CGImage? { homeImages[dark]?[variant] }

    /// One mountain with its `rim`, its own colours times `light`. Bounded: its few dozen squares.
    private static func image(_ variant: Int, squares: (width: Int, height: Int), pixels: Int, rim: UInt32 = 0xFFF6E2, light: Double = 1) -> CGImage? {
        let art = TerrainArt.peak(width: squares.width, height: squares.height, variant: variant)
        let columns = squares.width + 4, rows = squares.height + 2
        guard let context = CGContext(data: nil, width: columns * pixels, height: rows * pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // The art's squares run from -6 to 6 across and up from -1; the picture's rows run up, the rim's foot first.
        let fill = { (i: Int, j: Int, colour: UInt32, light: Double) in
            context.setFillColor(CGColor(red: Double(colour >> 16 & 0xFF) / 255 * light, green: Double(colour >> 8 & 0xFF) / 255 * light,
                                         blue: Double(colour & 0xFF) / 255 * light, alpha: 1))
            context.fill(CGRect(x: (i + columns / 2) * pixels, y: -j * pixels, width: pixels, height: pixels))
        }
        for unit in art.pixels.keys {
            for step in [(1, 0), (-1, 0), (0, 1), (0, -1)] { fill(unit.i + step.0, unit.j + step.1, rim, 1) }
        }
        for (unit, ink) in art.pixels {
            guard case .fixed(let colour) = ink else { continue }
            fill(unit.i, unit.j, colour, light)
        }
        return context.makeImage()
    }
}
