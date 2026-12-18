// ProximityRunPolicyTests.swift
// FernletTests
//
// Network migration P7 item 1: `ProximityRunPolicy`'s matrix over the FULL input product — the
// phase's central test, and one that needs no simulator, no scene and no manager.
//
// The table is the artefact. `ProximityRunPolicyProduct.rows()` enumerates every row of the input
// product (3 phases × 5 tabs × 4 continuation states × 3 session presences × 2⁷ Bool facts =
// 23 040) from the enums' own `allCases`, so a new input widens the pinned count deliberately and
// a dropped dimension collapses the set visibly. Over that product the suite states each claim
// the policy makes — the gate reads only its three facts, `.inactive` is a foreground scene, nothing
// but a continued mesh claims the background, discovery never runs there (invariant 5), a hard stop
// stops every radio, nothing outside the opt-in, the scene, the tab and the three hard stops parks a
// listener, the three non-running continuation states are one row — and pins plan §13's load-bearing
// rows by hand. A flat re-statement of every
// radio's rule (`expectedMesh` and friends) is compared on all 23 040 rows as the named expectation
// per row; being a re-statement, its value is catching a guard-order slip, not proving the
// semantics — the clauses do that.
//
// Session photos U3 (2026-09-30) widened the product from 11 520 to 23 040 with its seventh Bool,
// `sessionPhotoReviewBlocksDiscovery`: while an ended session's photos wait for the person's choice
// discovery never runs (so no second session forms and no answered session is resumed), and the
// block never lowers anything that was not running — `theReviewBlockOnlyLowersARunningDiscovery`.
//
// Item 2 added two projections, of which `belowMinimumAge(_:)` survives — P9-3-A's fix
// (2026-09-22) retired `appLockEngaged(_:)` with the input fact it projected, dropping the product
// from 23 040 rows to 11 520 — and the second
// suite in this file, `ProximityRunPolicyFunnelTests`: the store's funnel driven without a scene,
// asserting the manager holds exactly the gate the policy decided. `-only-testing:` names a SUITE,
// so this file answers to two names.
//
// House rules: `#expect(_, "one literal")` only, every `allSatisfy` bound to a `let` first, no
// `@Test(arguments: [])`, no rig, no clock, no RNG.

import Foundation
import SwiftUI
import Testing
import FernletDomainModel
import FernletLock
import LocalPersistence
import FernletSocial
import ProximityKit
@testable import Fernlet

// MARK: - ProximityRunPolicyProduct

/// The whole input product, enumerated dimension by dimension so no row can be skipped by a typo,
/// plus the hand-written rows and the flat re-statements the cells compare against.
enum ProximityRunPolicyProduct {

    /// The three phases SwiftUI declares today. `ScenePhase` is neither `CaseIterable` nor frozen,
    /// so this is a literal list; a fourth phase widens ``count`` deliberately.
    static let scenePhases: [ScenePhase] = [.active, .inactive, .background]

    /// The size of the product: 3 phases × 5 tabs × 4 continuation states × 3 presences × 2⁷.
    static let count = 3 * 5 * 4 * 3 * 128

    /// Every row of the product.
    static func rows() -> [ProximityRunPolicy.Input] {
        var rows: [ProximityRunPolicy.Input] = []
        rows.reserveCapacity(count)
        for phase in scenePhases {
            for tab in FernletTab.allCases {
                for continuation in ProximityContinuationState.allCases {
                    for session in ProximitySessionPresence.allCases {
                        rows.append(contentsOf: flagRows(
                            phase: phase, tab: tab, continuation: continuation, session: session
                        ))
                    }
                }
            }
        }
        return rows
    }

    /// The seven Bool inputs as one 7-bit counter, so none can be left out. It was seven until
    /// P9-3-A's fix retired `appLockEngaged`, six until session photos U3 added the review block.
    private static func flagRows(
        phase: ScenePhase,
        tab: FernletTab,
        continuation: ProximityContinuationState,
        session: ProximitySessionPresence
    ) -> [ProximityRunPolicy.Input] {
        (0..<128).map { bits in
            ProximityRunPolicy.Input(
                scenePhase: phase,
                selectedTab: tab,
                duressSessionActive: (bits & 1) != 0,
                protectedDataAvailable: (bits & 2) != 0,
                belowMinimumAge: (bits & 4) != 0,
                deleteAllInProgress: (bits & 8) != 0,
                continuation: continuation,
                session: session,
                allowNearbyPresence: (bits & 16) != 0,
                allowNearbyRecipeShares: (bits & 32) != 0,
                sessionPhotoReviewBlocksDiscovery: (bits & 64) != 0
            )
        }
    }

    /// One row with named defaults — a fresh, opted-in Friends visit — for the hand-written cells.
    static func row(
        phase: ScenePhase = .active,
        tab: FernletTab = .social,
        duress: Bool = false,
        protected: Bool = true,
        belowAge: Bool = false,
        wipe: Bool = false,
        continuation: ProximityContinuationState = .notRequested,
        session: ProximitySessionPresence = .absent,
        presence: Bool = true,
        recipe: Bool = true,
        reviewBlock: Bool = false
    ) -> ProximityRunPolicy.Input {
        ProximityRunPolicy.Input(
            scenePhase: phase,
            selectedTab: tab,
            duressSessionActive: duress,
            protectedDataAvailable: protected,
            belowMinimumAge: belowAge,
            deleteAllInProgress: wipe,
            continuation: continuation,
            session: session,
            allowNearbyPresence: presence,
            allowNearbyRecipeShares: recipe,
            sessionPhotoReviewBlocksDiscovery: reviewBlock
        )
    }

    /// A copy of one row with the named facts replaced and every other fact kept.
    static func copy(
        _ r: ProximityRunPolicy.Input,
        phase: ScenePhase? = nil,
        belowAge: Bool? = nil,
        wipe: Bool? = nil,
        continuation: ProximityContinuationState? = nil,
        reviewBlock: Bool? = nil,
        sheets: Set<ProximityShareLane>? = nil,
        partners: Bool? = nil,
        cooking: Bool? = nil,
        stopped: Bool? = nil
    ) -> ProximityRunPolicy.Input {
        ProximityRunPolicy.Input(
            scenePhase: phase ?? r.scenePhase,
            selectedTab: r.selectedTab,
            duressSessionActive: r.duressSessionActive,
            protectedDataAvailable: r.protectedDataAvailable,
            belowMinimumAge: belowAge ?? r.belowMinimumAge,
            deleteAllInProgress: wipe ?? r.deleteAllInProgress,
            continuation: continuation ?? r.continuation,
            session: r.session,
            allowNearbyPresence: r.allowNearbyPresence,
            allowNearbyRecipeShares: r.allowNearbyRecipeShares,
            sessionPhotoReviewBlocksDiscovery: reviewBlock ?? r.sessionPhotoReviewBlocksDiscovery,
            openShareSheets: sheets ?? r.openShareSheets,
            householdHasPartners: partners ?? r.householdHasPartners,
            cookingScreenIsUp: cooking ?? r.cookingScreenIsUp,
            householdIsStopped: stopped ?? r.householdIsStopped
        )
    }

    /// The policy's verdict for one row — a shorthand.
    static func verdict(_ r: ProximityRunPolicy.Input) -> ProximityRunPolicy.Verdict {
        ProximityRunPolicy.verdict(for: r)
    }

    // MARK: The flat re-statements

    /// The raw foreground fact, spelled as a phase compare ON PURPOSE: this is the independent
    /// statement the policy's `routedGateForeground(for:)` call is checked against.
    static func foreground(_ r: ProximityRunPolicy.Input) -> Bool {
        r.scenePhase != .background
    }

    /// The three hard stops, flat.
    static func hardStop(_ r: ProximityRunPolicy.Input) -> Bool {
        r.deleteAllInProgress || r.duressSessionActive || r.belowMinimumAge
    }

    /// The mesh rule as an `if` chain.
    static func expectedMesh(_ r: ProximityRunPolicy.Input) -> ProximityRunState {
        if hardStop(r) { return .stop }
        let somethingToContinue = r.session == .meshHeld || r.session == .peerCommitted
        if r.continuation == .running && somethingToContinue { return .run }
        return foreground(r) ? .foregroundOnly : .hold
    }

    /// The discovery rule as an `if` chain. The session-photo review's block turns the one running
    /// row — foreground on the Friends tab — into a committed peer's hold or a stop; off the Friends
    /// tab a foreground mesh, held or linked, keeps its radios as they are (state map `discovery-radio#1`).
    static func expectedDiscovery(_ r: ProximityRunPolicy.Input) -> ProximityRunState {
        if hardStop(r) { return .stop }
        let keep: ProximityRunState = r.session == .peerCommitted ? .hold : .stop
        if foreground(r) {
            if r.selectedTab == .social { return r.sessionPhotoReviewBlocksDiscovery ? keep : .foregroundOnly }
            return r.session == .absent ? .stop : .hold
        }
        if r.continuation == .running { return .stop }
        return keep
    }

    /// The presence rule, flat, with `.inactive` counted as foreground. The `!appLockEngaged` leg
    /// it carried over from `ContentView.shouldRunPresence` is gone (P9-3-A), and so is its tab leg
    /// (perf review 2026-10-31): presence runs on every tab.
    static func expectedPresence(_ r: ProximityRunPolicy.Input) -> ProximityRunState {
        let runs = r.allowNearbyPresence && foreground(r) && !hardStop(r) && r.session == .absent
        return runs ? .foregroundOnly : .stop
    }

    /// The recipe-listener rule, flat, with `.inactive` counted as foreground — its app-lock leg
    /// retired with presence's (P9-3-A).
    static func expectedRecipeShare(_ r: ProximityRunPolicy.Input) -> ProximityRunState {
        let listeningTab = r.selectedTab == .home || r.selectedTab == .food || r.selectedTab == .move
        let runs = r.allowNearbyRecipeShares && foreground(r) && listeningTab && !hardStop(r) && r.session == .absent
        return runs ? .foregroundOnly : .stop
    }
}

// MARK: - ProximityRunPolicyTests

/// The matrix, whole.
@Suite struct ProximityRunPolicyTests {

    /// The product and its helpers, shortened.
    private typealias Product = ProximityRunPolicyProduct

    // MARK: The product

    /// The product is the size it says, and no dimension collapsed into another.
    @Test func theInputProductIsWholeAndDistinct() {
        let rows = Product.rows()
        #expect(Product.scenePhases.count == 3,
                "the three phases SwiftUI declares today; a fourth widens the product on purpose")
        #expect(Product.count == 23_040, "3 × 5 × 4 × 3 × 128 — a new input must move this deliberately")
        #expect(rows.count == 23_040, "every row was built")
        #expect(Set(rows).count == 23_040, "and no two rows are the same input — no dimension collapsed")
        #expect(FernletTab.allCases.count == 5, "the five tabs")
        #expect(ProximityContinuationState.allCases.count == 4, "not requested, running, refused, expired")
        #expect(ProximitySessionPresence.allCases.count == 3, "absent, mesh held, peer committed")
    }

    // MARK: §13's load-bearing rows, by hand

    /// §13: user-started mesh + CPT granted → mesh `run` in the background, discovery foreground-only
    /// (invariant 5), presence and recipe `stop` on background.
    @Test func aContinuedMeshRunsInTheBackgroundAndAdmitsNobody() {
        let background = Product.verdict(Product.row(
            phase: .background, continuation: .running, session: .peerCommitted
        ))
        #expect(background.mesh == .run, "a running task lets the mesh keep its links in the background")
        #expect(background.discovery == .stop, "and a live background process never browses or admits")
        #expect(background.presence == .stop, "presence stops on background, as today")
        #expect(background.recipeShare == .stop, "recipe stops on background, as today")
        #expect(!background.routedAccessGate.appIsForeground,
                "while the gate's foreground leg fell with the scene — a continued mesh decrypts nothing")

        let foreground = Product.verdict(Product.row(continuation: .running, session: .peerCommitted))
        #expect(foreground.mesh == .run, "the task still exists in the foreground, so the claim stands")
        #expect(foreground.discovery == .foregroundOnly, "the Friends tab wants discovery")
        #expect(foreground.presence == .stop, "presence rests in a hangout, on Friends as anywhere")
        #expect(foreground.recipeShare == .stop, "recipe never listens on the Friends tab")

        let held = Product.verdict(Product.row(
            phase: .background, continuation: .running, session: .meshHeld
        ))
        #expect(held.mesh == .run,
                "a held mesh with no links is still something to continue — reconnecting members is what invariant 5 allows")
        let nothing = Product.verdict(Product.row(
            phase: .background, continuation: .running, session: .absent
        ))
        #expect(nothing.mesh == .hold, "a task with nothing to continue grants nothing")
    }

    /// §13: CPT refused → mesh `foregroundOnly`; and an expired task is the same row.
    @Test func aRefusedOrExpiredTaskLeavesTheMeshForegroundOnly() {
        let refused = Product.verdict(Product.row(continuation: .refused, session: .peerCommitted))
        #expect(refused.mesh == .foregroundOnly, "no background claim, so the mesh is a foreground radio")
        let refusedBackground = Product.verdict(Product.row(
            phase: .background, continuation: .refused, session: .peerCommitted
        ))
        #expect(refusedBackground.mesh == .hold, "and in the background it is held for the OS to suspend")
        #expect(refusedBackground.discovery == .hold, "with its committed link kept, not stood down")
        let expired = Product.verdict(Product.row(
            phase: .background, continuation: .expired, session: .peerCommitted
        ))
        #expect(expired == refusedBackground, "an expired task is the same row as a refused one")
    }

    /// §13: delete-all / below-age / duress → `stop` + teardown — every radio, and the gate touched
    /// only through its own duress leg.
    @Test func theThreeHardStopsStopEveryRadio() {
        let wipe = Product.verdict(Product.row(wipe: true, session: .peerCommitted))
        #expect(wipe.mesh == .stop && wipe.discovery == .stop, "a delete-all tears the session down")
        #expect(wipe.presence == .stop && wipe.recipeShare == .stop, "and stops both listeners")
        #expect(wipe.routedAccessGate.isOpen,
                "while the gate reads no wipe fact — the wipe's own guard is the manager's, not the gate's")

        let age = Product.verdict(Product.row(belowAge: true, session: .peerCommitted))
        #expect(age.mesh == .stop && age.discovery == .stop, "a below-minimum-age ruling tears the session down")
        #expect(age.presence == .stop && age.recipeShare == .stop, "and stops both listeners")
        #expect(age.routedAccessGate.isOpen, "and the gate reads no age fact either")

        let duress = Product.verdict(Product.row(duress: true, session: .peerCommitted))
        #expect(duress.mesh == .stop && duress.discovery == .stop, "a duress session tears the session down")
        #expect(duress.presence == .stop && duress.recipeShare == .stop, "and stops both listeners")
        #expect(duress.routedAccessGate.duressActive, "and closes the gate through its own leg")
        #expect(!duress.routedAccessGate.isOpen, "so nothing is decrypted under duress")
    }

    /// Today's sessions, one row each: the fresh visit, a blip off-tab, a committed session off-tab.
    @Test func todaysForegroundSessionsAsRows() {
        let fresh = Product.verdict(Product.row())
        #expect(fresh.discovery == .foregroundOnly, "a fresh Friends visit searches")
        #expect(fresh.mesh == .foregroundOnly, "and a session may form")
        #expect(fresh.presence == .foregroundOnly, "presence runs on the Friends tab")
        #expect(fresh.recipeShare == .stop, "recipe does not")

        let blipOffTab = Product.verdict(Product.row(tab: .home, session: .meshHeld))
        #expect(blipOffTab.discovery == .hold,
                "a mesh that outlived its links keeps its search off-tab, so the phones can re-link (discovery-radio#1)")
        #expect(blipOffTab.mesh == .foregroundOnly, "and the held mesh is never torn down by a tab")

        let committedOffTab = Product.verdict(Product.row(tab: .home, session: .peerCommitted))
        #expect(committedOffTab.discovery == .hold,
                "a committed peer's links are kept off-tab, exactly the `hasCommittedPeer` guard today")
        #expect(committedOffTab.mesh == .foregroundOnly, "the session continues")
        #expect(committedOffTab.presence == .stop && committedOffTab.recipeShare == .stop,
                "and the listeners beside it rest until the hangout ends (owner 2026-12-17)")

        let sheetInAHangout = Product.verdict(ProximityRunReasonsProduct.home(session: .peerCommitted, sheets: [.recipe]))
        #expect(sheetInAHangout.recipeShare == .foregroundOnly && sheetInAHangout.presence == .stop,
                "a share sheet opened in a hangout still runs the share radio, and only that")
        let workoutSheetInAHangout = Product.verdict(ProximityRunReasonsProduct.home(session: .peerCommitted, sheets: [.workout]))
        #expect(workoutSheetInAHangout == sheetInAHangout, "a workout's sheet as a recipe's: one radio since 2026-12-17")

        let privateTab = Product.verdict(Product.row(tab: .personal, session: .peerCommitted))
        #expect(privateTab.presence == .stop && privateTab.recipeShare == .stop, "the Private tab as Home: the hangout is the radio")
        let privateAlone = Product.verdict(Product.row(tab: .personal))
        #expect(privateAlone.presence == .foregroundOnly && privateAlone.recipeShare == .stop,
                "with no hangout the Private tab keeps presence up (no restart per visit) and runs no recipe listener")
        #expect(privateTab.discovery == .hold, "but keeps a committed link")
    }

    /// Today's backgrounded session, and the row P9-3-A used to park, one each.
    @Test func todaysBackgroundedSessionAndTheRowTheLockUsedToParkAsRows() {
        let suspended = Product.verdict(Product.row(phase: .background, session: .peerCommitted))
        #expect(suspended.mesh == .hold, "no task, so the session is kept for the OS to suspend")
        #expect(suspended.discovery == .hold, "with its link kept — today's guard, as a value")
        #expect(suspended.presence == .stop && suspended.recipeShare == .stop, "and both listeners stop")
        #expect(!suspended.anyRadioRuns, "nothing is up in a suspended session")

        let searchingBackgrounded = Product.verdict(Product.row(phase: .background))
        #expect(searchingBackgrounded.discovery == .stop, "a search with nobody stands down on background")
        #expect(searchingBackgrounded.mesh == .hold, "and there is nothing to tear down")

        // P9-3-A's row, from the other side. With a configured Fernlet Lock at rest this exact
        // visit read `policy=stop` on both listeners forever, while the mesh and the gate — which
        // never had the leg — carried on, so nothing in the app could show the person a reason.
        let homeWithAPeer = Product.verdict(Product.row(tab: .home, session: .peerCommitted))
        #expect(homeWithAPeer.presence == .stop && homeWithAPeer.recipeShare == .stop,
                "a Home visit in a hangout rests both listeners (owner 2026-12-17), lock or no lock")
        let homeAlone = Product.verdict(Product.row(tab: .home))
        #expect(homeAlone.presence == .foregroundOnly && homeAlone.recipeShare == .foregroundOnly,
                "and a Home visit without one runs both")
        #expect(homeWithAPeer.discovery == .hold && homeWithAPeer.mesh == .foregroundOnly,
                "while the mesh row, which never carried the lock leg, is unmoved (D-10.3)")
        #expect(homeWithAPeer.routedAccessGate.isOpen, "and the gate is open — only the OS lock closes that")
    }

    // MARK: Clauses over the whole product

    /// The gate is the same three facts the app assembles today, and nothing else.
    @Test func theGateReadsOnlyItsThreeFacts() {
        let rows = Product.rows()
        let agrees = rows.allSatisfy { r in
            Product.verdict(r).routedAccessGate == MeshRoutedAccessGate(
                protectedDataAvailable: r.protectedDataAvailable,
                appIsForeground: FernletApp.routedGateForeground(for: r.scenePhase),
                duressActive: r.duressSessionActive
            )
        }
        #expect(agrees, "on every row the gate is protected data, the one foreground mapping, and duress")
        let blindToStops = rows.allSatisfy { r in
            let flipped = Product.copy(r, belowAge: !r.belowMinimumAge, wipe: !r.deleteAllInProgress)
            return Product.verdict(r).routedAccessGate == Product.verdict(flipped).routedAccessGate
        }
        #expect(blindToStops, "and flipping the wipe and age facts moves no gate leg — radios only, never plaintext")
        let blindToTheTask = rows.allSatisfy { r in
            let flipped = Product.copy(r, continuation: .running)
            return Product.verdict(r).routedAccessGate == Product.verdict(flipped).routedAccessGate
        }
        #expect(blindToTheTask, "nor does a continuation task — and Fernlet's app lock cannot, having no fact left")
    }

    /// `.inactive` is a foreground scene: every inactive row equals its active twin.
    @Test func anInactiveSceneIsAForegroundScene() {
        let rows = Product.rows()
        let inactive = rows.filter { $0.scenePhase == .inactive }
        #expect(inactive.count == 7_680, "one third of the product")
        let sameAsActive = inactive.allSatisfy { Product.verdict($0) == Product.verdict(Product.copy($0, phase: .active)) }
        #expect(sameAsActive,
                "Control Center, a call banner, the Face ID sheet and Split View change no radio and no gate leg")
        let backgroundDiffers = rows.filter { $0.scenePhase == .active }.contains {
            Product.verdict($0) != Product.verdict(Product.copy($0, phase: .background))
        }
        #expect(backgroundDiffers, "while a background scene IS a different row — the claim is not vacuous")
    }

    /// Only a mesh continued by a running task ever claims the background — and it always does.
    @Test func nothingButAContinuedMeshClaimsTheBackground() {
        let rows = Product.rows()
        let continued = rows.filter { r in
            r.continuation == .running && r.session != .absent && !ProximityRunPolicy.isHardStop(r)
        }
        #expect(continued.count == 480, "3 phases × 5 tabs × 2 presences × the 16 hard-stop-free flag rows")
        let everyContinuedRuns = continued.allSatisfy { Product.verdict($0).mesh == .run }
        #expect(everyContinuedRuns, "a running task with something to continue always grants the background")
        let onlyContinuedRuns = rows.filter { Product.verdict($0).mesh == .run }.count == continued.count
        #expect(onlyContinuedRuns, "and nothing else does")
        let otherRadiosNeverRun = rows.allSatisfy { r in
            let v = Product.verdict(r)
            return v.discovery != .run && v.presence != .run && v.recipeShare != .run
        }
        #expect(otherRadiosNeverRun, "`run` is the mesh's alone")
        let background = rows.filter { $0.scenePhase == .background }
        let noForegroundOnlyInBackground = background.allSatisfy { r in
            let v = Product.verdict(r)
            return v.mesh != .foregroundOnly && v.discovery != .foregroundOnly
                && v.presence != .foregroundOnly && v.recipeShare != .foregroundOnly
        }
        #expect(noForegroundOnlyInBackground, "`foregroundOnly` is a foreground verdict, never a mode")
        let listenersStopInBackground = background.allSatisfy { r in
            let v = Product.verdict(r)
            return v.presence == .stop && v.recipeShare == .stop
        }
        #expect(listenersStopInBackground, "presence and recipe stop on every background row")
    }

    /// Invariant 5: admission is foreground-only. Discovery never runs in the background, and a
    /// live background process stops it outright.
    @Test func discoveryNeverRunsInTheBackground() {
        let background = Product.rows().filter { $0.scenePhase == .background }
        let heldOrStopped = background.allSatisfy { r in
            let d = Product.verdict(r).discovery
            return d == .hold || d == .stop
        }
        #expect(heldOrStopped, "in the background discovery is held or stopped, never up")
        let stoppedUnderATask = background.filter { $0.continuation == .running }
            .allSatisfy { Product.verdict($0).discovery == .stop }
        #expect(stoppedUnderATask, "and a live background process must not browse or admit — P8's seam")
        let heldForALink = background.filter { r in
            r.session == .peerCommitted && r.continuation != .running && !ProximityRunPolicy.isHardStop(r)
        }.allSatisfy { Product.verdict($0).discovery == .hold }
        #expect(heldForALink, "while without a task a committed link is kept for the OS to suspend")
        let stoodDownWithNobody = background.filter { $0.session != .peerCommitted }
            .allSatisfy { Product.verdict($0).discovery == .stop }
        #expect(stoodDownWithNobody, "and a search with nobody stands down")
    }

    /// A hard stop stops every radio; and the mesh's `stop` is a teardown that only a hard stop asks
    /// for.
    @Test func aHardStopStopsEveryRadioAndOnlyAHardStopTearsTheMeshDown() {
        let rows = Product.rows()
        let hard = rows.filter { ProximityRunPolicy.isHardStop($0) }
        #expect(hard.count == 20_160, "seven of every eight rows carry at least one of the three")
        let allStopped = hard.allSatisfy { r in
            let v = Product.verdict(r)
            return v.mesh == .stop && v.discovery == .stop && v.presence == .stop && v.recipeShare == .stop
        }
        #expect(allStopped, "every radio, whatever the scene, tab, lock, task or session says")
        let meshStopsOnlyForAHardStop = rows.filter { !ProximityRunPolicy.isHardStop($0) }
            .allSatisfy { Product.verdict($0).mesh != .stop }
        #expect(meshStopsOnlyForAHardStop,
                "a tab bounce or a scene exit never tears the session down — that is `hold`'s whole job")
    }

    /// An open share sheet (2026-12-12) runs the share radio on every tab, whatever the switch says, in every
    /// foreground row without a hard stop, and changes nothing else. A decoy session, the age ruling and a
    /// delete-all stop it like any radio (owner, 2026-12-12, for the decoy).
    ///
    /// Recipes and workouts are one radio since 2026-12-17 (before, each lane had its own and a sheet ran only
    /// its own), so a sheet on either lane, or on both, gives the same verdict.
    @Test func aShareSheetOnEitherLaneRunsTheOneShareRadio() {
        let rows = Product.rows()
        let lanes: [Set<ProximityShareLane>] = [[.recipe], [.workout], [.recipe, .workout]]
        for sheets in lanes {
            let shareRadioOnly = rows.allSatisfy { r in
                let (before, after) = (Product.verdict(r), Product.verdict(Product.copy(r, sheets: sheets)))
                let wanted: ProximityRunState = Product.foreground(r) && !Product.hardStop(r) ? .foregroundOnly : .stop
                return after == ProximityRunPolicy.Verdict(
                    mesh: before.mesh, discovery: before.discovery, presence: before.presence, recipeShare: wanted,
                    routedAccessGate: before.routedAccessGate, tapRendezvous: before.tapRendezvous)
            }
            #expect(shareRadioOnly, "a sheet decides the share radio alone, whichever lane it is on")
        }
        let offTabSwitchOff = Product.row(tab: .social, recipe: false)
        #expect(Product.verdict(offTabSwitchOff).recipeShare == .stop, "no sheet, switch off, Friends tab: no share radio")
        #expect(Product.verdict(Product.copy(offTabSwitchOff, sheets: [.workout])).recipeShare == .foregroundOnly,
                "a workout sheet runs the one share radio there")
        #expect(Product.verdict(Product.copy(offTabSwitchOff, sheets: [.recipe])).recipeShare == .foregroundOnly,
                "and so does a recipe sheet")
        let decoy = Product.verdict(Product.copy(Product.row(tab: .food, duress: true), sheets: [.recipe, .workout]))
        #expect(!decoy.anyRadioRuns, "no sheet brings a radio up in a decoy session")
    }

    /// The household's radio (household step 3a), by the design's table: in front, with somebody to look for, on Home, Food
    /// and Move, or on every tab while somebody cooks. A hard stop and the household's own gate stop it, and nothing else
    /// in the product moves it: not a hangout, not a continued mesh, not the other switches, not the photos' review.
    @Test func theHouseholdsRadioFollowsItsTable() {
        let rows = Product.rows()
        let silentByDefault = rows.allSatisfy { Product.verdict($0).householdCatchUp == .stop }
        #expect(silentByDefault, "with its facts unsaid there is no such radio")
        for cooking in [false, true] {
            let asSaid = rows.allSatisfy { r in
                let tabIsHome = [FernletTab.home, .food, .move].contains(r.selectedTab)
                let runs = Product.foreground(r) && !Product.hardStop(r) && (tabIsHome || cooking)
                return Product.verdict(Product.copy(r, partners: true, cooking: cooking)).householdCatchUp == (runs ? .foregroundOnly : .stop)
            }
            #expect(asSaid, "the table, cooking or not")
        }
        let nobody = rows.allSatisfy { Product.verdict(Product.copy($0, partners: false, cooking: true)).householdCatchUp == .stop }
        #expect(nobody, "nobody to look for: off, also under a cooking screen")
        let stopped = rows.allSatisfy { Product.verdict(Product.copy($0, partners: true, cooking: true, stopped: true)).householdCatchUp == .stop }
        #expect(stopped, "the household's gate is shut: off")
    }

    /// The three facts move the household's radio and no other: every other verdict, and the gate, is what it was.
    @Test func theHouseholdsFactsMoveNoOtherRadio() {
        let unmoved = Product.rows().allSatisfy { r in
            let (before, after) = (Product.verdict(r), Product.verdict(Product.copy(r, partners: true, cooking: true)))
            return after == ProximityRunPolicy.Verdict(
                mesh: before.mesh, discovery: before.discovery, presence: before.presence, recipeShare: before.recipeShare,
                routedAccessGate: before.routedAccessGate, tapRendezvous: before.tapRendezvous,
                householdCatchUp: after.householdCatchUp)
        }
        #expect(unmoved)
        let alone = Product.verdict(Product.copy(Product.row(tab: .home, presence: false, recipe: false), partners: true))
        #expect(alone.householdCatchUp == .foregroundOnly && alone.anyRadioRuns, "it counts as a radio that runs")
    }

    /// Rows of the design's table that the product has no dimension for: Low Power Mode, an open share sheet, a tap's
    /// hand-off and a hangout going on all leave it on.
    @Test func lowPowerSheetsAndHangoutsLeaveTheHouseholdsRadioOn() {
        func row(lowPower: Bool = false, session: ProximitySessionPresence = .absent, tap: Bool = false,
                 sheets: Set<ProximityShareLane> = []) -> ProximityRunPolicy.Verdict {
            Product.verdict(ProximityRunPolicy.Input(
                scenePhase: .active, selectedTab: .home, duressSessionActive: false, protectedDataAvailable: true,
                belowMinimumAge: false, deleteAllInProgress: false, continuation: .notRequested, session: session,
                allowNearbyPresence: true, allowNearbyRecipeShares: true, sessionPhotoReviewBlocksDiscovery: false,
                allowConnectByTapping: true, lowPowerMode: lowPower, homeIsFrontmost: true, tapHangoutPending: tap,
                openShareSheets: sheets, householdHasPartners: true))
        }
        #expect(row(lowPower: true).householdCatchUp == .foregroundOnly && row(lowPower: true).tapRendezvous == .stop,
                "Low Power Mode stops only the tap")
        #expect(row(session: .peerCommitted).householdCatchUp == .foregroundOnly, "a hangout or a road trip going on")
        #expect(row(tap: true).householdCatchUp == .foregroundOnly)
        #expect(row(sheets: [.recipe, .workout]).householdCatchUp == .foregroundOnly, "a share sheet open, on its own row")
    }

    /// P9-3-A (2026-09-22): Fernlet's own app lock reaches NO radio, so the cell that used to say
    /// "the lock moves presence and recipe only" is replaced by its inverse, stated positively —
    /// on every opted-in, foreground, hard-stop-free row of a listening tab with no hangout the listener RUNS.
    ///
    /// The finding this answers: `FernletLockState.locked` is the RESTING state of a configured
    /// lock, so the retired leg parked both 1:1 radios permanently for anyone who had one — while
    /// the mesh row, carrying the same person's session, never had the leg at all, and no surface
    /// said why the two radios had gone quiet. A scoped lock protects the Private tab, the progress
    /// photos and the lock settings; it is not a radio switch.
    @Test func noLockLegSurvivesAndAListenerRunsWheneverItsOwnRuleAllows() {
        let rows = Product.rows()
        #expect(Product.count == 23_040,
                "the product lost its lock dimension and gained the review block: 2⁷ flag rows, not 2⁸")
        let presenceRows = rows.filter { r in
            r.allowNearbyPresence && Product.foreground(r) && !Product.hardStop(r) && r.session == .absent
        }
        #expect(presenceRows.count == 320,
                "2 foreground phases × 5 tabs × 4 tasks × no hangout × the 8 opted-in, hard-stop-free flag rows")
        let everyPresenceRowRuns = presenceRows.allSatisfy { Product.verdict($0).presence == .foregroundOnly }
        #expect(everyPresenceRowRuns,
                "presence runs on every one of them — a configured lock at rest can no longer park it")
        let recipeRows = rows.filter { r in
            r.allowNearbyRecipeShares && Product.foreground(r) && !Product.hardStop(r) && r.session == .absent
                && (r.selectedTab == .home || r.selectedTab == .food || r.selectedTab == .move)
        }
        #expect(recipeRows.count == 192, "and three listening tabs' worth for the recipe listener")
        let everyRecipeRowRuns = recipeRows.allSatisfy { Product.verdict($0).recipeShare == .foregroundOnly }
        #expect(everyRecipeRowRuns, "which runs on every one of its own")
        let listenersStillStopSomewhere = rows.contains { r in
            let v = Product.verdict(r)
            return v.presence == .stop && v.recipeShare == .stop
        }
        #expect(listenersStillStopSomewhere, "while the remaining rules do stop them somewhere — the claim is not vacuous")
    }

    /// The three non-running continuation states are one row, and under the only state the app can
    /// feed today no radio claims the background — "inert until P8" stated positively.
    @Test func theNonRunningContinuationStatesAreOneRow() {
        let rows = Product.rows()
        let oneRow = rows.filter { $0.continuation == .refused || $0.continuation == .expired }
            .allSatisfy { Product.verdict($0) == Product.verdict(Product.copy($0, continuation: .notRequested)) }
        #expect(oneRow, "refused and expired decide exactly what not-requested decides — the difference is P8's copy")
        let nothingRunsInert = rows.filter { $0.continuation == .notRequested }.allSatisfy { r in
            let v = Product.verdict(r)
            return v.mesh != .run && v.discovery != .run && v.presence != .run && v.recipeShare != .run
        }
        #expect(nothingRunsInert, "so P7's wiring, which can only feed not-requested, never asserts a running task")
    }

    /// The listener rules are today's `ContentView` chains, flat, on every row.
    @Test func thePresenceAndRecipeRulesAreTodaysListenerChains() {
        let rows = Product.rows()
        let presenceAgrees = rows.allSatisfy { Product.verdict($0).presence == Product.expectedPresence($0) }
        #expect(presenceAgrees, "presence: opted in, foreground, unlocked, on every tab")
        let recipeAgrees = rows.allSatisfy { Product.verdict($0).recipeShare == Product.expectedRecipeShare($0) }
        #expect(recipeAgrees, "recipe: opted in, foreground, unlocked, on Home / Food / Move")
        let recipeNeverOnFriends = rows.filter { $0.selectedTab == .social }
            .allSatisfy { Product.verdict($0).recipeShare == .stop }
        #expect(recipeNeverOnFriends, "the recipe listener never runs on the Friends tab")
        let someRecipeRuns = rows.contains { Product.verdict($0).recipeShare == .foregroundOnly }
        #expect(someRecipeRuns, "and it does run somewhere — the rule is not vacuous")
    }

    /// Session photos U3, invariant I11: with the review block raised discovery never runs — no
    /// `startJoin`, no resume, so no second session forms and no answered session comes back — and
    /// the block moves nothing else: no other radio, no gate leg, and no discovery verdict that was
    /// not running anyway.
    @Test func theReviewBlockOnlyLowersARunningDiscovery() {
        let rows = Product.rows()
        let blocked = rows.filter(\.sessionPhotoReviewBlocksDiscovery)
        #expect(blocked.count == 11_520, "half the product")
        let neverRuns = blocked.allSatisfy { !Product.verdict($0).discovery.isRunning }
        #expect(neverRuns, "no blocked row runs discovery")
        let free = rows.filter { !$0.sessionPhotoReviewBlocksDiscovery }
        let nothingElseMoves = free.allSatisfy { r in
            let open = Product.verdict(r)
            let shut = Product.verdict(Product.copy(r, reviewBlock: true))
            return open.mesh == shut.mesh && open.presence == shut.presence
                && open.recipeShare == shut.recipeShare && open.routedAccessGate == shut.routedAccessGate
        }
        #expect(nothingElseMoves, "the block moves no other radio and no gate leg")
        let heldOrStoppedUntouched = free.filter { !Product.verdict($0).discovery.isRunning }.allSatisfy { r in
            Product.verdict(r).discovery == Product.verdict(Product.copy(r, reviewBlock: true)).discovery
        }
        #expect(heldOrStoppedUntouched, "and every discovery verdict that was not running is unchanged")
        #expect(Product.verdict(Product.row(reviewBlock: true)).discovery == .stop,
                "a Friends visit with photos waiting searches for nobody")
        #expect(Product.verdict(Product.row(session: .meshHeld, reviewBlock: true)).discovery == .stop,
                "and does not resume a held mesh")
    }

    /// A copy of one row with the background-hold fact raised and every other fact kept.
    private static func owedItsSearch(_ r: ProximityRunPolicy.Input) -> ProximityRunPolicy.Input {
        ProximityRunPolicy.Input(
            scenePhase: r.scenePhase, selectedTab: r.selectedTab, duressSessionActive: r.duressSessionActive,
            protectedDataAvailable: r.protectedDataAvailable, belowMinimumAge: r.belowMinimumAge,
            deleteAllInProgress: r.deleteAllInProgress, continuation: r.continuation, session: r.session,
            allowNearbyPresence: r.allowNearbyPresence, allowNearbyRecipeShares: r.allowNearbyRecipeShares,
            sessionPhotoReviewBlocksDiscovery: r.sessionPhotoReviewBlocksDiscovery,
            searchOwedAfterBackgroundHold: true
        )
    }

    /// **A session whose search a background hold stood down gets it back on every tab**
    /// (2026-11-09, the owner's phone test). `holdCommittedLinks()` takes the browser and advertiser
    /// down, a link that dies behind it can only heal once they are back, and until this fact the
    /// only row that brought them back was a Friends visit — so a World hangout, which lives on
    /// Home, never reconnected after a trip to the background. Over the whole product the fact
    /// raises exactly the rows it names to `foregroundOnly` and moves nothing else at all.
    @Test func aSessionOwedItsSearchAfterAHoldSearchesOnEveryForegroundTab() {
        let rows = Product.rows()
        var raised = 0
        var wrong = 0
        // R2: bounded by the product.
        for r in rows {
            // Unreachable pairs: the owed fact needs a live session and the review's block a session that
            // is not live (`SessionPhotoReviewCoordinator.blocksDiscovery`), so no edge feeds both.
            if r.sessionPhotoReviewBlocksDiscovery { continue }
            let before = Product.verdict(r)
            let after = Product.verdict(Self.owedItsSearch(r))
            let named = Product.foreground(r) && !Product.hardStop(r) && r.selectedTab != .social
                && r.session != .absent && !r.sessionPhotoReviewBlocksDiscovery
            let expected: ProximityRunState = named ? .foregroundOnly : before.discovery
            if named { raised += 1 }
            let restUnmoved = after.mesh == before.mesh && after.presence == before.presence
                && after.recipeShare == before.recipeShare && after.routedAccessGate == before.routedAccessGate
                && after.tapRendezvous == before.tapRendezvous
            if after.discovery != expected || !restUnmoved { wrong += 1 }
        }
        #expect(wrong == 0, "the fact moves discovery on the named rows and nothing anywhere else")
        #expect(raised == 2 * 4 * 4 * 2 * 8, "2 foreground phases × 4 tabs × 4 task states × 2 held sessions × protected data × the 4 opt-in pairs")
        let home = Product.row(tab: .home, continuation: .expired, session: .meshHeld)
        #expect(Product.verdict(home).discovery == .hold, "the row the phones were stranded on: Home, task expired, links gone — now kept as it is")
        #expect(Product.verdict(Self.owedItsSearch(home)).discovery == .foregroundOnly, "and the same row once the hold is remembered")
        let background = Product.row(phase: .background, tab: .home, continuation: .running, session: .peerCommitted)
        #expect(Product.verdict(Self.owedItsSearch(background)).discovery == .stop,
                "it never runs discovery in the background (invariant 5)")
    }

    /// The flat re-statements of the mesh and discovery rules agree on every row — the named
    /// expectation per row, whose value is catching a guard-order slip.
    @Test func theMirrorOracleAgreesOnEveryRow() {
        let rows = Product.rows()
        let meshAgrees = rows.allSatisfy { Product.verdict($0).mesh == Product.expectedMesh($0) }
        #expect(meshAgrees, "mesh: hard stop, then a continued mesh, then the scene")
        let discoveryAgrees = rows.allSatisfy { Product.verdict($0).discovery == Product.expectedDiscovery($0) }
        #expect(discoveryAgrees, "discovery: hard stop, then the tab in the foreground, then the task, then the link")
    }

    // MARK: The fold, and what is not claimed

    /// `ProximitySessionPresence.folding` is total, and answers the unrepresentable row rather than
    /// trapping on it.
    @Test func theSessionPresenceFoldIsTotal() {
        #expect(ProximitySessionPresence.folding(isInSession: false, hasCommittedPeer: false) == .absent,
                "no mesh and no slot is nothing to keep")
        #expect(ProximitySessionPresence.folding(isInSession: true, hasCommittedPeer: false) == .meshHeld,
                "a mesh with no committed slot is held")
        #expect(ProximitySessionPresence.folding(isInSession: true, hasCommittedPeer: true) == .peerCommitted,
                "a committed slot is a peer")
        #expect(ProximitySessionPresence.folding(isInSession: false, hasCommittedPeer: true) == .peerCommitted,
                "and the unrepresentable row is ANSWERED as a peer, not trapped — `FriendsDiscoveryEntry`'s rule")
    }

    /// What this table does not claim: no scene, no manager, no seam (items 2–4 wire the policy; until
    /// then no shipping code calls it), no continuation task (`.running` is P8 item 6's line, and
    /// `.continuingInBackground` — unreachable when this was written — is raised since P8 item 5 by
    /// `MeshContinuationDriver`, which feeds this policy nothing), and no derivation of
    /// `belowMinimumAge` (item 3's).
    /// What it does pin: the vocabulary's shape.
    @Test func whatThisTableDoesNotClaim() {
        #expect(ProximityRunState.allCases.count == 4,
                "four run states — `hold` is the one §13's sketch lacks, and it is a recorded deviation")
        #expect(ProximityRunState.run.isRunning && ProximityRunState.foregroundOnly.isRunning,
                "two of them mean the radio is up")
        #expect(!ProximityRunState.hold.isRunning && !ProximityRunState.stop.isRunning,
                "and two mean it is not")
        let silent = ProximityRunPolicy.Verdict(
            mesh: .hold, discovery: .stop, presence: .stop, recipeShare: .stop, routedAccessGate: .closed
        )
        #expect(!silent.anyRadioRuns, "a held session with everything else stopped has no radio up")
        let up = ProximityRunPolicy.Verdict(
            mesh: .foregroundOnly, discovery: .stop, presence: .stop, recipeShare: .stop, routedAccessGate: .closed
        )
        #expect(up.anyRadioRuns, "and one foreground radio is enough to say something is up")
    }

    // MARK: The projection (item 2; `appLockEngaged(_:)` retired by P9-3-A, 2026-09-22)

    /// `belowMinimumAge(_:)` is a RULING, never an absence: only the system's final `.below` against
    /// the chat gate, or a guardian's communication limits, stop the radios.
    @Test func theAgeProjectionIsARulingNeverAnAbsence() {
        let epoch = Date(timeIntervalSince1970: 0)
        let never = AgeAssuranceRecord.unknown
        #expect(!ProximityRunPolicy.belowMinimumAge(never), "a device that never asked keeps its radios")
        let declined = never.undetermined(now: epoch)
        #expect(!ProximityRunPolicy.belowMinimumAge(declined), "and so does one that declined to share")
        let below = never.determining(lowerBound: nil, upperBound: 13, provenance: .confirmed, now: epoch)
        #expect(ProximityRunPolicy.belowMinimumAge(below), "a bracket under the line is final")
        let atTheLineUnproven = never.determining(lowerBound: 13, upperBound: nil, provenance: nil, now: epoch)
        #expect(!ProximityRunPolicy.belowMinimumAge(atTheLineUnproven),
                "a bracket at the line with no provenance is undetermined, not below — chat stays shut, the radios do not")
        let meets = never.determining(lowerBound: 16, upperBound: nil, provenance: .confirmed, now: epoch)
        #expect(!ProximityRunPolicy.belowMinimumAge(meets), "a bracket over the line keeps everything")
        let limited = never.determining(
            lowerBound: 16, upperBound: nil, provenance: .confirmed, hasCommunicationLimits: true, now: epoch
        )
        #expect(ProximityRunPolicy.belowMinimumAge(limited),
                "a guardian's communication limits close every interpersonal gate, whatever the age says")
        let agreesWithTheChatGate = !below.allows(.chat) && !limited.allows(.chat) && meets.allows(.chat)
        #expect(agreesWithTheChatGate, "and on the rulings the projection agrees with the chat gate itself")
    }
}

// MARK: - ProximityRunPolicyFunnelTests

/// The store's funnel (P7 items 2–3): the ONE place the app assembles the policy's input, the only
/// writer of the routed access gate outside ProximityKit, and — since item 3 — the one caller of
/// the seams' executor. Driven here without a scene, on a real `FernletStore`.
///
/// **Every row here keeps every radio stopped or held.** A row that starts a radio (`foregroundOnly`
/// for discovery or a listener) would call the real manager's `startJoin()` / `start()` on the
/// store's production transports inside a unit test, so the rows use the Private tab (which stops
/// both listeners and the search without closing a gate leg), the background scene, or duress. The
/// app lock did that job until P9-3-A's fix (2026-09-22) retired it from the policy, and
/// `allowNearbyRecipeShares` DEFAULTS TO TRUE — so a foreground row on a listening tab would now
/// start a real recipe listener, and the Private tab is what keeps these rows honest. Which tab the
/// funnel reads is pinned by the pure table and by construction, not by a row here.
///
/// Serialized and main-actor like `AgeGateWiringTests`, whose store construction this mirrors: each
/// cell pins its own directories so the manager's sidecars are never shared across cells.
@MainActor
@Suite(.serialized)
struct ProximityRunPolicyFunnelTests {

    /// One instant every push is judged against; nothing here reads a clock.
    private static let epoch = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeStore(_ name: String) -> FernletStore {
        makeStore(name, proximity: uniqueProximityDirectory())
    }

    /// A store on the given proximity root — two stores on one root stand in for one device's
    /// launches, since the session photos' stores are files under it.
    private func makeStore(_ name: String, proximity: URL) -> FernletStore {
        FernletStore(
            repository: LocalFernletRepository(
                fileURL: FileManager.default.temporaryDirectory
                    .appendingPathComponent("\(name)-\(UUID().uuidString).json")
            ),
            sensitiveVisibilityDefaults: UserDefaults(suiteName: "\(name)-\(UUID().uuidString)") ?? .standard,
            appGroupDirectory: uniqueAppGroupDirectory(),
            photoDocumentsDirectory: uniquePhotoDirectory(),
            proximitySupportDirectory: proximity,
            heartDropKeychainService: uniqueHeartDropKeychainService()
        )
    }

    /// State map `discovery-radio#0`: a Friends search that gave up stays down — so the page can say
    /// "Stopped looking" — until "Look again" starts another, and any other tab clears the fact.
    @Test func aGivenUpFriendsSearchStaysDownUntilLookAgain() {
        let store = makeStore("run-policy-gave-up")
        let manager = store.meshNetworkManager
        defer { if manager.isSearching { manager.stopJoin() } }
        store.selectedTab = .social
        store.nearbySearchGaveUp = true
        let down = store.applyProximityRunPolicy(
            scenePhase: .active, protectedDataAvailable: true, duressSessionActive: false, now: Self.epoch
        )
        #expect(down.discovery == .stop && !manager.isSearching, "a given-up search is not restarted by an edge")
        store.lookForNearbyFriendsAgain()
        #expect(!store.nearbySearchGaveUp, "Look again clears the fact")
        #expect(store.proximityRunVerdict?.discovery == .foregroundOnly && manager.isSearching,
                "and searches again")
        store.nearbySearchGaveUp = true
        store.selectedTab = .home
        _ = store.reapplyProximityRunPolicy(now: Self.epoch)
        #expect(!store.nearbySearchGaveUp, "another tab clears it: the next Friends visit is fresh")
    }

    /// State map `discovery-radio#0`: a wanted Friends search that went down under the policy (the
    /// manager's own give-up clock) is recorded as given up at the next edge, not left behind "Looking…".
    @Test func aWantedSearchThatWentDownIsRecordedAsGivenUp() {
        let store = makeStore("run-policy-dropped")
        let manager = store.meshNetworkManager
        defer { if manager.isSearching { manager.stopJoin() } }
        store.selectedTab = .social
        let up = store.applyProximityRunPolicy(
            scenePhase: .active, protectedDataAvailable: true, duressSessionActive: false, now: Self.epoch
        )
        #expect(up.discovery == .foregroundOnly && manager.isSearching && !store.nearbySearchGaveUp,
                "precondition: a fresh Friends visit searches")
        manager.stopJoin()   // stands in for the manager's own give-up
        let after = store.reapplyProximityRunPolicy(now: Self.epoch)
        #expect(store.nearbySearchGaveUp && after.discovery == .stop, "the drop is recorded and the verdict agrees")
    }

    /// ProximityKit 0.2.1: the give-up is the package's own answer (`sessionSearchGaveUp`), raised by door
    /// 3 and lowered only by the next search. The funnel records it, and Look again answers it: the
    /// package's flag, still up until the new search starts, does not raise the page's fact again.
    @Test func thePackagesGiveUpIsRecordedAndLookAgainAnswersIt() {
        let store = makeStore("run-policy-package-gave-up")
        let manager = store.meshNetworkManager
        defer { if manager.isSearching { manager.stopJoin() } }
        store.selectedTab = .social
        _ = store.applyProximityRunPolicy(
            scenePhase: .active, protectedDataAvailable: true, duressSessionActive: false, now: Self.epoch
        )
        #expect(manager.isSearching && !manager.sessionSearchGaveUp, "precondition: a fresh Friends visit searches")
        manager.endSessionAfterDiscoveryTimeout()
        #expect(manager.sessionSearchGaveUp && !manager.isSearching, "the package's door 3 gave up")
        let after = store.reapplyProximityRunPolicy(now: Self.epoch)
        #expect(store.nearbySearchGaveUp && after.discovery == .stop, "the funnel records the package's answer")
        store.lookForNearbyFriendsAgain()
        #expect(!store.nearbySearchGaveUp && manager.isSearching, "Look again searches again")
        #expect(!manager.sessionSearchGaveUp, "and the new search lowers the package's flag")
    }

    /// The manager holds exactly the gate the policy decided, on every edge, and the verdict is kept.
    @Test func theFunnelWritesTheGateItDecided() {
        let store = makeStore("run-policy-funnel")
        store.selectedTab = .personal
        #expect(store.meshNetworkManager.routedAccessGate == .closed, "every manager starts fail-closed")
        #expect(store.proximityRunVerdict == nil, "and no verdict exists before the first edge")

        let opened = store.applyProximityRunPolicy(
            scenePhase: .active, protectedDataAvailable: true, duressSessionActive: false, now: Self.epoch
        )
        let openGate = MeshRoutedAccessGate(protectedDataAvailable: true, appIsForeground: true, duressActive: false)
        #expect(opened.routedAccessGate == openGate,
                "an unlocked-device, foreground, duress-free edge opens the gate")
        #expect(store.meshNetworkManager.routedAccessGate == openGate,
                "and the manager holds exactly the gate the policy decided")
        #expect(store.proximityRunVerdict == opened, "the store keeps the last verdict — the next edge is diffed against it")
        #expect(opened.presence == .stop && opened.recipeShare == .stop,
                "the Private tab keeps both listeners stopped, so this row starts no radio")
        #expect(opened.discovery == .stop, "and it wants no search")

        let backgrounded = store.applyProximityRunPolicy(
            scenePhase: .background, protectedDataAvailable: true, duressSessionActive: false, now: Self.epoch
        )
        #expect(!store.meshNetworkManager.routedAccessGate.appIsForeground, "a background edge drops the foreground leg")
        #expect(backgrounded.mesh == .hold && backgrounded.discovery == .stop,
                "and the radio half is decided — held, stopped — even though nothing was up")

        let duress = store.applyProximityRunPolicy(
            scenePhase: .active, protectedDataAvailable: true, duressSessionActive: true, now: Self.epoch
        )
        let held = store.meshNetworkManager.routedAccessGate
        #expect(held.duressActive && !held.isOpen, "duress closes the gate through its own leg")
        #expect(duress.mesh == .stop && duress.presence == .stop, "and stops every radio in the verdict")
        #expect(!store.meshNetworkManager.isInSession && !store.meshNetworkManager.isSearching,
                "with nothing to tear down on a fresh store")
    }

    /// The view's entry reuses the scene facts the last scene edge retained, the store's entry
    /// reuses everything — and before any scene edge both assume the most restrictive scene.
    @Test func theViewAndStoreEntriesReuseTheRetainedSceneFacts() {
        let store = makeStore("run-policy-funnel-entries")
        let beforeAnyEdge = store.reapplyProximityRunPolicy(now: Self.epoch)
        #expect(beforeAnyEdge.routedAccessGate == .closed,
                "before the first scene edge the store's entry assumes a backgrounded, locked-down scene")
        #expect(store.meshNetworkManager.routedAccessGate == .closed,
                "so the manager's fail-closed gate is left exactly as it was")
        #expect(beforeAnyEdge.mesh == .hold && beforeAnyEdge.discovery == .stop,
                "and every radio is held or stopped — never started")

        store.applyProximityRunPolicy(
            scenePhase: .background, protectedDataAvailable: true, duressSessionActive: false, now: Self.epoch
        )
        let viewEdge = store.applyProximityRunPolicy(duressSessionActive: true, now: Self.epoch)
        #expect(!viewEdge.routedAccessGate.appIsForeground, "a view edge reuses the retained background phase")
        #expect(viewEdge.routedAccessGate.protectedDataAvailable, "and the retained protected-data fact")
        #expect(viewEdge.routedAccessGate.duressActive && viewEdge.presence == .stop,
                "while reading its own fresh duress fact, which the retained scene facts did not carry")

        let storeEdge = store.reapplyProximityRunPolicy(now: Self.epoch)
        #expect(storeEdge == viewEdge, "a store edge reuses everything the view edge left retained")
        #expect(store.proximityRunVerdict == storeEdge, "and the kept verdict is the latest")
    }

    /// The store's own facts reach the input: the tab mirror, no ruling, no wipe, no task, no session.
    @Test func theFunnelReadsTheStoresFactsAndTheEdgesFacts() {
        let store = makeStore("run-policy-funnel-facts")
        store.selectedTab = .personal
        let verdict = store.applyProximityRunPolicy(
            scenePhase: .active, protectedDataAvailable: true, duressSessionActive: false, now: Self.epoch
        )
        let expected = ProximityRunPolicy.verdict(for: ProximityRunPolicy.Input(
            scenePhase: .active,
            selectedTab: .personal,
            duressSessionActive: false,
            protectedDataAvailable: true,
            belowMinimumAge: false,
            deleteAllInProgress: false,
            continuation: .notRequested,
            session: .absent,
            allowNearbyPresence: store.settings.allowNearbyPresence,
            allowNearbyRecipeShares: store.settings.allowNearbyRecipeShares,
            sessionPhotoReviewBlocksDiscovery: false
        ))
        #expect(verdict == expected,
                "a fresh store's input is the edge's three facts, the mirrored tab, the two opt-ins, no ruling, no wipe, no task, no session, no photo review")
        #expect(!store.deleteAllInProgress, "no wipe is in flight on a fresh store")
        #expect(store.discoveryTimeoutTask == nil, "and no fresh-search timeout was armed — nothing here starts a search")
    }

    /// Session photos U3, fix round 1 (U3-L-U3-R1): the gate's own pass can CREATE the session-photo
    /// review — the unlock re-reads a photo index deferred at a locked launch and offers the held
    /// photos (and the foreground re-entry projects a late routed photo as awaiting) — so the radio
    /// half is decided over a sample taken AFTER that pass. Before the fix the Friends tab's first
    /// unlocked edge read the block before the pass created the review, and started the very search
    /// the review blocks (`startJoin` resets the roster and drops a restored context; over a held
    /// mesh the same stale sample answered `resumeSearch` and revived the ended session).
    ///
    /// The one row here on the Friends tab: after the fix it starts no radio (presence is off by
    /// default and the recipe listener never runs on Friends); the `defer` stands down the search an
    /// unfixed funnel starts.
    @Test func aReviewTheGatesPassCreatesHoldsThatEdgesSearchBack() throws {
        let proximity = uniqueProximityDirectory()
        let before = makeStore("run-policy-funnel-review-seed", proximity: proximity)
        let seedingFeatures = LastMemberReviewFixtures.foundedFeatures(store: before)
        let seeding = seedingFeatures.mesh
        LastMemberReviewFixtures.capture(2, on: seedingFeatures.photos)
        seeding.leaveSession()
        let aside = try HeldPhotoFixtures.makeWallUnreadable(before)   // the next launch is a locked one
        let store = makeStore("run-policy-funnel-review", proximity: proximity)
        let manager = store.meshNetworkManager
        let photos = store.meshFeatures.photos
        defer { if manager.isSearching { manager.stopJoin() } }
        try #require(!photos.hasOutstandingPhotoReview && !store.sessionPhotoReviewCoordinator.blocksDiscovery,
                     "precondition: over a wall that could not be read at launch nothing is offered yet")
        try HeldPhotoFixtures.restoreWall(store, aside: aside)   // the unlock makes it readable
        store.selectedTab = .social

        let verdict = store.applyProximityRunPolicy(
            scenePhase: .active, protectedDataAvailable: true, duressSessionActive: false, now: Self.epoch
        )

        #expect(photos.hasOutstandingPhotoReview && store.sessionPhotoReviewCoordinator.blocksDiscovery,
                "the unlock edge's own gate pass re-read the index and offered the held photos")
        #expect(verdict.discovery == .stop, "and the radio half saw that review: discovery stays down")
        #expect(!manager.isSearching, "so no search started under a review that blocks it")
        #expect(store.proximityRunVerdict == verdict, "the kept verdict is the one the radios were driven by")
        #expect(verdict.routedAccessGate == manager.routedAccessGate, "while the gate is exactly the one pushed")
    }
}
