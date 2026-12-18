// ProximityRunReasonsTests.swift
// FernletTests
//
// The Nearby check page's pure half (2026-12-17): `ProximityRunPolicy.explanation(of:for:setupInProgress:)`,
// the reasons a radio is not running, held to the policy's own verdict over a product of its inputs; the
// recorder that keeps a run for the page; the counts, which keep no identifier; and the Settings entry.
//
// The product here is not `ProximityRunPolicyProduct`'s: that one leaves the tap facts at their defaults,
// and the tap radio is the one this page exists for. This one walks 3 phases × 5 tabs × 3 presences ×
// 2 continuation states × 4 hard-stop rows × 2¹⁰ Bool facts = 368 640 rows.
//
// House rules, as `ProximityRunPolicyTests`: `#expect(_, "one literal")`, every `allSatisfy` bound to a
// `let` first, no clock, no RNG, no store.

import Foundation
import SwiftUI
import Testing
import FernletDomainModel
import FernletFoundation
import FernletSocial
import ProximityKit
@testable import Fernlet

// MARK: - ProximityRunReasonsProduct

enum ProximityRunReasonsProduct {

    static let scenePhases: [ScenePhase] = [.active, .inactive, .background]
    static let continuations: [ProximityContinuationState] = [.notRequested, .running]
    /// No hard stop, then each one alone: (age, decoy, delete).
    static let hardStops: [(Bool, Bool, Bool)] = [(false, false, false), (true, false, false), (false, true, false), (false, false, true)]

    static let count = 3 * 5 * 3 * 2 * 4 * 1024

    static func rows() -> [ProximityRunPolicy.Input] {
        var rows: [ProximityRunPolicy.Input] = []
        rows.reserveCapacity(count)
        for phase in scenePhases {
            for tab in FernletTab.allCases {
                for session in ProximitySessionPresence.allCases {
                    for continuation in continuations {
                        for stop in hardStops {
                            for bits in 0..<1024 {
                                rows.append(row(phase: phase, tab: tab, session: session, continuation: continuation,
                                                stop: stop, bits: bits))
                            }
                        }
                    }
                }
            }
        }
        return rows
    }

    private static func row(
        phase: ScenePhase, tab: FernletTab, session: ProximitySessionPresence,
        continuation: ProximityContinuationState, stop: (Bool, Bool, Bool), bits: Int
    ) -> ProximityRunPolicy.Input {
        ProximityRunPolicy.Input(
            scenePhase: phase, selectedTab: tab,
            duressSessionActive: stop.1, protectedDataAvailable: true,
            belowMinimumAge: stop.0, deleteAllInProgress: stop.2,
            continuation: continuation, session: session,
            allowNearbyPresence: (bits & 1) != 0,
            allowNearbyRecipeShares: (bits & 2) != 0,
            sessionPhotoReviewBlocksDiscovery: (bits & 4) != 0,
            allowConnectByTapping: (bits & 8) != 0,
            lowPowerMode: (bits & 16) != 0,
            homeIsFrontmost: (bits & 32) != 0,
            friendsNearbyIsFrontmost: (bits & 64) != 0,
            tapHangoutPending: (bits & 128) != 0,
            searchOwedAfterBackgroundHold: (bits & 256) != 0,
            nearbySearchGaveUp: (bits & 512) != 0
        )
    }

    /// Home in front of an active app with every switch on and nothing held: the row the rings run in.
    static func home(
        phase: ScenePhase = .active, tab: FernletTab = .home, session: ProximitySessionPresence = .absent,
        duress: Bool = false, belowAge: Bool = false, wipe: Bool = false,
        presence: Bool = true, shares: Bool = true, reviewBlock: Bool = false,
        tapSwitch: Bool = true, lowPower: Bool = false, homeFront: Bool = true, friendsFront: Bool = false,
        pending: Bool = false, gaveUp: Bool = false, sheets: Set<ProximityShareLane> = []
    ) -> ProximityRunPolicy.Input {
        ProximityRunPolicy.Input(
            scenePhase: phase, selectedTab: tab, duressSessionActive: duress, protectedDataAvailable: true,
            belowMinimumAge: belowAge, deleteAllInProgress: wipe, continuation: .notRequested, session: session,
            allowNearbyPresence: presence, allowNearbyRecipeShares: shares,
            sessionPhotoReviewBlocksDiscovery: reviewBlock, allowConnectByTapping: tapSwitch, lowPowerMode: lowPower,
            homeIsFrontmost: homeFront, friendsNearbyIsFrontmost: friendsFront, tapHangoutPending: pending,
            nearbySearchGaveUp: gaveUp, openShareSheets: sheets
        )
    }
}

// MARK: - ProximityRunReasonsTests

struct ProximityRunReasonsTests {

    private typealias Policy = ProximityRunPolicy

    private func reasons(_ radio: Policy.Radio, _ input: Policy.Input, setup: Bool = false) -> [Policy.StopReason] {
        Policy.explanation(of: radio, for: input, setupInProgress: setup).reasons
    }

    // MARK: Against the policy

    @Test func aRadioHasNoReasonExactlyWhenThePolicyRunsIt() {
        let rows = ProximityRunReasonsProduct.rows()
        #expect(rows.count == ProximityRunReasonsProduct.count, "the product is whole")
        let agrees = rows.allSatisfy { input in
            let verdict = Policy.verdict(for: input)
            return Policy.Radio.allCases.allSatisfy { radio in
                let explanation = Policy.explanation(of: radio, for: input, setupInProgress: false)
                return explanation.state == Policy.state(of: radio, in: verdict)
                    && explanation.reasons.isEmpty == explanation.state.isRunning
            }
        }
        #expect(agrees, "every radio's state is the verdict's, and it has reasons exactly when it is not running")
    }

    @Test func noReasonIsSaidTwiceAndAHardStopIsNamedOnlyWhenItsFactIsUp() {
        let rows = ProximityRunReasonsProduct.rows()
        let holds = rows.allSatisfy { input in
            Policy.Radio.allCases.allSatisfy { radio in
                let explanation = Policy.explanation(of: radio, for: input, setupInProgress: false)
                let reasons = explanation.reasons
                // A running radio has no reasons at all; a continued hangout runs in the background.
                if explanation.state.isRunning { return reasons.isEmpty }
                return Set(reasons).count == reasons.count
                    && reasons.contains(.ageRule) == input.belowMinimumAge
                    && reasons.contains(.privateSession) == input.duressSessionActive
                    && reasons.contains(.deleteInProgress) == input.deleteAllInProgress
                    && reasons.contains(.appNotInFront) == (input.scenePhase == .background)
                    && !reasons.contains(.setupInProgress)
            }
        }
        #expect(holds, "reasons are distinct; a stopped radio names each hard stop and the background exactly when true")
    }

    @Test func theSetupHoldReplacesTheSwitchAndNothingElse() {
        let rows = ProximityRunReasonsProduct.rows()
        let holds = rows.allSatisfy { input in
            Policy.Radio.allCases.allSatisfy { radio in
                let plain = Policy.explanation(of: radio, for: input, setupInProgress: false).reasons
                let held = Policy.explanation(of: radio, for: input, setupInProgress: true).reasons
                let listensBehindSetup = radio == .tapRendezvous || radio == .recipeShare
                let expected = listensBehindSetup ? plain.map { $0 == .switchOff ? .setupInProgress : $0 } : plain
                return held == expected
            }
        }
        #expect(holds, "with setup up, the tap and share switches read as the setup hold; presence and the hangout don't change")
    }

    // MARK: The rings, by hand

    @Test func theRingsRunOnHomeAndOnFriendsNearby() {
        #expect(reasons(.tapRendezvous, ProximityRunReasonsProduct.home()).isEmpty, "Home in front runs the rings")
        let friends = ProximityRunReasonsProduct.home(tab: .social, homeFront: false, friendsFront: true)
        #expect(reasons(.tapRendezvous, friends).isEmpty, "Friends nearby in front runs the rings")
    }

    @Test func aHeldHangoutIsTheRingsOnlyReason() {
        let held = ProximityRunReasonsProduct.home(session: .meshHeld)
        #expect(reasons(.tapRendezvous, held) == [.hangoutHeld], "a hangout held with nobody linked stops the rings")
        let linked = ProximityRunReasonsProduct.home(session: .peerCommitted)
        #expect(reasons(.tapRendezvous, linked) == [.hangoutLinked], "a hangout with somebody linked stops the rings")
    }

    @Test func eachOfTheRingsOtherConditionsIsNamedAlone() {
        typealias Home = ProximityRunReasonsProduct
        #expect(reasons(.tapRendezvous, Home.home(homeFront: false)) == [.tapPageCovered], "Settings over Home")
        #expect(reasons(.tapRendezvous, Home.home(tab: .social)) == [.tapPageCovered], "the Album's grid, not Friends nearby")
        #expect(reasons(.tapRendezvous, Home.home(tab: .food)) == [.otherTab], "the Food tab")
        #expect(reasons(.tapRendezvous, Home.home(tapSwitch: false)) == [.switchOff], "the switch off")
        #expect(reasons(.tapRendezvous, Home.home(tapSwitch: false), setup: true) == [.setupInProgress], "setup still up")
        #expect(reasons(.tapRendezvous, Home.home(lowPower: true)) == [.lowPowerMode], "Low Power Mode")
        #expect(reasons(.tapRendezvous, Home.home(pending: true)) == [.tapHandOffPending], "a tap being handed off")
        #expect(reasons(.tapRendezvous, Home.home(phase: .background)) == [.appNotInFront], "the background")
        #expect(reasons(.tapRendezvous, Home.home(duress: true)) == [.privateSession], "a decoy session")
        #expect(reasons(.tapRendezvous, Home.home(belowAge: true)) == [.ageRule], "the age ruling")
        #expect(reasons(.tapRendezvous, Home.home(wipe: true)) == [.deleteInProgress], "a delete in progress")
    }

    @Test func severalReasonsComeInThePolicysOrder() {
        let input = ProximityRunReasonsProduct.home(
            phase: .background, tab: .move, session: .meshHeld, tapSwitch: false, lowPower: true)
        #expect(reasons(.tapRendezvous, input) == [.appNotInFront, .switchOff, .lowPowerMode, .otherTab, .hangoutHeld],
                "every failing condition is listed, scene first")
    }

    // MARK: The other radios, by hand

    /// Recipes and workouts are one radio since 2026-12-17, so there is one share listener to explain, and a
    /// sheet open on either lane leaves it nothing to name.
    @Test func aShareListenerNamesItsSwitchAndItsTabUnlessItsSheetIsOpen() {
        typealias Home = ProximityRunReasonsProduct
        #expect(reasons(.recipeShare, Home.home()).isEmpty, "Home receives shares")
        #expect(reasons(.recipeShare, Home.home(tab: .move, homeFront: false)).isEmpty, "Move receives shares")
        #expect(reasons(.recipeShare, Home.home(tab: .social)) == [.otherTab], "the Friends tab receives none")
        #expect(reasons(.recipeShare, Home.home(tab: .personal)) == [.otherTab], "the Private tab receives none")
        #expect(reasons(.recipeShare, Home.home(shares: false)) == [.switchOff], "the switch off")
        #expect(reasons(.recipeShare, Home.home(shares: false), setup: true) == [.setupInProgress], "setup still up")
        #expect(reasons(.recipeShare, Home.home(tab: .social, shares: false)) == [.switchOff, .otherTab], "both, with no sheet")
        let sheet = Home.home(tab: .social, shares: false, sheets: [.workout])
        #expect(reasons(.recipeShare, sheet).isEmpty, "an open workout share sheet runs the share radio anywhere")
        #expect(reasons(.recipeShare, Home.home(tab: .social, shares: false, sheets: [.recipe])).isEmpty,
                "and so does a recipe's")
        #expect(reasons(.recipeShare, Home.home(session: .meshHeld)) == [.hangoutHeld], "a held hangout rests the listener")
        #expect(reasons(.recipeShare, Home.home(session: .peerCommitted)) == [.hangoutLinked], "and so does a linked one")
        #expect(reasons(.recipeShare, Home.home(session: .peerCommitted, sheets: [.recipe])).isEmpty,
                "an open sheet runs the radio in a hangout too")
        #expect(reasons(.recipeShare, Home.home(session: .peerCommitted, sheets: [.workout])).isEmpty,
                "whichever lane the sheet is on")
    }

    @Test func presenceNamesItsSwitchAndTheHangoutSearchNamesItsOwnThree() {
        typealias Home = ProximityRunReasonsProduct
        #expect(reasons(.presence, Home.home(presence: false)) == [.switchOff], "presence off")
        #expect(reasons(.presence, Home.home(tab: .personal)).isEmpty, "presence runs on every tab")
        #expect(reasons(.presence, Home.home(session: .peerCommitted)) == [.hangoutLinked], "and rests in a hangout")
        #expect(reasons(.discovery, Home.home()) == [.otherTab], "the search runs on Friends")
        #expect(reasons(.discovery, Home.home(tab: .social)).isEmpty, "and does run there")
        #expect(reasons(.discovery, Home.home(tab: .social, gaveUp: true)) == [.searchGaveUp], "a search that gave up")
        #expect(reasons(.discovery, Home.home(tab: .social, reviewBlock: true)) == [.photoReviewWaiting], "photos waiting")
        #expect(reasons(.discovery, Home.home(reviewBlock: true)) == [.otherTab], "the block is no reason where nothing would run")
        #expect(reasons(.discovery, Home.home(phase: .background)) == [.appNotInFront], "the background")
        #expect(reasons(.mesh, Home.home()).isEmpty, "the hangout's links are kept up in front")
        #expect(reasons(.mesh, Home.home(phase: .background)) == [.appNotInFront], "and held in the background")
    }
}

// MARK: - NearbyCheckRecorderTests

@MainActor
struct NearbyCheckRecorderTests {

    private static let epoch = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func theLastRunOnHomeIsKeptAfterSettingsCoversIt() {
        let recorder = NearbyCheckRecorder(now: Self.epoch)
        let onHome = ProximityRunReasonsProduct.home(session: .meshHeld)
        recorder.record(input: onHome, setupInProgress: false, tapListeningBefore: false, tapListeningAfter: false,
                        at: Self.epoch)
        #expect(recorder.lastOnTapPage?.input == onHome, "a run with Home in front is kept, whatever stopped the radio")
        #expect(recorder.tapListeningWhenLeft == nil, "nothing is said about leaving while Home is in front")
        let covered = ProximityRunReasonsProduct.home(session: .meshHeld, homeFront: false)
        recorder.record(input: covered, setupInProgress: false, tapListeningBefore: true, tapListeningAfter: false,
                        at: Self.epoch.addingTimeInterval(5))
        #expect(recorder.lastOnTapPage?.input == onHome, "Settings opening keeps the run from Home")
        #expect(recorder.latest?.input == covered, "and the latest run is the covered one")
        #expect(recorder.tapListeningWhenLeft == true, "the radio's state on leaving is the one before that run's actions")
        recorder.record(input: covered, setupInProgress: false, tapListeningBefore: false, tapListeningAfter: false,
                        at: Self.epoch.addingTimeInterval(6))
        #expect(recorder.tapListeningWhenLeft == true, "a later covered run does not overwrite it")
    }

    @Test func aBackgroundOrOtherTabRunIsNotATapPageRun() {
        #expect(NearbyCheckRecorder.hasTapPageInFront(ProximityRunReasonsProduct.home()), "Home in front")
        #expect(NearbyCheckRecorder.hasTapPageInFront(ProximityRunReasonsProduct.home(tapSwitch: false, lowPower: true)),
                "Home in front with the radio stopped for other reasons")
        #expect(!NearbyCheckRecorder.hasTapPageInFront(ProximityRunReasonsProduct.home(phase: .background)), "the background")
        #expect(!NearbyCheckRecorder.hasTapPageInFront(ProximityRunReasonsProduct.home(tab: .food)), "the Food tab")
        #expect(!NearbyCheckRecorder.hasTapPageInFront(ProximityRunReasonsProduct.home(homeFront: false)), "Home covered")
    }

    @Test func theRecorderCountsAuditEventsAndClears() {
        let recorder = NearbyCheckRecorder(now: Self.epoch)
        let before = recorder.currentCounts.total(.searchFailures)
        FernletAuditLog.log("pair.quic.browserFailed", context: ["busy": "false"])
        #expect(recorder.currentCounts.total(.searchFailures) > before, "an audit event reaches the recorder's counts")
        recorder.noteRingsShown()
        recorder.clearCounts(now: Self.epoch.addingTimeInterval(60))
        #expect(recorder.currentCounts == NearbyCheckCounts(), "clearing empties the counts")
        #expect(recorder.ringsShown == 0, "and the rings' count")
        #expect(recorder.countingSince == Self.epoch.addingTimeInterval(60), "and restarts the clock")
    }
}

// MARK: - NearbyCheckCountsTests

struct NearbyCheckCountsTests {

    private static let epoch = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func eventsAreCountedByNameAndASightingOnlyWhenItIsAnotherPhones() {
        var counts = NearbyCheckCounts()
        counts.count("pair.quic.sighted", context: ["peer": "p-1", "recipe": "true"], at: Self.epoch)
        counts.count("pair.quic.sighted", context: ["peer": "p-2", "recipe": "false"], at: Self.epoch)
        counts.count("pair.quic.connected", context: ["tunnels": "1", "interface": "wifi"], at: Self.epoch)
        counts.count("pair.quic.pendingBooked", context: [:], at: Self.epoch)
        counts.count("presence.quic.sighted", context: [:], at: Self.epoch)
        counts.count("mesh.quic.sessionIDRotated", context: [:], at: Self.epoch)
        counts.count("pair.quic.advertised", context: ["name": "fn-3f9a22c1d07b", "certificate": "0011223344556677"], at: Self.epoch)
        #expect(counts.total(.advertised) == 1, "a radio going on the air is counted")
        #expect(counts.lastErrorEvent == nil, "and its name and certificate label are not kept")
        #expect(counts.total(.phonesSighted) == 1, "this phone's own other radio on the shared row is not another phone")
        #expect(counts.total(.linksOpened) == 1, "a link is counted")
        #expect(counts.total(.incomingConnections) == 1, "a connection in is counted")
        #expect(counts.total(.friendsSighted) == 1, "a presence sighting is counted")
        #expect(counts.totals.values.reduce(0, +) == 5, "an event the page does not name is not counted")
        #expect(counts.lastErrorEvent == nil, "none of those is an error")
    }

    @Test func everyAreasRadioAndRangingErrorsAreCounted() {
        var counts = NearbyCheckCounts()
        counts.count("tapConnect.radioDidNotStart", context: ["error": "-65555: NoAuth"], at: Self.epoch)
        counts.count("workoutShare.radioFailed", context: ["error": "POSIXErrorCode(rawValue: 48): Address already in use"],
                     at: Self.epoch)
        counts.count("recipeShare.identity.provisionFailed", context: [:], at: Self.epoch)
        counts.count("tapConnect.ranging.didNotStart", context: ["error": "unsupportedPlatform"], at: Self.epoch)
        #expect(counts.total(.radioErrors) == 3, "a radio that did not start, failed, or was refused its identity")
        #expect(counts.total(.rangingFailures) == 1, "ranging that did not start")
        #expect(counts.lastErrorEvent == "tapConnect.ranging.didNotStart", "the last error's event name is kept")
        #expect(counts.lastErrorText == "unsupportedPlatform", "with its text when the text names nobody")
        #expect(counts.lastErrorAt == Self.epoch, "and its time")
    }

    @Test func aRecordIOSTookOffTheAirIsCountedAndIsNotAnError() {
        var counts = NearbyCheckCounts()
        counts.count("pair.quic.registrationWithdrawn", context: [:], at: Self.epoch)
        #expect(counts.total(.advertisingWithdrawn) == 1, "it is counted")
        #expect(counts.lastErrorEvent == nil && counts.lastErrorAt == nil, "and is not the last error: the radio comes back by design")
        #expect(!NearbyCheckCounts.isError(.advertisingWithdrawn) && NearbyCheckCounts.isError(.searchFailures),
                "a search that failed still is")
    }

    @Test func anErrorsTextIsDroppedWhenItCouldHoldAnIdentifier() {
        var counts = NearbyCheckCounts()
        counts.count("pair.quic.dialRefused", context: ["peer": "p-3f9a22c1", "reason": "noBrowsedEndpoint"], at: Self.epoch)
        #expect(counts.lastErrorText == "noBrowsedEndpoint", "a refusal's reason token is shown, its peer label never")
        counts.count("tapConnect.radioFailed", context: ["error": "listener fn-3f9a22c1d07b failed"], at: Self.epoch)
        #expect(counts.lastErrorEvent == "tapConnect.radioFailed", "the event name is still kept")
        #expect(counts.lastErrorText == nil, "text holding a radio name is not")
    }

    @Test func theTextRuleLetsSystemErrorsThroughAndStopsIdentifierShapes() {
        #expect(NearbyCheckErrorText.safe("-65555: NoAuth") == "-65555: NoAuth", "a DNS-SD error")
        #expect(NearbyCheckErrorText.safe(" POSIXErrorCode(rawValue: 50): Network is down ") == "POSIXErrorCode(rawValue: 50): Network is down",
                "a POSIX error, trimmed")
        #expect(NearbyCheckErrorText.safe("peer 3f9a22c1d07b44e2") == nil, "a hexadecimal run")
        #expect(NearbyCheckErrorText.safe("session 1234567890") == nil, "a long number")
        #expect(NearbyCheckErrorText.safe("name QWxhZGRpbjpvcGVuIHNlc2FtZQhello") == nil, "a long run of letters")
        #expect(NearbyCheckErrorText.safe("fn-a1b2c3d4") == nil, "a short radio name: letters and digits mixed, eight long")
        #expect(NearbyCheckErrorText.safe("code 48, port 5353") == "code 48, port 5353", "short numbers pass")
        #expect(NearbyCheckErrorText.safe(String(repeating: "word ", count: 40)) == nil, "over the length limit")
        #expect(NearbyCheckErrorText.safe("  ") == nil, "nothing to show")
    }

    // MARK: Steps (ProximityKit 0.3.1)

    @Test func aRadioComingUpIsCountedStepByStepForThatRadioOnly() {
        var counts = NearbyCheckCounts()
        let tap = ["radio": "tapConnect"]
        counts.count("pair.quic.advertised", context: ["name": "fn-3f9a22c1d07b", "certificate": "0011223344556677", "radio": "tapConnect"],
                     at: Self.epoch)
        counts.count("pair.quic.listenerWaiting", context: ["radio": "tapConnect", "error": "POSIXErrorCode(rawValue: 50): Network is down"],
                     at: Self.epoch)
        #expect(counts.total(.listenerCreated, for: .tapConnect) == 1, "a listener that was built is counted as created")
        #expect(counts.total(.listenerReady, for: .tapConnect) == 0 && counts.total(.registered, for: .tapConnect) == 0,
                "and not as ready or on the air: Wi-Fi off stops here")
        #expect(counts.lastWaitText[.tapConnect]?[.listenerWaiting] == "POSIXErrorCode(rawValue: 50): Network is down",
                "the wait keeps what iOS said")
        #expect(counts.lastErrorEvent == "pair.quic.listenerWaiting", "and is the last error")

        for event in ["listenerReady", "registered", "browserStarted", "browserReady", "dialStarted"] {
            counts.count("pair.quic.\(event)", context: tap, at: Self.epoch)
        }
        counts.count("pair.quic.browserWaiting", context: ["radio": "recipeShare", "error": "-65570: PolicyDenied"], at: Self.epoch)
        counts.count("pair.quic.sighted", context: ["peer": "p-1", "recipe": "true", "radio": "tapConnect"], at: Self.epoch)
        counts.count("pair.quic.sighted", context: ["peer": "p-2", "recipe": "false", "radio": "tapConnect"], at: Self.epoch)
        counts.count("pair.quic.connected", context: ["tunnels": "1", "interface": "wifi", "radio": "tapConnect"], at: Self.epoch)
        counts.count("pair.quic.helloRefused", context: ["connection": "p-9", "reason": "ownerRefused", "pending": "1", "radio": "recipeShare"],
                     at: Self.epoch)
        let expected: [NearbyCheckCounts.Step: Int] = [
            .listenerCreated: 1, .listenerWaiting: 1, .listenerReady: 1, .registered: 1, .searchStarted: 1, .searchReady: 1,
            .dialStarted: 1, .phoneHeard: 1, .linkOpened: 1
        ]
        #expect(counts.steps[.tapConnect] == expected, "each step once, a sighting only when it is another phone's: \(counts.steps)")
        #expect(counts.steps[.recipeShare] == [.searchWaiting: 1, .incomingRefused: 1],
                "each radio's own lines only")
        #expect(counts.lastWaitText[.recipeShare]?[.searchWaiting] == "-65570: PolicyDenied")
        #expect(counts.total(.advertised) == 1 && counts.total(.linksOpened) == 1 && counts.total(.incomingRefused) == 1,
                "the counts for the radios together still count them")

        var older = NearbyCheckCounts()
        older.count("pair.quic.advertised", context: ["name": "fn-3f9a22c1d07b"], at: Self.epoch)
        older.count("pair.quic.listenerReady", context: ["radio": "somethingElse"], at: Self.epoch)
        #expect(older.steps.isEmpty && older.total(.advertised) == 1, "a line that names no radio the page knows is no step")
    }

    @Test func aLinkIsCountedStepByStepWithItsReasonsAndNeverItsPeer() {
        var counts = NearbyCheckCounts()
        let lines: [(String, [String: String])] = [
            ("tapConnect.dial.failed", [:]), ("tapConnect.dial.timedOut", [:]),
            ("tapConnect.dialer.refused", ["reason": "cooling"]), ("tapConnect.dialer.refused", ["reason": "cooling"]),
            ("tapConnect.dialer.refused", ["reason": "linkUp"]), ("tapConnect.dialer.refused", ["reason": "fn-3f9a22c1d07b"]),
            ("tapConnect.link.opened", ["role": "dialed"]), ("tapConnect.link.opened", ["role": "accepted"]),
            ("tapConnect.ranging.tokenReady", [:]), ("tapConnect.ranging.tokenSent", [:]),
            ("tapConnect.ranging.peerTokenReceived", [:]), ("tapConnect.ranging.started", ["hardware": "true"]),
            ("tapConnect.ranging.started", ["hardware": "false"]), ("tapConnect.ranging.unsupported", [:]),
            ("tapConnect.ranging.noDistanceYet", ["seconds": "2"]),
            ("tapConnect.ranging.firstDistance", ["close": "true", "seconds": "4"]),
            ("tapConnect.ranging.suspended", [:]), ("tapConnect.ranging.resumed", [:]),
            ("tapConnect.ranging.peerRemoved", ["reason": "timedOut", "measured": "true", "seconds": "6"]),
            ("tapConnect.ranging.peerRemoved", ["reason": "timedOut", "measured": "true", "seconds": "9"]),
            ("tapConnect.ranging.peerRemoved", ["reason": "fn-3f9a22c1d07b"]),
            ("tapConnect.link.ended", ["reason": "idle", "measured": "false", "close": "false", "tapped": "false", "seconds": "30"]),
            ("tapConnect.link.ended", ["reason": "idle", "measured": "true", "close": "false", "tapped": "false", "seconds": "31"]),
            ("tapConnect.link.ended", ["reason": "disconnected", "measured": "true", "close": "true", "tapped": "false", "seconds": "9"])
        ]
        for (event, context) in lines { counts.count(event, context: context, at: Self.epoch) }
        let tap = counts.steps[.tapConnect] ?? [:]
        let once: [NearbyCheckCounts.Step] = [
            .dialFailed, .dialTimedOut, .linkDialed, .linkAccepted, .tokenReady, .tokenSent, .peerTokenReceived,
            .rangingStarted, .rangingUnsupported, .noDistanceYet, .firstDistance, .rangingSuspended, .rangingResumed,
            .endedUnmeasured, .endedMeasuredFar, .endedAfterClose
        ]
        #expect(once.allSatisfy { tap[$0] == 1 }, "each step once; a provider that measures nothing did not start measuring: \(tap)")
        #expect(tap[.dialerRefused] == 4, "every call turned away is counted")
        #expect(counts.reasonLines(for: .dialerRefused) == ["cooling 2", "linkUp 1"],
                "by ProximityKit's own tokens, most often first; text that is not one of them is never kept")
        #expect(counts.reasonLines(for: .linkEnded) == ["idle 2", "disconnected 1"])
        #expect(tap[.peerDropped] == 3 && counts.reasonLines(for: .peerDropped) == ["timedOut 2"],
                "why iOS dropped the other phone, by ProximityKit's own tokens only")
        #expect(counts.lastFirstDistanceSeconds == 4, "how long the first distance took")
        #expect(counts.lastErrorEvent == nil, "none of those is a fault")

        counts.count("tapConnect.ranging.tokenFailed", context: ["error": "tokenUnavailable"], at: Self.epoch)
        #expect(counts.lastErrorEvent == "tapConnect.ranging.tokenFailed" && counts.lastErrorText == "tokenUnavailable")
        counts.count("tapConnect.ranging.invalidated", context: ["error": "The user did not allow it."], at: Self.epoch)
        #expect(counts.total(.rangingInvalidated, for: .tapConnect) == 1 && counts.lastErrorText == "The user did not allow it.")
        counts.count("tapConnect.link.ended", context: ["reason": "refused", "detail": "out-of-order message", "measured": "false"],
                     at: Self.epoch)
        #expect(counts.lastErrorEvent == "tapConnect.link.ended" && counts.lastErrorText == "out-of-order message",
                "a link whose protocol broke is a fault, with the rule that broke")
        // ProximityKit 0.4.0's: a link that stopped measuring ends early, and says so.
        for reason in ["measuringEnded", "peerStoppedMeasuring", "silent"] {
            counts.count("tapConnect.link.ended", context: ["reason": reason, "measured": "true", "close": "true"], at: Self.epoch)
            #expect(counts.reasonLines(for: .linkEnded).contains("\(reason) 1"))
        }
        #expect(counts.total(.rangingFailures) == 0, "the older count is untouched by the new lines")
    }

    @Test func everyStepIsListedOnceAndHasWordsOfItsOwn() {
        let listed = NearbyCheckCounts.Step.radioSteps + NearbyCheckCounts.Step.linkSteps
        #expect(listed.count == NearbyCheckCounts.Step.allCases.count && Set(listed) == Set(NearbyCheckCounts.Step.allCases),
                "the page's two lists hold every step once")
        let names = NearbyCheckCounts.Step.allCases.map { AddressedCopy.plain(NearbyCheckCopy.name(of: $0)) }
        #expect(Set(names).count == names.count, "each step has a name of its own")
        #expect(NearbyCheckCounts.Radio.allCases.map(\.rawValue) == ["tapConnect", "recipeShare"],
                "the radios are the pair profiles' audit areas")
        #expect(Set(NearbyCheckCounts.Radio.allCases.map(NearbyCheckCopy.policyRadio)).count == 2)
        #expect(!AddressedCopy.plain(NearbyCheckCopy.name(of: .advertised)).contains("on the air")
                    || AddressedCopy.plain(NearbyCheckCopy.name(of: .advertised)).contains("not yet"),
                "a listener that was only created is not said to be on the air")
    }

    @MainActor @Test func theRingsAreCountedEveryTimeTheyComeUpThoughOnlyANewAppearanceIsAnnounced() {
        let cue = TapToConnectHomeCue()
        #expect(cue.update(closeness: 0.5, isFrontmost: true, at: Self.epoch), "the first appearance is new")
        #expect(!cue.update(closeness: 0.6, isFrontmost: true, at: Self.epoch.addingTimeInterval(1)), "still up")
        #expect(cue.appearances == 1)
        _ = cue.update(closeness: nil, isFrontmost: true, at: Self.epoch.addingTimeInterval(2))
        #expect(!cue.update(closeness: 0.4, isFrontmost: true, at: Self.epoch.addingTimeInterval(5)),
                "back within ten seconds: not announced again")
        #expect(cue.appearances == 2, "and still counted")
        _ = cue.update(closeness: 0.4, isFrontmost: false, at: Self.epoch.addingTimeInterval(6))
        #expect(!cue.isRinging && cue.appearances == 2, "rings behind another page do not show")
    }

    @Test func everyCountAndEveryReasonHasWordsForEveryRadio() {
        let names = NearbyCheckCounts.Kind.allCases.map { AddressedCopy.plain(NearbyCheckCopy.name(of: $0)) }
        #expect(Set(names).count == NearbyCheckCounts.Kind.allCases.count, "each count has a name of its own")
        let worded = ProximityRunPolicy.Radio.allCases.allSatisfy { radio in
            ProximityRunPolicy.StopReason.allCases.allSatisfy { !AddressedCopy.plain(NearbyCheckCopy.reason($0, for: radio)).isEmpty }
        }
        #expect(worded, "every reason is worded for every radio")
    }
}

// MARK: - NearbyCheckSettingsTests

struct NearbyCheckSettingsTests {

    @Test func searchFindsThePageInEveryBuildAndEverySession() {
        let found = SettingsSearchIndex.results(for: "nearby check", languages: .englishOnly, met: [])
        #expect(found.contains { $0.route == .nearbyCheck }, "search lists the page with no requirement met: a decoy session lists it too")
        let rings = SettingsSearchIndex.results(for: "rings", languages: .englishOnly, met: [])
        #expect(rings.contains { $0.route == .nearbyCheck }, "the word on Home finds it too")
        let entries = SettingsSearchIndex.entries.filter { $0.route == .nearbyCheck }
        let ungated = entries.allSatisfy { $0.requirement == nil }
        #expect(!entries.isEmpty && ungated, "no requirement hides the page")
    }
}
