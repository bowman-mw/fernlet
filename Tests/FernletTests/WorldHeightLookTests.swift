import Foundation
import Testing
import WorldMapStore

/// The look rules both maps share (`WorldHeightLook`): the tree line's three approved columns and their blend, the
/// colour bands and the shade steps. The expected numbers are the ones the approved pictures were drawn with
/// (owner, 2026-12-28).
@MainActor
struct WorldHeightLookTests {
    private func line(_ latitude: Double, _ longitude: Double) -> Double {
        WorldHeightLook.treeLine(latitude: latitude, longitude: longitude)
    }

    /// The three columns, row for row, as approved.
    @Test func theColumnsAreTheApprovedOnes() {
        #expect(WorldHeightLook.westColumn.map(\.latitude) == [0, 30, 40, 43, 51, 61, 68, 72])
        #expect(WorldHeightLook.westColumn.map(\.metres) == [3900, 3900, 3400, 3000, 2400, 800, 300, 0])
        #expect(WorldHeightLook.elsewhereColumn.map(\.latitude) == [0, 30, 36, 42, 47, 50, 55, 61, 69, 72])
        #expect(WorldHeightLook.elsewhereColumn.map(\.metres) == [3900, 3900, 2700, 2350, 2000, 1600, 1100, 1000, 500, 0])
        #expect(WorldHeightLook.southColumn.map(\.latitude) == [0, 20, 30, 36, 40, 45, 50, 55, 62])
        #expect(WorldHeightLook.southColumn.map(\.metres) == [3900, 3900, 2400, 1750, 1400, 1050, 950, 600, 200])
        // Each row is the line at its own latitude: the west at 110° W, elsewhere at 10° E, the south at any longitude.
        for row in WorldHeightLook.westColumn { #expect(line(row.latitude, -110) == row.metres) }
        for row in WorldHeightLook.elsewhereColumn { #expect(line(row.latitude, 10) == row.metres) }
        for row in WorldHeightLook.southColumn.dropFirst() { #expect(line(-row.latitude, -110) == row.metres) }
    }

    /// The line at the places the pictures show, to the metre.
    @Test func theLineAtTheDrawnPlaces() {
        let places: [(String, Double, Double, Double)] = [
            ("Aneto", 42.631, 0.657, 2306), ("Hotaka", 36.31, 137.65, 2682), ("Mulhacén", 37.06, -3.33, 2638),
            ("Banff", 51.21, -115.56, 2366), ("Mount Washington", 44.27, -71.303, 2191),
            ("Rocky Mountain National Park", 40.255, -105.615, 3366), ("Aoraki", -43.595, 170.142, 1148),
            ("Aconcagua", -32.65, -70.01, 2113),
        ]
        for (name, latitude, longitude, metres) in places {
            #expect(line(latitude, longitude).rounded() == metres, "\(name)")
            #expect(WorldHeightLook.treeLine(at: GeoPoint(latitude, longitude)) == line(latitude, longitude))
        }
    }

    /// The two northern columns blend from 105° W to 95° W; the western one stops at 169° W with no blend; the
    /// south has one column.
    @Test func theNorthernColumnsBlendAcrossThePlains() {
        let west = 3400.0, elsewhere = 2700 - 350 * 4.0 / 6
        #expect(line(40, -105) == west && line(40, -120) == west && line(40, -169) == west)
        #expect(abs(line(40, -95) - elsewhere) < 1e-9 && abs(line(40, 0) - elsewhere) < 1e-9)
        #expect(abs(line(40, -100) - (west + elsewhere) / 2) < 1e-9)
        #expect(abs(line(40, -102.5) - (0.75 * west + 0.25 * elsewhere)) < 1e-9)
        #expect(abs(line(40, -169.01) - elsewhere) < 1e-9 && abs(line(40, 180) - elsewhere) < 1e-9)
        #expect(abs(line(40, -180) - elsewhere) < 1e-9 && abs(line(40, 260) - (west + elsewhere) / 2) < 1e-9)
        #expect(WorldHeightLook.westShare(longitude: -100) == 0.5 && WorldHeightLook.westShare(longitude: -170) == 0)
        #expect(line(-40, -120) == line(-40, 60) && line(-40, 0) == 1400)
    }

    /// Past a column's last row the line stays where it ended; the equator joins both halves; bad numbers read as
    /// the equator.
    @Test func theLineBeyondTheTables() {
        #expect(line(72, -110) == 0 && line(80, -110) == 0 && line(90, 10) == 0 && line(75, -100) == 0)
        #expect(line(-62, 0) == 200 && line(-75, 0) == 200 && line(-90, 0) == 200)
        #expect(line(0, 0) == 3900 && line(-0.0001, 0) == 3900 && line(15, -110) == 3900 && line(-20, 0) == 3900)
        #expect(line(.nan, 0) == 3900 && line(10, .infinity) == 3900)
    }

    /// The eight bands: a height as a share of the tree line, each band ending halfway between two stops.
    @Test func theColourBands() {
        #expect(WorldHeightLook.bandStops == [0, 0.50, 0.66, 0.80, 0.90, 1.0, 1.07, 1.13])
        #expect(WorldHeightLook.bandEdges.count == 7 && WorldHeightLook.bandCount == 8)
        for (edge, expected) in zip(WorldHeightLook.bandEdges, [0.25, 0.58, 0.73, 0.85, 0.95, 1.035, 1.10]) {
            #expect(abs(edge - expected) < 1e-12)
        }
        let shares: [(Double, Int)] = [(-0.1, 0), (0, 0), (0.25, 0), (0.26, 1), (0.57, 1), (0.6, 2), (0.74, 3), (0.9, 4),
                                       (1.0, 5), (1.03, 5), (1.04, 6), (1.09, 6), (1.11, 7), (3, 7)]
        for (share, band) in shares {
            #expect(WorldHeightLook.band(height: share * 1000, treeLine: 1000) == band, "share \(share)")
        }
        // Longs Peak (3,970 m in the overview) against Colorado's line: above it, so the top band; Wichita: the lowest.
        #expect(WorldHeightLook.band(height: 3970, treeLine: line(40.255, -105.615)) == 7)
        #expect(WorldHeightLook.band(height: 400, treeLine: line(37.69, -97.33)) == 0)
        // Where the line is at sea level (the far north), land at or above the sea is the top band.
        #expect(WorldHeightLook.band(height: 10, treeLine: 0) == 7 && WorldHeightLook.band(height: 0, treeLine: 0) == 7)
        #expect(WorldHeightLook.band(height: -10, treeLine: 0) == 0 && WorldHeightLook.band(height: .nan, treeLine: 100) == 0)
        #expect(WorldHeightLook.band(height: 100, treeLine: .nan) == 0)
    }

    /// The smooth shade: light from the upper left, flat ground untouched, lit and shadowed capped. The numbers are
    /// the drawing script's own for the same heights.
    @Test func theShadeOfASlope() {
        func shade(_ east: Double, _ west: Double, _ north: Double, _ south: Double, _ spacing: Double, _ taller: Double) -> Double {
            WorldHeightLook.shade(east: east, west: west, north: north, south: south, spacing: spacing, exaggeration: taller)
        }
        let cases: [(Double, Double, Double, Double, Double, Double, Double)] = [
            (400, 0, 0, 0, 1000, 1, 0.16389735024440794), (0, 400, 0, 0, 1000, 1, -0.2027359988625677),
            (0, 0, 400, 0, 1000, 1, -0.2027359988625677), (0, 0, 0, 400, 1000, 1, 0.16389735024440794),
            (20, 0, 0, 0, 1000, 1, 0), (0, 0, 0, 0, 1000, 1, 0), (3000, 0, 0, 3000, 1000, 2, 0.73),
            (0, 3000, 3000, 0, 1000, 2, -0.93), (100, 0, 0, 40, 3700, 5, 0.04922498184947727),
        ]
        for (east, west, north, south, spacing, taller, expected) in cases {
            #expect(abs(shade(east, west, north, south, spacing, taller) - expected) < 1e-12, "\(east) \(west) \(north) \(south)")
        }
        #expect(shade(400, 0, 0, 0, 0, 1) == 0 && shade(400, 0, 0, 0, .nan, 1) == 0 && shade(.nan, 0, 0, 0, 1000, 1) == 0)
        #expect(shade(.infinity, 0, 0, 0, 1000, 1) == 0 && shade(400, 0, 0, 0, 1000, .infinity) == 0)
        let light = WorldHeightLook.light
        #expect(abs(light.east * light.east + light.south * light.south + light.up * light.up - 1) < 1e-12)
        #expect(light.east < 0 && light.south < 0 && light.up > 0 && WorldHeightLook.deadBand == 0.07)
    }

    /// Five steps, -2 to +2: each ends at its edge, the flat one reaching a little past the untouched band.
    @Test func theShadeSteps() {
        let steps: [(Double, Int)] = [(-0.93, -2), (-0.31, -2), (-0.30, -2), (-0.29, -1), (-0.05, -1), (-0.04, 0), (0, 0),
                                      (0.05, 0), (0.06, 1), (0.22, 1), (0.23, 2), (0.73, 2), (.nan, 0)]
        for (shade, step) in steps { #expect(WorldHeightLook.shadeStep(shade) == step, "shade \(shade)") }
        #expect(WorldHeightLook.shadeSteps == -2...2)
        #expect((-2...2).map(WorldHeightLook.strength(ofShadeStep:)) == [-0.52, -0.17, 0, 0.13, 0.36])
        #expect(WorldHeightLook.strength(ofShadeStep: 3) == 0 && WorldHeightLook.strength(ofShadeStep: -3) == 0)
        #expect(WorldHeightLook.shadeStep(east: 400, west: 0, north: 0, south: 0, spacing: 1000, exaggeration: 1) == 1)
        #expect(WorldHeightLook.shadeStep(east: 0, west: 400, north: 0, south: 0, spacing: 1000, exaggeration: 1) == -1)
        #expect(WorldHeightLook.shadeStep(east: 0, west: 3000, north: 3000, south: 0, spacing: 1000, exaggeration: 2) == -2)
        #expect(WorldHeightLook.shadeStep(east: 3000, west: 0, north: 0, south: 3000, spacing: 1000, exaggeration: 2) == 2)
        #expect(WorldHeightLook.shadeStep(east: 5, west: 0, north: 0, south: 0, spacing: 1000, exaggeration: 1) == 0)
    }

    /// Land is drawn taller from far away: no taller for cells of 250 m or less, about five times for 2.5 km.
    @Test func theExaggeration() {
        #expect(WorldHeightLook.exaggeration(cellMetres: 250) == 1 && WorldHeightLook.exaggeration(cellMetres: 20) == 1)
        #expect(abs(WorldHeightLook.exaggeration(cellMetres: 2500) - 5.011872336272722) < 1e-12)
        #expect(abs(WorldHeightLook.exaggeration(cellMetres: 3700) - 6.594520167695059) < 1e-12)
        #expect(WorldHeightLook.exaggeration(cellMetres: 0) == 1 && WorldHeightLook.exaggeration(cellMetres: .nan) == 1)
    }
}
