// ProximityRunSeamsTests.swift
// FernletTests
//
// Network migration P7 item 3: the seams' decision table and the retirement wall.
//
// `ProximityRunTransition.actions(from:to:mesh:)` is pure — last verdict, new verdict, the mesh
// manager's three live predicates → an ordered action list — so every "which radio verb, and
// when" claim the old `ContentView` chain made by construction is a row here: the fresh Friends
// visit, the tab exit that keeps a committed link, the tab exit that stands a blipped search down,
// the background exit, the return after a blip, the three hard stops, the cleared hard stop, the
// background-continuation row P7 could only refuse and P8 item 3 now HOLDS, and the foreground
// return out of that hold. The executor is a `switch` with nothing to decide, and the two listener
// seams are `switch`es too; neither is driven here, because a real manager starts a real radio —
// the honesty cell says so.
//
// Two walls beside the retirement one, both P8 item 3's: `.holdCommittedLinks(` has exactly one
// home, and `proximityRunPolicy.unsupportedTransition` has NONE — the app refuses no policy row
// any more. A third cell names the three spellings of the hold, so pass 1 cannot ship without
// pass 2: a verb nobody calls has no home for the retirement wall to count.
//
// A pair added for finding L-4 (P8 item 2's tier-2 lane): the DEBUG Lane C harness is the one
// starter of the radios that is not the policy, so its own first verdict is a row here — the
// Social tab it now selects leaves its start standing, and the Home tab it used to launch on
// stops it. That second row is the defect `df0ce5b` shipped, kept as documentation.
//
// The wall: every radio verb under `App/` lives in `ProximityRunSeams.swift`, exactly once each,
// except the DEBUG Lane C harness's own `startJoin()`, exempted BY NAME; the two listeners are
// never started or stopped by a qualified call anywhere; `ContentView` names none of the retired
// chain; and the store's own edges run the policy rather than reaching around it.

import Foundation
import SwiftUI
import Testing
import FernletSocial
import ProximityKit
@testable import Fernlet

/// The transition table, and the wall that keeps every radio verb in the seams file.
@Suite struct ProximityRunSeamsTests {

    // MARK: Fixtures

    /// One verdict from the policy, named by the facts that differ from a fresh Friends visit.
    private static func verdict(
        phase: ScenePhase = .active,
        tab: FernletTab = .social,
        duress: Bool = false,
        wipe: Bool = false,
        continuation: ProximityContinuationState = .notRequested,
        session: ProximitySessionPresence = .absent,
        reviewBlock: Bool = false
    ) -> ProximityRunPolicy.Verdict {
        ProximityRunPolicy.verdict(for: ProximityRunPolicyProduct.row(
            phase: phase, tab: tab, duress: duress, protected: true, belowAge: false,
            wipe: wipe, continuation: continuation, session: session, presence: true, recipe: true,
            reviewBlock: reviewBlock
        ))
    }

    /// The mesh manager's facts, named by what is up. A listener left unnamed AGREES with the
    /// verdict it is applied under — the steady state every cell below assumes unless it is the
    /// reconcile it is testing.
    private struct Facts {
        var searching = false
        var inSession = false
        var committed = false
        var presenceListening: Bool?
        var recipeListening: Bool?
    }

    /// The facts, named by what is up.
    private static func facts(
        searching: Bool = false, inSession: Bool = false, committed: Bool = false,
        presenceListening: Bool? = nil, recipeListening: Bool? = nil
    ) -> Facts {
        Facts(searching: searching, inSession: inSession, committed: committed,
              presenceListening: presenceListening, recipeListening: recipeListening)
    }

    /// The transition, shortened: an unnamed listener is resolved to the verdict's own state.
    private static func actions(
        from previous: ProximityRunPolicy.Verdict?,
        to next: ProximityRunPolicy.Verdict,
        _ mesh: Facts
    ) -> [ProximityRunAction] {
        ProximityRunTransition.actions(from: previous, to: next, mesh: ProximityRunTransition.MeshFacts(
            isSearching: mesh.searching, isInSession: mesh.inSession, hasCommittedPeer: mesh.committed,
            presenceListening: mesh.presenceListening ?? next.presence.isRunning,
            recipeShareListening: mesh.recipeListening ?? next.recipeShare.isRunning
        ))
    }

    // MARK: The table

    /// The first application counts every radio as an edge: a fresh Friends visit starts a fresh
    /// search, arms the tab's timeout, starts presence and leaves recipe stopped.
    @Test func theFirstApplicationTreatsEveryRadioAsAnEdge() {
        let fresh = Self.actions(from: nil, to: Self.verdict(), Self.facts())
        #expect(fresh == [.startJoin, .armDiscoveryTimeout, .presence(.foregroundOnly), .recipeShare(.stop),
                          .tapRendezvous(.stop)],
                "a fresh Friends visit: `startJoin()`, the timeout, presence on, recipe off, the tap off — in that order")
    }

    /// An unchanged verdict asks for nothing while the radios agree with it — the discipline that
    /// keeps `stopSearching()`'s once-per-ending hooks from firing on every tab bounce. The mesh
    /// radio is edge-triggered without exception; the two listeners are silent only while they
    /// match (the next two cells are the exception).
    @Test func anUnchangedVerdictIsSilent() {
        let same = Self.verdict(session: .peerCommitted)
        let again = Self.actions(from: same, to: same, Self.facts(searching: true, inSession: true, committed: true))
        #expect(again.isEmpty, "the same verdict twice, radios matching, runs no verb at all")
        let stillStopped = Self.actions(
            from: Self.verdict(duress: true, session: .peerCommitted),
            to: Self.verdict(duress: true, wipe: true, session: .peerCommitted),
            Self.facts()
        )
        #expect(stillStopped.isEmpty, "a hard stop that stays a hard stop tears nothing down twice")
    }

    /// P8 item 0, device finding (b): a listener that stood itself down — the recipe manager's
    /// self-stop on a `didNotStart*`, which the Local Network prompt guarantees on a fresh
    /// install's very first start — is re-started on the next policy run even though the verdict
    /// never moved. The prompt's inactive → active round trip is not a verdict change (`.inactive`
    /// is foreground by design), so an edge-only seam left the listener dark until the share
    /// sheet's own `start()` — the owner's observed workaround.
    @Test func aStoppedListenerUnderAnUnchangedRunningVerdictIsRestarted() {
        let home = Self.verdict(tab: .home)
        let recipeDark = Self.actions(from: home, to: home, Self.facts(recipeListening: false))
        #expect(recipeDark == [.recipeShare(.foregroundOnly)],
                "the recipe listener the verdict wants up, and which is down, is started — nothing else runs")
        let presenceDark = Self.actions(from: home, to: home, Self.facts(presenceListening: false))
        #expect(presenceDark == [.presence(.foregroundOnly)],
                "and the presence radio on the same terms")
        let bothDark = Self.actions(from: home, to: home, Self.facts(presenceListening: false, recipeListening: false))
        #expect(bothDark == [.presence(.foregroundOnly), .recipeShare(.foregroundOnly)],
                "both, in the executor's order, and still no mesh verb")
    }

    /// Workouts ride the recipe radio since 2026-12-17 (for five days before, they had a listener of their own
    /// that followed the recipe verdict on its own account). There is one share listener to reconcile, so a
    /// hard stop asks for one stop, and closing a share sheet stops that radio whichever lane the sheet was on,
    /// then leaves the policy to bring it back.
    @Test func closingAWorkoutSheetStopsTheOneShareRadio() throws {
        let home = Self.verdict(tab: .home)
        let stopped = Self.actions(from: home, to: Self.verdict(tab: .home, duress: true), Self.facts(recipeListening: true))
        #expect(stopped.filter { $0 == .recipeShare(.stop) }.count == 1, "a hard stop stops the share radio once: \(stopped)")
        // The closing itself runs on a store (a real radio), so it is read where it is written.
        let seams = MeshRoutedSourceScan.codeOnly(try RepoRoot.source("App/Fernlet/ProximityRunSeams.swift"))
        let closing = try #require(MeshRoutedSourceScan.bracedBody(after: "func nearbyShareSheetClosed(", in: seams),
                                   "the share sheet's closing seam is gone")
        #expect(closing.contains("if !keepingRadio, nearbyShareSheets.isEmpty { executeProximityRunActions([.recipeShare(.stop)]) }"),
                "a closed sheet stops the share radio, a workout's as a recipe's")
        #expect(!closing.contains("switch lane"), "and the lane no longer picks a radio to stop")
        #expect(closing.contains("reapplyProximityRunPolicy()"), "then the policy decides whether it comes back")
        #expect(!seams.contains("workoutShare"), "no second share radio is named in the seams")
    }

    /// The household's radio (household step 3a) is asked for only where one was made, and then by its own account: started
    /// when the policy wants it and it is down, also where the last verdict already did (it was just made, or stood itself
    /// down); stopped when it is up and not wanted; after the other radios.
    @Test func theHouseholdsRadioIsReconciledOnlyWhereThereIsOne() {
        func actions(_ from: ProximityRunPolicy.Verdict?, _ to: ProximityRunPolicy.Verdict, listening: Bool?) -> [ProximityRunAction] {
            ProximityRunTransition.actions(from: from, to: to, mesh: ProximityRunTransition.MeshFacts(
                isSearching: false, isInSession: false, hasCommittedPeer: false, presenceListening: to.presence.isRunning,
                recipeShareListening: to.recipeShare.isRunning, householdListening: listening))
        }
        let home = ProximityRunPolicyProduct.row(tab: .home)
        let wanted = ProximityRunPolicy.verdict(for: ProximityRunPolicyProduct.copy(home, partners: true))
        let unwanted = ProximityRunPolicy.verdict(for: home)
        #expect(actions(unwanted, wanted, listening: nil).isEmpty && actions(wanted, unwanted, listening: nil).isEmpty,
                "with no such radio nothing is asked of it")
        #expect(!actions(nil, unwanted, listening: nil).contains(.householdCatchUp(.stop)), "not at the first application either")
        #expect(actions(unwanted, wanted, listening: false) == [.householdCatchUp(.foregroundOnly)])
        #expect(actions(wanted, wanted, listening: false) == [.householdCatchUp(.foregroundOnly)])
        #expect(actions(wanted, wanted, listening: true).isEmpty)
        #expect(actions(wanted, unwanted, listening: true) == [.householdCatchUp(.stop)])
        #expect(actions(nil, wanted, listening: false).last == .householdCatchUp(.foregroundOnly), "after the others")
    }

    /// The reconcile runs the other way too: a listener still up under a verdict that says `stop`
    /// is stopped, and a listener the verdict would `hold` is never touched — `hold` keeps what it
    /// has, up or down.
    @Test func aRunningListenerUnderAnUnchangedStopVerdictIsStopped() {
        let friends = Self.verdict()
        let recipeUp = Self.actions(from: friends, to: friends, Self.facts(searching: true, recipeListening: true))
        #expect(recipeUp == [.recipeShare(.stop)],
                "the Friends tab wants the recipe listener down; one that is up is stopped")
        let background = Self.verdict(phase: .background, session: .peerCommitted)
        let presenceUp = Self.actions(
            from: background, to: background,
            Self.facts(searching: true, inSession: true, committed: true, presenceListening: true)
        )
        #expect(presenceUp == [.presence(.stop)],
                "presence is stopped in the background, not held: the mesh is what `hold` is for")
        #expect(!ProximityRunTransition.listenerNeedsReconciling(.hold, listening: true)
                && !ProximityRunTransition.listenerNeedsReconciling(.hold, listening: false),
                "`hold` reconciles nothing, whichever way the radio is")
    }

    /// Leaving the Friends tab with a committed peer keeps the link — `hold` — and only cancels the
    /// tab's timeout, exactly the `hasCommittedPeer` guard `stopFriendsDiscovery()` had.
    @Test func aTabExitKeepsACommittedLinkAndCancelsTheTimeout() {
        let moved = Self.actions(
            from: Self.verdict(session: .peerCommitted),
            to: Self.verdict(tab: .home, session: .peerCommitted),
            Self.facts(searching: true, inSession: true, committed: true)
        )
        #expect(moved == [.cancelDiscoveryTimeout],
                "no `stopJoin()` over a committed link, and no listener comes on for Home in a hangout")
    }

    /// The hangout slowdown (owner 2026-12-17): the radios beside a hangout go down when it links, stay down
    /// while its friend is out of range, and come back when it ends.
    @Test func aHangoutRestsTheOtherListenersUntilItEnds() {
        let alone = Self.verdict(tab: .home)
        let linked = Self.verdict(tab: .home, session: .peerCommitted)
        let blipped = Self.verdict(tab: .home, session: .meshHeld)
        let starts = Self.actions(from: alone, to: linked, Self.facts(searching: true, inSession: true, committed: true))
        let rests: [ProximityRunAction] = [.presence(.stop), .recipeShare(.stop)]
        #expect(rests.allSatisfy(starts.contains), "both rest: \(starts)")
        let blips = Self.actions(from: linked, to: blipped, Self.facts(searching: true, inSession: true))
        #expect(blips.isEmpty, "a friend stepping out of range starts nothing: \(blips)")
        let ends = Self.actions(from: blipped, to: alone, Self.facts())
        let returns: [ProximityRunAction] = [.presence(.foregroundOnly), .recipeShare(.foregroundOnly)]
        #expect(returns.allSatisfy(ends.contains), "and both are back: \(ends)")
    }

    /// Leaving the Friends tab with a mesh that outlived its links keeps its search up and its timeout
    /// counting (state map `discovery-radio#1`): the search is what re-links the two phones, and the
    /// timeout is what bounds it. The mesh itself is never torn down by a tab.
    @Test func aTabExitKeepsABlippedSearchAndItsTimeout() {
        let moved = Self.actions(
            from: Self.verdict(session: .meshHeld),
            to: Self.verdict(tab: .home, session: .meshHeld),
            Self.facts(searching: true, inSession: true)
        )
        #expect(moved.isEmpty,
                "no stand-down and no cancelled timeout over a held mesh, and no listener beside it")
        #expect(!moved.contains(.leaveSession), "a tab never tears a mesh down")
    }

    /// State map `discovery-radio#1`: the edge that stranded a World hangout. On Home a linked friend
    /// steps out of range (the mesh is held, its search still up) and an unrelated edge re-runs the
    /// policy — a sheet over Home, a Control Center peek. Before the fix that edge was `stopJoin()`.
    @Test func anUnrelatedEdgeOverABlipOnHomeKeepsTheSearch() {
        let linked = Self.verdict(tab: .home, session: .peerCommitted)
        let blipped = Self.verdict(tab: .home, session: .meshHeld)
        let moved = Self.actions(from: linked, to: blipped, Self.facts(searching: true, inSession: true))
        #expect(!moved.contains(.stopJoin) && !moved.contains(.cancelDiscoveryTimeout),
                "the search that re-links them stays up, bounded by its clock")
    }

    /// State map `discovery-radio#1`, the background twin: a live held mesh whose search the background
    /// row stands down is owed it back on the next foreground edge, on any tab.
    @Test func aBackgroundStandDownOfALiveHeldMeshOwesTheSearch() throws {
        let seams = MeshRoutedSourceScan.codeOnly(try RepoRoot.source("App/Fernlet/ProximityRunSeams.swift"))
        #expect(seams.contains("if meshNetworkManager.isInSession, meshNetworkManager.isSessionLive { meshSearchHeldInBackground = true }"),
                "the executor's stopJoin arm records the debt for a live held mesh")
    }

    /// State map `discovery-radio#0`: the Friends search that gave up is a stop, and "Look again" is a
    /// real edge back into a fresh, timed search.
    @Test func lookAgainAfterAGiveUpStartsAFreshTimedSearch() {
        func friends(gaveUp: Bool) -> ProximityRunPolicy.Input {
            ProximityRunPolicy.Input(
                scenePhase: .active, selectedTab: .social, duressSessionActive: false, protectedDataAvailable: true,
                belowMinimumAge: false, deleteAllInProgress: false, continuation: .notRequested, session: .absent,
                allowNearbyPresence: true, allowNearbyRecipeShares: true, sessionPhotoReviewBlocksDiscovery: false,
                nearbySearchGaveUp: gaveUp
            )
        }
        let gaveUp = ProximityRunPolicy.verdict(for: friends(gaveUp: true))
        let again = ProximityRunPolicy.verdict(for: friends(gaveUp: false))
        #expect(gaveUp.discovery == .stop, "the given-up search stays down on the Friends tab")
        let moved = Self.actions(from: gaveUp, to: again, Self.facts(searching: false))
        #expect(moved.contains(.startJoin) && moved.contains(.armDiscoveryTimeout),
                "Look again searches for another five minutes")
    }

    /// Entering the Friends tab over a live session arms nothing: the radios are already up, and
    /// `FriendsDiscoveryEntry.none` never arms the timeout.
    @Test func aTabEntryOverALiveSessionArmsNothing() {
        let entered = Self.actions(
            from: Self.verdict(tab: .home, session: .peerCommitted),
            to: Self.verdict(session: .peerCommitted),
            Self.facts(searching: true, inSession: true, committed: true)
        )
        #expect(entered.isEmpty,
                "nothing moves: the listeners were already resting for the hangout")
        #expect(!entered.contains(.armDiscoveryTimeout) && !entered.contains(.startJoin),
                "a live session's radios are not re-armed and its timeout is not re-armed")
    }

    /// Backgrounding a committed session holds the link for the OS to suspend and stops the
    /// listeners; nothing is torn down.
    @Test func aBackgroundExitHoldsTheLinkAndStopsTheListeners() {
        let backgrounded = Self.actions(
            from: Self.verdict(session: .peerCommitted),
            to: Self.verdict(phase: .background, session: .peerCommitted),
            Self.facts(searching: true, inSession: true, committed: true)
        )
        #expect(backgrounded == [.cancelDiscoveryTimeout],
                "the timeout goes, presence was already resting, the link is held — no `stopJoin()`, no `leaveSession()`")
    }

    /// Returning to the foreground on the Friends tab after a blip resumes the partitioned mesh
    /// rather than founding a new one, and arms the timeout for the resumed search.
    @Test func aForegroundReturnAfterABlipResumesTheSearch() {
        let resumed = Self.actions(
            from: Self.verdict(phase: .background, session: .meshHeld),
            to: Self.verdict(session: .meshHeld),
            Self.facts(inSession: true)
        )
        #expect(resumed == [.resumeSearch, .armDiscoveryTimeout],
                "`resumeSearchingForPartitionedMesh()`, never `startJoin()` — that would nil the ceiling")
    }

    /// Session photos U3, the edge invariant I21 exists to prevent, documented: the review block
    /// FALLING while an ended mesh is still held is a discovery edge into `foregroundOnly` over
    /// `.meshHeld`, which the transition answers with the resume arm —
    /// `resumeSearchingForPartitionedMesh()`, which does not refuse a given-up session, so it would
    /// revive the session the person just closed. That is why the coordinator leaves the held mesh
    /// at PRESENT and keeps the block up until that leave has returned. Over `.absent` — where the
    /// block does fall — the same edge is today's fresh search.
    @Test func theReviewBlockFallingOverAHeldMeshWouldResumeItAndOverNothingIsAFreshSearch() {
        let blockedHeld = Self.verdict(session: .meshHeld, reviewBlock: true)
        #expect(blockedHeld.discovery == .stop, "while blocked, a Friends visit over the held mesh searches nobody")
        let overHeld = Self.actions(from: blockedHeld, to: Self.verdict(session: .meshHeld), Self.facts(inSession: true))
        #expect(overHeld == [.resumeSearch, .armDiscoveryTimeout],
                "the edge I21 prevents: a block falling over a held mesh resumes it")
        let overNothing = Self.actions(
            from: Self.verdict(reviewBlock: true), to: Self.verdict(), Self.facts()
        )
        #expect(overNothing == [.startJoin, .armDiscoveryTimeout],
                "the edge the block actually falls on once the leave returned: a fresh search")
        let rising = Self.actions(from: Self.verdict(), to: Self.verdict(reviewBlock: true), Self.facts(searching: true))
        #expect(rising == [.cancelDiscoveryTimeout, .stopJoin], "and the block rising over a search stands it down")
    }

    /// A hard stop over a live session tears it down through `leaveSession()`, the mesh's own
    /// teardown, and stops the listeners.
    @Test func aHardStopTearsALiveSessionDown() {
        let duress = Self.actions(
            from: Self.verdict(session: .peerCommitted),
            to: Self.verdict(duress: true, session: .peerCommitted),
            Self.facts(searching: true, inSession: true, committed: true)
        )
        #expect(duress == [.cancelDiscoveryTimeout, .leaveSession],
                "duress: the session is torn down, not merely stood down")
        #expect(!duress.contains(.stopJoin), "and `leaveSession()` already funnels through the stand-down, so `stopJoin()` is not run on top")
    }

    /// A hard stop over a mere search stands the search down; over nothing it only cancels.
    @Test func aHardStopStandsASearchDownAndCancelsOverNothing() {
        let searching = Self.actions(
            from: Self.verdict(),
            to: Self.verdict(wipe: true),
            Self.facts(searching: true)
        )
        #expect(searching == [.cancelDiscoveryTimeout, .stopJoin, .presence(.stop)],
                "a delete-all during a search stands it down")
        let nothing = Self.actions(from: nil, to: Self.verdict(duress: true), Self.facts())
        #expect(nothing == [.cancelDiscoveryTimeout, .presence(.stop), .recipeShare(.stop), .tapRendezvous(.stop)],
                "a hard stop with nothing up runs no mesh verb — the first application still counts every radio")
    }

    /// A cleared hard stop on the Friends tab starts a fresh search again.
    @Test func aClearedHardStopStartsAFreshSearch() {
        let cleared = Self.actions(from: Self.verdict(duress: true), to: Self.verdict(), Self.facts())
        #expect(cleared == [.startJoin, .armDiscoveryTimeout, .presence(.foregroundOnly)],
                "the real passcode clears duress: search, timeout, presence — recipe stays off on Friends")
    }

    /// The row P7 could only refuse is executed now: discovery `stop` while the mesh keeps `run`
    /// runs `holdCommittedLinks()`, which stops browsing and admission and keeps every committed
    /// link. `stopJoin()` would drop them, and is still not emitted here.
    @Test func theBackgroundContinuationRowHoldsTheLinksInsteadOfRefusing() {
        let continued = Self.actions(
            from: Self.verdict(continuation: .running, session: .peerCommitted),
            to: Self.verdict(phase: .background, continuation: .running, session: .peerCommitted),
            Self.facts(searching: true, inSession: true, committed: true)
        )
        #expect(continued == [.holdLinks],
                "the hold, not `stopJoin()` and not `leaveSession()` — and no timeout to cancel")
    }

    /// **The way back out**, which the three-way alone does not have (P8 item 3).
    ///
    /// After the hold the radios are down with a peer still committed, and
    /// `FriendsDiscoveryEntry.entry(true, true)` is `.none` — right for a Friends visit over a live
    /// session, and a ONE-WAY DOOR here: the session would never browse, admit or re-dial again.
    /// The explicit row emits `.resumeSearch` and arms NO timeout, because a committed peer is not
    /// "found nobody".
    @Test func aForegroundReturnFromTheBackgroundHoldResumesTheSearch() {
        let held = Self.verdict(phase: .background, continuation: .running, session: .peerCommitted)
        let returned = Self.actions(
            from: held,
            to: Self.verdict(continuation: .running, session: .peerCommitted),
            Self.facts(inSession: true, committed: true)
        )
        #expect(returned == [.resumeSearch],
                "the radios come back, and no `armDiscoveryTimeout` rides along")
        #expect(!FriendsDiscoveryEntry.entry(isInSession: true, hasCommittedPeer: true).armsDiscoveryTimeout,
                "the three-way it overrides answers `.none` here — read through the property, never `== .none`")
        let stillUp = Self.actions(
            from: held,
            to: Self.verdict(continuation: .running, session: .peerCommitted),
            Self.facts(searching: true, inSession: true, committed: true)
        )
        #expect(stillUp.isEmpty, """
            and the row is gated on the radios actually being DOWN: a session still searching asks \
            for nothing, exactly as the tab's own `!isSearching` arm always did
            """)
        let heldWithNoPeer = Self.actions(
            from: Self.verdict(phase: .background, continuation: .running, session: .meshHeld),
            to: Self.verdict(continuation: .running, session: .meshHeld),
            Self.facts(inSession: true)
        )
        #expect(heldWithNoPeer == [.resumeSearch, .armDiscoveryTimeout],
                "a hold with no committed peer falls through to the three-way, which arms the clock")
    }

    /// The way out is not required to be DIRECT, which is why the row reads the facts and not the
    /// verdict it is leaving.
    ///
    /// Foreground on any tab but Friends is discovery `hold` — "keep what you have" — which after a
    /// background hold means "keep the radios down", and leaves the hold row two verdicts behind by
    /// the time the user opens Friends. A row keyed on `previous` would see `(run, hold)` there and
    /// answer nothing, and the session would be just as stranded as before item 3.
    @Test func theWayOutOfAHoldSurvivesAStopOnAnotherTab() {
        let held = Self.verdict(phase: .background, continuation: .running, session: .peerCommitted)
        let downstairs = Self.verdict(tab: .home, continuation: .running, session: .peerCommitted)
        let ontoHome = Self.actions(from: held, to: downstairs, Self.facts(inSession: true, committed: true))
        #expect(ontoHome == [.cancelDiscoveryTimeout],
                "discovery `hold` touches no radio — without the store's hold fact the mesh is still held, and still dark")
        let ontoFriends = Self.actions(
            from: downstairs,
            to: Self.verdict(continuation: .running, session: .peerCommitted),
            Self.facts(inSession: true, committed: true)
        )
        #expect(ontoFriends == [.resumeSearch],
                "and the next Friends visit still gets its radios back")
    }

    /// **The way out no longer waits for Friends** (2026-11-09, the owner's phone test: two phones
    /// with a World hangout up went to the background, the continued task expired, and neither
    /// reconnected on return). Once the executor has recorded the hold, the policy answers
    /// discovery `foregroundOnly` on Home too, and the same `discoveryStart` rows re-open the
    /// radios: over a peer still committed, over a mesh whose links died behind the hold (with the
    /// give-up timeout, since nobody is committed), and never twice over a search already up.
    @Test func aForegroundReturnOntoHomeAfterAHoldResumesTheSearch() {
        func owed(_ phase: ScenePhase, _ continuation: ProximityContinuationState,
                  _ session: ProximitySessionPresence) -> ProximityRunPolicy.Verdict {
            ProximityRunPolicy.verdict(for: ProximityRunPolicy.Input(
                scenePhase: phase, selectedTab: .home, duressSessionActive: false, protectedDataAvailable: true,
                belowMinimumAge: false, deleteAllInProgress: false, continuation: continuation, session: session,
                allowNearbyPresence: true, allowNearbyRecipeShares: true, sessionPhotoReviewBlocksDiscovery: false,
                searchOwedAfterBackgroundHold: true
            ))
        }
        let expiredWithAPeer = Self.actions(
            from: owed(.background, .expired, .peerCommitted), to: owed(.active, .expired, .peerCommitted),
            Self.facts(inSession: true, committed: true)
        )
        #expect(expiredWithAPeer == [.resumeSearch],
                "the task expired behind the hold and the slot still reads committed: the radios come back, no timeout")
        let expiredLinksGone = Self.actions(
            from: owed(.background, .expired, .meshHeld), to: owed(.active, .expired, .meshHeld),
            Self.facts(inSession: true)
        )
        #expect(expiredLinksGone == [.resumeSearch, .armDiscoveryTimeout],
                "the links died behind the hold: resume the same mesh, and arm the give-up clock for a peer who never returns")
        let alreadyUp = Self.actions(
            from: owed(.background, .expired, .peerCommitted), to: owed(.active, .expired, .peerCommitted),
            Self.facts(searching: true, inSession: true, committed: true)
        )
        #expect(alreadyUp.isEmpty,
                "a search that is already up is not started twice")
        let blip = Self.actions(
            from: owed(.active, .expired, .peerCommitted), to: owed(.active, .expired, .meshHeld),
            Self.facts(searching: true, inSession: true)
        )
        #expect(blip.isEmpty, "and a link that drops later, on Home, no longer stands the search down under it")
    }

    /// The executor is what remembers the hold: it raises the store's flag on `.holdLinks` and
    /// lowers it on a fresh search or a teardown — the three writes, and the funnel's one read.
    @Test func theExecutorRecordsTheHoldAndTheFunnelFeedsIt() throws {
        let seams = MeshRoutedSourceScan.codeOnly(try RepoRoot.source("App/Fernlet/ProximityRunSeams.swift"))
        #expect(seams.components(separatedBy: "meshSearchHeldInBackground = true").count - 1 == 2,
                "raised beside `holdCommittedLinks()`, and beside a `stopJoin()` of a live held mesh (discovery-radio#1)")
        #expect(seams.components(separatedBy: "meshSearchHeldInBackground = false").count - 1 == 2,
                "lowered by a fresh search and by the session's teardown, and by nothing else")
        let store = MeshRoutedSourceScan.codeOnly(try RepoRoot.source("App/Fernlet/FernletStore.swift"))
        #expect(store.contains("searchOwedAfterBackgroundHold: meshSearchHeldInBackground && meshNetworkManager.isSessionLive"),
                "the funnel feeds the flag only while the session is live, so an ended session is never revived")
    }

    /// A discovery verdict of `run` never occurs (invariant 5); the transition answers it with no
    /// mesh verb rather than trapping.
    @Test func discoveryRunIsAnsweredNotTrapped() {
        let impossible = ProximityRunPolicy.Verdict(
            mesh: .foregroundOnly, discovery: .run, presence: .stop, recipeShare: .stop, routedAccessGate: .closed
        )
        let answered = Self.actions(from: nil, to: impossible, Self.facts())
        #expect(answered == [.presence(.stop), .recipeShare(.stop), .tapRendezvous(.stop)],
                "no mesh verb for a value the policy never emits")
    }

    // MARK: The one starter that is not the policy (finding L-4)

    /// **The DEBUG Lane C harness's own first verdict — the defect `df0ce5b` shipped.**
    ///
    /// The matrix harness is the only starter of the radios that is not the run policy (the wall
    /// below exempts its `startJoin()` by name), so it owes the policy the facts that leave its
    /// start standing. It selects the Social tab before starting, and the funnel's first apply —
    /// `previous == nil`, where every radio is an edge — then asks for no mesh verb at all: the
    /// radios are already up, so `discoveryStart` has nothing to add and, crucially, nothing to
    /// undo.
    ///
    /// Both halves are the cell. The pure transition alone would have stayed green through the
    /// whole defect: `ProximityRunPolicyTests` pins the verdict product and
    /// ``theFirstApplicationTreatsEveryRadioAsAnEdge()`` above pins `previous == nil ⇒ every radio
    /// is an edge`, both correct, and `.stopJoin` over a Home tab with no peer is the intended
    /// answer (the twin below). What was missing is the claim that the HARNESS stands on the right
    /// side of that answer, which is why the harness source is read here: delete the tab line and
    /// this cell goes red by name.
    @Test func theMatrixHarnessSurvivesTheFirstRunPolicyVerdict() throws {
        let harness = MeshRoutedSourceScan.codeOnly(
            try RepoRoot.source("App/Fernlet/Proximity/Feasibility/MeshRejectionMatrixHarness.swift")
        )
        let selects = try #require(harness.range(of: "store.selectedTab = .social"),
                                   "L-4: the Lane C harness must select the tab the policy runs discovery for")
        let starts = try #require(harness.range(of: "manager.startJoin()"),
                                  "the harness starts the radios itself — which is why it owes the tab")
        #expect(selects.upperBound < starts.lowerBound,
                "the tab is selected BEFORE the radios start, so the first verdict never stops them")
        let survived = Self.actions(from: nil, to: Self.verdict(tab: .social, session: .absent), Self.facts(searching: true))
        #expect(survived == [.presence(.foregroundOnly), .recipeShare(.stop), .tapRendezvous(.stop)],
                "the harness's start survives its own first verdict: no mesh verb, so no .stopJoin and no .leaveSession")
    }

    /// **The trap, stated as a row so nobody re-introduces it (L-4).** The same first apply from
    /// the Home tab — where a matrix launch used to sit — DOES tear the start down: foreground,
    /// no committed peer, any tab but Friends resolves discovery to `.stop`, and `previous == nil`
    /// makes that a moved radio. Nothing here is a bug to fix; the verdict and the seam are both
    /// right, and a `startJoin()` that runs outside the policy on this tab is the thing that is not.
    @Test func aHomeTabStartIsTornDownByItsOwnFirstVerdict() {
        let torn = Self.actions(from: nil, to: Self.verdict(tab: .home, session: .absent), Self.facts(searching: true))
        #expect(torn == [.cancelDiscoveryTimeout, .stopJoin, .presence(.foregroundOnly), .recipeShare(.foregroundOnly),
                         .tapRendezvous(.stop)],
                "L-4: the first verdict over a Home-tab start cancels the timeout and calls stopJoin()")
    }

    // MARK: The wall

    /// Every Swift file under `App/`, comment-stripped.
    private static func appSources() throws -> [(name: String, code: String)] {
        let root = RepoRoot.url("App")
        let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        let files = (walker?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
        var sources: [(name: String, code: String)] = []
        // R2: bounded by the app's own file list.
        for file in files.sorted(by: { $0.path < $1.path }) {
            sources.append((
                file.lastPathComponent,
                MeshRoutedSourceScan.codeOnly(try String(contentsOf: file, encoding: .utf8))
            ))
        }
        return sources
    }

    /// The file names in which `needle` occurs, one entry per occurrence.
    private static func homes(of needle: String, in sources: [(name: String, code: String)]) -> [String] {
        var homes: [String] = []
        // R2: bounded by the file list.
        for source in sources {
            let count = source.code.components(separatedBy: needle).count - 1
            homes.append(contentsOf: Array(repeating: source.name, count: count))
        }
        return homes
    }

    /// **The retirement wall.** Every mesh radio verb under `App/` lives in the seams file exactly
    /// once — plus the DEBUG Lane C harness's own `startJoin()`, exempted by name — and the two
    /// listeners are started and stopped by no qualified call anywhere.
    ///
    /// **The exemption carries an obligation, and finding L-4 is what it costs when it is missed.**
    /// The two homes counted here are the whole population of `startJoin()` /
    /// `resumeSearchingForPartitionedMesh()` under `App/`: the seams file, and the harness. A
    /// starter that is not the policy must leave the policy's facts in a state whose first verdict
    /// does not undo it — for the harness that is the Social tab, pinned by
    /// ``theMatrixHarnessSurvivesTheFirstRunPolicyVerdict()`` above. A third home added here without
    /// that check is `df0ce5b` again: a radio started and stopped ~20 ms later by the funnel's own
    /// first apply, with a clean build and a green suite.
    ///
    /// **P8 item 5's raise pair is deliberately NOT on this needle list.**
    /// `MeshNetworkManager.beginBackgroundContinuation()` / `endBackgroundContinuation()` touch no
    /// radio whatever — each offers one event to the session state machine — so listing them here
    /// would say the continuation driver is a radio speaker, which is the one claim P8 must not
    /// make. They are counted by `MeshContinuationRaiseWallTests` instead.
    @Test func everyRadioVerbLivesInTheSeamsFile() throws {
        let sources = try Self.appSources()
        #expect(sources.count >= 100, "the app-target scan lost its files")
        let seams = "ProximityRunSeams.swift"
        #expect(Self.homes(of: ".startJoin(", in: sources).sorted() == ["MeshRejectionMatrixHarness.swift", seams],
                "`startJoin()` is spoken by the seams once, and by the DEBUG Lane C harness once, by name")
        #expect(Self.homes(of: ".stopJoin(", in: sources) == [seams], "`stopJoin()` is spoken by the seams once")
        #expect(Self.homes(of: ".resumeSearchingForPartitionedMesh(", in: sources) == [seams],
                "the resume seam is spoken by the seams once")
        #expect(Self.homes(of: ".holdCommittedLinks(", in: sources) == [seams],
                "P8 item 3's hold is spoken by the seams once — and by no continuation coordinator")
        #expect(Self.homes(of: ".leaveSession()", in: sources).sorted() == ["FernletStore+HangoutBlock.swift", seams],
                """
                the silent teardown is spoken by the seams once, and by `MeshNetworkManager.leaveHangout()` once for \
                a session a record already ended (ProximityKit 0.2.1's `endedSessionState`) — every other user \
                ending goes through `leaveSessionAfterNotifyingPeers()`
                """)
        #expect(Self.homes(of: ".endSessionAfterDiscoveryTimeout(", in: sources) == [seams],
                "door 3's tab half fires from the seams' timeout once")
        let listenerVerbs = ["presenceManager.start(", "presenceManager.stop(",
                             "recipeShareManager.start(", "recipeShareManager.stop(",
                             "tapToConnect.start(", "tapToConnect.stop("]
        for verb in listenerVerbs {
            let found = Self.homes(of: verb, in: sources)
            #expect(found.isEmpty, "a listener is started or stopped by a qualified call outside its seam")
        }
        // The tap rendezvous's own start and stop live in its controller's `apply(_:)` alone.
        #expect(Self.homes(of: "rendezvous.start(", in: sources) == ["TapToConnect.swift"],
                "the tap rendezvous is started only by its controller's apply(_:)")
        #expect(Self.homes(of: "rendezvous.stop(", in: sources) == ["TapToConnect.swift"],
                "the tap rendezvous is stopped only by its controller's apply(_:)")
        // The household's radio (step 3a): its two verbs are in its seam, once each, and its one caller is the executor.
        #expect(Self.homes(of: "radio.start(", in: sources) == [seams], "the household's radio is started by the seams alone")
        #expect(Self.homes(of: "radio.stop(", in: sources) == [seams], "and stopped by the seams alone")
        #expect(Self.homes(of: "householdCatchUp?.apply(", in: sources) == [seams])
        let applied = Self.homes(of: ".apply(", in: sources)
        #expect(applied.filter { $0 == seams }.count == 4,
                "each listener's `apply(_:)` seam (presence, the share radio, the tap rendezvous, the household) is called exactly once, by the executor; five until 2026-12-17, when workouts moved onto the recipe radio")
    }

    /// **The zero-count wall.** P7's refusal is gone from the app — the action case, the executor
    /// arm and the audit token with it.
    ///
    /// The token is the wall's subject rather than the case name because it is what a device
    /// transcript is read for (`Docs/Mesh-P7-Physical-Device-Test-Plan-2026-09-18.md`: one sighting
    /// is a bug), and because a dead refusal arm left standing beside the verb that replaced it is
    /// exactly the shape this must forbid. Scanned over `App/` only, so this file's own literal can
    /// never be the thing it counts.
    @Test func theRefusedRowsTokenIsGoneFromTheApp() throws {
        let sources = try Self.appSources()
        #expect(sources.count >= 100, "the app-target scan lost its files")
        #expect(Self.homes(of: "proximityRunPolicy.unsupportedTransition", in: sources).isEmpty,
                "no shipping file refuses a policy row any more — item 3 executes the only one there was")
        #expect(Self.homes(of: "refuseBackgroundDiscoveryStop", in: sources).isEmpty,
                "and the action case it rode on is gone with it")
    }

    /// **The gate's proof that pass 2 ran.** Pass 1 could ship the verb and leave the seam refusing,
    /// and every other wall here would survive it — `everyRadioVerbLivesInTheSeamsFile` counts the
    /// verb's *home*, and a verb nobody calls has no home to count, so `[]` would be its answer and
    /// `== [seams]` its only complaint. This says the two halves out loud instead: the transition
    /// EMITS the action for the mesh-`run` row, and the executor RUNS the verb.
    ///
    /// Deliberately **not** a check that `case holdLinks` is declared. A source scan cannot police a
    /// rename: the needle is a literal in this file, so renaming the case here and there in one
    /// sweep satisfies the cell by accident (observed, when this cell's own red-once was planted as
    /// a rename). What a rename cannot survive is the row cells above, which name the actions by
    /// case and stop compiling — that is where a rename is caught, and this is where a missing
    /// pass 2 is.
    @Test func theSeamsFileDeclaresEmitsAndExecutesTheHold() throws {
        let seams = MeshRoutedSourceScan.codeOnly(try RepoRoot.source("App/Fernlet/ProximityRunSeams.swift"))
        #expect(seams.contains("return [.holdLinks]"), "the transition emits it for the mesh-`run` row")
        #expect(seams.contains("meshNetworkManager.holdCommittedLinks()"), "and the executor runs the verb")
        #expect(seams.contains("case .resumeSearch:"), "the inverse still has its arm")
    }

    /// The retired chain is gone from the view, and the store's own edges run the policy.
    @Test func theViewSpeaksNoRadioVerbAndTheStoreRunsThePolicyOnItsOwnEdges() throws {
        let view = MeshRoutedSourceScan.codeOnly(try RepoRoot.source("App/Fernlet/ContentView.swift"))
        let retired = ["startFriendsDiscovery", "stopFriendsDiscovery", "armDiscoveryTimeout",
                       "discoveryTimeoutTask", "updatePresenceListener", "updateRecipeShareListener",
                       "shouldRunPresence", "shouldListenForRecipeShares"]
        for name in retired {
            #expect(!view.contains(name), "a retired radio member came back to ContentView")
        }
        let viewEdges = view.components(separatedBy: "applyProximityRunPolicyFromView()").count - 1
        #expect(viewEdges == 8, "the view hands the funnel seven edges through one helper — tab, the lock transition (the view's duress feed since P9-3-A retired the lock fact), opt-in, age, session liveness, the session-photo review's discovery block (U3), launch — plus that helper's declaration")
        let store = MeshRoutedSourceScan.codeOnly(try RepoRoot.source("App/Fernlet/FernletStore.swift"))
        let storeEdges = store.components(separatedBy: "reapplyProximityRunPolicy(").count - 1
        #expect(storeEdges == 9, "the store's own edges — three opt-in setters (presence, recipe shares, Connect by tapping phones), setup finishing, P8 item 6's continuation feed, the wipe's raise and lower, Friends nearby's Look again (discovery-radio#0) — plus the declaration")
        let block = MeshRoutedSourceScan.codeOnly(try RepoRoot.source("App/Fernlet/FernletStore+HangoutBlock.swift"))
        #expect(block.components(separatedBy: "reapplyProximityRunPolicy(").count - 1 == 1,
                "a block or report re-runs the policy once, so the mesh doors close at once (friend-record#1)")
        let tap = MeshRoutedSourceScan.codeOnly(try RepoRoot.source("App/Fernlet/FernletStore+TapToConnect.swift"))
        let tapEdges = tap.components(separatedBy: "reapplyProximityRunPolicy(").count - 1
        #expect(tapEdges == 4, "the tap's four edges: Home coming to the front or leaving it; Friends nearby doing the same; a match, a hand-off ending or Low Power Mode changing (the controller reports all three); and the hand-off's loop, only while it still owes a fresh search")
        let household = MeshRoutedSourceScan.codeOnly(try RepoRoot.source("App/Fernlet/FernletStore+HouseholdCatchUp.swift"))
        #expect(household.components(separatedBy: "reapplyProximityRunPolicy(").count - 1 == 4,
                "the household's four edges: whom to look for or the switch changing, its gate closing, and the first cooking screen coming and the last one going")
        let wipe = try #require(
            MeshRoutedSourceScan.bracedBody(after: "func deleteAllData(includingHealthKitSamples", in: store),
            "the wipe funnel is gone"
        )
        #expect(wipe.contains("deleteAllInProgress = true") && wipe.contains("reapplyProximityRunPolicy()"),
                "the wipe raises the fact and re-runs the policy at leg 0, so every radio stands down there")
    }

    /// What this file does not claim: the executor's `switch` and the two listener seams are not
    /// driven here (a real `MeshNetworkManager`, `PresenceManager` or `ProximityRecipeShareManager`
    /// starts a real radio), so their correctness rests on the wall — one verb per case, all in one
    /// file — and on the funnel tests, which only ever apply verdicts that start nothing.
    @Test func whatThisTableDoesNotClaim() {
        let held = Self.actions(from: nil, to: Self.verdict(phase: .background, session: .peerCommitted), Self.facts(searching: true, inSession: true, committed: true))
        #expect(held == [.cancelDiscoveryTimeout, .presence(.stop), .recipeShare(.stop), .tapRendezvous(.stop)],
                "a first application into a held session runs no mesh verb — the only kind of first application a test may execute for real")
    }
}
