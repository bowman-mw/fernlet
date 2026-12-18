// NearbyCheckRecorder.swift
// Fernlet
//
// What the Nearby check page reads (2026-12-17): the run policy's last inputs, the last ones sampled
// while Home or Friends nearby was in front, and counts of what the radios reported. Memory only,
// in every build, and with no identifier in it: an event's NAME is counted and its context is never
// kept, except a start or radio error's own text once `NearbyCheckErrorText` finds no identifier in it,
// and ProximityKit's own reason tokens and whole seconds (2026-12-17, the step lines of 0.3.1).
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
        /// A tap or share radio built its listener (`pair.quic.advertised`). Written before the listener is ready
        /// and before Bonjour confirms its record, so it does not say the radio is on the air: a phone with
        /// Wi-Fi off counts here too. ``Step/listenerReady`` and ``Step/registered`` say that.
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

    /// A radio ProximityKit's step lines name (0.3.1): the `radio` of a `pair.quic.*` line, and the area a
    /// rendezvous line is written under. The raw value is the profile's audit area (`FernletPairProfiles`).
    nonisolated enum Radio: String, Hashable, Sendable, CaseIterable {
        /// The rings' radio.
        case tapConnect
        /// The one share radio, for recipes and workouts.
        case recipeShare
    }

    /// One step of a radio coming up, or of a link between two phones reaching a distance, in the order they
    /// happen. Two phones read the list down: the first step at 0 is the one that is missing.
    nonisolated enum Step: String, Hashable, Sendable, CaseIterable {
        // A radio coming up, and what it then hears and opens. Counted for each radio.
        /// The listener was built (`pair.quic.advertised`): nothing is confirmed yet.
        case listenerCreated
        /// The listener can take connections (`pair.quic.listenerReady`).
        case listenerReady
        /// Bonjour confirmed the radio's record, so other phones can find it (`pair.quic.registered`).
        case registered
        /// The listener is waiting on the network (`pair.quic.listenerWaiting`): Wi-Fi off, usually.
        case listenerWaiting
        /// The search for other phones started (`pair.quic.browserStarted`).
        case searchStarted
        /// The search is running (`pair.quic.browserReady`).
        case searchReady
        /// The search is waiting on the network or on Local Network permission (`pair.quic.browserWaiting`).
        case searchWaiting
        /// Another phone's radio of this kind was heard (`pair.quic.sighted`, own kind).
        case phoneHeard
        /// This phone called another (`pair.quic.dialStarted`).
        case dialStarted
        /// A link came up (`pair.quic.connected`). The calling side counts it before the other phone has
        /// accepted, so a call the other phone turns away still counts here.
        case linkOpened
        /// A connection in was turned away (`pair.quic.helloRefused`).
        case incomingRefused

        // A link reaching a distance. The rings' radio only.
        /// A call out ended before a link (`dial.failed`).
        case dialFailed
        /// A call out did not connect in time (`dial.timedOut`).
        case dialTimedOut
        /// This phone turned another's call away (`dialer.refused`); the reasons are in ``NearbyCheckCounts/reasons``.
        case dialerRefused
        /// A link this phone called (`link.opened`, `dialed`).
        case linkDialed
        /// A link this phone answered (`link.opened`, `accepted`).
        case linkAccepted
        /// This phone's own measuring token is ready (`ranging.tokenReady`).
        case tokenReady
        /// This phone could not make its token (`ranging.tokenFailed`).
        case tokenFailed
        /// This phone's token was sent: both hellos had crossed (`ranging.tokenSent`).
        case tokenSent
        /// The other phone's token arrived (`ranging.peerTokenReceived`).
        case peerTokenReceived
        /// Distance measuring started (`ranging.started` with hardware).
        case rangingStarted
        /// A link had no Ultra Wideband to measure with (`ranging.unsupported`).
        case rangingUnsupported
        /// The other phone was found with no distance yet (`ranging.noDistanceYet`).
        case noDistanceYet
        /// The first distance was read on a link (`ranging.firstDistance`).
        case firstDistance
        /// iOS paused measuring (`ranging.suspended`).
        case rangingSuspended
        /// Measuring ran again after a pause (`ranging.resumed`).
        case rangingResumed
        /// iOS dropped the other phone from measuring (`ranging.peerRemoved`, ProximityKit 0.4.0); why is in
        /// ``NearbyCheckCounts/reasons``.
        case peerDropped
        /// iOS ended the measuring session (`ranging.invalidated`).
        case rangingInvalidated
        /// A link ended with no distance ever read (`link.ended`, `measured` false).
        case endedUnmeasured
        /// A link ended having measured, but never within reach (`link.ended`, `close` false).
        case endedMeasuredFar
        /// A link ended after the phones were within reach (`link.ended`, `close` true).
        case endedAfterClose

        /// The steps every radio counts, in order.
        static let radioSteps: [Step] = [
            .listenerCreated, .listenerReady, .registered, .listenerWaiting, .searchStarted, .searchReady,
            .searchWaiting, .phoneHeard, .dialStarted, .linkOpened, .incomingRefused
        ]

        /// The steps of a link between two phones, in order. The rings' radio only.
        static let linkSteps: [Step] = [
            .dialFailed, .dialTimedOut, .dialerRefused, .linkDialed, .linkAccepted, .tokenReady, .tokenFailed,
            .tokenSent, .peerTokenReceived, .rangingStarted, .rangingUnsupported, .noDistanceYet, .firstDistance,
            .rangingSuspended, .rangingResumed, .peerDropped, .rangingInvalidated, .endedUnmeasured,
            .endedMeasuredFar, .endedAfterClose
        ]

        /// Whether the step is a fault, kept as the last error.
        var isError: Bool {
            switch self {
            case .listenerWaiting, .searchWaiting, .tokenFailed, .rangingInvalidated: true
            default: false
            }
        }
    }

    /// A step whose line says why, counted by its reason token.
    nonisolated enum ReasonedStep: Hashable, Sendable {
        /// Why this phone turned a call away.
        case dialerRefused
        /// Why iOS dropped the other phone from measuring.
        case peerDropped
        /// Why a link ended.
        case linkEnded
    }

    /// The reason tokens ProximityKit writes, the only ones counted: a token outside these is dropped, so no
    /// text from a line's context is ever kept as a key.
    static let knownReasons: [ReasonedStep: Set<String>] = [
        .dialerRefused: ["notRunning", "linkUp", "cooling", "connecting", "unknownPeer"],
        .peerDropped: ["timedOut", "peerEnded", "unknown"],
        .linkEnded: ["idle", "measuringEnded", "peerStoppedMeasuring", "silent", "disconnected", "leftTheAir", "sendFailed", "declinedHere", "declinedThere",
                     "questionTimedOut", "peerAnswerTimedOut", "withdrawn", "refused", "matched", "rotated", "stopped"]
    ]

    /// How many of each kind.
    var totals: [Kind: Int] = [:]
    /// How many of each step, for each radio.
    var steps: [Radio: [Step: Int]] = [:]
    /// How many times each reason was given, for the three steps that give one.
    var reasons: [ReasonedStep: [String: Int]] = [:]
    /// What each radio's listener or search last said it was waiting on, when ``NearbyCheckErrorText`` let it through.
    var lastWaitText: [Radio: [Step: String]] = [:]
    /// How many seconds after its link opened the last first distance was read.
    var lastFirstDistanceSeconds: Int?
    /// The last error's event name: a frozen token such as `tapConnect.radioFailed`.
    var lastErrorEvent: String?
    /// The last error's own text, when ``NearbyCheckErrorText`` let it through.
    var lastErrorText: String?
    /// When the last error was reported.
    var lastErrorAt: Date?

    /// The count for `kind`.
    func total(_ kind: Kind) -> Int { totals[kind, default: 0] }

    /// The count of `step` for `radio`.
    func total(_ step: Step, for radio: Radio) -> Int { steps[radio]?[step] ?? 0 }

    /// The reasons given for `step`, most often first, as "token 3" pairs: frozen tokens, the same in every language.
    func reasonLines(for step: ReasonedStep) -> [String] {
        (reasons[step] ?? [:]).sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { "\($0.key) \($0.value)" }
    }

    /// The radio and step an audit event counts as, or `nil` for an event that is no step.
    ///
    /// - Parameters:
    ///   - event: The event's name.
    ///   - context: Its context, read for the radio's kind and for yes-or-no and reason tokens only.
    static func step(of event: String, context: [String: String]) -> (radio: Radio, step: Step)? {
        let pairPrefix = "pair.quic."
        if event.hasPrefix(pairPrefix) {
            guard let radio = context["radio"].flatMap(Radio.init(rawValue:)) else { return nil }
            let step: Step? = switch event.dropFirst(pairPrefix.count) {
            case "advertised": .listenerCreated
            case "listenerReady": .listenerReady
            case "registered": .registered
            case "listenerWaiting": .listenerWaiting
            case "browserStarted": .searchStarted
            case "browserReady": .searchReady
            case "browserWaiting": .searchWaiting
            case "sighted": context["recipe"] == "true" ? .phoneHeard : nil
            case "dialStarted": .dialStarted
            case "connected": .linkOpened
            case "helloRefused": .incomingRefused
            default: nil
            }
            return step.map { (radio, $0) }
        }
        guard let dot = event.firstIndex(of: "."), let radio = Radio(rawValue: String(event[..<dot])) else { return nil }
        let step: Step? = switch event[event.index(after: dot)...] {
        case "dial.failed": .dialFailed
        case "dial.timedOut": .dialTimedOut
        case "dialer.refused": .dialerRefused
        case "link.opened": context["role"] == "dialed" ? .linkDialed : .linkAccepted
        case "ranging.tokenReady": .tokenReady
        case "ranging.tokenFailed": .tokenFailed
        case "ranging.tokenSent": .tokenSent
        case "ranging.peerTokenReceived": .peerTokenReceived
        case "ranging.started": context["hardware"] == "false" ? nil : .rangingStarted
        case "ranging.unsupported": .rangingUnsupported
        case "ranging.noDistanceYet": .noDistanceYet
        case "ranging.firstDistance": .firstDistance
        case "ranging.suspended": .rangingSuspended
        case "ranging.resumed": .rangingResumed
        case "ranging.peerRemoved": .peerDropped
        case "ranging.invalidated": .rangingInvalidated
        case "link.ended":
            context["measured"] != "true" ? .endedUnmeasured : context["close"] == "true" ? .endedAfterClose : .endedMeasuredFar
        default: nil
        }
        return step.map { (radio, $0) }
    }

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

    /// Whether `kind` is an error, whose event name and text are kept as the last error. A record iOS took off the
    /// air is counted and is not one: the radio puts itself back on the air under a new name, by design, and a
    /// normal session does it many times.
    static func isError(_ kind: Kind) -> Bool {
        switch kind {
        case .dialsRefused, .incomingRefused, .searchFailures, .radioErrors, .rangingFailures: true
        case .advertised, .advertisingWithdrawn, .phonesSighted, .friendsSighted, .incomingConnections, .linksOpened: false
        }
    }

    /// Counts one audit event. Its context is read for these only: the sighting's own-kind flag; the radio's
    /// kind; a step's yes-or-no, role and reason tokens, and its whole seconds; and an error's `error` or
    /// `reason` text, kept only when ``NearbyCheckErrorText/safe(_:)`` passes it.
    mutating func count(_ event: String, context: [String: String], at date: Date) {
        countStep(event, context: context, at: date)
        guard let kind = Self.kind(of: event, matchesOwnKind: context["recipe"] == "true") else { return }
        totals[kind, default: 0] += 1
        guard Self.isError(kind) else { return }
        lastErrorEvent = event
        lastErrorText = (context["error"] ?? context["reason"]).flatMap(NearbyCheckErrorText.safe)
        lastErrorAt = date
    }
}

nonisolated extension NearbyCheckCounts {

    /// Counts `event` as a step, with its reason, wait text and seconds where it has them.
    private mutating func countStep(_ event: String, context: [String: String], at date: Date) {
        guard let (radio, step) = Self.step(of: event, context: context) else { return }
        steps[radio, default: [:]][step, default: 0] += 1
        switch step {
        case .dialerRefused: countReason(context["reason"], for: .dialerRefused)
        case .peerDropped: countReason(context["reason"], for: .peerDropped)
        case .endedUnmeasured, .endedMeasuredFar, .endedAfterClose: countReason(context["reason"], for: .linkEnded)
        case .listenerWaiting, .searchWaiting:
            lastWaitText[radio, default: [:]][step] = context["error"].flatMap(NearbyCheckErrorText.safe)
        case .firstDistance: lastFirstDistanceSeconds = context["seconds"].flatMap(Int.init)
        default: break
        }
        // A link the other phone's protocol broke is a fault too; its `detail` is the rule, in ProximityKit's words.
        let brokeProtocol = context["reason"] == "refused" && event.hasSuffix(".link.ended")
        guard step.isError || brokeProtocol else { return }
        lastErrorEvent = event
        lastErrorText = (context["error"] ?? context["detail"]).flatMap(NearbyCheckErrorText.safe)
        lastErrorAt = date
    }

    /// Counts a reason token ProximityKit is known to write; anything else is dropped.
    private mutating func countReason(_ reason: String?, for step: ReasonedStep) {
        guard let reason, Self.knownReasons[step]?.contains(reason) == true else { return }
        reasons[step, default: [:]][reason, default: 0] += 1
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
