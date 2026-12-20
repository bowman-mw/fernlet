// WorkoutRouteScreenTests.swift
// FernletTests
//
// What the outdoor screens decide (watch plan step 6, A to E): the line and button under "Going outside?", the card with
// the distance so far, what the finish screen may call measured, the units, the route's written line, and the one thing
// asked of Apple's map.

import CoreGraphics
import Foundation
import Testing
import FernletDomainModel
import WorldMapStore
@testable import Fernlet

@MainActor
@Suite struct WorkoutRouteScreenTests {
    private let us = Locale(identifier: "en_US")
    private let home = GeoPoint(40.0, -75.0)

    private func workout(miles: Double?, up: Double? = nil, down: Double? = nil, parts: [CardioPartResult]? = nil) -> Workout {
        var workout = Workout(name: "Easy run-walk", type: .cardio, exercises: "", rpe: nil, notes: "", duration: 29,
                              distanceMiles: miles, intensity: .moderate)
        workout.elevationGainMeters = up
        workout.elevationLossMeters = down
        workout.cardioPartResults = parts
        return workout
    }

    private func line(_ steps: [(east: Double, north: Double)]) -> [RoutePoint] {
        steps.map { RoutePoint(home.offset(east: $0.east, north: $0.north)) }
    }

    // MARK: Before you start

    private func note(_ pick: GuidedOutdoorPick?, _ permission: WorldLocationPermission, hasAnswer: Bool = true,
                      precise: Bool = true, saves: Bool = true, decoy: Bool = false) -> GuidedOutdoorNote? {
        .note(for: pick, permission: permission, hasAnswer: hasAnswer, isPrecise: precise, savesRoutes: saves, isDecoy: decoy)
    }

    @Test func nothingIsSaidOrAskedUntilAnOutdoorChoiceIsTapped() {
        for permission in [WorldLocationPermission.notAsked, .denied, .whileUsing, .always] {
            #expect(note(nil, permission) == nil)
            #expect(note(.inside, permission) == nil)
        }
        #expect(note(.run, .notAsked, hasAnswer: false) == nil, "iOS hasn't said yet")
    }

    @Test func theNoteFollowsThePermissionAndTheRoutesSwitch() {
        for pick in [GuidedOutdoorPick.run, .walk, .ride] {
            #expect(note(pick, .notAsked) == .needsLocation)
            #expect(note(pick, .denied) == .locationOff)
            #expect(note(pick, .whileUsing) == .measuresAndKeepsRoute)
            #expect(note(pick, .always) == .measuresAndKeepsRoute)
            #expect(note(pick, .whileUsing, saves: false) == .measuresOnly)
            #expect(note(pick, .whileUsing, precise: false) == .notPrecise, "approximate location promises no distance")
            #expect(note(pick, .denied, precise: false) == .locationOff)
        }
        #expect(note(.run, .notAsked, decoy: true) == .locationOff, "a decoy never asks iOS")
    }

    @Test func insideStartsTheRunAsUnansweredDoes() {
        #expect(GuidedOutdoorPick.inside.activity == nil)
        #expect(GuidedOutdoorPick.allCases.compactMap(\.activity) == [.run, .walk, .ride])
    }

    // MARK: While you run, and at the end

    @Test func theDistanceCardShowsANumberOnlyOnceThereIsOne() {
        #expect(GuidedOutdoorDistanceCard.distance(.finding) == nil)
        #expect(GuidedOutdoorDistanceCard.distance(.notPrecise) == nil)
        #expect(GuidedOutdoorDistanceCard.distance(.metres(1_770), imperial: true, locale: us) == "1.1 mi")
        #expect(GuidedOutdoorDistanceCard.distance(.metres(0), imperial: true, locale: us) == "0.0 mi")
    }

    @Test func aPlannedDistanceIsNeverShownAsMeasured() {
        let planned = workout(miles: 3)
        #expect(!GuidedOutdoorFinishCard.isShown(for: planned, outdoorRaw: "run", hasRoute: false), "copied from the plan")
        #expect(GuidedOutdoorFinishCard.isShown(for: planned, outdoorRaw: "run", hasRoute: true))
        #expect(GuidedOutdoorFinishCard.isShown(for: workout(miles: 2.4, up: 0), outdoorRaw: "run", hasRoute: false))
        let part = CardioPartResult(paceToken: "steady", seconds: 600, distanceMeters: 900)
        #expect(GuidedOutdoorFinishCard.isShown(for: workout(miles: 2.4, parts: [part]), outdoorRaw: "run", hasRoute: false))
        #expect(!GuidedOutdoorFinishCard.isShown(for: workout(miles: 2.4, up: 20), outdoorRaw: nil, hasRoute: true), "indoors")
        #expect(!GuidedOutdoorFinishCard.isShown(for: workout(miles: nil, up: 20), outdoorRaw: "run", hasRoute: true))
    }

    // MARK: Units

    @Test func distancesAndHeightsReadInTheDevicesUnits() {
        #expect(OutdoorWords.distance(metres: 3_862, imperial: true, locale: us) == "2.4 mi")
        #expect(OutdoorWords.distance(metres: 3_862, imperial: false, locale: us) == "3.9 km")
        #expect(OutdoorWords.distance(metres: 3_862, imperial: false, locale: Locale(identifier: "es_ES")) == "3,9 km")
        #expect(OutdoorWords.distance(metres: 60, imperial: true, locale: us) == "0.04 mi", "a short way isn't none")
        #expect(OutdoorWords.climb(up: 25.6, down: 24.4, imperial: true, locale: us) == "up 84 ft · down 80 ft")
        #expect(OutdoorWords.climb(up: 25.6, down: 24.4, imperial: false, locale: us) == "up 26 m · down 24 m")
    }

    @Test func anUnknownOrFlatClimbIsLeftOut() {
        #expect(OutdoorWords.climb(up: nil, down: nil, imperial: true, locale: us) == nil)
        #expect(OutdoorWords.climb(up: 0, down: 0.1, imperial: true, locale: us) == nil)
        #expect(OutdoorWords.climb(up: 25.6, down: nil, imperial: true, locale: us) == "up 84 ft")
        #expect(OutdoorWords.climb(up: 0, down: 24.4, imperial: true, locale: us) == "down 80 ft")
        #expect(OutdoorWords.climbed(0, imperial: true, locale: us) == nil)
    }

    // MARK: The written line

    private func sentence(_ form: RouteShape.Form, _ heading: CompassPoint?, miles: Double = 2.4, imperial: Bool = true) -> String? {
        WorkoutRouteWords.sentence(for: RouteShape(form: form, firstHeading: heading), workout: workout(miles: miles),
                                   imperial: imperial, locale: us)
    }

    @Test func theWrittenLineSaysTheApprovedWords() {
        #expect(sentence(.loop, .n) == "A 2.4-mile loop that ends where it started, heading north first.")
        #expect(sentence(.loop, .n, imperial: false) == "A 3.9-kilometer loop that ends where it started, heading north first.")
        #expect(sentence(.oneWay(endDistance: 1_287), .n) == "A 2.4-mile route that ends 0.8 miles from where it started, heading north first.")
        #expect(sentence(.oneWay(endDistance: 1_609.344), nil) == "A 2.4-mile route that ends 1.0 miles from where it started.")
        #expect(sentence(.loop, .n, miles: 8.2) == "An 8.2-mile loop that ends where it started, heading north first.")
    }

    @Test func everyHeadingHasItsOwnSentence() {
        let loops = Set(CompassPoint.allCases.compactMap { sentence(.loop, $0) })
        let oneWays = Set(CompassPoint.allCases.compactMap { sentence(.oneWay(endDistance: 900), $0) })
        #expect(loops.count == 8)
        #expect(oneWays.count == 8)
    }

    @Test func noShapeOrNoDistanceSaysNothing() {
        #expect(WorkoutRouteWords.sentence(for: nil, workout: workout(miles: 2.4)) == nil)
        #expect(WorkoutRouteWords.sentence(for: RouteShape(form: .loop, firstHeading: .n), workout: workout(miles: nil)) == nil)
    }

    @Test func theArticleFollowsTheNumberAndOnlyInEnglish() {
        for number in ["8.0", "11.4", "18.9", "80.2"] { #expect(WorkoutRouteWords.withArticle("A \(number)-mile loop") == "An \(number)-mile loop") }
        for number in ["1.1", "2.4", "10.8", "110.0", "0.8"] { #expect(WorkoutRouteWords.withArticle("A \(number)-mile loop") == "A \(number)-mile loop") }
        #expect(WorkoutRouteWords.withArticle("Una ruta de 8,2 km") == "Una ruta de 8,2 km")
    }

    @Test func aWeekdayNamesOnlyTheLastSevenDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 9)))
        let day = { (back: Int) in
            WorkoutRouteWords.day(of: now.addingTimeInterval(-86_400 * Double(back)), now: now, calendar: calendar, locale: self.us)
        }
        #expect(day(0) == "Saturday")
        #expect(day(6) == "Sunday")
        #expect(day(7) == "Dec 12")
        #expect(WorkoutRouteWords.day(of: now, now: now, calendar: calendar, locale: Locale(identifier: "es_ES")) == "Sábado")
    }

    // MARK: The map

    @Test func whatASavedLineCanShow() {
        #expect(WorkoutRouteLine.read(nil) == .unreadable)
        #expect(WorkoutRouteLine.read([RoutePoint(home)]) == .undrawable)
        #expect(WorkoutRouteLine.read([RoutePoint(GeoPoint(0, 179.9)), RoutePoint(GeoPoint(0, -179.9))]) == .undrawable)
        let walk = line([(0, 0), (0, 400)])
        #expect(WorkoutRouteLine.read(walk) == .drawn(walk))
    }

    @Test func theWholeLineStaysInThePictureAndOffApplesLogo() throws {
        let size = CGSize(width: 330, height: 206)
        for points in [line([(0, 0), (900, 0)]), line([(0, 0), (0, 900)]), line([(0, 0), (5, 5)])] {
            let request = try #require(WorkoutRoutePictureRequest.make(for: points, size: size, dark: false))
            let places = points.map { request.viewport.screenPoint(for: $0.point, in: size) }
            #expect(places.allSatisfy { CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6).contains($0) })
            #expect(places.allSatisfy { $0.y <= size.height - WorldMapCreditClearance.creditHeight })
            // One scale both ways, so the drawn line lies on the streets of the picture.
            #expect(abs(request.viewport.width / size.width - request.viewport.height / size.height) < 1e-12)
        }
    }

    @Test func nothingIsAskedBeforeThereIsASize() {
        #expect(WorkoutRoutePictureRequest.make(for: line([(0, 0), (0, 400)]), size: .zero, dark: false) == nil)
    }

    @Test func aLoopsFinishNeverHidesItsStart() {
        let start = CGPoint(x: 100, y: 100)
        #expect(WorkoutRouteDrawing.startRadius(start: start, finish: CGPoint(x: 104, y: 100)) > WorkoutRouteDrawing.markRadius)
        #expect(WorkoutRouteDrawing.startRadius(start: start, finish: CGPoint(x: 160, y: 100)) == WorkoutRouteDrawing.markRadius)
    }

    /// Apple is asked for a rectangle and nothing else, by the widget's writer and the opened route alone.
    @Test func onlyTheRectangleIsAskedOfApplesMap() throws {
        let sheet = try RepoRoot.source("App/Fernlet/WorkoutRouteSheet.swift")
        #expect(sheet.components(separatedBy: "AppleMapSnapshot.image(").count == 2, "one request site")
        #expect(sheet.contains("AppleMapSnapshot.image(of: request.viewport, size: request.size, scale: displayScale, dark: request.dark)"))
        let request = try #require(WorkoutRoutePictureRequest.make(for: line([(0, 0), (0, 400)]), size: CGSize(width: 330, height: 206), dark: true))
        #expect(Mirror(reflecting: request).children.compactMap(\.label) == ["viewport", "size", "dark"])
        for list in ["App/Fernlet/MoveView.swift", "App/Fernlet/JournalView.swift"] {
            #expect(try !RepoRoot.source(list).contains("AppleMapSnapshot"), "\(list) asks for no picture")
        }
    }
}
