import CoreGraphics
import CryptoKit
import FernletDomainModel
import Foundation
import SwiftUI
import Testing
import WorldMapStore
@testable import Fernlet

/// The list of high points that ships in the app: the highest peak of each state or province, one to a state.
struct WorldHighPointsTests {
    private static func read(_ text: String) throws -> WorldHighPoints { try WorldHighPoints(data: Data(text.utf8)) }

    private static func bundled() throws -> Data {
        try Data(contentsOf: #require(Bundle.main.url(forResource: "WorldHighPoints", withExtension: "tsv")))
    }

    /// The file is the one `Scripts/map-store/build_high_points.py` wrote; a new one needs this line changed with it.
    @Test func theFileInTheAppIsTheOneThatWasBuilt() throws {
        let data = try Self.bundled(), sum = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #expect(data.count == 86_933 && sum == "8713afa18efc6f8f6fecea68bd838fbd1acde1e8c638731bc38e5f2146c3afc4")
        #expect(try WorldHighPoints(data: data).entries.count == 1_724)
    }

    /// One a state, highest first, and each token a state the atlas knows.
    @Test func oneAStateAndTheRightOnes() throws {
        let entries = try WorldHighPoints(data: Self.bundled()).entries
        let atlas = try WorldAtlas(data: Data(contentsOf: #require(Bundle.main.url(forResource: "WorldAtlas", withExtension: "pack"))))
        #expect(Set(entries.map(\.state)).count == entries.count && zip(entries, entries.dropFirst()).allSatisfy { $0.metres >= $1.metres })
        #expect(entries.allSatisfy { !$0.name.local.isEmpty && $0.point.isValid && (-500...9_000).contains($0.metres) })
        let known: [(state: String, name: String, metres: ClosedRange<Int>)] = [
            ("US-GA", "Brasstown Bald", 1_450...1_465), ("US-NC", "Mount Mitchell", 2_030...2_045), ("US-CO", "Mount Elbert", 4_390...4_405),
            ("US-CA", "Mount Whitney", 4_410...4_425), ("US-WA", "Mount Rainier", 4_385...4_400)
        ]
        for (state, name, metres) in known {
            let entry = try #require(entries.first { $0.state == state }, "\(state)")
            #expect(entry.name.english ?? entry.name.local == name && metres.contains(entry.metres))
            #expect(atlas.admin1Group(at: entry.point)?.token == state, "\(name) stands in its state")
        }
    }

    @Test func aFileThatIsNotOneIsRefused() throws {
        let good = "US-GA\t1458\t34.8742\t-83.8110\tBrasstown Bald\t\t"
        #expect(try Self.read("# a note\n" + good + "\n").entries.map(\.state) == ["US-GA"])
        let bad = ["US-GA\t1458\t34.8742\t-83.8110", "US-GA\thigh\t34.8742\t-83.8110\tBrasstown Bald\t\t", "US-GA\t1458\t94.8742\t-83.8110\tBrasstown Bald\t\t",
                   "\t1458\t34.8742\t-83.8110\tBrasstown Bald\t\t", "US-GA\t1458\t34.8742\t-83.8110\t\t\t", good + "\n" + good]
        for text in bad { #expect(throws: (any Error).self, "\(text)") { try Self.read(text) } }
        #expect(throws: (any Error).self) { try WorldHighPoints(data: Data([0xFF, 0xFE, 0xFF])) }
        #expect(throws: (any Error).self) { try WorldHighPoints(data: Data(count: WorldHighPoints.maxBytes + 1)) }
    }
}

/// The peaks on Your world: one a state, the highest, from State in, with its name, and no park's name (the owner, 2026-12-31).
@MainActor
struct WorldViewPeakTests {
    private static let phone = CGSize(width: 402, height: 874)

    /// Two states' high points, and a third that shares the first's summit.
    private static func highPoints() throws -> WorldHighPoints {
        try WorldHighPoints(data: Data("""
        US-GA\t1458\t34.8742\t-83.8110\tBrasstown Bald\t\t
        US-NC\t2038\t35.7649\t-82.2651\tMount Mitchell\t\t
        XX-ONE\t1458\t34.8743\t-83.8111\tBrasstown Bald\t\t
        """.utf8))
    }

    private static func camera(_ centre: GeoPoint, zoom: Double) -> WorldViewCamera {
        var camera = WorldViewCamera(level: .world, centre: centre, size: phone)
        camera.setZoom(zoom)
        camera.centre(on: centre)
        return camera
    }

    private static func content(land: WorldViewLandFiles? = nil, highPoints: @escaping @Sendable () -> WorldHighPoints? = { nil }) -> WorldViewContent {
        var content = WorldViewContent(atlas: nil, pins: [], cityCount: 0, countryCount: 0, liftedCells: [], start: nil)
        content.land = land
        content.highPoints = highPoints
        return content
    }

    private static func mark(_ name: String, east: Double, south: Double, step: Int) -> WorldViewLandMark {
        let scale = AtlasZoomLevel.pointsPerMercatorUnit(atZoom: Double(step) / 4)
        return WorldViewLandMark(id: name, name: name, x: 0.2 + east / scale, y: 0.4 + south / scale, variant: 0)
    }

    private static func plan(_ step: Int, _ peaks: [WorldViewLandMark]) -> WorldViewLandPlan {
        WorldViewLandPlan(step: step, peaks: peaks, cities: nil, flights: .none)
    }

    /// One mark a state at every zoom, a shared summit once, and nothing farther out than State.
    @Test func onePeakAState() throws {
        let plans = WorldViewLandPlan.all(highPoints: try Self.highPoints(), cities: [:], flights: .none, language: .english)
        #expect(plans.keys.sorted() == Array(8...19) && WorldViewLandPlan.step(of: 1.99) == 7 && WorldViewLandPlan.step(of: 4.8) == 19)
        for (step, plan) in plans { #expect(plan.marks.map(\.name).sorted() == ["Brasstown Bald", "Mount Mitchell"], "step \(step)") }
        #expect(WorldViewLandPlan.all(highPoints: nil, cities: [:], flights: .none).isEmpty)
    }

    /// A land file full of peaks and parks adds none: the marks are the list's, and the page names no park.
    @Test func aLandFileAddsNoPeakAndNoParkName() async throws {
        let sample = try WorldLandRegion(data: Data(contentsOf: RepoRoot.url("Tests/TestData/Land-Sample-Region.pack")))
        #expect(sample.peaks.count == 4 && sample.parks.contains { !$0.name.local.isEmpty })
        let files = WorldViewLandFiles(regions: [sample], field: WorldHeightField(overview: nil, regions: [sample]))
        let list = try Self.highPoints(), model = WorldViewModel(), bare = WorldViewModel()
        model.load(Self.content(land: files) { list })
        bare.load(Self.content { list })
        for one in [model, bare] {
            await one.prepare()
            await one.preparePeaks()
            await one.prepareLand()
        }
        #expect(model.land?.parks.isEmpty == false && bare.land == nil && bare.drawsOpenStreetMapData)
        for step in WorldViewLandPlan.steps {
            let marks = try #require(model.peakPlans[step]).marks
            #expect(Set(marks) == Set(try #require(bare.peakPlans[step]).marks) && Set(marks.map(\.name)) == ["Brasstown Bald", "Mount Mitchell"])
        }
        let layer = try RepoRoot.source("App/Fernlet/World/WorldView/WorldViewLandLayer.swift")
        #expect(!layer.contains("parkSpoken") && !layer.contains(".parks"))
    }

    /// Off, the list is not read and no peak stands. On, the app's own list, in a decoy as well: it says nothing of the person.
    @Test func theSwitchDecidesAndADecoyShowsTheSame() async {
        WorldHeightsFeature.$testOverride.withValue(false) { #expect(WorldHeightShelf.highPoints() == nil) }
        let store = makeTestStore()
        var counts: [Int] = []
        for decoy in [false, true] {
            store.duressSessionActive = decoy
            store.worldFog.setDecoy(decoy)
            let content = WorldViewContent.live(store: store)
            #expect(!decoy || content.land == nil, "a decoy holds no land file")
            counts.append(content.highPoints()?.entries.count ?? 0)
        }
        store.worldFog.setDecoy(false)
        #expect(counts == [1_724, 1_724])
        let model = WorldViewModel()
        model.load(Self.content())
        await model.prepare()
        await model.preparePeaks()
        #expect(model.peakPlans.isEmpty && !model.drawsOpenStreetMapData)
    }

    /// The higher of two peaks whose plates would touch stays; zooming in brings the lower one back.
    @Test func theHigherPeakStaysAndZoomingInBringsTheOther() {
        let peaks = [Self.mark("High", east: 0, south: 0, step: 16), Self.mark("Near", east: 25, south: 20, step: 16), Self.mark("Far", east: 140, south: 0, step: 16)]
        #expect(Set(Self.plan(16, peaks).marks.map(\.name)) == ["High", "Far"])
        #expect(Set(Self.plan(19, peaks).marks.map(\.name)) == ["High", "Near", "Far"])
    }

    /// No two marks of the whole world's list cover each other, at any zoom.
    @Test func noTwoMarksCoverEachOther() throws {
        let list = try #require(WorldHeightShelf.highPoints())
        for (step, plan) in WorldViewLandPlan.all(highPoints: list, cities: [:], flights: .none, language: .english) {
            let scale = AtlasZoomLevel.pointsPerMercatorUnit(atZoom: Double(step) / 4)
            let rects = plan.marks.map { WorldViewLandMarks.peakRect($0.name, at: CGPoint(x: $0.x * scale, y: $0.y * scale)) }.sorted { $0.minX < $1.minX }
            #expect(!rects.isEmpty && Set(plan.marks.map(\.id)).count == rects.count)
            for one in rects.indices {
                for other in rects[(one + 1)...] {
                    if other.minX >= rects[one].maxX { break }
                    #expect(!rects[one].intersects(other), "step \(step)")
                }
            }
        }
    }

    /// Every mark the plan has on a screen is drawn, however many stand just outside it.
    @Test func everyMarkOnTheScreenIsDrawn() {
        let camera = Self.camera(WebMercator.geo(x: 0.2, y: 0.4), zoom: 3)
        // Bounded: a field of mountains nine screens large, each clear of the next.
        let peaks = (-9...9).flatMap { column in
            (-19...19).map { row in Self.mark("\(column).\(row)", east: Double(column) * 125, south: Double(row) * 88, step: 12) }
        }
        let plan = Self.plan(12, peaks), shown = Set(plan.shown(on: camera).map(\.id)), screen = CGRect(origin: .zero, size: Self.phone)
        let onScreen = plan.marks.filter { screen.contains(camera.screenPoint(x: $0.x, y: $0.y)) }
        #expect(plan.marks.count == peaks.count && onScreen.count > 20)
        #expect(onScreen.allSatisfy { shown.contains($0.id) } && shown.count < 80)
    }

    /// The English or Spanish name where the list has it and the phone's language asks for it, else the local one; and
    /// VoiceOver says the whole of it, cut or not.
    @Test func namesFollowTheLanguage() throws {
        let fuji = try WorldLandRegion(data: Data(contentsOf: RepoRoot.url("Tests/TestData/Land-Sample-Region.pack"))).peaks[1].name
        #expect(WorldViewNames.pick(fuji, in: .spanish) == "Monte Fuji")
        #expect(WorldViewNames.pick(fuji, in: .english) == "富士山")
        #expect(WorldViewCopy.peakSpoken("Longs Peak") == "Longs Peak, mountain")
        let long = String(repeating: "Berg ", count: 9)
        #expect(WorldViewLandMarks.cut(long, to: WorldViewLandMarks.maxLetters).count <= WorldViewLandMarks.maxLetters)
        let layer = try RepoRoot.source("App/Fernlet/World/WorldView/WorldViewLandLayer.swift")
        #expect(layer.contains("accessibilityLabel(Text(verbatim: WorldViewCopy.peakSpoken(name)))"))
    }

    /// The four mountains are drawn.
    @Test func everyMountainHasItsArt() {
        #expect(WorldViewMountainArt.images.count == WorldViewLandMarks.variants)
    }
}
