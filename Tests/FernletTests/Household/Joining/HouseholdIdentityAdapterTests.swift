import CryptoKit
import FernletConnections
import FernletCrypto
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import FernletHousehold
@testable import FernletSocial
@testable import ProximityKit

/// Household step 2c, the identity adapter: the core's `HouseholdDeviceIdentity` over a real ProximityKit identity
/// (a throwaway keychain service of the test's own; shipping code builds none). Each of the household's three
/// signature purposes signs through its twin and verifies with the core's own verifier; a purpose with no twin, a
/// misframed transcript and an identity whose key changed are refused; and a key wrap sealed to the phone opens
/// through its static key agreement.
@Suite(.serialized) @MainActor
struct HouseholdIdentityAdapterTests {

    /// A provisioned identity on its own keychain service, and its adapter.
    private func adapter() throws -> (IdentityService, HouseholdProximityIdentity, String) {
        let service = "com.fernlet.identity.test.household-adapter.\(UUID().uuidString)"
        let identity = IdentityService(namespace: .fernlet, keychainService: service)
        try identity.ensureProvisioned()
        let adapter = try #require(HouseholdProximityIdentity(identity: identity))
        return (identity, adapter, service)
    }

    /// The adapter names the identity's own keys, and an identity with none gives no adapter.
    @Test func theAdapterNamesTheIdentitysKeys() throws {
        let (identity, adapter, service) = try adapter()
        defer { KeychainItem.deleteAll(service: service) }
        #expect(adapter.keys.signing == identity.localSigningPublicKey)
        #expect(adapter.keys.agreement == identity.localKeyAgreementPublicKey)
        let bare = IdentityService(namespace: .fernlet, keychainService: "com.fernlet.identity.test.unprovisioned.\(UUID())")
        #expect(HouseholdProximityIdentity(identity: bare) == nil, "no keys, no adapter")
    }

    /// Each twin is its purpose's spelling and framing, and the table maps exactly the core's five.
    @Test func eachTwinIsItsPurpose() {
        typealias Signature = FernletCryptoPurpose.Signature
        let twins = HouseholdSignatureLabels.twins
        #expect(twins.map(\.purpose) == [Signature.householdRowV1, Signature.householdRosterV1,
                                         Signature.householdKeyCertificateV1, Signature.householdDeviceCodeV1,
                                         Signature.householdTodayRowV1])
        // R2: bounded by the five twins.
        for twin in twins {
            #expect(twin.label.rawValue == twin.purpose.rawValue && twin.label.data == twin.purpose.data)
            #expect(twin.label.role == .signature(.lengthPrefixed))
            #expect(HouseholdSignatureLabels.label(for: twin.purpose) == twin.label)
        }
        #expect(HouseholdSignatureLabels.label(for: Signature.moderationReportV2) == nil, "not the household's")
    }

    /// A row signed through the adapter verifies with the core's verifier and decodes as a row.
    @Test func aRowSignedThroughTheAdapterVerifiesInTheCore() async throws {
        let (_, adapter, service) = try adapter()
        defer { KeychainItem.deleteAll(service: service) }
        let draft = try HouseholdFoundingDraft(keys: adapter.keys, access: nil, now: Date())
        let row = try await adapter.sign(draft.statement)
        #expect(HouseholdSignature.isValid(row.signature, over: draft.statement.transcript, by: adapter.keys.signing,
                                           purpose: FernletCryptoPurpose.Signature.householdRowV1))
        #expect((try? HouseholdLastingRow.decode(row.bytes)) != nil, "the core reads it back")
    }

    /// A today row signs through the real adapter, and the core reads it back: with no twin for its purpose a
    /// phone could write no dish at all.
    @Test func aTodayRowSignedThroughTheAdapterVerifiesInTheCore() async throws {
        let (_, adapter, service) = try adapter()
        defer { KeychainItem.deleteAll(service: service) }
        let cook = HouseholdMemberID(firstPhone: adapter.keys.signing)
        let stamp = HouseholdStamp(milliseconds: 1_800_000_000_000, counter: 0, tieBreak: 7)
        let header = HouseholdTodayHeader(household: HouseholdID.random(), kind: HouseholdRowKind(.dish), owner: cook,
                                          item: HouseholdItemID.random(), stamp: stamp,
                                          keepUntil: stamp.milliseconds + 86_400_000)
        let draft = try HouseholdTodayDraft(header: header, author: cook, device: adapter.keys.signing, body: Data("soup".utf8))
        let row = try await adapter.sign(draft)
        #expect(try HouseholdTodayRow.decode(row.bytes) == row)
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(row.bytes) }
    }

    /// A key certificate signed through the adapter verifies with the core's verifier, and founds a household.
    @Test func aKeyCertificateSignedThroughTheAdapterVerifiesInTheCore() async throws {
        let (_, adapter, service) = try adapter()
        defer { KeychainItem.deleteAll(service: service) }
        let draft = try HouseholdFoundingDraft(keys: adapter.keys, access: nil, now: Date())
        let purpose = FernletCryptoPurpose.Signature.householdKeyCertificateV1
        let signature = try await adapter.sign(draft.key.transcript, purpose: purpose)
        #expect(HouseholdSignature.isValid(signature, over: draft.key.transcript, by: adapter.keys.signing, purpose: purpose))
        let replica = try await adapter.found(draft)
        #expect(replica.roster.view.isCurrent(device: adapter.keys.signing, of: draft.member))
    }

    /// A newcomer's consent signed through the adapter verifies with the core's verifier, and the `added` it is in
    /// counts.
    @Test func aConsentSignedThroughTheAdapterVerifiesInTheCore() async throws {
        let (_, founder, founderService) = try adapter()
        let (_, newcomer, newcomerService) = try adapter()
        defer {
            KeychainItem.deleteAll(service: founderService)
            KeychainItem.deleteAll(service: newcomerService)
        }
        var replica = try await founder.found(try HouseholdFoundingDraft(keys: founder.keys, access: nil, now: Date()))
        let member = HouseholdMemberID(firstPhone: newcomer.keys.signing)
        let request = try replica.makeAddRequest(member: member, keys: newcomer.keys, access: nil, now: Date())
        let consent = try await newcomer.consent(to: request)
        #expect(HouseholdSignature.isValid(consent, over: request.consentTranscript, by: newcomer.keys.signing,
                                           purpose: FernletCryptoPurpose.Signature.householdRosterV1))
        try replica.commit(try await founder.sign(try replica.draftAdd(request, consent: consent)))
        #expect(replica.roster.view.isCurrent(device: newcomer.keys.signing, of: member))
    }

    /// A purpose with no twin, and a transcript that does not begin with its purpose, are refused before the
    /// identity is asked.
    @Test func anUnknownPurposeOrAMisframedTranscriptIsRefused() async throws {
        let (_, adapter, service) = try adapter()
        defer { KeychainItem.deleteAll(service: service) }
        let other = FernletCryptoPurpose.Signature.moderationReportV2
        await #expect(throws: HouseholdCryptoError.wrongPurpose) {
            try await adapter.sign(Self.lengthPrefixed(other.data) + Data("x".utf8), purpose: other)
        }
        await #expect(throws: HouseholdCryptoError.wrongPurpose) {
            try await adapter.sign(Data("not framed".utf8), purpose: FernletCryptoPurpose.Signature.householdRowV1)
        }
    }

    /// An identity whose key changed since the adapter was made (a wipe and a new identity) signs nothing for it.
    @Test func anIdentityWhoseKeyChangedSignsNothing() async throws {
        let (identity, adapter, service) = try adapter()
        defer { KeychainItem.deleteAll(service: service) }
        try identity.wipe()
        try identity.ensureProvisioned()
        #expect(identity.localSigningPublicKey != adapter.keys.signing)
        let purpose = FernletCryptoPurpose.Signature.householdRowV1
        await #expect(throws: HouseholdCryptoError.identityUnavailable) {
            try await adapter.sign(Self.lengthPrefixed(purpose.data) + Data("x".utf8), purpose: purpose)
        }
    }

    /// A household key wrapped to this phone opens through the adapter's static key agreement.
    @Test func aWrapSealedToThePhoneOpensThroughItsAgreement() async throws {
        let (_, adapter, service) = try adapter()
        defer { KeychainItem.deleteAll(service: service) }
        let replica = try await adapter.found(try HouseholdFoundingDraft(keys: adapter.keys, access: nil, now: Date()))
        let key = try #require(replica.ring.keys.values.first)
        let wrap = try HouseholdKeyWrap.make(key, for: adapter.keys)
        let secret = try await adapter.sharedSecret(withEphemeralPublicKey: wrap.ephemeral)
        #expect(try wrap.open(sharedSecret: secret, recipient: adapter.keys) == key)
        await #expect(throws: HouseholdCryptoError.invalidKey) {
            try await adapter.sharedSecret(withEphemeralPublicKey: Data(count: 31))
        }
    }

    /// `bytes` behind their 64-bit big-endian length, as a length-prefixed transcript begins.
    private static func lengthPrefixed(_ bytes: Data) -> Data {
        let count = UInt64(bytes.count)
        // R2: bounded by the eight bytes of a 64-bit length.
        return Data(stride(from: 56, through: 0, by: -8).map { UInt8(truncatingIfNeeded: count >> UInt64($0)) }) + bytes
    }
}
