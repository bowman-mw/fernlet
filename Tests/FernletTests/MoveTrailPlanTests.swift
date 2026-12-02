// MoveTrailPlanTests.swift
// FernletTests
//
// The plan sheet's one-Sprout rule (the Move trail review, approved 2026-12-02): which session card
// Sprout stands on, which cards are all ticks, and where Sprout ends the day. Nothing here draws.

import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// `MoveTrailStanding.standing(at:logged:)`, the pure rule behind each session card's trail.
struct MoveTrailPlanTests {

    @Test func aSingleSessionStillToDoHasSproutOnItsFirstStop() {
        let card = MoveTrailStanding.standing(at: 0, logged: [false])
        #expect(card == MoveTrailStanding(current: 0, allDone: false, showsCompanion: true))
    }

    @Test func aSingleLoggedSessionIsAllTicksWithSproutAtTheFlag() {
        let card = MoveTrailStanding.standing(at: 0, logged: [true])
        #expect(card == MoveTrailStanding(current: nil, allDone: true, showsCompanion: true))
    }

    @Test func sproutStandsOnTheFirstSessionNotYetLogged() {
        let logged = [true, false, false]
        #expect(MoveTrailStanding.standing(at: 0, logged: logged) == MoveTrailStanding(current: nil, allDone: true, showsCompanion: false))
        #expect(MoveTrailStanding.standing(at: 1, logged: logged) == MoveTrailStanding(current: 0, allDone: false, showsCompanion: true))
        #expect(MoveTrailStanding.standing(at: 2, logged: logged) == MoveTrailStanding(current: nil, allDone: false, showsCompanion: false))
    }

    @Test func onceEverySessionIsLoggedSproutEndsOnTheLastCard() {
        let logged = [true, true]
        #expect(MoveTrailStanding.standing(at: 0, logged: logged).showsCompanion == false)
        #expect(MoveTrailStanding.standing(at: 1, logged: logged) == MoveTrailStanding(current: nil, allDone: true, showsCompanion: true))
    }

    @Test func thereIsNeverMoreThanOneSprout() {
        // Bounded: every logged/not-logged pattern of up to four sessions.
        for count in 1...4 {
            for pattern in 0..<(1 << count) {
                let logged = (0..<count).map { pattern & (1 << $0) != 0 }
                let sprouts = (0..<count).filter { MoveTrailStanding.standing(at: $0, logged: logged).showsCompanion }
                #expect(sprouts.count == 1, "logged: \(logged)")
            }
        }
    }

    @Test func anIndexOutsideThePlanDrawsThePlanUntouched() {
        #expect(MoveTrailStanding.standing(at: 3, logged: [false]) == MoveTrailStanding(current: nil, allDone: false, showsCompanion: false))
        #expect(MoveTrailStanding.standing(at: 0, logged: []) == MoveTrailStanding(current: nil, allDone: false, showsCompanion: false))
    }
}

/// `MoveTrailPlanStop.stops(_:folded:)`: a lift's warm-up sets row and the lift are one stop on the
/// standing trail, as they are on the runner's strip.
@MainActor
struct MoveTrailPlanStopTests {

    private static func row(_ name: String, warmUps: Int = 0, holdSeconds: Int? = nil) -> GuidedPlanRow {
        let step = PrescribedExercise(name: name, sets: 3, reps: "8", role: .accessory, fromCatalog: true,
                                      block: .lifting, holdSeconds: holdSeconds)
        return GuidedPlanRow(id: step.id, step: step, warmUpCount: warmUps)
    }

    @Test func warmUpSetsJoinTheirLift() {
        let rows = [Self.row("Back squat", warmUps: 3), Self.row("Back squat"), Self.row("Dumbbell row")]
        let stops = MoveTrailPlanStop.stops(rows, folded: true)
        #expect(stops.count == 2)
        #expect(stops[0].id == rows[0].id)
        #expect(stops[0].warmUps?.warmUpCount == 3)
        #expect(stops[0].row.id == rows[1].id)
        #expect(stops[0].kind == .sets)
        #expect(stops[1].warmUps == nil)
        #expect(stops[1].row.id == rows[2].id)
    }

    @Test func thePlainListKeepsEveryRow() {
        let rows = [Self.row("Back squat", warmUps: 3), Self.row("Back squat"), Self.row("Dumbbell row")]
        let stops = MoveTrailPlanStop.stops(rows, folded: false)
        #expect(stops.map(\.id) == rows.map(\.id))
        #expect(stops.allSatisfy { $0.warmUps == nil })
    }

    @Test func warmUpSetsWithNoLiftAfterThemStandAlone() {
        let rows = [Self.row("Back squat", warmUps: 2), Self.row("Dumbbell row"), Self.row("Deadlift", warmUps: 1)]
        let stops = MoveTrailPlanStop.stops(rows, folded: true)
        #expect(stops.count == 3)
        #expect(stops.allSatisfy { $0.warmUps == nil })
        #expect(stops[0].kind == .sets)
        #expect(stops[2].kind == .sets)
    }

    @Test func aHoldKeepsItsPicture() {
        let stops = MoveTrailPlanStop.stops([Self.row("Plank", holdSeconds: 30)], folded: true)
        #expect(stops.map(\.kind) == [.hold])
    }
}
