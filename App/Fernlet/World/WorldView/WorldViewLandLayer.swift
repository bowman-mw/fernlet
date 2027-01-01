import CoreGraphics
import FernletUI
import SwiftUI
import WorldMapStore

/// The highest peak of each state or province on Your world (heights build plan, step 7; one a state since 2026-12-31): a small
/// drawn mountain with its name on a cream plate under it. They take no touch and lie under the cities, which stay the
/// only things to tap.
///
/// The mountains are one drawing. Only the names on screen are views, so a pan moves a few plates.
///
/// To VoiceOver each peak on screen is one element, "Longs Peak, mountain".
struct WorldViewLandLayer: View {
    let camera: WorldViewCamera
    /// The plan for the zoom on screen.
    let plan: WorldViewLandPlan

    var body: some View {
        let peaks = plan.shown(on: camera)
        ZStack(alignment: .topLeading) {
            mountains(peaks)
            ForEach(peaks) { peak in
                plate(peak.mark.name)
                    .worldMapPinned(at: CGPoint(x: peak.point.x, y: peak.point.y + WorldViewLandMarks.peakPlateDrop), .top)
            }
        }
        .frame(width: camera.size.width, height: camera.size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    /// Every mountain on screen, in one drawing; the plates speak for them.
    private func mountains(_ peaks: [WorldViewLandPlan.Placed]) -> some View {
        Canvas(rendersAsynchronously: false) { context, _ in
            // Bounded: WorldViewLandPlan.maxOnScreen.
            for peak in peaks {
                guard let art = WorldViewMountainArt.images[peak.mark.variant] else { continue }
                context.draw(Image(decorative: art, scale: WorldViewMountainArt.scale),
                             at: CGPoint(x: peak.point.x, y: peak.point.y + WorldViewMountainArt.foot), anchor: .bottom)
            }
        }
        .frame(width: camera.size.width, height: camera.size.height)
        .accessibilityHidden(true)
    }

    /// A peak's name on its plate, as a city's.
    private func plate(_ name: String) -> some View {
        Text(verbatim: WorldViewLandMarks.cut(name, to: WorldViewLandMarks.maxLetters))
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
