import CoreGraphics
import FernletDomainModel
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// Mountain peaks and park names on Home (heights build plan, step 9): the switch, the decoy and a phone with no land
/// file; that all of it waits for a walk or hike; which peaks are read, and in whose language; who gives way to whom; the
/// park's one plate; what VoiceOver says; and that nothing is counted or kept.
@MainActor
struct WorldPeakLayerTests {
    private typealias File = WorldLandTestFile
    private typealias Ground = WorldPeakGround
    nonisolated private static let phone = CGSize(width: 402, height: 874)
    /// The middle of the screen's ground in the layout tests.
    nonisolated private static let middle = WebMercator.unit(GeoPoint(44.5, -109.5))
    /// The side of the tests' view, in Mercator units a point.
    nonisolated private static let unit = 1e-7

    private static func sample() throws -> WorldLandRegion {
        try WorldLandRegion(data: Data(contentsOf: RepoRoot.url("Tests/TestData/Land-Sample-Region.pack")))
    }

    /// One Mercator unit a ten-millionth of a point, the middle of the screen at ``middle``.
    private static var viewport: MapViewport {
        MapViewport(minX: middle.x - phone.width / 2 * unit, minY: middle.y - phone.height / 2 * unit,
                    width: phone.width * unit, height: phone.height * unit)
    }

    /// A peak that stands at `x`, `y` on that screen.
    private static func peak(_ name: String, _ metres: Int, _ x: Double, _ y: Double) -> Ground.Peak {
        Ground.Peak(id: name, name: name, metres: metres, x: middle.x + (x - phone.width / 2) * unit,
                    y: middle.y + (y - phone.height / 2) * unit, variant: 0)
    }

    private static func park(_ name: String, at point: CGPoint?) -> Ground.Park {
        Ground.Park(name: name, label: point.map {
            CGPoint(x: middle.x + ($0.x - phone.width / 2) * unit, y: middle.y + ($0.y - phone.height / 2) * unit)
        })
    }

    nonisolated private static func standing(_ taken: [CGRect] = [], feet: CGPoint? = nil) -> WorldPeakStanding {
        WorldPeakStanding(taken: taken, feet: feet, pin: CGPoint(x: phone.width / 2, y: 254), width: phone.width - 24)
    }

    private static func layout(_ peaks: [Ground.Peak], park: Ground.Park? = nil, _ standing: WorldPeakStanding = standing(),
                               scale: CGFloat = 1) -> WorldPeakLayout {
        WorldPeakLayout(Ground(peaks: peaks, park: park), viewport: viewport, size: phone, standing: standing, scale: scale)
    }

    private static func view(round point: GeoPoint, metres: Double) -> MapViewport {
        MapViewport.around(point, heightMetres: metres, size: phone)
    }

    private static func read(_ regions: [WorldLandRegion], round point: GeoPoint, metres: Double = 4_000,
                             language: FernletLanguage = .english) throws -> Ground {
        let ask = try #require(WorldPeakAsk(view(round: point, metres: metres)))
        return Ground.read(regions, parks: WorldParkIndex(regions: regions), round: ask, language: language)
    }

    // MARK: The switch

    /// On in every shipping build since 2027-01-01 (the owner's word), and a test can still turn it off.
    @Test func itShipsOn() {
        #expect(WorldPeaksFeature.isOnInShippingBuilds)
        #expect(WorldPeaksFeature.isOn)
        WorldPeaksFeature.$testOverride.withValue(false) { #expect(!WorldPeaksFeature.isOn) }
    }

    /// Land files are read only with both switches on, one on the phone, and no decoy.
    @Test func onlyADownloadedLandFileIsRead() throws {
        let atlas = WorldAtlasKeeper(vault: .ephemeral(), openAtlas: { nil }), sample = try Self.sample()
        atlas.mapLand = [sample]
        WorldHeightsFeature.$testOverride.withValue(true) {
            WorldPeaksFeature.$testOverride.withValue(false) { #expect(WorldPeakSource.live(atlas) == nil, "off") }
            WorldPeaksFeature.$testOverride.withValue(true) {
                #expect(WorldPeakSource.live(atlas)?.regions.count == 1)
                WorldHeightsFeature.$testOverride.withValue(false) { #expect(WorldPeakSource.live(atlas) == nil, "no heights") }
                atlas.setDecoy(true)
                atlas.mapLand = [sample]
                #expect(WorldPeakSource.live(atlas) == nil, "a decoy, even handed a file")
                atlas.setDecoy(false)
                atlas.mapLand = []
                #expect(WorldPeakSource.live(atlas) == nil, "no land file")
            }
        }
    }

    // MARK: Only on a walk or hike

    /// Peaks and the park's name show on the map's own walk and on a guided walk or run outdoors, paused too; not on a ride,
    /// indoors, on a lift, once it is done, or with nothing under way (owner, 2026-12-31).
    @Test func theyShowOnlyOnAWalkOrHike() {
        typealias Fixture = GuidedOutdoorFixture
        func shows(_ guided: GuidedWorkoutRunState?) -> Bool { WorldPeakOuting.isUnderWay(mapWalk: false, guided: guided) }
        let steps = [Fixture.part(600), Fixture.lift()]
        #expect(!shows(nil))
        #expect(shows(Fixture.run(steps, outdoor: .walk)) && shows(Fixture.run(steps, outdoor: .run)))
        #expect(!shows(Fixture.run(steps, outdoor: .ride)) && !shows(Fixture.run(steps, outdoor: nil)))
        #expect(!shows(Fixture.run([Fixture.lift(), Fixture.part(600)], outdoor: .walk)), "still lifting")
        var hike = Fixture.run(steps, outdoor: .walk)
        hike.pausedAt = Fixture.start
        #expect(shows(hike), "a rest at the top")
        hike.phase = .done
        #expect(!shows(hike))
        #expect(WorldPeakOuting.isUnderWay(mapWalk: true, guided: nil) && WorldPeakOuting.isUnderWay(mapWalk: true, guided: hike))
    }

    /// Off a walk there is no source, so nothing is read, drawn or said, and what was read is let go.
    @Test func offAWalkNothingIsRead() throws {
        let code = try Self.code("WorldPeakLayer.swift")
        #expect(code.contains("WorldPeakOuting.isUnderWay(mapWalk: store.worldLocation.isWalking, guided: store.guidedRunState)"))
        #expect(code.contains("store.duressSessionActive || !onFoot ? nil : WorldPeakSource.live"))
        #expect(code.contains("if source != nil, !model.ground.isEmpty {") && code.contains("model.update(source, ask: ask)"))
    }

    // MARK: Reading

    /// Every peak of the file round the view and no other, highest first, on either turn round the world.
    @Test func thePeaksRoundTheViewAreRead() throws {
        let region = try Self.sample(), first = try #require(region.peaks.first), at = region.point(of: first.place)
        let ground = try Self.read([region], round: at)
        #expect(ground.peaks.contains { $0.name == first.name.english ?? first.name.local })
        #expect(ground.peaks.map(\.metres) == ground.peaks.map(\.metres).sorted(by: >))
        let ask = try #require(WorldPeakAsk(Self.view(round: at, metres: 4_000)))
        let expected = region.peaks.filter { peak in
            let unit = WebMercator.unit(region.point(of: peak.place))
            return abs(unit.x - ask.centre.x) <= ask.span && abs(unit.y - ask.centre.y) <= ask.span
        }
        #expect(ground.peaks.count == expected.count)
        #expect(try Self.read([region], round: GeoPoint(0, 0)).isEmpty)
        var turned = Self.view(round: at, metres: 4_000)
        turned.minX += 1
        let far = Ground.read([region], parks: WorldParkIndex(regions: []), round: try #require(WorldPeakAsk(turned)), language: .english)
        #expect(far.peaks.map(\.id) == ground.peaks.map(\.id))
        let screen = turned.screenPoint(x: try #require(far.peaks.first).x, y: try #require(far.peaks.first).y, in: Self.phone)
        #expect(CGRect(origin: .zero, size: Self.phone).insetBy(dx: -900, dy: -900).contains(screen))
    }

    /// A crowded file gives at most ``WorldPeakGround/maxPeaks``.
    @Test func aCrowdedFileIsBounded() throws {
        let more: [UInt8] = [0, 5, 6, 1, 65, 0, 0]
        let peaks = File.peak + (1..<1_000).flatMap { _ in more }
        let region = try WorldLandRegion(data: File(peaks: Data(peaks), peakCount: 1_000).build())
        #expect(try Self.read([region], round: region.point(of: region.peaks[0].place)).peaks.count == Ground.maxPeaks)
    }

    /// Names are the file's own: English or Spanish where it has one and the app uses it, else the place's.
    @Test func namesAreDataInTheAppsLanguage() throws {
        let start = Data(File.peak.prefix(4))
        for (bytes, names) in [([1, 65, 1, 66, 1, 67] as [UInt8], ["B", "C", "A"]), ([1, 65, 0, 0], ["A", "A", "A"])] {
            let region = try WorldLandRegion(data: File(peaks: start + bytes, peakCount: 1).build()), at = region.point(of: region.peaks[0].place)
            for language in FernletLanguage.allCases {
                let name = try Self.read([region], round: at, language: language).peaks.first?.name
                #expect(name == (language == .english ? names[0] : language == .spanish ? names[1] : names[2]), "\(language)")
            }
        }
    }

    /// The park round the middle of the view is the one named, and none is named outside them all.
    @Test func theParkIsTheOneTheMapIsIn() throws {
        let region = try Self.sample()
        let named = try #require(region.parks.first { !$0.name.local.isEmpty && $0.contains($0.label) })
        let at = region.point(of: named.label), index = WorldParkIndex(regions: [region])
        let expected = try #require(index.namedPark(at: at)).park
        #expect(try Self.read([region], round: at, metres: 500).park?.name == expected.name.english ?? expected.name.local)
        #expect(try Self.read([region], round: GeoPoint(0, 0)).park == nil)
    }

    /// A small move asks nothing new; a longer one, and a zoom, do.
    @Test func aPanAsksOnlyNowAndThen() throws {
        let view = Self.view(round: GeoPoint(40, -105), metres: 4_000), ask = try #require(WorldPeakAsk(view))
        var moved = view
        moved.minX = ask.centre.x - view.width / 2
        moved.minY = ask.centre.y - view.height / 2
        #expect(WorldPeakAsk(moved) == ask)
        moved.minX += ask.span / 100
        #expect(WorldPeakAsk(moved) == ask)
        moved.minX += ask.span / 16
        #expect(WorldPeakAsk(moved) != ask)
        #expect(WorldPeakAsk(Self.view(round: GeoPoint(40, -105), metres: 9_000)) != ask)
        #expect(WorldPeakAsk(MapViewport(minX: 0, minY: 0, width: 0, height: 0)) == nil)
    }

    /// The model reads off the main actor, keeps the newest question's answer, and forgets it all with no source.
    @Test func theModelReadsAndForgets() async throws {
        let region = try Self.sample(), at = region.point(of: try #require(region.peaks.first).place)
        let model = WorldPeakModel(), source = WorldPeakSource(regions: [region], change: 1)
        model.update(source, ask: WorldPeakAsk(Self.view(round: GeoPoint(0, 0), metres: 4_000)))
        model.update(source, ask: WorldPeakAsk(Self.view(round: at, metres: 4_000)))
        try await WorldRoadCrossingTests.wait { !model.ground.isEmpty }
        model.update(nil, ask: nil)
        #expect(model.ground.isEmpty)
        model.update(source, ask: WorldPeakAsk(Self.view(round: at, metres: 4_000)))
        model.forget()
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.ground.isEmpty, "a read under way when a decoy starts comes to nothing")
        let code = try Self.code("WorldPeakLayer.swift")
        #expect(code.contains("await Task.detached") && code.contains("store.duressSessionActive ||"))
    }

    // MARK: Peaks

    /// Of two that overlap the higher shows; apart, both do.
    @Test func theHigherPeakWins() {
        let close = Self.layout([Self.peak("High", 4_000, 200, 400), Self.peak("Low", 3_000, 220, 410)])
        #expect(close.peaks.map(\.id) == ["High"])
        let apart = Self.layout([Self.peak("High", 4_000, 100, 400), Self.peak("Low", 3_000, 300, 500)])
        #expect(apart.peaks.map(\.id) == ["High", "Low"] && apart.peaks.allSatisfy { $0.foot != nil })
    }

    /// At most twelve, the highest.
    @Test func atMostTwelveShow() {
        let many = (0..<40).map { Self.peak("P\($0)", 4_000 - $0, 40 + Double($0 % 5) * 80, 60 + Double($0 / 5) * 95) }
        #expect(Self.layout(many).peaks.map(\.id) == many.prefix(12).map(\.id))
    }

    /// A peak gives way when its mountain or its plate alone would lie over a tag, a building or a button.
    @Test func aPeakGivesWayToWhatStands() {
        let peak = Self.peak("Longs Peak", 4_346, 200, 400)
        let onMountain = CGRect(x: 190, y: 370, width: 10, height: 10), onPlate = CGRect(x: 160, y: 410, width: 20, height: 10)
        #expect(Self.layout([peak]).peaks.count == 1)
        for taken in [onMountain, onPlate] { #expect(Self.layout([peak], Self.standing([taken])).peaks.isEmpty) }
        let kept = WorldPeakControls.place(at: CGPoint(x: 200, y: 360), tag: "Trailhead cabin")
        #expect(kept.count == 2 && Self.layout([peak], Self.standing(kept)).peaks.isEmpty)
        let bars = WorldPeakControls.bars(.phone, placement: .split, size: Self.phone)
        #expect(Self.layout([Self.peak("Pagoda Mountain", 4_000, 80, 750)], Self.standing(bars)).peaks.isEmpty)
        #expect(Self.layout([Self.peak("Clear", 4_000, 80, 700)], Self.standing(bars)).peaks.count == 1)
    }

    /// Near Sprout a peak hides; right behind Sprout its name alone stands under Sprout's feet.
    @Test func aSummitPutsTheNameUnderSproutsFeet() throws {
        let feet = CGPoint(x: 201, y: 507)
        #expect(Self.layout([Self.peak("Storm Peak", 4_000, 160, 500)], Self.standing(feet: feet)).peaks.isEmpty)
        let summit = try #require(Self.layout([Self.peak("Flattop Mountain", 3_757, 203, 500)], Self.standing(feet: feet)).peaks.first)
        #expect(summit.foot == nil && abs(summit.plate.x - 203) < 0.01 && summit.plate.y == 519)
    }

    /// A plate by the screen's side is moved in, whole.
    @Test func aPlateStaysOnTheScreen() throws {
        let shown = try #require(Self.layout([Self.peak("Mount Lady Washington", 4_050, 12, 400)]).peaks.first)
        #expect(shown.foot?.x.rounded() == 12)
        #expect(shown.plate.x - WorldPeakLayout.plateSize("Mount Lady Washington", scale: 1).width / 2 >= WorldPeakLayout.edge - 0.01)
        #expect(Self.layout([Self.peak("Off", 4_050, -40, 400)]).peaks.isEmpty)
    }

    /// On the open iPhone Duo no name lies across the fold: a plate moves to its mountain's side, and one clear of it stays.
    @Test func noNameLiesAcrossTheFold() throws {
        var open = Self.standing()
        open.fold = 181...221
        let name = "Chiefs Head Peak", half = WorldPeakLayout.plateSize(name, scale: 1).width / 2
        for (x, middle) in [(190.0, 181 - half), (210.0, 221 + half), (90.0, 90)] {
            let shown = try #require(Self.layout([Self.peak(name, 4_000, x, 400)], open).peaks.first)
            #expect(abs(shown.plate.x - middle) < 0.01 && abs((shown.foot?.x ?? 0) - x) < 0.01)
        }
        let blocked = CGRect(x: 60, y: 405, width: 20, height: 20)
        open.taken = [blocked]
        #expect(Self.layout([Self.peak(name, 4_000, 190, 400)], open).peaks.isEmpty, "the moved plate still gives way")
        open.taken = []
        open.feet = CGPoint(x: 195, y: 507)
        let summit = try #require(Self.layout([Self.peak(name, 4_000, 195, 500)], open).peaks.first)
        #expect(summit.foot == nil && abs(summit.plate.x - (181 - half)) < 0.01)
        open.feet = nil
        #expect(Self.layout([], park: Self.park("Hixon Forest", at: CGPoint(x: 200, y: 420)), open).park?.isPinned == true)
    }

    /// The word beside the blue button ("Camera") is one of the things a name keeps clear of, for as long as it is out.
    @Test func theWordBesideTheBlueButtonTakesItsRoom() throws {
        let model = WorldPeakModel(), word = CGRect(x: 230, y: 680, width: 110, height: 60)
        WorldPeaksFeature.$testOverride.withValue(true) {
            model.note(.buttonWord, at: word)
            #expect(model.controls[.buttonWord] == word)
            model.note(.buttonWord, at: nil)
            #expect(model.controls.isEmpty)
        }
        #expect(Self.layout([Self.peak("Longs Peak", 4_346, 200, 700)], Self.standing([word])).peaks.isEmpty)
        let label = try String(contentsOf: RepoRoot.url("App/Fernlet/World/QuickStart/WorldQuickStartLabel.swift"), encoding: .utf8)
        #expect(label.contains("onChange(of: isOut ? room : nil)"))
        #expect(try Self.code("WorldPeakLayer.swift").contains("controls[.buttonWord]"))
        #expect(try Self.code("WorldMapHome.swift").contains("bottomControls.environment(peaks)"))
    }

    // MARK: The park's name

    /// At its label where there is room; at the top when the label is off screen, not in the file, or taken.
    @Test func theParkHasOnePlate() throws {
        let spot = CGPoint(x: 200, y: 420)
        let free = try #require(Self.layout([], park: Self.park("Hixon Forest", at: spot)).park)
        #expect(!free.isPinned && free.lines == ["Hixon Forest"] && abs(free.plate.x - 200) < 0.01 && abs(free.plate.y - 408) < 0.01)
        for label in [CGPoint(x: -300, y: 420), CGPoint(x: 10, y: 420), nil] {
            let top = try #require(Self.layout([], park: Self.park("Hixon Forest", at: label)).park)
            #expect(top.isPinned && top.plate == CGPoint(x: 201, y: 254))
        }
        let cafe = WorldPeakControls.place(at: spot, tag: "Café")
        #expect(Self.layout([], park: Self.park("Hixon Forest", at: spot), Self.standing(cafe)).park?.isPinned == true)
        #expect(Self.layout([], park: Self.park("Hixon Forest", at: spot), Self.standing(feet: CGPoint(x: 200, y: 440))).park?.isPinned == true)
        let peak = Self.peak("Grandad Bluff", 360, 200, 425)
        let both = Self.layout([peak], park: Self.park("Hixon Forest", at: spot))
        #expect(both.park?.isPinned == true && both.peaks.count == 1, "the park gives way to a peak")
    }

    /// At the top the name counts as a button: a peak under it hides.
    @Test func aPeakUnderThePinnedNameHides() {
        let peak = Self.peak("Knobtop Mountain", 3_700, 201, 270), park = Self.park("Rocky Mountain National Park", at: nil)
        #expect(Self.layout([peak]).peaks.count == 1)
        #expect(Self.layout([peak], park: park).peaks.isEmpty)
    }

    /// No name when large text and notices push the top spot down to Sprout, or before Home's buttons are measured.
    @Test func noNameWithoutRoom() {
        let park = Self.park("Hixon Forest", at: nil)
        #expect(Self.layout([], park: park, Self.standing(feet: CGPoint(x: 201, y: 290))).park == nil)
        #expect(Self.layout([], park: park, WorldPeakStanding()).park == nil)
    }

    /// One line when it fits, two even ones when not, three dots only when two will not do.
    @Test func longParkNamesTakeTwoLines() {
        let width = Self.phone.width - 24
        #expect(WorldPeakLayout.parkLines("Parque Nacional de las Montañas", width: width, scale: 1).count == 1)
        let refuge = "Upper Mississippi River National Wildlife and Fish Refuge"
        let two = WorldPeakLayout.parkLines(refuge, width: width, scale: 1)
        #expect(two == ["Upper Mississippi River National", "Wildlife and Fish Refuge"])
        let large = WorldPeakLayout.parkLines(refuge, width: width, scale: 1.6)
        #expect(large.count == 2 && large.contains { $0.hasSuffix("…") })
        #expect(large.allSatisfy { WorldPeakLayout.parkSize([$0], scale: 1.6).width <= width })
        let oneWord = WorldPeakLayout.parkLines(String(repeating: "a", count: 90), width: width, scale: 1)
        #expect(oneWord.count == 1 && oneWord[0].hasSuffix("…"))
    }

    // MARK: VoiceOver, and nothing kept

    /// "Longs Peak, mountain" and "Hixon Forest, park", in every language the app is in, the name itself untouched.
    @Test func voiceOverSaysWhatEachIs() throws {
        #expect(WorldViewCopy.peakSpoken("Longs Peak").contains("Longs Peak"))
        #expect(WorldViewCopy.parkSpoken("Hixon Forest").contains("Hixon Forest"))
        let catalog = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: RepoRoot.url("App/Fernlet/Localizable.xcstrings"))) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: Any])
        for (key, words) in [("worldView.peak.spoken", ["en": "%@, mountain", "es": "%@, montaña", "es-MX": "%@, montaña"]),
                             ("worldView.park.spoken", ["en": "%@, park", "es": "%@, parque", "es-MX": "%@, parque"])] {
            let copies = try #require((strings[key] as? [String: Any])?["localizations"] as? [String: Any])
            for (language, value) in words {
                let unit = (copies[language] as? [String: Any])?["stringUnit"] as? [String: Any]
                #expect(unit?["value"] as? String == value, "\(key) \(language)")
            }
        }
        let code = try Self.code("WorldPeakLayer.swift")
        #expect(code.contains("WorldViewCopy.peakSpoken(shown.peak.name)") && code.contains("WorldViewCopy.parkSpoken(park.name)"))
    }

    /// Nothing about a peak or a park is counted, logged or saved, and none takes a touch.
    @Test func nothingIsCountedOrKept() throws {
        for file in ["WorldPeakPlan.swift", "WorldPeakLayer.swift"] {
            let code = try Self.code(file)
            for word in ["UserDefaults", "FernletAuditLog", "FileManager", "Button(", "onTapGesture", "recordVisit", "foundLandmarkCount", "FernletFeedback"] {
                #expect(!code.contains(word), "\(file) names \(word)")
            }
        }
        #expect(try Self.code("WorldPeakLayer.swift").contains(".allowsHitTesting(false)"))
        #expect(try Self.code("WorldMapHome.swift").contains("if WorldPeaksFeature.isOn {"))
    }

    private static func code(_ file: String) throws -> String {
        try String(contentsOf: RepoRoot.url("App/Fernlet/World/Home/\(file)"), encoding: .utf8)
    }
}
