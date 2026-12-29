// FernletPairProfiles.swift
// FernletConnections
//
// Fernlet's connection profiles for ProximityKit's one-to-one pair session (ProximityKit plan step
// A0.7): what makes a kind of pairing Fernlet's own, read off the host's namespace. The recipe profile
// is the recipe-share radio's row, the TXT mode `recipe` and the audit area `recipeShare`, the values
// the recipe radio and its manager spelled before the profile existed, byte for byte; FernletSocial's
// recipe-share manager builds its pair session over it. `FernletFeatureGoldenTests` 31f pins it.
// Since 2026-12-17 the same radio carries workouts too, and its record says so with the feature `workout`.

import ProximityKit

nonisolated extension ProximityPairProfile {

    /// Fernlet's recipe-share profile under `namespace`: its recipe-share radio row
    /// (`family.radios.pair`, `_fernlet-recipe2._udp` / `fernlet-recipe-v1` under `.fernlet`),
    /// the TXT mode `recipe`, and the audit area `recipeShare`: the values the recipe radio and its
    /// manager spelled before the profile existed, byte for byte. Read off the host's own namespace,
    /// as the radio always read its row, so a pair session checking it against that namespace accepts
    /// it. Every value is a frozen token, never localized.
    ///
    /// - Parameter namespace: The host's namespace, whose recipe-share radio row the profile runs on.
    /// - Returns: The recipe profile.
    ///
    /// **One radio for recipes and workouts (2026-12-17).** Workouts had a radio row of their own for five
    /// days (`_fernlet-workout._udp`, 2026-12-12), because a second pair session on this row would have
    /// shown every phone twice. They now ride this session: the record lists ``takesWorkoutsFeature``
    /// (ProximityKit 0.3.1's `advertisedFeatures`, the TXT key `f`), and a workout is offered only to a row
    /// that lists it. A Fernlet from before this reads the record as it always did and ignores the key, so
    /// recipes go both ways; it listens for workouts on the retired row, so a workout reaches it only once
    /// it updates.
    ///
    /// The person picked the other phone from a list, so a verified one is in (`friendOnceVerified`).
    public static func recipeShare(in namespace: ProximityNamespace) -> ProximityPairProfile {
        ProximityPairProfile(auditArea: "recipeShare", radio: namespace.family.radios.pair,
                             advertisementMode: "recipe", advertisedFeatures: [takesWorkoutsFeature],
                             policy: .friendOnceVerified)
    }

    /// The feature the recipe radio's record lists when its phone takes a workout share too. A frozen
    /// wire token, never localized.
    public static let takesWorkoutsFeature = "workout"
}

nonisolated extension ProximityNamespace {

    /// This namespace with its presence radio moved to the household catch-up's row (`_fernlet-catchup._udp`,
    /// `fernlet-catchup-v1`) and everything else the same (household step 3a): labels, vocabulary, keychain
    /// rows, storage names and the peer-name policy, so the radio signs, seals and is wiped as the same device.
    ///
    /// A row of its own, because a presence radio hands its host every record on its row: on presence's own,
    /// every older Fernlet nearby would read a household's codes as a friend's it doesn't know, and a home's
    /// codes and friends' hearts would share four connection places. Both spellings are frozen wire tokens,
    /// the service name the longest Bonjour allows (15 characters), and the app's Info.plist names it.
    public func forHouseholdCatchUps() -> ProximityNamespace {
        ProximityNamespace(
            family: ProximityNamespace.Family(
                purposes: family.purposes,
                radios: family.radios.movingPresence(
                    to: ProximityNamespace.Radio(serviceType: "_fernlet-catchup._udp", alpn: "fernlet-catchup-v1")),
                verifyQR: family.verifyQR,
                vocabulary: family.vocabulary),
            installation: installation)
    }
}

nonisolated extension ProximityNamespace.Radios {

    /// These radios with the presence one on `radio`'s row and every other value the same. A namespace need not
    /// have a mesh (ProximityKit 0.5.0), so one without stays without.
    fileprivate func movingPresence(to radio: ProximityNamespace.Radio) -> ProximityNamespace.Radios {
        guard let mesh, let meshHeartbeat else {
            return ProximityNamespace.Radios(
                presence: radio, pair: pair, pairInstanceNamePrefix: meshInstanceNamePrefix,
                presenceInstanceNamePrefix: presenceInstanceNamePrefix, tlsCommonName: tlsCommonName)
        }
        return ProximityNamespace.Radios(
            mesh: mesh, presence: radio, pair: pair, meshHeartbeat: meshHeartbeat,
            meshInstanceNamePrefix: meshInstanceNamePrefix,
            presenceInstanceNamePrefix: presenceInstanceNamePrefix, tlsCommonName: tlsCommonName)
    }
}

nonisolated extension ProximityTapRendezvousProfile {

    /// Fernlet's tap to connect (World Friends, 2026-10-31): the pair radio's row under its own TXT mode
    /// `tap`, so the recipe radio on the same row never dials it, with the audit area `tapConnect` and
    /// Fernlet's two labels for the rendezvous: the card signature `fernlet.tap.card.v1` (length-prefixed)
    /// and the seal salt `fernlet.tap.seal.v1`. All four spellings are frozen wire tokens: a changed byte
    /// and two Fernlets no longer find, open or verify each other.
    ///
    /// The tap is Fernlet's hold (`friendWhenClose`), the question waits two minutes, and the rings show a
    /// phone within 3 m: Fernlet's own numbers, none of them sent.
    public static func tapToConnect(in namespace: ProximityNamespace) -> ProximityTapRendezvousProfile {
        ProximityTapRendezvousProfile(
            pair: ProximityPairProfile(auditArea: "tapConnect", radio: namespace.family.radios.pair,
                                       advertisementMode: "tap", policy: .friendWhenClose),
            cardSignature: .featureSignature("fernlet.tap.card.v1", framing: .lengthPrefixed),
            sealSalt: .featureKeyDerivationSalt("fernlet.tap.seal.v1"),
            questionSeconds: 120,
            closeDistanceMeters: 3
        )
    }
}
