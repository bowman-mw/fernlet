// NearbyCheckRecorder.swift
// Fernlet
//
// What the Nearby check page reads (2026-12-17): the run policy's last inputs, the last ones sampled
// while Home or Friends nearby was in front, and counts of what the radios reported. Memory only,
// in every build, and with no identifier in it: an event's NAME is counted and its context is never
// kept, except a start or radio error's own text once `NearbyCheckErrorText` finds no identifier in it.
//
// Why "the last time Home was in front": the tap radio runs only with Home or Friends nearby as the
// front page, and Settings covers both. So the page can never watch that radio live; it shows what
// the policy decided the last time it could have run, and whether the radio was still up on leaving.

import Foundation
import Observation
import os
import FernletFoundation

// MARK: - NearbyCheckErrorText

/// Decides whether an error's text may be shown on the Nearby check page.
nonisolated enum NearbyCheckErrorText {

    /// The longest text shown.
    static let maxLength = 160

    /// `text`, or `nil` when it could hold an identifier: over ``maxLength``, a run of letters and digits mixed
    /// that is 8 or longer (a key, a fingerprint, a session id, an instance name), a run of digits over 7, or a
    /// run of letters over 24. System error text ("POSIXErrorCode(rawValue: 48): Address already in use",
    /// "-65555: NoAuth") passes.
    static func safe(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxLength else { return nil }
        // R2: bounded by `maxLength` characters.
        for run in trimmed.split(whereSeparator: { !($0.isLetter || $0.isNumber) }) {
            let digits = run.filter(\.isNumber).count
            if digits == run.count {
                if run.count > 7 { return nil }
            } else if digits > 0 {
                if run.count >= 8 { return nil }
            } else if run.count > 24 {
                return nil
            }
        }
        return trimmed
    }
}

// MARK: - NearbyCheckCounts

/// What the radios reported since the counts were last cleared: how many of each, never who.
nonisolated struct NearbyCheckCounts: Equatable, Sendable {

    /// One thing counted.
    nonisolated enum Kind: Hashable, Sendable, CaseIterable {
        /// A tap or share radio's listener came up and put its record on the air (`pair.quic.advertised`).
        case advertised
        /// A radio's record was taken off the air by the system (`pair.quic.registrationWithdrawn`).
        case advertisingWithdrawn
        /// Another phone's matching radio was heard (`pair.quic.sighted` whose record is this radio's own kind).
        case phonesSighted
        /// A friend's presence radio was heard (`presence.quic.sighted`).
        case friendsSighted
        /// Another phone connected in (`pair.quic.pendingBooked`).
        case incomingConnections
        /// A link came up (`pair.quic.connected`).
        case linksOpened
        /// A dial out was refused before it left (`pair.quic.dialRefused`).
        case dialsRefused
        /// An incoming connection was refused (`pair.quic.helloRefused`).
        case incomingRefused
        /// The search for phones failed (`pair.quic.browserFailed`).
        case searchFailures
        /// A radio could not start or failed (`<area>.radioDidNotStart`, `<area>.radioFailed`, and a radio refused
        /// for its identity or profile).
        case radioErrors
        /// Ultra Wideband ranging could not start on a link (`<area>.ranging.didNotStart`).
        case rangingFailures
    }

    /// How many of each kind.
    var totals: [Kind: Int] = [:]
    /// The last error's event name: a frozen token such as `tapConnect.radioFailed`.
    var lastErrorEvent: String?
    /// The last error's own text, when ``NearbyCheckErrorText`` let it through.
    var lastErrorText: String?
    /// When the last error was reported.
    var lastErrorAt: Date?

    /// The count for `kind`.
    func total(_ kind: Kind) -> Int { totals[kind, default: 0] }

    /// What an audit event counts as, or `nil` for an event the page does not count.
    ///
    /// - Parameters:
    ///   - event: The event's name.
    ///   - matchesOwnKind: `pair.quic.sighted`'s `recipe` value: whether the record heard is the hearing radio's
    ///     own kind. A phone's tap radio hears its own recipe radio on the row they share, and that record is
    ///     not its kind; a matching one can only be another phone's.
    static func kind(of event: String, matchesOwnKind: Bool) -> Kind? {
        switch event {
        case "pair.quic.advertised": return .advertised
        case "pair.quic.registrationWithdrawn": return .advertisingWithdrawn
        case "pair.quic.sighted": return matchesOwnKind ? .phonesSighted : nil
        case "presence.quic.sighted": return .friendsSighted
        case "pair.quic.pendingBooked": return .incomingConnections
        case "pair.quic.connected": return .linksOpened
        case "pair.quic.dialRefused": return .dialsRefused
        case "pair.quic.helloRefused": return .incomingRefused
        case "pair.quic.browserFailed": return .searchFailures
        default: break
        }
        if event.hasSuffix(".ranging.didNotStart") { return .rangingFailures }
        let radioErrorSuffixes = [".radioDidNotStart", ".radioFailed", ".identity.provisionFailed",
                                  ".identity.namespaceMismatch", ".profile.namespaceMismatch"]
        return radioErrorSuffixes.contains { event.hasSuffix($0) } ? .radioErrors : nil
    }

    /// Whether `kind` is an error, whose event name and text are kept as the last error.
    static func isError(_ kind: Kind) -> Bool {
        switch kind {
        case .advertisingWithdrawn, .dialsRefused, .incomingRefused, .searchFailures, .radioErrors, .rangingFailures: true
        case .advertised, .phonesSighted, .friendsSighted, .incomingConnections, .linksOpened: false
        }
    }

    /// Counts one audit event. Its context is read for two things only: the sighting's own-kind flag, and an
    /// error's `error` or `reason` text, kept only when ``NearbyCheckErrorText/safe(_:)`` passes it.
    mutating func count(_ event: String, context: [String: String], at date: Date) {
        guard let kind = Self.kind(of: event, matchesOwnKind: context["recipe"] == "true") else { return }
        totals[kind, default: 0] += 1
        guard Self.isError(kind) else { return }
        lastErrorEvent = event
        lastErrorText = (context["error"] ?? context["reason"]).flatMap(NearbyCheckErrorText.safe)
        lastErrorAt = date
    }
}

// MARK: - NearbyCheckRecorder

/// The Nearby check page's memory: the policy's last sample, the last one with a tap page in front, and
/// the radios' counts. Owned by the store; nothing here is saved, synced or sent.
@MainActor
@Observable
final class NearbyCheckRecorder {

    /// One run of the policy, as the page reads it back.
    struct Sample: Equatable {
        /// What the policy decided over.
        let input: ProximityRunPolicy.Input
        /// `FernletStore.onboardingInProgress` at that run.
        let setupInProgress: Bool
        /// Whether the tap radio was up once the run's actions had been carried out.
        let tapListening: Bool
        /// When the run happened.
        let at: Date
    }

    /// The latest run.
    private(set) var latest: Sample?
    /// The latest run with Home or Friends nearby in front of a foreground app: the only runs the tap radio can
    /// be wanted in.
    private(set) var lastOnTapPage: Sample?
    /// Whether the tap radio was still up when the person left that page; `nil` while they are on it, and before
    /// they have been.
    private(set) var tapListeningWhenLeft: Bool?
    /// How many times a phone was measured close enough for the rings since the counts were cleared.
    private(set) var ringsShown = 0
    /// When the counts were last cleared (the launch, at first).
    private(set) var countingSince: Date

    @ObservationIgnored private let counts = OSAllocatedUnfairLock(initialState: NearbyCheckCounts())
    @ObservationIgnored private var captureToken: UUID?

    /// A recorder counting the audit log's events from now on.
    init(now: Date = Date()) {
        countingSince = now
        let counts = counts
        captureToken = FernletAuditLog.addCaptureHandler { event, context in
            counts.withLock { $0.count(event, context: context, at: Date()) }
        }
    }

    isolated deinit {
        if let captureToken { FernletAuditLog.removeCaptureHandler(captureToken) }
    }

    /// The counts as of now.
    var currentCounts: NearbyCheckCounts { counts.withLock { $0 } }

    /// Starts the counts over.
    func clearCounts(now: Date = Date()) {
        counts.withLock { $0 = NearbyCheckCounts() }
        ringsShown = 0
        countingSince = now
    }

    /// The rings came up: another phone was measured within reach.
    func noteRingsShown() { ringsShown += 1 }

    /// Keeps one run of the policy (`FernletStore.runProximityPolicy`).
    ///
    /// - Parameters:
    ///   - input: The input the radios were decided over.
    ///   - setupInProgress: Whether first-run setup was still up.
    ///   - tapListeningBefore: Whether the tap radio was up before this run's actions.
    ///   - tapListeningAfter: Whether it was up after them.
    ///   - date: When the run happened.
    func record(
        input: ProximityRunPolicy.Input, setupInProgress: Bool,
        tapListeningBefore: Bool, tapListeningAfter: Bool, at date: Date
    ) {
        let sample = Sample(input: input, setupInProgress: setupInProgress, tapListening: tapListeningAfter, at: date)
        if Self.hasTapPageInFront(input) {
            lastOnTapPage = sample
            tapListeningWhenLeft = nil
        } else if let latest, Self.hasTapPageInFront(latest.input) {
            tapListeningWhenLeft = tapListeningBefore
        }
        latest = sample
    }

    /// Whether `input` has Home or Friends nearby as the front page of a foreground app, by the policy's own
    /// reasons: none of the three that say otherwise.
    nonisolated static func hasTapPageInFront(_ input: ProximityRunPolicy.Input) -> Bool {
        let reasons = ProximityRunPolicy.explanation(of: .tapRendezvous, for: input, setupInProgress: false).reasons
        return !reasons.contains(.appNotInFront) && !reasons.contains(.otherTab) && !reasons.contains(.tapPageCovered)
    }
}

// MARK: - FernletStore

extension FernletStore {

    /// Whether Settings lists the Nearby check page: in every build, and never in a decoy session, where the
    /// page would read out that a decoy is what stopped the radios.
    var listsNearbyCheck: Bool {
        !(duressSessionActive || proximityEdgeFacts?.duressSessionActive == true)
    }
}
