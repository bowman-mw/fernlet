import Foundation

/// The rules that turn a height into a look, shared by Your world and the Home fog so the two maps never disagree:
/// where the trees stop at a latitude, which colour band a height falls in, and how lit or shaded a slope is. Pure
/// arithmetic on plain numbers: no colours, no drawing, no map data. Every answer is a small whole number, so a map
/// draws a handful of fills and never one per hex.
///
/// **The tree line** is the height where forest gives way to rock, in metres, by latitude. Three columns, each
/// approved by the owner on 2026-12-28 after a check against published tree lines: north of the equator west of
/// 100° W (the Rockies, the Sierra Nevada, Alaska), north of the equator everywhere else, and the southern
/// hemisphere. The two northern columns blend across the Great Plains, from 105° W to 95° W; the western one ends at
/// 169° W, in the Bering Strait, with no blend. Between a column's rows the line runs straight.
///
/// **The colour band** (0 to 7) is the height as a share of the tree line: green low down, ochre, grey rock near the
/// line and white above it. Bands 0 and 1 are the same green today.
///
/// **The shade step** (-2 to +2) comes from the slope under a light in the upper left; nearly flat ground stays 0,
/// so plains do not flicker.
public nonisolated enum WorldHeightLook {
    // MARK: The tree line

    /// One row of a tree line column: at `latitude` degrees from the equator the trees stop at `metres`.
    public typealias TreeLineRow = (latitude: Double, metres: Double)

    /// North of the equator, west of 100° W.
    public static let westColumn: [TreeLineRow] = [
        (0, 3900), (30, 3900), (40, 3400), (43, 3000), (51, 2400), (61, 800), (68, 300), (72, 0),
    ]
    /// North of the equator, everywhere else.
    public static let elsewhereColumn: [TreeLineRow] = [
        (0, 3900), (30, 3900), (36, 2700), (42, 2350), (47, 2000), (50, 1600), (55, 1100), (61, 1000), (69, 500), (72, 0),
    ]
    /// South of the equator.
    public static let southColumn: [TreeLineRow] = [
        (0, 3900), (20, 3900), (30, 2400), (36, 1750), (40, 1400), (45, 1050), (50, 950), (55, 600), (62, 200),
    ]
    /// The longitude at the middle of the blend between the two northern columns.
    public static let blendMiddle = -100.0
    /// How many degrees of longitude the blend takes: from 105° W to 95° W.
    public static let blendWidth = 10.0
    /// The western column's far edge: west of it (Siberia) the other column applies, with no blend.
    public static let westFarEdge = -169.0

    /// The tree line at a place, in metres. A latitude or longitude that is not a number reads as the equator's.
    public static func treeLine(latitude: Double, longitude: Double) -> Double {
        guard latitude.isFinite, longitude.isFinite else { return metres(in: southColumn, at: 0) }
        let fromEquator = min(abs(latitude), 90)
        guard latitude >= 0 else { return metres(in: southColumn, at: fromEquator) }
        let share = westShare(longitude: longitude)
        return share * metres(in: westColumn, at: fromEquator) + (1 - share) * metres(in: elsewhereColumn, at: fromEquator)
    }

    /// The tree line at `point`, in metres.
    public static func treeLine(at point: GeoPoint) -> Double {
        treeLine(latitude: point.latitude, longitude: point.longitude)
    }

    /// How much of the western column a northern longitude takes, 0 to 1.
    public static func westShare(longitude: Double) -> Double {
        let longitude = AtlasGrid.normalised(longitude)
        guard longitude >= westFarEdge else { return 0 }
        return min(max((blendMiddle + blendWidth / 2 - longitude) / blendWidth, 0), 1)
    }

    /// A column's height at `latitude` degrees from the equator: straight between two rows, the first or last row's
    /// beyond them. Bounded: a column's rows (ten at most).
    static func metres(in column: [TreeLineRow], at latitude: Double) -> Double {
        guard let first = column.first, let last = column.last else { return 0 }
        guard latitude > first.latitude else { return first.metres }
        for (lower, upper) in zip(column, column.dropFirst()) where latitude <= upper.latitude {
            let along = (latitude - lower.latitude) / (upper.latitude - lower.latitude)
            return lower.metres + (upper.metres - lower.metres) * along
        }
        return last.metres
    }

    // MARK: The colour band

    /// Where each band's colour sits, as a share of the tree line (the approved pictures' stops).
    public static let bandStops: [Double] = [0, 0.50, 0.66, 0.80, 0.90, 1.0, 1.07, 1.13]
    /// Where one band ends and the next begins: halfway between two stops.
    public static let bandEdges: [Double] = zip(bandStops, bandStops.dropFirst()).map { ($0 + $1) / 2 }
    /// How many bands there are.
    public static let bandCount = 8

    /// The colour band, 0 to 7, of land `height` metres high where the trees stop at `treeLine` metres. Where the
    /// tree line is at sea level (the far north) land at or above the sea takes the top band. Bounded: seven edges.
    public static func band(height: Double, treeLine: Double) -> Int {
        guard height.isFinite, treeLine.isFinite else { return 0 }
        guard treeLine > 0 else { return height >= 0 ? bandCount - 1 : 0 }
        let share = height / treeLine
        return bandEdges.reduce(0) { $0 + ($1 < share ? 1 : 0) }
    }

    // MARK: The shade

    /// Where the light comes from: the upper left, a little above the ground (east, south, up).
    public static let light: (east: Double, south: Double, up: Double) = {
        let length = (0.62 * 0.62 * 2 + 0.48 * 0.48).squareRoot()
        return (-0.62 / length, -0.62 / length, 0.48 / length)
    }()
    /// Ground this close to flat is left untouched.
    public static let deadBand = 0.07
    /// The most a slope is lit.
    public static let brightest = 0.8
    /// The smooth shade at which each step ends, from -2 up; anything above the last is +2.
    public static let shadeStepEdges: [Double] = [-0.30, -0.05, 0.05, 0.22]
    /// How strongly each step is drawn, from -2 to +2: below zero toward the shadow colour, above it toward the
    /// highlight.
    public static let shadeStepStrengths: [Double] = [-0.52, -0.17, 0, 0.13, 0.36]
    /// The lowest and highest shade step.
    public static let shadeSteps = -2...2

    /// How much taller the land is drawn than it is, for cells `metres` wide: 1 close in, more from far away, so a
    /// mountain range still casts a shade when a cell is many kilometres wide.
    public static func exaggeration(cellMetres metres: Double) -> Double {
        guard metres.isFinite, metres > 0 else { return 1 }
        return max(1, pow(metres / 250, 0.7))
    }

    /// The smooth shade of a cell from the heights (in metres) one cell to its east, west, north and south, the
    /// cells `spacing` metres apart: 0 flat, above 0 lit (to 0.73), below 0 in shadow (to -0.93). Flat when the
    /// spacing or a height is not a usable number.
    public static func shade(east: Double, west: Double, north: Double, south: Double, spacing: Double,
                             exaggeration: Double) -> Double {
        guard spacing.isFinite, spacing > 0, exaggeration.isFinite else { return 0 }
        let towardEast = -exaggeration * (east - west) / (2 * spacing)
        let towardSouth = -exaggeration * (south - north) / (2 * spacing)
        guard towardEast.isFinite, towardSouth.isFinite else { return 0 }
        let facing = (towardEast * light.east + towardSouth * light.south + light.up)
            / (towardEast * towardEast + towardSouth * towardSouth + 1).squareRoot()
        let raw = min(max(facing / light.up - 1, -1), brightest)
        let kept = max(abs(raw) - deadBand, 0)
        return raw < 0 ? -kept : kept
    }

    /// The shade step, -2 to +2, of a smooth shade. Bounded: four edges.
    public static func shadeStep(_ shade: Double) -> Int {
        guard shade.isFinite else { return 0 }
        return shadeSteps.lowerBound + shadeStepEdges.reduce(0) { $0 + ($1 < shade ? 1 : 0) }
    }

    /// The shade step, -2 to +2, of a cell from its four neighbours' heights; see ``shade(east:west:north:south:spacing:exaggeration:)``.
    public static func shadeStep(east: Double, west: Double, north: Double, south: Double, spacing: Double,
                                 exaggeration: Double) -> Int {
        shadeStep(shade(east: east, west: west, north: north, south: south, spacing: spacing, exaggeration: exaggeration))
    }

    /// How strongly `step` is drawn; 0 for a step outside -2 to +2.
    public static func strength(ofShadeStep step: Int) -> Double {
        let index = step - shadeSteps.lowerBound
        return shadeStepStrengths.indices.contains(index) ? shadeStepStrengths[index] : 0
    }

    // MARK: The Home fog

    /// What a height makes of a hex of the Home fog.
    public enum FogGround: Sendable {
        /// The climate decides, as with no heights.
        case asClimate
        /// Bare rock.
        case rock
        /// Snow.
        case snow
    }

    /// How far from the tree line the fog's rock starts, in metres: a little below it, where the forest thins.
    public static let fogRockMargin = -120.0
    /// How far above the tree line the fog's snow starts, in metres.
    public static let fogSnowMargin = 380.0
    /// The lowest ground that turns to rock, in metres. Where the tree line is at sea level (the far north) a flat coast
    /// stays the climate's tundra.
    public static let fogLowestRock = 120.0

    /// What the fog draws on land `height` metres high where the trees stop at `treeLine` metres. `isFine` says the height
    /// is a land file's: the overview's 3.7 km cells may give rock but never snow (the owner's round 2 pick 6 of
    /// 2026-12-28), because they are too coarse to say where snow starts.
    public static func fogGround(height: Double, treeLine: Double, isFine: Bool) -> FogGround {
        guard height.isFinite, treeLine.isFinite, height > max(treeLine + fogRockMargin, fogLowestRock) else { return .asClimate }
        return isFine && height > treeLine + fogSnowMargin ? .snow : .rock
    }

    /// The smooth shade at which each of the fog's steps ends, from -2 up; anything above the last is +2. The approved
    /// Home pictures' own: the fog's hexes are a hundredth of Your world's, so their slopes are steeper.
    public static let fogShadeStepEdges: [Double] = [-0.44, -0.04, 0.04, 0.30]

    /// The fog's shade step, -2 to +2, of a smooth shade. Bounded: four edges.
    public static func fogShadeStep(_ shade: Double) -> Int {
        guard shade.isFinite else { return 0 }
        return shadeSteps.lowerBound + fogShadeStepEdges.reduce(0) { $0 + ($1 < shade ? 1 : 0) }
    }
}
