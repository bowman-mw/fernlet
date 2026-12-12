import Foundation
import FernletDomainModel

/// Why a task landed on the deterministic (non-AI) path instead of a model destination.
///
/// Carried inside ``AIRouteResolution/deterministicFallback(_:)`` so callers (notably deferred /
/// queued tasks) can distinguish a transient budget fallback (`.resting` / `.sleepy`, clears at
/// midnight) from a persistent one (`.deviceIncapable`, `.allRungsExhausted`) when deciding whether
/// to spend a bounded retry.
public enum AIDeterministicReason: String, Sendable, Equatable {
    /// User turned AI off.
    case aiOff
    /// Daily budget exhausted (`.resting`, ≥60 calls) — everything falls back.
    case resting
    /// Daily budget in the sleepy band (`.sleepy`, ≥30 calls) and this task is ambient/background
    /// rather than user-invoked (an explicit tap still runs in the sleepy band).
    case sleepy
    /// No rung on the tier's ladder is reachable on this device (e.g. no Apple Intelligence).
    case deviceIncapable
    /// Every rung was tried and stepped down; nothing left.
    case allRungsExhausted
    /// A provider issued a content-refusal — a privacy event that terminates to the fallback and is
    /// NEVER re-sent to another vendor.
    case contentRefusal
}

/// The outcome of a routing decision: either a concrete destination to call, or the deterministic
/// fallback with the reason it was chosen.
///
/// Returned by ``FernletModelRouter/resolve(tier:effectiveStatus:userInvoked:)`` and
/// ``FernletModelRouter/stepDown(from:tier:reason:)``, and surfaced to call sites through
/// ``FernletAIGate/resolveRoute(tier:userInvoked:)``. A fallback means the caller MUST take its
/// existing deterministic path — there is no "no result" state.
public enum AIRouteResolution: Sendable, Equatable {
    /// Dispatch the call to this rung.
    case destination(AIDestination)
    /// Do not call a model; take the deterministic path for the given reason.
    case deterministicFallback(AIDeterministicReason)
}

/// Why a resolved destination failed, driving the step-down decision.
///
/// Passed by a call site into ``FernletModelRouter/stepDown(from:tier:reason:)`` after a dispatched
/// rung failed; every case steps down the ladder except `contentRefusal`, which terminates.
public enum AIRouteFailureReason: String, Sendable, Equatable {
    /// The rung reported itself unavailable at call time.
    case unavailable
    /// The call threw a generic error.
    case error
    /// The call timed out.
    case timeout
    /// The model responded but the structured result failed validation.
    case schemaValidation
    /// A provider safety refusal. NOT a step-down trigger — it terminates to the deterministic
    /// fallback (re-sending the same health-adjacent data to a different company would leak it
    /// further). Encoded here now so the cloud adapters inherit the rule the moment they land.
    case contentRefusal
}

/// Resolves an AI task to a destination per the Ladder §3.2 resolution order, capped by device
/// capability.
///
/// The routing brain inside ``FernletAIGate``: it walks the tier's ``AICapabilityTier/escalationLadder``
/// (budget/intent gate first, then cheapest reachable rung) and hands back an ``AIRouteResolution``.
/// Escalation is downward only; the router never promotes a task to a destination the user did not
/// enable, and never sends a `light` payload or a `picture` off the device — `finalize` fails closed on that pin
/// even in release builds.
///
/// Pure and settings-driven: it takes the *effective* `AIStatus` (already overlaid with the local
/// quota by the caller via ``AIStatusOverlay``), so the router itself never reaches the quota store —
/// which keeps the device-local counter unreachable from the walled `AIProviders` module except
/// through the injected ``AICallQuotaStore`` seam. A `Sendable` value with no mutable state; safe to
/// rebuild or share freely.
public struct FernletModelRouter: Sendable {
    /// The seam that reports which rungs this device can reach; read fresh on every resolution.
    private let capabilityProvider: AIDeviceCapabilityProviding

    /// Creates a router capped by the given capability seam (the live check in production, a
    /// ``StaticAIDeviceCapabilityProvider`` in tests).
    public init(capabilityProvider: AIDeviceCapabilityProviding) {
        self.capabilityProvider = capabilityProvider
    }

    /// Why the on-device model can or cannot run right now, read from the capability seam. Display
    /// and copy only: routing reads the seam's `capability`, so a ``AIDeterministicReason/deviceIncapable``
    /// fallback can say *which* incapability it was (Apple Intelligence off, still downloading, the
    /// app's language) instead of blaming the device for all of them.
    public var onDeviceAvailability: OnDeviceModelAvailability {
        capabilityProvider.onDeviceAvailability
    }

    /// Resolve the first destination for `tier`.
    ///
    /// - Parameters:
    ///   - tier: the minimum capability the task needs.
    ///   - effectiveStatus: `AIStatusOverlay.effectiveStatus(intent:quota:)` — stored intent already
    ///     combined with the device-local daily counter.
    ///   - userInvoked: `true` when the user explicitly triggered this task (e.g. tapped "Resolve
    ///     meal", "Adjust workout", "Import recipe"); `false` for ambient/background work (day
    ///     summaries, thought bubbles, memory work). A user-invoked task still runs in the `.sleepy`
    ///     band; ambient work falls back.
    public func resolve(
        tier: AICapabilityTier,
        effectiveStatus: AIStatus,
        userInvoked: Bool
    ) -> AIRouteResolution {
        // 1–3: budget/intent gate (resolution order steps 1–3).
        switch effectiveStatus {
        case .off:
            return .deterministicFallback(.aiOff)
        case .resting:
            return .deterministicFallback(.resting)
        case .sleepy:
            // Ladder §3.2 step 3, made precise: "non-essential" == ambient/background work, which
            // takes the fallback in the sleepy band; anything the user explicitly invoked still runs
            // (regardless of tier). Only the daily budget being fully spent (`.resting`) stops a tap.
            if !userInvoked {
                return .deterministicFallback(.sleepy)
            }
        case .ready:
            break
        }

        // 4: cheapest available rung for the tier, capped by device capability.
        let capability = capabilityProvider.capability
        guard let destination = tier.escalationLadder.first(where: { capability.isAvailable($0) }) else {
            return .deterministicFallback(.deviceIncapable)
        }
        return finalize(destination, tier: tier)
    }

    /// Step down after a resolved destination fails. Returns the next reachable rung below `from` on
    /// the tier's ladder, or the deterministic fallback when the ladder is exhausted.
    ///
    /// A `contentRefusal` is NEVER a step-down: it terminates to the deterministic fallback so the
    /// same data is not re-sent to another provider.
    public func stepDown(
        from destination: AIDestination,
        tier: AICapabilityTier,
        reason: AIRouteFailureReason
    ) -> AIRouteResolution {
        if reason == .contentRefusal {
            return .deterministicFallback(.contentRefusal)
        }
        let ladder = tier.escalationLadder
        guard let index = ladder.firstIndex(of: destination) else {
            return .deterministicFallback(.allRungsExhausted)
        }
        let capability = capabilityProvider.capability
        let next = ladder[(index + 1)...].first(where: { capability.isAvailable($0) })
        guard let next else {
            return .deterministicFallback(.allRungsExhausted)
        }
        return finalize(next, tier: tier)
    }

    /// Enforces the on-device pin at the type boundary: a `light` or `picture` task can never resolve to
    /// a destination that leaves the device. This is the HARD rule (journal, memory and photos stay here)
    /// expressed as an assertion so it survives future ladder edits, not a comment.
    private func finalize(_ destination: AIDestination, tier: AICapabilityTier) -> AIRouteResolution {
        if !tier.allowsOffDeviceEscalation {
            assert(!destination.leavesDevice, "\(tier.rawValue)-tier work must never leave the device: \(destination)")
            if destination.leavesDevice {
                // Fail closed even in release builds where the assert is compiled out.
                return .deterministicFallback(.deviceIncapable)
            }
        }
        return .destination(destination)
    }
}
