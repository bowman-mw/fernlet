// MoveTrailPlanTests.swift
// FernletTests
//
// The plan sheet's one-Sprout rule (the Move trail review, approved 2026-12-02): which session card
// Sprout stands on, which cards are all ticks, and where Sprout ends the day. Nothing here draws.

import Testing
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
