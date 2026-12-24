// FernletConnectionPolicies.swift
// FernletConnections
//
// How Fernlet's connections behave, stated in one place. Since 0.5.0 ProximityKit has no kinds of
// connection and no defaults: how near a tap is, whether a lost link comes back and how large a message may
// be are the app's to say, once for each kind. These are the values ProximityKit 0.4.x held itself, so a
// Fernlet from before meets this one exactly as it did (`FernletConnectionPolicyTests` pins them).

import FernletDomainModel
import ProximityKit

nonisolated extension ProximityTapHold {

    /// Fernlet's tap: 25 cm for one second (owner, 2026-12-18; 15 cm for 0.8 s before), so phones held side by
    /// side connect without touching. The hangout, tap to connect and the "Hold still…" line all read it.
    public static let fernlet = ProximityTapHold(distanceMeters: 0.25, seconds: 1.0)
}

nonisolated extension ProximityConnectionPolicy {

    /// Two people meeting: the hangout's connections and tap to connect. Holding the phones together
    /// (``ProximityKit/ProximityTapHold/fernlet``) is the yes, or the on-screen confirm where there is no Ultra
    /// Wideband. A lost link is looked for again, and a message may be as large as the radios carry (16 MiB).
    public static let friendWhenClose = ProximityConnectionPolicy(
        label: ProximityMode.friend.rawValue, confirmation: .whenClose(.fernlet), reconnects: true,
        maximumInboundBytes: inboundCeilingBytes)

    /// A person already picked the other phone: a recipe or workout share, chosen from a list, and a heart to a
    /// kept friend, whose connection is sealed to that friend's own key. Otherwise ``friendWhenClose``.
    ///
    /// **It lets in whoever the radio reaches** and the trust policy does not refuse, so it is only for those
    /// two. Never the household's radio: see ``householdCatchUp``.
    public static let friendOnceVerified = ProximityConnectionPolicy(
        label: ProximityMode.friend.rawValue, confirmation: .onceVerified, reconnects: true,
        maximumInboundBytes: inboundCeilingBytes)

    /// A catch-up between a household's devices. The household's radio reads its roster once more after the other
    /// side has proved who it is, and only then lets it in, with ProximityKit's `commitManualProximity()`. So the
    /// connection has to **wait** for that: it is a policy that waits for closeness, over a ranging provider that
    /// measures nothing (`NoopRangingProvider`), and closeness itself never answers.
    ///
    /// Under `onceVerified` ProximityKit would let the device in by itself, before the roster is read:
    /// somebody taken out of the household a moment ago would be in.
    public static let householdCatchUp = friendWhenClose

    /// Fernlet's side of a session with a coach (not shipped yet): the person says yes to a coach they never
    /// accepted and an accepted one is let in, a lost link is not looked for, and a message is at most
    /// ``TrainerExportPayload/maxTrainerWireBytes``. What ProximityKit 0.4.x called trainer mode.
    public static let trainer = ProximityConnectionPolicy(
        label: ProximityMode.trainer.rawValue, confirmation: .byPerson(rememberedPeersSkip: true), reconnects: false,
        maximumInboundBytes: TrainerExportPayload.maxTrainerWireBytes)
}
