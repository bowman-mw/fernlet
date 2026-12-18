// ProximityRunReasons.swift
// Fernlet
//
// Why a radio is not running, in the run policy's own terms (the Nearby check page, 2026-12-17).
//
// `ProximityRunPolicy.verdict(for:)` says WHAT each radio must do; a Release build had no way to say
// WHY, so two people whose phones would not meet could only guess. This file is the policy's second
// pure function: from the same `Input` (and the one fact the store folds into it before the policy
// sees it, the setup hold) to the list of things standing between a radio and running. It decides
// nothing: the state it reports is `verdict(for:)`'s own, and `ProximityRunReasonsTests` holds the
// two together over the whole input product (a radio has no reason exactly when it runs).

import Foundation
import FernletDomainModel
import FernletSocial

nonisolated extension ProximityRunPolicy {

    // MARK: Radio

    /// The radios the Nearby check page reads out, named as ``Verdict`` names them.
    nonisolated enum Radio: Equatable, Hashable, Sendable, CaseIterable {
        /// ``Verdict/tapRendezvous``: the rings on Home and Friends nearby.
        case tapRendezvous
        /// ``Verdict/workoutShare``: the listener a nearby workout share arrives on.
        case workoutShare
        /// ``Verdict/recipeShare``: the listener a nearby recipe share arrives on.
        case recipeShare
        /// ``Verdict/presence``: friends seeing each other nearby, and hearts.
        case presence
        /// ``Verdict/discovery``: the hangout search.
        case discovery
        /// ``Verdict/mesh``: the hangout's own links.
        case mesh
    }

    // MARK: StopReason

    /// One thing standing between a radio and running. A token, never display copy: the page words each.
    nonisolated enum StopReason: Equatable, Hashable, Sendable, CaseIterable {
        /// A hard stop: the system ruled this account below the minimum age, or a guardian limits communication.
        case ageRule
        /// A hard stop: ``Input/duressSessionActive``.
        case privateSession
        /// A hard stop: a delete-everything is running.
        case deleteInProgress
        /// The scene is in the background.
        case appNotInFront
        /// First-run setup, or the wait for it to be decided, is still up (`FernletStore.onboardingInProgress`).
        case setupInProgress
        /// The radio's own switch is off in Settings.
        case switchOff
        /// Low Power Mode is on.
        case lowPowerMode
        /// The selected tab is not one this radio runs on.
        case otherTab
        /// Home or Friends is the selected tab, but its tap page is not the front page: a sheet, a panel, another
        /// page of the Album or Settings is over it.
        case tapPageCovered
        /// A hangout is held with nobody linked (``ProximitySessionPresence/meshHeld``): the tap, share and presence radios wait for it to end.
        case hangoutHeld
        /// A hangout is up with somebody linked (``ProximitySessionPresence/peerCommitted``).
        case hangoutLinked
        /// A tap both people said yes to is being handed to the hangout search.
        case tapHandOffPending
        /// The Friends search found nobody for five minutes and stopped, until "Look again".
        case searchGaveUp
        /// An ended hangout's photos are waiting for the person's choice.
        case photoReviewWaiting
    }

    // MARK: Explanation

    /// What one radio must do, and why it is not running when it is not.
    nonisolated struct Explanation: Equatable, Sendable {
        /// The policy's own verdict for the radio.
        let state: ProximityRunState
        /// Everything standing between the radio and running, in the order the policy checks; empty exactly when
        /// ``state`` is running.
        let reasons: [StopReason]
    }

    // MARK: The function

    /// The policy's verdict for `radio`, read off ``Verdict``.
    static func state(of radio: Radio, in verdict: Verdict) -> ProximityRunState {
        switch radio {
        case .tapRendezvous: verdict.tapRendezvous
        case .workoutShare: verdict.workoutShare
        case .recipeShare: verdict.recipeShare
        case .presence: verdict.presence
        case .discovery: verdict.discovery
        case .mesh: verdict.mesh
        }
    }

    /// Why `radio` is or is not running under `input`.
    ///
    /// - Parameters:
    ///   - radio: The radio asked about.
    ///   - input: The input the policy decided over.
    ///   - setupInProgress: `FernletStore.onboardingInProgress` when `input` was sampled. The store folds it into
    ///     the tap and share switches before the policy sees them, so with it up a switch that reads off is
    ///     reported as the setup hold; the switch's own state shows once setup is done.
    /// - Returns: The policy's state for the radio and every reason it is not running.
    static func explanation(of radio: Radio, for input: Input, setupInProgress: Bool) -> Explanation {
        let state = state(of: radio, in: verdict(for: input))
        guard !state.isRunning else { return Explanation(state: state, reasons: []) }
        var reasons = sceneReasons(input)
        switch radio {
        case .tapRendezvous: reasons += tapReasons(input, setupInProgress: setupInProgress)
        case .workoutShare: reasons += shareReasons(input, lane: .workout, setupInProgress: setupInProgress)
        case .recipeShare: reasons += shareReasons(input, lane: .recipe, setupInProgress: setupInProgress)
        case .presence: reasons += (input.allowNearbyPresence ? [] : [.switchOff]) + hangoutReasons(input)
        case .discovery: reasons += discoveryReasons(input, stopped: !reasons.isEmpty)
        case .mesh: break
        }
        return Explanation(state: state, reasons: reasons)
    }

    /// The hard stops in force and the background: what stops every radio alike.
    private static func sceneReasons(_ input: Input) -> [StopReason] {
        var reasons: [StopReason] = []
        if input.belowMinimumAge { reasons.append(.ageRule) }
        if input.duressSessionActive { reasons.append(.privateSession) }
        if input.deleteAllInProgress { reasons.append(.deleteInProgress) }
        if !isForeground(input) { reasons.append(.appNotInFront) }
        return reasons
    }

    /// The tap rendezvous's own conditions, each on its own: the switch, Low Power Mode, the page, the hangout.
    private static func tapReasons(_ input: Input, setupInProgress: Bool) -> [StopReason] {
        var reasons: [StopReason] = []
        if !input.allowConnectByTapping { reasons.append(setupInProgress ? .setupInProgress : .switchOff) }
        if input.lowPowerMode { reasons.append(.lowPowerMode) }
        switch input.selectedTab {
        case .home: if !input.homeIsFrontmost { reasons.append(.tapPageCovered) }
        case .social: if !input.friendsNearbyIsFrontmost { reasons.append(.tapPageCovered) }
        case .food, .move, .personal: reasons.append(.otherTab)
        }
        reasons += hangoutReasons(input)
        if input.tapHangoutPending { reasons.append(.tapHandOffPending) }
        return reasons
    }

    /// The hangout that keeps the rings, the share listeners and presence down, if one is up.
    private static func hangoutReasons(_ input: Input) -> [StopReason] {
        switch input.session {
        case .absent: []
        case .meshHeld: [.hangoutHeld]
        case .peerCommitted: [.hangoutLinked]
        }
    }

    /// A share listener's own conditions. An open share sheet on the lane needs neither the switch nor the tab.
    private static func shareReasons(_ input: Input, lane: ProximityShareLane, setupInProgress: Bool) -> [StopReason] {
        guard !input.openShareSheets.contains(lane) else { return [] }
        var reasons: [StopReason] = []
        if !input.allowNearbyRecipeShares { reasons.append(setupInProgress ? .setupInProgress : .switchOff) }
        switch input.selectedTab {
        case .home, .food, .move: break
        case .social, .personal: reasons.append(.otherTab)
        }
        return reasons + hangoutReasons(input)
    }

    /// Why the hangout search is down in a foreground scene with no hard stop: the photo review, a search that
    /// gave up, or a tab that is not Friends. Nothing when the scene or a hard stop already stops it.
    private static func discoveryReasons(_ input: Input, stopped: Bool) -> [StopReason] {
        guard !stopped else { return [] }
        // The policy's own rule for the search before the review's block: running there and not here means the
        // block is what lowered it.
        if input.sessionPhotoReviewBlocksDiscovery,
           unblockedDiscoveryState(input, foreground: true, hardStop: false).isRunning {
            return [.photoReviewWaiting]
        }
        switch input.selectedTab {
        case .social: return [.searchGaveUp]
        case .home, .food, .move, .personal: return [.otherTab]
        }
    }
}
