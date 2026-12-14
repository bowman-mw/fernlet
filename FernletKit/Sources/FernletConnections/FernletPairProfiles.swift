// FernletPairProfiles.swift
// FernletConnections
//
// Fernlet's connection profiles for ProximityKit's one-to-one pair session (ProximityKit plan step
// A0.7): what makes a kind of pairing Fernlet's own, read off the host's namespace. The recipe profile
// is the recipe-share radio's row, the TXT mode `recipe` and the audit area `recipeShare`, the values
// the recipe radio and its manager spelled before the profile existed, byte for byte; FernletSocial's
// recipe-share manager builds its pair session over it. `FernletFeatureGoldenTests` 31f pins it.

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
    public static func recipeShare(in namespace: ProximityNamespace) -> ProximityPairProfile {
        ProximityPairProfile(auditArea: "recipeShare", radio: namespace.family.radios.pair,
                             advertisementMode: "recipe")
    }

    /// Fernlet's workout-share profile (2026-12-12): the workout lane's own radio row, the TXT mode
    /// `workout` and the audit area `workoutShare`. A pair session runs it only over a host whose
    /// namespace is `ProximityNamespace.forWorkoutShares()`; over any other it is refused
    /// and starts no radio. Every value is a frozen token, never localized.
    ///
    /// - Parameter namespace: The host's namespace, the lane's own or the one it derives from.
    /// - Returns: The workout profile.
    public static func workoutShare(in namespace: ProximityNamespace) -> ProximityPairProfile {
        ProximityPairProfile(auditArea: "workoutShare", radio: namespace.forWorkoutShares().family.radios.pair,
                             advertisementMode: "workout")
    }
}

nonisolated extension ProximityNamespace {

    /// This namespace with its pair radio moved to the workout lane's row (`_fernlet-workout._udp`,
    /// `fernlet-workout-v1`) and everything else the same: labels, vocabulary, keychain rows, storage
    /// names and the peer-name policy, so the lane signs, seals and is wiped as the same device.
    ///
    /// Workouts don't share the recipe radio's row because a pair session lists every record on its row,
    /// whatever its TXT mode: each phone would see its own second radio, and every Fernlet from before
    /// workouts would show a nearby phone twice in its recipe picker, the second row dead.
    public func forWorkoutShares() -> ProximityNamespace {
        let radios = family.radios
        return ProximityNamespace(
            family: ProximityNamespace.Family(
                purposes: family.purposes,
                radios: ProximityNamespace.Radios(
                    mesh: radios.mesh, presence: radios.presence,
                    pair: ProximityNamespace.Radio(serviceType: "_fernlet-workout._udp", alpn: "fernlet-workout-v1"),
                    meshHeartbeat: radios.meshHeartbeat, meshInstanceNamePrefix: radios.meshInstanceNamePrefix,
                    presenceInstanceNamePrefix: radios.presenceInstanceNamePrefix, tlsCommonName: radios.tlsCommonName),
                verifyQR: family.verifyQR,
                vocabulary: family.vocabulary),
            installation: installation)
    }

    /// This namespace with its presence radio moved to the household catch-up's row (`_fernlet-catchup._udp`,
    /// `fernlet-catchup-v1`) and everything else the same (household step 3a): labels, vocabulary, keychain
    /// rows, storage names and the peer-name policy, so the radio signs, seals and is wiped as the same device.
    ///
    /// A row of its own, because a presence radio hands its host every record on its row: on presence's own,
    /// every older Fernlet nearby would read a household's codes as a friend's it doesn't know, and a home's
    /// codes and friends' hearts would share four connection places. Both spellings are frozen wire tokens,
    /// the service name the longest Bonjour allows (15 characters), and the app's Info.plist names it.
    public func forHouseholdCatchUps() -> ProximityNamespace {
        let radios = family.radios
        return ProximityNamespace(
            family: ProximityNamespace.Family(
                purposes: family.purposes,
                radios: ProximityNamespace.Radios(
                    mesh: radios.mesh,
                    presence: ProximityNamespace.Radio(serviceType: "_fernlet-catchup._udp", alpn: "fernlet-catchup-v1"),
                    pair: radios.pair, meshHeartbeat: radios.meshHeartbeat,
                    meshInstanceNamePrefix: radios.meshInstanceNamePrefix,
                    presenceInstanceNamePrefix: radios.presenceInstanceNamePrefix, tlsCommonName: radios.tlsCommonName),
                verifyQR: family.verifyQR,
                vocabulary: family.vocabulary),
            installation: installation)
    }
}

nonisolated extension ProximityTapRendezvousProfile {

    /// Fernlet's tap to connect (World Friends, 2026-10-31): the pair radio's row under its own TXT mode
    /// `tap`, so the recipe radio on the same row never dials it, with the audit area `tapConnect` and
    /// Fernlet's two labels for the rendezvous: the card signature `fernlet.tap.card.v1` (length-prefixed)
    /// and the seal salt `fernlet.tap.seal.v1`. All four spellings are frozen wire tokens: a changed byte
    /// and two Fernlets no longer find, open or verify each other.
    public static func tapToConnect(in namespace: ProximityNamespace) -> ProximityTapRendezvousProfile {
        ProximityTapRendezvousProfile(
            pair: ProximityPairProfile(auditArea: "tapConnect", radio: namespace.family.radios.pair,
                                       advertisementMode: "tap"),
            cardSignature: .featureSignature("fernlet.tap.card.v1", framing: .lengthPrefixed),
            sealSalt: .featureKeyDerivationSalt("fernlet.tap.seal.v1")
        )
    }
}
