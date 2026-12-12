// HouseholdJoinConsentTranscript.swift
// FernletSocial/Household
//
// Household step 2c, part 2: the bytes a newcomer's phone signs to consent to its `added` statement, built on the
// newcomer's side from what it was handed and what it knows of itself, never taken from the host. The host holds
// the core's `HouseholdAddRequest` and its `consentTranscript`; the newcomer cannot make one (the core's
// initializer is not public at the 2b tip), so it writes the same layout here, field by field:
//
//   u64 length ‖ "fernlet.household.roster.v1" ‖ 16 household ‖ 32 host signing key ‖ 16 member ‖
//   32 own signing key ‖ 32 own agreement key ‖ u32 length ‖ access ‖ 8 ms ‖ 4 counter ‖ 8 tie-break ‖
//   u8 count ‖ count × 16 endings
//
// HouseholdJoinConsentTests holds it byte for byte to the core's `consentTranscript` for random requests, and a
// signature over it to the core's acceptance of the `added` it lands in. A changed byte is a consent no phone
// accepts, so a newcomer could never join; it is a frozen layout, the core's.

import FernletCrypto
import FernletHousehold
import Foundation

/// The newcomer's consent transcript, written as the core writes `HouseholdAddRequest.consentTranscript`.
nonisolated enum HouseholdJoinConsentTranscript {
    /// The transcript for a newcomer's phone with `keys` joining `household` as `member`, hosted by the phone whose
    /// signing key is `host`, reached by `access`, under the host's `stamp` and the endings it relies on.
    static func bytes(household: HouseholdID, host: Data, member: HouseholdMemberID, keys: HouseholdDeviceKeys,
                      access: Data?, stamp: HouseholdStamp, after: [HouseholdItemID]) -> Data {
        let label = FernletCryptoPurpose.Signature.householdRosterV1.data
        let access = access ?? Data()
        var out = Data()
        HouseholdJoinStamp.appendBigEndian(UInt64(label.count), byteCount: 8, to: &out)
        out.append(label)
        out.append(household.bytes)
        out.append(host)
        out.append(member.bytes)
        out.append(keys.signing)
        out.append(keys.agreement)
        HouseholdJoinStamp.appendBigEndian(UInt64(access.count), byteCount: 4, to: &out)
        out.append(access)
        out.append(HouseholdJoinStamp.bytes(stamp))
        let endings = after.prefix(HouseholdJoinRequest.maxAfter)
        out.append(UInt8(truncatingIfNeeded: endings.count))
        // R2: bounded by the request's cap on endings (24).
        for id in endings {
            out.append(id.bytes)
        }
        return out
    }
}
