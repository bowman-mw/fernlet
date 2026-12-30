import FernletFoundation
import Foundation
import WorldMapStore

/// Whether Your world colours and shades its land by height, and shows the parks and peaks of the downloaded land files
/// (heights build plan, steps 4 and 7), and Home's fog takes the mountain's shape and the parks' (step 8).
///
/// Off, both maps draw exactly as before: they are handed no heights and no land files, so nothing is read from
/// `WorldHeights.pack` or a land file.
/// It also decides whether land files are downloaded with the map regions (``MapStoreKeeper``, ``AppleHostedMapEdition``).
/// How far the fog clears is not its question: that is ``WorldFogReachFeature``.
///
/// The owner turned it on in shipping builds on 2026-12-30, for a field trial on a hike in Georgia, before the look and
/// the speed had been checked on a real phone.
nonisolated enum WorldHeightsFeature {
    /// What every shipping build does. This constant is the whole Release answer.
    static let isOnInShippingBuilds = true

    #if DEBUG
    /// The launch argument that turns the height look on in a debug build of a tree where it ships off.
    static let launchArgument = "-worldHeightsOn"

    /// A test's own answer, for the task it is set in and no other.
    @TaskLocal static var testOverride: Bool?

    /// Whether the maps draw heights here.
    static var isOn: Bool {
        testOverride ?? (isOnInShippingBuilds || ProcessInfo.processInfo.arguments.contains(launchArgument))
    }
    #else
    /// Whether the maps draw heights here.
    static var isOn: Bool { isOnInShippingBuilds }
    #endif
}

/// Whether the fog clears farther from high ground (heights build plan, section 7; `WorldFogKeeper+Reach.swift`).
///
/// Off, the fog keeper asks for no heights and uncovers exactly the cells it always did, land files or not. The owner asked
/// for it off while ``WorldHeightsFeature`` is on trial (2026-12-30): a cell once cleared stays cleared.
nonisolated enum WorldFogReachFeature {
    /// What every shipping build does. This constant is the whole Release answer.
    static let isOnInShippingBuilds = false

    #if DEBUG
    /// A test's own answer, for the task it is set in and no other.
    @TaskLocal static var testOverride: Bool?

    /// Whether high ground clears a wider circle here.
    static var isOn: Bool { testOverride ?? isOnInShippingBuilds }
    #else
    /// Whether high ground clears a wider circle here.
    static var isOn: Bool { isOnInShippingBuilds }
    #endif
}

/// Opens the heights overview that ships in the app.
nonisolated enum WorldHeightShelf {
    /// The bundled `WorldHeights.pack`, mapped (opening reads only its table), or nil when it is missing or refused:
    /// the map then draws with no heights.
    static func bundled(in bundle: Bundle = .main) -> WorldHeightOverview? {
        guard let url = bundle.url(forResource: "WorldHeights", withExtension: "pack") else {
            FernletAuditLog.log("worldMap.heights.packMissing")
            return nil
        }
        do {
            return try WorldHeightOverview(data: Data(contentsOf: url, options: .mappedIfSafe))
        } catch {
            FernletAuditLog.log("worldMap.heights.packUnreadable")
            return nil
        }
    }
}

/// Your world's height colours (approved 2026-12-28, the pictures' own tables): green lowlands, ochre uplands, grey
/// rock near the tree line and white above it, each lit or shaded by its slope. Found land takes the colours at full
/// strength, in both modes; fogged land takes a pale share of them over its sand, so found land always stands out
/// and a tan upland is never mistaken for land not yet found.
nonisolated extension WorldViewInk {
    /// Found land's colour per band (``WorldHeightLook``'s 0 to 7). The first two are today's green.
    static let heightFound: [UInt32] = [0x9DC27A, 0x9DC27A, 0xB4C870, 0xCBAA62, 0xB39F7E, 0x9E9A92, 0xC9C4BA, 0xFFFFFF]
    /// What fogged land leans toward per band by day. The first two are today's sand.
    static let heightFogLight: [UInt32] = [0xD9C9A2, 0xD9C9A2, 0xD6C39A, 0xCFB88F, 0xC6B79C, 0xBDB8AD, 0xD2D0C8, 0xEFEEE8]
    /// What fogged land leans toward per band at night.
    static let heightFogDark: [UInt32] = [0x5A513E, 0x5A513E, 0x5F543D, 0x68583C, 0x686150, 0x6C6A62, 0x878780, 0xABADAA]
    /// How far fogged land goes from its sand toward its band's colour.
    static let heightFogTint = 0.6
    /// What a lit slope leans toward: by day (and on found land at night), and on fogged land at night.
    static let heightHighlight: (light: UInt32, dark: UInt32) = (0xFFF8DE, 0xAA9E80)
    /// What a shaded slope leans toward, as ``heightHighlight``.
    static let heightShadow: (light: UInt32, dark: UInt32) = (0x2C3446, 0x0E1016)
    /// How far the brightest light takes a colour toward the highlight.
    static let heightLitStrength = 0.42
    /// How far the deepest shade takes a colour toward the shadow.
    static let heightShadowStrength = 0.40
    /// How much darker than its fill a height-coloured hex's edge is; fogged land at night takes the second.
    static let heightEdge: (usual: Double, fogAtNight: Double) = (0.07, 0.14)

    /// Park green, found and fogged by day and at night: a deeper green than found land, sage under the fog.
    static let park: (found: UInt32, fogLight: UInt32, fogDark: UInt32) = (0x86B064, 0xBFCC98, 0x56683F)
    /// How far a park's hex goes from the lowland colour toward the park green.
    static let parkTint = 0.85

    /// A hex's fill and edge with its height look. Water, and land whose look is low and level
    /// (``WorldHeightHexLook/drawsAsToday``), come out exactly as ``hex(land:found:dark:)`` gives them, so flat
    /// country and the passport's small map look as they always have. One table read.
    static func hex(land: Bool, found: Bool, dark: Bool, look: WorldHeightHexLook) -> (fill: UInt32, edge: UInt32) {
        guard land, !look.drawsAsToday else { return hex(land: land, found: found, dark: dark) }
        return heightInks[heightIndex(found: found, dark: dark, look: look)]
    }

    /// The looks an ink is worked out for: 8 bands of 5 shade steps, then the same in a park.
    private static let inkedLooks = WorldHeightLook.bandCount * WorldHeightLook.shadeSteps.count

    /// Every height ink, worked out once: found or fogged, day or night, 8 bands, 5 shade steps, a park or not.
    private static let heightInks: [(fill: UInt32, edge: UInt32)] = {
        var inks: [(fill: UInt32, edge: UInt32)] = []
        // Bounded: 2 x 2 x 80 looks.
        for found in [false, true] {
            for dark in [false, true] {
                for isPark in [false, true] {
                    for code in 0..<UInt8(inkedLooks) {
                        inks.append(heightInk(found: found, dark: dark, look: WorldHeightHexLook(code: code).inPark(isPark)))
                    }
                }
            }
        }
        return inks
    }()

    /// Where a look's ink sits in ``heightInks``.
    private static func heightIndex(found: Bool, dark: Bool, look: WorldHeightHexLook) -> Int {
        ((found ? 4 : 0) + (dark ? 2 : 0) + (look.isPark ? 1 : 0)) * inkedLooks + Int(look.inPark(false).code)
    }

    /// One look's fill and edge, as the approved pictures worked them out: the band's colour (fogged land only
    /// ``heightFogTint`` of the way to it), then the light or the shade, then an edge a little darker than the fill.
    /// A park's hex takes the park green over the lowland colour whatever its band: within 7 levels of the drawn mix, and
    /// one path in place of four.
    static func heightInk(found: Bool, dark: Bool, look: WorldHeightHexLook) -> (fill: UInt32, edge: UInt32) {
        let fog = dark ? heightFogDark : heightFogLight
        var colour = channels(found ? heightFound[look.band] : fog[look.band])
        if !found {
            let sand = channels(fog[0])
            colour = mixed(sand, colour, heightFogTint)
        }
        if look.isPark {
            let lowland = found ? heightFound[0] : fog[0], green = found ? park.found : dark ? park.fogDark : park.fogLight
            colour = mixed(channels(lowland), channels(green), parkTint)
        }
        let night = dark && !found, strength = WorldHeightLook.strength(ofShadeStep: look.shade)
        if strength > 0 {
            colour = mixed(colour, channels(night ? heightHighlight.dark : heightHighlight.light),
                           strength / WorldHeightLook.brightest * heightLitStrength)
        } else if strength < 0 {
            colour = mixed(colour, channels(night ? heightShadow.dark : heightShadow.light), -strength * heightShadowStrength)
        }
        let fill = colour.map { min(max($0.rounded(.down), 0), 255) }
        let edge = mixed(fill, [0, 0, 0], night ? heightEdge.fogAtNight : heightEdge.usual).map { $0.rounded() }
        return (packed(fill), packed(edge))
    }

    /// A colour's red, green and blue, 0 to 255.
    private static func channels(_ colour: UInt32) -> [Double] {
        [Double(colour >> 16 & 0xFF), Double(colour >> 8 & 0xFF), Double(colour & 0xFF)]
    }

    /// `from` taken `share` of the way to `to`, channel by channel.
    private static func mixed(_ from: [Double], _ to: [Double], _ share: Double) -> [Double] {
        zip(from, to).map { $0 + ($1 - $0) * share }
    }

    /// Three whole channels as one colour.
    private static func packed(_ colour: [Double]) -> UInt32 {
        colour.reduce(0) { $0 << 8 | UInt32(min(max($1, 0), 255)) }
    }
}
