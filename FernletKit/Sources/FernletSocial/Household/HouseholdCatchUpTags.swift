// HouseholdCatchUpTags.swift
// FernletSocial/Household
//
// The codes a household's devices put on the air to find each other (household step 3a), and what a device
// makes of the codes it hears.
//
//   - Each code is for one pair of devices and one quarter of an hour: an HMAC under a secret only those two
//     can work out, over the epoch, the household and the key of the device that ADVERTISES it. Two devices
//     thus put different codes on the air for each other. Presence's codes are the same on both sides, and a
//     home of two devices would look like its own echo there.
//   - A device always advertises exactly 24, whatever the household's size. The places no partner fills are
//     codes too, under a secret this device shares with nobody. They are worked out, not drawn, so that they
//     stay the same for the whole epoch, after a new start of the radio too: were they drawn again, whoever
//     listened twice would see which codes stayed, and count the household.
//   - It listens for the epoch before and the one after as well, since no two clocks agree.
//   - Codes that name two devices at once are nobody's: somebody put together what they heard.
//
// A code says nothing about who sent it: a stranger can repeat one. It only says which key to check.

import CryptoKit
import FernletConnections
import FernletCrypto
import FernletHousehold
import Foundation
import ProximityKit

extension IdentityService {
    /// Bytes kept of a code's HMAC: 12 characters on the air.
    nonisolated static let householdRadioTagByteCount = 8

    /// The secret this device and the one with `agreementKey` share for the household radio's codes:
    /// ProximityKit's `pairSecret(with:purpose:)` under a salt of its own
    /// (`FernletFeaturePurposes.householdRadioPairV1`). The same on both sides.
    ///
    /// - Throws: `IdentityError.notProvisioned` with no key of one's own, `.invalidKeyData` for a key that is
    ///   none, or what the door throws.
    func householdRadioPairSecret(with agreementKey: Data) throws -> SymmetricKey {
        guard !localKeyAgreementPublicKey.isEmpty else { throw IdentityError.notProvisioned }
        guard let theirs = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: agreementKey) else {
            throw IdentityError.invalidKeyData
        }
        return try pairSecret(with: theirs, purpose: FernletFeaturePurposes.householdRadioPairV1)
    }
}

/// The codes of one device for one epoch: what it advertises and whom it would recognise.
struct HouseholdCatchUpTags: Equatable {
    /// How many codes are on the air, always: ProximityKit's record holds 36 of this length.
    nonisolated static let advertisedCount = HouseholdTodayBounds.maxPartners

    /// What a code heard on the air stands for.
    struct Match: Equatable {
        /// The signing key of the device whose code it is.
        let device: Data
        /// The epoch it was made for, by that device's clock.
        let epoch: UInt64
    }

    /// The epoch these codes are for, by this device's clock.
    let epoch: UInt64
    /// Everything on the air: one code for each partner, then codes for nobody. Exactly ``advertisedCount``.
    let advertised: Set<String>
    /// The code this device advertises for each partner, by the partner's signing key: what a dial claims.
    let own: [Data: String]
    /// The codes partners advertise for this device, of this epoch and the two beside it.
    let expected: [String: Match]

    /// Works out the codes of the device `me` for `partners` in `household`.
    ///
    /// - Parameters:
    ///   - identity: This device's identity, with its keys loaded.
    ///   - household: The household.
    ///   - me: This device's signing key.
    ///   - partners: The devices to look for. Only the first ``advertisedCount`` count.
    ///   - epoch: The epoch by this device's clock.
    @MainActor
    init(identity: IdentityService, household: HouseholdID, me: Data, partners: [HouseholdDeviceKeys], epoch: UInt64) {
        var own: [Data: String] = [:]
        var expected: [String: Match] = [:]
        // R2: bounded by the codes on the air (advertisedCount).
        for partner in partners.prefix(Self.advertisedCount) where partner.signing != me {
            // A key that is none has no code, and its device is not looked for.
            guard let secret = try? identity.householdRadioPairSecret(with: partner.agreement) else { continue }
            own[partner.signing] = Self.code(secret, epoch, household, of: me)
            for one in [epoch &- 1, epoch, epoch &+ 1] {
                expected[Self.code(secret, one, household, of: partner.signing)] = Match(device: partner.signing, epoch: one)
            }
        }
        self.epoch = epoch
        self.own = own
        self.expected = expected
        advertised = Self.filled(Set(own.values), secret: try? identity.householdRadioPairSecret(with: identity.localKeyAgreementPublicKey),
                                 epoch: epoch, household: household)
    }

    /// Which device the codes of one sighting name, if they name exactly one. This device's own codes,
    /// come back as an echo, name nobody: the key in a code is its advertiser's.
    func match(_ heard: Set<String>) -> Match? {
        let matches = heard.compactMap { expected[$0] }
        guard let first = matches.first, matches.allSatisfy({ $0.device == first.device }) else { return nil }
        return matches.max { $0.epoch < $1.epoch }
    }

    /// One code: an HMAC over the label, the epoch, the household and the advertising device's key.
    nonisolated static func code(_ secret: SymmetricKey, _ epoch: UInt64, _ household: HouseholdID, of advertiser: Data) -> String {
        let fields = Data(TagCounterBytes.bigEndian(epoch)) + household.bytes + advertiser
        let purpose = FernletCryptoPurpose.HMAC.householdRadioTagV1
        let mac = HMAC<SHA256>.authenticationCode(for: purpose.data + fields, using: secret)
        return Data(Data(mac).prefix(IdentityService.householdRadioTagByteCount)).base64EncodedString()
    }

    /// `codes` and as many for nobody as make ``advertisedCount``. Those are made as the others are, under the
    /// secret this device shares with itself, with their place where an advertiser's key would be (one byte, so
    /// that none is ever a real one). With no secret they are random.
    private static func filled(_ codes: Set<String>, secret: SymmetricKey?, epoch: UInt64, household: HouseholdID) -> Set<String> {
        var all = codes
        // R2: bounded; twice the places, since two codes of 8 bytes are never the same in practice.
        for place in 0 ..< UInt8(advertisedCount * 2) where all.count < advertisedCount {
            all.insert(secret.map { code($0, epoch, household, of: Data([place])) } ?? random())
        }
        return all
    }

    private static func random() -> String {
        var generator = SystemRandomNumberGenerator()
        return Data((0 ..< IdentityService.householdRadioTagByteCount).map { _ in
            UInt8.random(in: .min ... .max, using: &generator)
        }).base64EncodedString()
    }
}
