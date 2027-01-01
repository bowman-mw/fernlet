import FernletDomainModel
import FernletFoundation
import Foundation
import SwiftUI
import Testing
import WorldMapStore
@testable import Fernlet

/// The rules the watch's map page draws by (watch plan step 10b, `WatchMapRules.swift`).
@MainActor
@Suite struct WatchMapRulesTests {
    /// A park in Portland.
    nonisolated private static let park = GeoPoint(45.5118, -122.6260)
    /// The two sizes of screen the pages are drawn for, in points.
    nonisolated private static let screens = [CGSize(width: 187, height: 223), CGSize(width: 208, height: 248)]

    private static func camera(_ zoom: WatchMapZoom, _ screen: CGSize = screens[1], at centre: GeoPoint = park) -> WatchMapCamera {
        WatchMapCamera(centre: centre, zoom: zoom, width: screen.width, height: screen.height)
    }

    // MARK: Map or no map

    /// Precise location alone brings the map: refused, approximate and not yet asked all keep today's page.
    @Test func onlyPreciseLocationBringsTheMap() {
        #expect(WatchLocationAccess.allCases.filter(WatchMapRules.hasMap) == [.precise])
        #expect(WatchMapRules.hasMapPage(isOutdoors: true, access: .precise))
        #expect(!WatchMapRules.hasMapPage(isOutdoors: false, access: .precise), "indoors the workout keeps its two pages")
        #expect(!WatchMapRules.hasMapPage(isOutdoors: true, access: .off))
        #expect(!WatchMapRules.hasMapPage(isOutdoors: true, access: .approximate))
    }

    @Test func locationIsReadOnlyForAMapSomebodySees() {
        #expect(WatchMapRules.readsLocation(isPageInFront: true, isCovered: false, isWristDown: false))
        #expect(!WatchMapRules.readsLocation(isPageInFront: false, isCovered: false, isWristDown: false))
        #expect(!WatchMapRules.readsLocation(isPageInFront: true, isCovered: true, isWristDown: false))
        #expect(!WatchMapRules.readsLocation(isPageInFront: true, isCovered: false, isWristDown: true))
    }

    @Test func theLineAboutStreetsIsForAWorkoutWithNoConnection() {
        #expect(WatchMapRules.saysNoStreets(isConnected: false, isWorkout: true, losses: 1, said: 0))
        #expect(!WatchMapRules.saysNoStreets(isConnected: false, isWorkout: true, losses: 1, said: 1), "said again at a turn back to the map")
        #expect(WatchMapRules.saysNoStreets(isConnected: false, isWorkout: true, losses: 2, said: 1), "lost once more")
        #expect(!WatchMapRules.saysNoStreets(isConnected: true, isWorkout: true, losses: 1, said: 0))
        #expect(!WatchMapRules.saysNoStreets(isConnected: false, isWorkout: false, losses: 1, said: 0), "the first screen has no line to speak of")
        #expect(WatchMapRules.noStreetsSeconds == 4)
    }

    /// The credit for the map's water stands five seconds in sight, then goes (owner's pick B, 2026-12-28).
    @Test func openStreetMapsCreditStandsUntilItWasSeen() {
        #expect(WatchMapRules.showsCredit(drawsPiece: true, isInSight: true, wasSeen: false))
        #expect(!WatchMapRules.showsCredit(drawsPiece: true, isInSight: true, wasSeen: true))
        #expect(!WatchMapRules.showsCredit(drawsPiece: false, isInSight: true, wasSeen: false), "nothing of OpenStreetMap's is drawn yet")
        #expect(!WatchMapRules.showsCredit(drawsPiece: true, isInSight: false, wasSeen: false), "nobody sees it, so its time doesn't run")
        #expect(WatchMapRules.creditSeconds >= 5, "the OSMF's guideline: five seconds at least")
        #expect(WatchMapRules.credit == WorldOpenStreetMapCredit.notice)
    }

    /// The map page shows the credit and lets it go only after its time, and the iPhone's Acknowledgments keep naming the
    /// watch's map beside the link to the licence.
    @Test func theCreditIsOnTheMapAndInAcknowledgments() throws {
        let page = try RepoRoot.source("App/FernletWatch/WatchMapPage.swift")
        #expect(page.contains("WatchMapTopCredit(isShown: showsCredit"))
        #expect(page.contains("Task.sleep(for: .seconds(WatchMapRules.creditSeconds))"))
        let thanks = try RepoRoot.source("App/Fernlet/AcknowledgmentsView.swift")
        #expect(thanks.contains("The water on the Apple Watch map comes from the same OpenStreetMap data."))
    }

    // MARK: The pointer

    @Test func thePointerIsTheCompassOrTheWayBack() {
        func pointer(_ heading: Double?, _ back: Double?, going: Bool, down: Bool = false) -> Double? {
            WatchMapRules.pointer(heading: heading, wayBack: back, isGoingBack: going, isWristDown: down)
        }
        #expect(pointer(40, nil, going: false) == 40)
        #expect(pointer(nil, nil, going: false) == nil, "nobody knows: no pointer")
        #expect(pointer(40, nil, going: false, down: true) == nil, "the compass isn't read with the wrist down")
        #expect(pointer(40, 200, going: true) == 200)
        #expect(pointer(40, nil, going: true) == nil, "never the compass while going back")
        #expect(pointer(nil, 200, going: true, down: true) == 200)
    }

    @Test func theEightDirections() {
        #expect(WatchCompassPoint(degrees: 0) == .north && WatchCompassPoint(degrees: 359) == .north && WatchCompassPoint(degrees: 22) == .north)
        #expect(WatchCompassPoint(degrees: 23) == .northEast && WatchCompassPoint(degrees: 180) == .south)
        #expect(WatchCompassPoint(degrees: 292) == .west && WatchCompassPoint(degrees: 293) == .northWest)
        #expect(WatchCompassPoint(degrees: -90) == .west && WatchCompassPoint(degrees: 720) == .north)
        #expect(WatchCompassPoint(degrees: nil) == nil && WatchCompassPoint(degrees: .nan) == nil)
    }

    // MARK: Zoom

    @Test func threeStepsOfZoom() {
        #expect(WatchMapZoom.allCases.map(\.metres) == [300, 800, 2_000])
        #expect(WatchMapZoom.near.closer == nil && WatchMapZoom.near.farther == .middle)
        #expect(WatchMapZoom.far.farther == nil && WatchMapZoom.far.closer == .middle)
        for zoom in WatchMapZoom.allCases { #expect(WatchMapZoom(crown: zoom.crown) == zoom) }
        #expect(WatchMapZoom(crown: 9) == .near && WatchMapZoom(crown: -9) == .far && WatchMapZoom(crown: 1.2) == .middle)
        #expect(WatchMapZoom(crown: .nan) == .far)
    }

    @Test(arguments: WatchMapZoom.allCases, screens) func aStepReachesItsMetres(_ zoom: WatchMapZoom, _ screen: CGSize) {
        for latitude in [0.0, 45.5118, -33.86, 60.17] {
            let centre = GeoPoint(latitude, 10), camera = Self.camera(zoom, screen, at: centre)
            let across = screen.width / camera.pointsPerMetre(at: latitude)
            #expect(abs(across - zoom.metres) < zoom.metres * 0.004)
            let middle = camera.spot(of: centre)
            #expect(abs(middle.x - screen.width / 2) < 0.001 && abs(middle.y - screen.height / 2) < 0.001)
            let east = camera.spot(of: centre.offset(east: zoom.metres / 4, north: 0))
            #expect(abs(east.x - screen.width * 0.75) < 1 && abs(east.y - screen.height / 2) < 1)
            #expect(camera.spot(of: centre.offset(east: 0, north: zoom.metres / 4)).y < screen.height / 2, "north is up")
        }
    }

    // MARK: The forest's picture

    /// One picture does for a good walk, so nothing is drawn with each reading, and a new one comes before it runs out.
    @Test(arguments: WatchMapZoom.allCases) func onePictureDoesForAGoodWalk(_ zoom: WatchMapZoom) {
        let camera = Self.camera(zoom), frame = WatchForestFrame(round: camera)
        #expect(frame.covers(camera))
        let near = Self.camera(zoom, at: Self.park.offset(east: zoom.metres * 0.2, north: 0))
        #expect(frame.covers(near))
        let far = Self.camera(zoom, at: Self.park.offset(east: zoom.metres * 0.25, north: 0))
        #expect(!frame.covers(far))
        #expect(frame.corner(on: far).x + frame.width > far.width, "it still fills the screen while the next is drawn")
        #expect(!frame.covers(Self.camera(zoom, Self.screens[0])))
        for other in WatchMapZoom.allCases where other != zoom { #expect(!frame.covers(Self.camera(other))) }
        let corner = frame.corner(on: camera)
        #expect(abs(corner.x + 62) < 0.01 && abs(corner.y + 62) < 0.01)
    }

    // MARK: The line

    @Test func aLongLineDrawsOnlyWhatIsSeen() {
        let camera = Self.camera(.near)
        let line = (0..<50_000).map { Self.park.offset(east: Double($0 - 25_000) * 0.5, north: 0) }
        let parts = camera.visible(line)
        #expect(parts.count == 1 && parts[0].count < 200)
        #expect((parts.first?.first?.x ?? 1) <= 0 && (parts.first?.last?.x ?? 0) >= camera.width)
        #expect(camera.visible([GeoPoint]()).isEmpty && camera.visible([Self.park]).isEmpty)
        let away = (0..<100).map { Self.park.offset(east: Double($0) * 5, north: 2_000) }
        #expect(camera.visible(away).isEmpty)
    }

    // MARK: The scale bar

    @Test(arguments: WatchMapZoom.allCases, screens) func theScaleBarFits(_ zoom: WatchMapZoom, _ screen: CGSize) throws {
        for imperial in [false, true] {
            let perMetre = Self.camera(zoom, screen).pointsPerMetre(at: Self.park.latitude)
            let bar = try #require(WatchScaleBar(pointsPerMetre: perMetre, imperial: imperial))
            #expect((20...WatchScaleBar.longest).contains(bar.points))
            #expect(abs(bar.points - bar.length.converted(to: .meters).value * perMetre) < 0.001, "as long as it says")
        }
    }

    @Test func theScaleBarSaysRoundLengths() throws {
        func text(_ zoom: WatchMapZoom, _ imperial: Bool, _ locale: String) throws -> String {
            let perMetre = Self.camera(zoom).pointsPerMetre(at: Self.park.latitude)
            return try #require(WatchScaleBar(pointsPerMetre: perMetre, imperial: imperial)).text(locale: Locale(identifier: locale))
                .replacingOccurrences(of: "\u{a0}", with: " ")
        }
        #expect(try WatchMapZoom.allCases.map { try text($0, false, "en_US") } == ["100 m", "200 m", "500 m"])
        #expect(try WatchMapZoom.allCases.map { try text($0, true, "en_US") } == ["200 ft", "500 ft", "0.25 mi"])
        #expect(try text(.far, true, "es_ES") == "0,25 mi")
        #expect(WatchScaleBar(pointsPerMetre: 0, imperial: false) == nil && WatchScaleBar(pointsPerMetre: .nan, imperial: true) == nil)
    }

    // MARK: The first screen's plates

    @Test func thePlatesSayWhatTheFirstPageSays() throws {
        let none = WatchHomePlates(WatchRunCarrier(), arrival: .gym)
        #expect(none.bottom == .none && !none.isNearlyFull, "nothing to start: the place isn't said either")
        let (_, watch) = try WatchLinkFixture.ready()
        let title = try #require(watch.plan?.title)
        #expect(WatchHomePlates(watch, arrival: nil).bottom == .start(title: title, canStart: true, place: nil))
        #expect(WatchHomePlates(watch, arrival: .home).bottom == .start(title: title, canStart: true, place: .home))
    }

    /// The gold plate comes with the third waiting workout; at the fifth nothing starts, and the workout stays in sight.
    @Test func theGoldPlateComesBeforeTheWatchIsFull() throws {
        typealias F = WatchLinkFixture
        var desk = WatchDesk(), watch = WatchRunCarrier()
        for round in 1...WatchRunCarrier.maxWaiting {
            #expect(desk.offer(F.plan(names: ["Lift \(round)"], sets: 1)) == true)
            _ = watch.receive(try F.context(desk), now: F.start)
            _ = watch.receive(try F.offer(desk), now: F.start)
            #expect(watch.start(now: F.start) != nil)
            _ = try F.finish(&watch)
            let plates = WatchHomePlates(watch, arrival: nil)
            #expect(plates.waiting == round && plates.room == WatchRunCarrier.maxWaiting - round)
            #expect(plates.isNearlyFull == (round >= 3))
            #expect(plates.bottom == (round >= 3 ? .nothing : .none))
        }
        #expect(desk.offer(F.plan()) == true)
        _ = watch.receive(try F.context(desk), now: F.start)
        _ = watch.receive(try F.offer(desk), now: F.start)
        let full = WatchHomePlates(watch, arrival: .gym)
        guard case .start(_, let canStart, let place) = full.bottom else { Issue.record("the workout is out of sight"); return }
        #expect(!canStart && place == nil && full.room == 0)
    }

    // MARK: The look

    /// The watch's worn paths are the iPhone's dirt.
    @Test func theWornPathsWearTheIPhonesDirt() {
        #expect(WatchWornLook.dirt == WornWaysStyle.dirt && WatchWornLook.edge == WornWaysStyle.dirtEdge)
        #expect(WatchWornLook.dirt.count == 4)
    }

    /// The approved words, in the three Spanish copies (page BXeaLSWs89RDbmCxjPWxds).
    @Test func theMapsWordsAreTheApprovedOnes() throws {
        let approved = [
            "No street map here. Your line still works.": "Aquí no hay mapa de calles. Tu línea sigue funcionando.",
            "Map": "Mapa", "Zoom in": "Acercar", "Zoom out": "Alejar", "Map options": "Opciones del mapa", "At home": "En casa",
            "Topographic map": "Mapa topográfico",
            "worldQuickStart.arrival.heading.gym": "En el gimnasio", "Back to start": "Volver al inicio", "Stop going back": "Dejar de volver",
            "north": "norte", "north-east": "noreste", "east": "este", "south-east": "sureste", "south": "sur", "south-west": "suroeste",
            "west": "oeste", "north-west": "noroeste", "You are here.": "Estás aquí.", "You are here, facing %@.": "Estás aquí, mirando al %@.",
            "You are here. %@ so far.": "Estás aquí. %@ hasta ahora.",
            "You are here, facing %@. %@ so far.": "Estás aquí, mirando al %1$@. %2$@ hasta ahora.",
        ]
        let data = try Data(contentsOf: RepoRoot.url("App/FernletWatch/Localizable.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        for (key, spanish) in approved {
            let languages = try #require(strings[key]?["localizations"] as? [String: [String: [String: String]]], "\(key)")
            for language in ["es", "es-MX", "es-419"] {
                #expect(languages[language]?["stringUnit"]?["value"] == spanish, "\(key) in \(language)")
            }
        }
    }
}
