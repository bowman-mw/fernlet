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

    @Test func searchFindsThePageInEveryBuildAndNeverInADecoy() {
        let found = SettingsSearchIndex.results(for: "nearby check", languages: .englishOnly, met: [.nearbyCheck])
        #expect(found.contains { $0.route == .nearbyCheck }, "search lists the page where no decoy session is on")
        let decoy = SettingsSearchIndex.results(for: "nearby check", languages: .englishOnly, met: [])
        #expect(!decoy.contains { $0.route == .nearbyCheck }, "and never without that requirement")
        let rings = SettingsSearchIndex.results(for: "rings", languages: .englishOnly, met: [.nearbyCheck])
        #expect(rings.contains { $0.route == .nearbyCheck }, "the word on Home finds it too")
    }
}
