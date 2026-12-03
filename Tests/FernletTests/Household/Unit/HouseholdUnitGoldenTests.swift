// HouseholdUnitGoldenTests.swift
// Frozen bytes. Every format the household core writes to a shelf, signs or hashes is pinned here to
// exact hex, so a change to a layout, a label or a derivation cannot pass unnoticed: rows on other
// people's shelves, and signatures made by phones that are gone, cannot be written again.
//
// Two kinds of vector:
//   - computed: built from fixed inputs and compared with a literal;
//   - frozen: made once with a random part (an Ed25519 signature, a nonce, an ephemeral key), pasted
//     here, and required to be read by today's code for good.
// If one of these fails, the format moved. Do not paste new hex over it: every row already written
// is in the old format.

import CryptoKit
import FernletCrypto
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdUnitGoldenTests {
    // MARK: - Fixed inputs

    private enum Fixed {
        static let nameKey = HouseholdUnitBytes.run(0x00, 32)
        static let household = HouseholdID(unchecked: HouseholdUnitBytes.run(0x10, 16))
        static let author = HouseholdMemberID(unchecked: HouseholdUnitBytes.run(0xa0, 16))
        static let item = HouseholdItemID(unchecked: HouseholdUnitBytes.run(0xb0, 16))
        static let keyID = HouseholdKeyID(unchecked: HouseholdUnitBytes.run(0xc0, 16))
        static let shelf = HouseholdMemberID(unchecked: HouseholdUnitBytes.run(0xd0, 16))
        static let stamp = HouseholdStamp(milliseconds: 1_800_000_000_000, counter: 3, tieBreak: 0x0102_0304_0506_0708)
        static let signingSeed = HouseholdUnitBytes.run(0x01, 32)
        static let agreementSeed = HouseholdUnitBytes.run(0x21, 32)
        static let nonce = HouseholdUnitBytes.run(0x40, 32)
        static let secret = HouseholdUnitBytes.run(0x70, 32)
        static let photo = HouseholdUnitBytes.run(0x80, 300)
        static let access = Data("shelf-token".utf8)
        static let recordName = String(repeating: "5a", count: 32)
        /// The ids of two `added`s that had ended when the frozen key was made.
        static let ended = [HouseholdItemID(unchecked: HouseholdUnitBytes.run(0xe0, 16)),
                            HouseholdItemID(unchecked: HouseholdUnitBytes.run(0xf0, 16))]

        static func signingKey() throws -> Curve25519.Signing.PrivateKey {
            try Curve25519.Signing.PrivateKey(rawRepresentation: signingSeed)
        }

        static func agreementKey() throws -> Curve25519.KeyAgreement.PrivateKey {
            try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: agreementSeed)
        }

        static func recipeHeader() -> HouseholdRowHeader {
            HouseholdRowHeader(household: household, kind: HouseholdRowKind(.recipe), item: item, stamp: stamp)
        }

        static func groceryRow() throws -> HouseholdJointRow {
            let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(.grocery), item: item, stamp: stamp)
            return try HouseholdJointRow(header: header, body: Data("leeks".utf8))
        }
    }

    private func hex(_ data: Data) -> String { HouseholdUnitBytes.hex(data) }

    // MARK: - Frozen values

    private enum Frozen {
        static let signingPublicKey = "79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664"
        static let agreementPublicKey = "5869aff450549732cbaaed5e5df9b30a6da31cb0e5742bad5ad4a1a768f1a67b"
        static let recordNameAuthored = "55cbc1fb09eea3b38ca0270dd48115b165150bbe5be59fc05aceee95a7005a2e"
        static let recordNameJoint = "7f704e8dedd745ba043a7c5c5dae29fe47d22275464e2a585aa89fcb9cc1d8df"
        static let householdID = "9ec2dab82a1799597700ce1876a66d7e"
        static let foundedBody = """
            01404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f5869aff450549732cbaaed5e5df9b3\
            0a6da31cb0e5742bad5ad4a1a768f1a67b0000000b7368656c662d746f6b656e
            """
        static let statementID = "34b90fc9768491c572034cb40bf70264"
        static let linkBody = "050000000b7368656c662d746f6b656e"
        static let endingBody = """
            04b0b1b2b3b4b5b6b7b8b9babbbcbdbebf0002e0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfc\
            fdfeff
            """
        static let consentTranscript = """
            000000000000001b6665726e6c65742e686f757365686f6c642e726f737465722e7631101112131415161718191a1b1c\
            1d1e1f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafa0a1a2a3a4a5a6a7a8a9aaabac\
            adaeaf79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad0496645869aff450549732cbaaed5e5d\
            f9b30a6da31cb0e5742bad5ad4a1a768f1a67b0000000b7368656c662d746f6b656e000001a3185c5000000000030102\
            030405060708
            """
        static let draftUnsigned = """
            010001000101101112131415161718191a1b1c1d1e1f06726563697065a0a1a2a3a4a5a6a7a8a9aaabacadaeaf79b556\
            2e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664b0b1b2b3b4b5b6b7b8b9babbbcbdbebf000001\
            a3185c5000000000030102030405060708000000000004736f7570
            """
        static let draftTranscript = """
            00000000000000186665726e6c65742e686f757365686f6c642e726f772e763101000100010110111213141516171819\
            1a1b1c1d1e1f06726563697065a0a1a2a3a4a5a6a7a8a9aaabacadaeaf79b5562e8fe654f94078b112e8a98ba7901f85\
            3ae695bed7e0e3910bad049664b0b1b2b3b4b5b6b7b8b9babbbcbdbebf000001a3185c50000000000301020304050607\
            08000000000004736f7570
            """
        static let jointRow = """
            010001000102101112131415161718191a1b1c1d1e1f0767726f63657279b0b1b2b3b4b5b6b7b8b9babbbcbdbebf0000\
            01a3185c50000000000301020304050607080000000000056c65656b73
            """
        static let rowDigest = "6e398c06848f7575ad6ea1ec27300aede3536ee85eaadfb5ef4ddb4454c2c8b9"
        static let photoDigest = "c484265f4ce5daae68479c66ddb0989eb5c73f8e0f98ee00b80e5b994fc15fda"
        static let keyCommitment = "cf968a8309a0c745feab4cbf993a63a400263c8cfbfa288e7b0583aaf1447fc8"
        static let wrapItem = "cdab1705c0a39aa3fbe3131459a6891c"
        static let removalItem = "6366bebb3d52def9356b5930c011bc88"
        static let endedDigestOfNobody = "801d6e76445140674aeaf49464259783e37e113e4c960fa34e1a83f09d1ce0de"
        static let endedDigestOfTwo = "30a2dd5611634d2bab3df6f2f88e368939c3aeb72d946bdbb31c5cc5778bf0dc"
        static let certificateUnsigned = """
            0100000007c0c1c2c3c4c5c6c7c8c9cacbcccdcecf101112131415161718191a1b1c1d1e1fa0a1a2a3a4a5a6a7a8a9aa\
            abacadaeaf79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664000001a3185c5000000000\
            030102030405060708cf968a8309a0c745feab4cbf993a63a400263c8cfbfa288e7b0583aaf1447fc830a2dd5611634d\
            2bab3df6f2f88e368939c3aeb72d946bdbb31c5cc5778bf0dc
            """
        static let certificateTranscript = """
            00000000000000246665726e6c65742e686f757365686f6c642e6b65792d63657274696669636174652e763101000000\
            07c0c1c2c3c4c5c6c7c8c9cacbcccdcecf101112131415161718191a1b1c1d1e1fa0a1a2a3a4a5a6a7a8a9aaabacadae\
            af79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664000001a3185c500000000003010203\
            0405060708cf968a8309a0c745feab4cbf993a63a400263c8cfbfa288e7b0583aaf1447fc830a2dd5611634d2bab3df6\
            f2f88e368939c3aeb72d946bdbb31c5cc5778bf0dc
            """
        // Made once, with a random part. See the note at the top of the file.
        static let signedRow = """
            010001000101101112131415161718191a1b1c1d1e1f06726563697065a0a1a2a3a4a5a6a7a8a9aaabacadaeaf79b556\
            2e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664b0b1b2b3b4b5b6b7b8b9babbbcbdbebf000001\
            a3185c5000000000030102030405060708000000000004736f7570004090ce6d224fcdcd2376bf4ed96b5997667198bb\
            0b231c64f53c62cbee235e6b90d7b5d2511c8b2d2e5eb1229daef49947a1197ab1e7dfbdc3dca3d6b26666f707
            """
        static let certificate = """
            0100000007c0c1c2c3c4c5c6c7c8c9cacbcccdcecf101112131415161718191a1b1c1d1e1fa0a1a2a3a4a5a6a7a8a9aa\
            abacadaeaf79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664000001a3185c5000000000\
            030102030405060708cf968a8309a0c745feab4cbf993a63a400263c8cfbfa288e7b0583aaf1447fc830a2dd5611634d\
            2bab3df6f2f88e368939c3aeb72d946bdbb31c5cc5778bf0dc004067e0fdfd27e10d795fa988e4e6e883a00a1e7989dc\
            0bc207afeb60a7cb1312b5f7c4d6782a139ba5e3399447d7a348e0218ffb66afb7e8e8c13c5697c9cc4e02
            """
        static let sealedRow = """
            01c0c1c2c3c4c5c6c7c8c9cacbcccdcecf26bab7d916b637663e5e51553ded98ccfaa926f8e478a982b26c296e5713bd\
            0ae314a2296ee1cb10ff33e4c28d4352b0015da2f44e64bd48ce597f3918f4a3fc6c258f4c83094dfae09d26fc24652d\
            ab5a877ae05c8b5fabe676aae606bdfee3d50873af641f4709fc48d9386ed0a68df89530f80e1b526c505d96655b707c\
            f7304e0dc21a579118621556e1a1ea4eb0b9bb8798cd422283a4a60195b5328c3453c1fa733617457d606ed1c95ff035\
            ff6df3e608f9fe6d503eac68af08535a15e405b46ea8964d923f56e7c8d12cc4be59655af6e58e8e72e114cd85257891\
            43d6284a7e1c729b6bcfe416acba90c5c5b2544e16e38a0101af6c601a587adc2f7dca8b3ed7f173d268a60d9f1ec3cf\
            73728cac456b34f066d62a497eb6a725558d8f464549d043f20d76dc59d234e5873ed120c3a89f252966cc76515b5118\
            744a4d50a7a8ff1f19134202d6428c11fdd94c56ed16320fdea877c7500281148c39eabe09b8e40a6b16e2a368633890\
            b26b557d8dcb568271dedf9247ecb9df8b35168b406323eab29ec6fe6aa64019b9f9bd77b25a222bd03ee30fbb3d0f75\
            c890099a28bc328bf6a61417da2fcbd58283a9ebff72f2f3da9542947e2dbfc6cb3affa7bd22dc41183165362add1d67\
            272239545239aae155133c4119578e6d3bc0fa422750dc14bf2d89c86f1a92457f3b29210fed70df8948e0fc68d24b65\
            c785d068928e78d930fee8aab155bdc8aecfa706f334a2b8a08c65c38406bfb370182d1f1694ec6611d5f5157d1245e0\
            8857a7de24b32db78a471fa09a6e45473350e3f588a47fbb6a3c0d4d7947b24d33cb7ccb3619ebeb6666670c074b1fa7\
            cad57b6013a0af8224f63ea40fade678d99716111da0a0b263e19140d4d442b37ed39a8dd4aa7ff84cefda85e071045c\
            d5aa08530b74d4f1f8c9998f3954e18f7d9c7331cbee0f18d4f0b1df8d3a41a02cca028669d5a743c25f36aaf7183dd7\
            b489d04d16e6613e3360e50215c4f544d4699f56ecbe52d3dc5a6ea75fc6a9fd546121e9dc56c46ee98629d4c2f3466e\
            0d6d9ed8d256c4124e23ee0356c4e805428394abe1b08e15ab8bb571e40a3541fd2ecd83971c0f87321efff55f584453\
            46e5f6d14b4d3a5a726075b500705f3bc963ec494715ae39fe8c2129744e10931e8faa21fca64753d619c43268c3ed09\
            1709ad311f09315ebbdd3cab8c01f24a1871eb2ef8a7c76a810abe4907fc040940bca47461c06c294aa4090278991687\
            a37b53f500d42c042b9d36b99f735f6ab85fbe9a97d714e8d3dff4c71412ee8dc3177993d2b48e35e1ab84bb96bfa4b4\
            e5367ddb2f583915e367febd205ccbe57abb9da438f9f6170be4cc90ad061fd8bb430d336a39967cd84dbd02ce70706d\
            4d49d7f7b5e32e7682dc575fecb550c1
            """
        static let sealedPhoto = """
            01c0c1c2c3c4c5c6c7c8c9cacbcccdcecfd751df834bf09e438d41b1015ff899835df7c37773ae944deac1f59b2a2417\
            cb800106d514e5488e477d9092de67c2d0127c4fa8833572b1ff7ddeefbae128d58321642f580f1eae747e2f24e9dcd4\
            00c1776bc3e368d487292771da1c93e2a43d6bf2d31955a94bb8d0fcdaa3539d103fda9fcc59ddeec0917fadb55f80c8\
            ad789ed765121bf5ed517d5ab226d234923e14d37181376e703ef0011648aedb3243aa3bd645655aa5445d837013b44a\
            cdafbfa50eb8412c875bf00acfcec1a3af636cecc65417f6038efe7644924bd4ce4e734dc182c00df2a47c15a89bdcfb\
            57ebc942c8b1177698d24876728ca1dda1443a91b417c72fa0ad4cffe0838304253a24af031cc665877f4f947772ba0c\
            738b559930ac951356c2dd84dff04e0e158ee295b76a61d60e1af5f561e0ddf60c3f8f6244f0254cbbb950728c7aae80\
            c3a4861ba9b3a08d723d07765a43bdb91df2765009b74753019625fef2b390be309facd65832906c3fa6c95f9f74e014\
            c08d7b01159863ee0d94663724575b7e182c1f2d33fe53673510bd2dcfd81f431e79cb184dd3b614f7239e7bebf1636c\
            3f1451f7fdea896b44fc3d9cfa094680274c5ea242f8e7422cccf5c190855de09131da55d461152b21fb655cc0136cbe\
            bbb86aa02f135f174d8f6dd643a147f40fb4f03eb6f6655142524ccac8308eeeb065c6294861653d3f8018f839522d5e\
            15bfcf13324024e9dd16a39935b4d5b3b2185dc0c02b3c18a11bd48e0a5aea57d678d6d4ed4d85af1ccdd267628df22c\
            509ad19fdc306e0634526e89c8a4f3229e3e0afc8b6bb5a7206c3972aebf18f4eed1903d37753012a1c294bbbbbfacf4\
            f28d1bdf1bffd97426854a440f34280435fac6385004e0b3532d97346277e8253b9a9769d1ab395d4915c77364eb65b6\
            e8df94fb95fc2c905eb5a56677558794e32171c4b2d57ac85675c3ae192e9ba192544a3bb0ad23e3e9b148de1f4c4b11\
            e06ba41a71d48df0decf49bb8c15d7642fccbc5da9f0a5761e125af1eaeaf38979a86277932db18cbbf9c409216628b2\
            aefc3ea657c860180542ee07e773f8c2980769cc1a59799a2d7dc7ea01c1bdc63f7249a8a89f366434da9acc42467379\
            d07251571a28c1722db67d1e9d864dd3d75ea897e5ad18fc38efd51a52a7594d75504846ef150fd41ab15d4b14714bd6\
            338eae0ad79bb1c833104d4ca9cd1ace23b75d0b63135e0ece0f7aa392c7af3a0730cef68504172da1d70b497223b49f\
            82c6db55e0b1195dd9e46f248f50627049e21932ed39abf0062830cdd2af9aabfa67cd9a1345f748921d76a48d49fa40\
            e4c5ba12329ac4f15f3df66b5ce38464b228c1bd0d7bc1496ee3dac661ce639371f54f64116fd022933a9eb11751cb42\
            a5f1a0cd341cc6aef8803bcdd4003549
            """
        static let wrapBody = """
            000000eb0100000007c0c1c2c3c4c5c6c7c8c9cacbcccdcecf101112131415161718191a1b1c1d1e1fa0a1a2a3a4a5a6\
            a7a8a9aaabacadaeaf79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664000001a3185c50\
            00000000030102030405060708cf968a8309a0c745feab4cbf993a63a400263c8cfbfa288e7b0583aaf1447fc830a2dd\
            5611634d2bab3df6f2f88e368939c3aeb72d946bdbb31c5cc5778bf0dc004067e0fdfd27e10d795fa988e4e6e883a00a\
            1e7989dc0bc207afeb60a7cb1312b5f7c4d6782a139ba5e3399447d7a348e0218ffb66afb7e8e8c13c5697c9cc4e0279\
            b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664949ab9aa5fa524b98a512fd8520fa7fdc7\
            d9892786f95b0951b32315341d817d0000003ca9d0c56ae645a2248ab60c007685ef88617e4eee0a3f5504c1d8823b67\
            8177b177123c5bec40680c90c8e14dbcda35720cf1695466feddae2fb0b391
            """
        static let ring = """
            010001000000eb0100000007c0c1c2c3c4c5c6c7c8c9cacbcccdcecf101112131415161718191a1b1c1d1e1fa0a1a2a3\
            a4a5a6a7a8a9aaabacadaeaf79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664000001a3\
            185c5000000000030102030405060708cf968a8309a0c745feab4cbf993a63a400263c8cfbfa288e7b0583aaf1447fc8\
            30a2dd5611634d2bab3df6f2f88e368939c3aeb72d946bdbb31c5cc5778bf0dc004067e0fdfd27e10d795fa988e4e6e8\
            83a00a1e7989dc0bc207afeb60a7cb1312b5f7c4d6782a139ba5e3399447d7a348e0218ffb66afb7e8e8c13c5697c9cc\
            4e02707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f
            """
    }

    // MARK: - (a) Record names

    @Test func theRecordNameOfAFixedKeyKindAuthorAndItem() throws {
        let namer = try #require(HouseholdRecordNamer(nameKey: Fixed.nameKey))
        #expect(namer.name(kind: HouseholdRowKind(.recipe), author: Fixed.author, item: Fixed.item) == Frozen.recordNameAuthored)
        #expect(namer.name(kind: HouseholdRowKind(.grocery), author: nil, item: Fixed.item) == Frozen.recordNameJoint)
    }

    @Test func aRecordNameIsAnHMACOverTheLabelTheClassTheKindTheAuthorAndTheItem() throws {
        // Written out from the comment in HouseholdSealing.swift, with CryptoKit and nothing of the module's.
        var message = Data([0, 0, 0, 0, 0, 0, 0, 32]) + Data("fernlet.household.record-name.v1".utf8)
        message += Data([1]) + Data([0, 0, 0, 6]) + Data("recipe".utf8) + Fixed.author.bytes + Fixed.item.bytes
        let code = HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: Fixed.nameKey))
        #expect(hex(Data(code)) == Frozen.recordNameAuthored)
        var joint = Data([0, 0, 0, 0, 0, 0, 0, 32]) + Data("fernlet.household.record-name.v1".utf8)
        joint += Data([2]) + Data([0, 0, 0, 7]) + Data("grocery".utf8) + Fixed.item.bytes
        let jointCode = HMAC<SHA256>.authenticationCode(for: joint, using: SymmetricKey(data: Fixed.nameKey))
        #expect(hex(Data(jointCode)) == Frozen.recordNameJoint)
    }

    // MARK: - (b) The household id, (c) statement ids and bodies

    @Test func theFixedKeysHaveTheFrozenPublicKeys() throws {
        #expect(hex(try Fixed.signingKey().publicKey.rawRepresentation) == Frozen.signingPublicKey)
        #expect(hex(try Fixed.agreementKey().publicKey.rawRepresentation) == Frozen.agreementPublicKey)
    }

    @Test func theHouseholdIdOfAFixedFoundingStatement() throws {
        let founder = try Fixed.signingKey().publicKey.rawRepresentation
        let agreement = try Fixed.agreementKey().publicKey.rawRepresentation
        let body = HouseholdStatementBody.founded(nonce: Fixed.nonce, agreement: agreement, access: Fixed.access)
        #expect(hex(body) == Frozen.foundedBody)
        let id = HouseholdStatement.householdID(founder: founder, member: Fixed.author, stamp: Fixed.stamp, body: body)
        #expect(id.hex == Frozen.householdID)
    }

    @Test func theIdOfAFixedStatement() throws {
        let signer = try Fixed.signingKey().publicKey.rawRepresentation
        let body = HouseholdStatementBody.link(access: Fixed.access)
        #expect(hex(body) == Frozen.linkBody)
        #expect(HouseholdStatement.id(signer: signer, stamp: Fixed.stamp, body: body).hex == Frozen.statementID)
        // Written out: SHA-256 over the label behind a 64-bit length, then the signer, the stamp and
        // the body, each behind a 32-bit length; the first 16 bytes.
        var message = Data([0, 0, 0, 0, 0, 0, 0, 38]) + Data("fernlet.household.statement-id.hash.v1".utf8)
        message += Data([0, 0, 0, 32]) + signer
        message += Data([0, 0, 0, 20]) + HouseholdUnitBytes.hex("000001a3185c5000" + "00000003" + "0102030405060708")
        message += Data([0, 0, 0, UInt8(body.count)]) + body
        #expect(hex(Data(SHA256.hash(data: message).prefix(16))) == Frozen.statementID)
    }

    @Test func theBodiesOfAnEndingAndTheConsentTranscriptOfAnAdded() throws {
        let honored = Fixed.ended
        #expect(hex(HouseholdStatementBody.ending(takenOut: true, target: Fixed.item, honored: honored)) == Frozen.endingBody)
        #expect(hex(HouseholdStatementBody.ending(takenOut: false, target: Fixed.item, honored: honored))
            == "03" + Frozen.endingBody.dropFirst(2))
        let keys = try #require(HouseholdDeviceKeys(signing: try Fixed.signingKey().publicKey.rawRepresentation,
                                                    agreement: try Fixed.agreementKey().publicKey.rawRepresentation))
        let request = HouseholdAddRequest(household: Fixed.household, host: HouseholdUnitBytes.run(0x90, 32),
                                          member: Fixed.author, keys: keys, access: Fixed.access, stamp: Fixed.stamp)
        #expect(hex(request.consentTranscript) == Frozen.consentTranscript)
        #expect(FernletCryptoPurpose.Signature.householdRosterV1.signingBytes(request.consentTranscript) != nil)
        #expect(FernletCryptoPurpose.Signature.householdRowV1.signingBytes(request.consentTranscript) == nil)
    }

    // MARK: - (d) An authored draft

    @Test func theUnsignedBytesAndTheTranscriptOfAFixedAuthoredDraft() throws {
        let device = try Fixed.signingKey().publicKey.rawRepresentation
        let draft = try HouseholdAuthoredDraft(header: Fixed.recipeHeader(), author: Fixed.author, device: device,
                                               body: Data("soup".utf8))
        #expect(hex(draft.unsigned) == Frozen.draftUnsigned)
        #expect(hex(draft.transcript) == Frozen.draftTranscript)
        // The transcript is the label behind a 64-bit length, then the unsigned row, and nothing else.
        let label = Data([0, 0, 0, 0, 0, 0, 0, 24]) + Data("fernlet.household.row.v1".utf8)
        #expect(draft.transcript == label + draft.unsigned)
    }

    @Test func theUnsignedBytesFollowTheLayoutCommentFieldByField() throws {
        let device = try Fixed.signingKey().publicKey.rawRepresentation
        var expected = "01" + "0001" + "0001" + "01"            // layout, format, minReader, class authored
        expected += "101112131415161718191a1b1c1d1e1f"            // household
        expected += "06" + hex(Data("recipe".utf8))               // kind token
        expected += "a0a1a2a3a4a5a6a7a8a9aaabacadaeaf"            // author
        expected += hex(device)                                   // device signing key
        expected += "b0b1b2b3b4b5b6b7b8b9babbbcbdbebf"            // item
        expected += "000001a3185c5000" + "00000003" + "0102030405060708" // stamp
        expected += "00" + "00"                                   // state live, no photo
        expected += "00000004" + hex(Data("soup".utf8))           // body
        #expect(Frozen.draftUnsigned == expected)
    }

    @Test func aFixedJointRowIsTheseBytes() throws {
        let row = try Fixed.groceryRow()
        #expect(hex(row.bytes) == Frozen.jointRow)
        var expected = "01" + "0001" + "0001" + "02"
        expected += "101112131415161718191a1b1c1d1e1f"
        expected += "07" + hex(Data("grocery".utf8))
        expected += "b0b1b2b3b4b5b6b7b8b9babbbcbdbebf"
        expected += "000001a3185c5000" + "00000003" + "0102030405060708"
        expected += "00" + "00"
        expected += "00000005" + hex(Data("leeks".utf8))
        #expect(Frozen.jointRow == expected)
        let decoded = try HouseholdLastingRow.decode(HouseholdUnitBytes.hex(Frozen.jointRow))
        #expect(decoded == .joint(row))
    }

    // MARK: - Digests

    @Test func theDigestsAndDerivedIdsOfFixedInputs() throws {
        let row = HouseholdLastingRow.joint(try Fixed.groceryRow())
        #expect(hex(row.digest) == Frozen.rowDigest)
        #expect(hex(HouseholdSealer.photoDigest(Fixed.photo)) == Frozen.photoDigest)
        #expect(hex(HouseholdKey.commitment(to: Fixed.secret)) == Frozen.keyCommitment)
        let recipient = try Fixed.signingKey().publicKey.rawRepresentation
        #expect(HouseholdKeyWrap.item(key: Fixed.keyID, recipient: recipient).hex == Frozen.wrapItem)
        #expect(HouseholdReplica.removalItem(forRecordNamed: Fixed.recordName).hex == Frozen.removalItem)
    }

    @Test func theDigestOfWhoHasGoneIsFrozenAndDoesNotDependOnOrder() {
        #expect(hex(HouseholdRosterView.digest(ofEnded: [])) == Frozen.endedDigestOfNobody)
        #expect(hex(HouseholdRosterView.empty.endedDigest) == Frozen.endedDigestOfNobody)
        #expect(hex(HouseholdRosterView.digest(ofEnded: Fixed.ended)) == Frozen.endedDigestOfTwo)
        #expect(hex(HouseholdRosterView.digest(ofEnded: Fixed.ended.reversed())) == Frozen.endedDigestOfTwo)
        #expect(Frozen.endedDigestOfNobody != Frozen.endedDigestOfTwo)
    }

    // MARK: - (f) A frozen signed row

    @Test func theFrozenSignedRowStillDecodesAndVerifies() throws {
        let bytes = HouseholdUnitBytes.hex(Frozen.signedRow)
        let decoded = try HouseholdLastingRow.decode(bytes)
        guard case .authored(let row) = decoded else {
            Issue.record("the frozen signed row is no longer an authored row")
            return
        }
        #expect(row.bytes == bytes)
        #expect(row.header == Fixed.recipeHeader())
        #expect(row.author == Fixed.author)
        #expect(row.device == (try Fixed.signingKey().publicKey.rawRepresentation))
        #expect(row.body == Data("soup".utf8))
        #expect(row.signature.count == 64)
        // It is the fixed draft plus a signature length and the signature.
        #expect(hex(bytes.prefix(bytes.count - 66)) == Frozen.draftUnsigned)
        #expect(bytes.dropFirst(bytes.count - 66).prefix(2) == Data([0, 64]))
        // The signature is over the frozen transcript, checked here with CryptoKit alone.
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: row.device)
        #expect(key.isValidSignature(row.signature, for: HouseholdUnitBytes.hex(Frozen.draftTranscript)))
        // One changed byte and it no longer verifies.
        #expect(throws: HouseholdDecodingError.self) {
            try HouseholdLastingRow.decode(HouseholdUnitBytes.flipped(bytes, at: bytes.count - 70))
        }
    }

    // MARK: - (e) A frozen certificate, sealed row, sealed photo and wrap

    private func frozenKey() throws -> HouseholdKey {
        let certificate = try HouseholdKeyCertificate.decode(HouseholdUnitBytes.hex(Frozen.certificate))
        return try #require(HouseholdKey(certificate: certificate, secret: Fixed.secret))
    }

    @Test func theFrozenCertificateStillVerifies() throws {
        let key = try frozenKey()
        let certificate = key.certificate
        #expect(certificate.number == 7)
        #expect(certificate.id == Fixed.keyID)
        #expect(certificate.household == Fixed.household)
        #expect(certificate.makerMember == Fixed.author)
        #expect(certificate.maker == (try Fixed.signingKey().publicKey.rawRepresentation))
        #expect(certificate.madeAt == Fixed.stamp)
        #expect(hex(certificate.commitment) == Frozen.keyCommitment)
        #expect(hex(certificate.ended) == Frozen.endedDigestOfTwo)
        let bytes = HouseholdUnitBytes.hex(Frozen.certificate)
        #expect(hex(bytes.prefix(bytes.count - 66)) == Frozen.certificateUnsigned)
        #expect(hex(HouseholdKeyDraft.transcript(unsigned: HouseholdUnitBytes.hex(Frozen.certificateUnsigned))) == Frozen.certificateTranscript)
        let label = Data([0, 0, 0, 0, 0, 0, 0, 36]) + Data("fernlet.household.key-certificate.v1".utf8)
        #expect(Frozen.certificateTranscript == hex(label) + Frozen.certificateUnsigned)
    }

    @Test func theFrozenSealedRowStillOpensToTheFrozenRowBytes() throws {
        let key = try frozenKey()
        let payload = HouseholdUnitBytes.hex(Frozen.sealedRow)
        #expect(payload.count == 1024)
        #expect(payload.first == 1)
        #expect(payload.dropFirst().prefix(16) == Fixed.keyID.bytes)
        let opened = try HouseholdSealer.open(payload, name: Fixed.recordName, shelf: Fixed.shelf, household: Fixed.household, key: key)
        #expect(hex(opened) == Frozen.jointRow)
        #expect(throws: HouseholdCryptoError.openFailed) {
            try HouseholdSealer.open(payload, name: Fixed.recordName, shelf: Fixed.author, household: Fixed.household, key: key)
        }
        #expect(throws: HouseholdCryptoError.openFailed) {
            try HouseholdSealer.openPhoto(payload, name: Fixed.recordName, shelf: Fixed.shelf, household: Fixed.household, key: key)
        }
    }

    @Test func theFrozenSealedPhotoStillOpensToThePhoto() throws {
        let key = try frozenKey()
        let payload = HouseholdUnitBytes.hex(Frozen.sealedPhoto)
        #expect(payload.count == 1024)
        let opened = try HouseholdSealer.openPhoto(payload, name: Fixed.recordName, shelf: Fixed.shelf, household: Fixed.household, key: key)
        #expect(opened == Fixed.photo)
    }

    @Test func theFrozenWrapStillOpensForTheFixedPhone() throws {
        let key = try frozenKey()
        let wrap = try HouseholdKeyWrap.decode(HouseholdUnitBytes.hex(Frozen.wrapBody))
        #expect(wrap.certificate == key.certificate)
        #expect(wrap.body == HouseholdUnitBytes.hex(Frozen.wrapBody))
        let recipient = try #require(HouseholdDeviceKeys(signing: try Fixed.signingKey().publicKey.rawRepresentation,
                                                         agreement: try Fixed.agreementKey().publicKey.rawRepresentation))
        #expect(wrap.recipient == recipient.signing)
        #expect(wrap.item.hex == Frozen.wrapItem)
        let peer = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: wrap.ephemeral)
        let secret = try Fixed.agreementKey().sharedSecretFromKeyAgreement(with: peer)
        #expect(try wrap.open(sharedSecret: secret, recipient: recipient) == key)
    }

    @Test func theFrozenRingStillReads() throws {
        let ring = try HouseholdKeyRing(decoding: HouseholdUnitBytes.hex(Frozen.ring))
        #expect(ring.keys.count == 1)
        #expect(ring.keys[Fixed.keyID] == (try frozenKey()))
        #expect(hex(ring.encoded()) == Frozen.ring)
        // layout, a 16-bit count, then each certificate behind a 32-bit length and its 32-byte secret.
        #expect(Frozen.ring.hasPrefix("01" + "0001"))
        #expect(Frozen.ring.hasSuffix(hex(Fixed.secret)))
    }

    // MARK: - (g) Purposes

    @Test func theFourteenPurposeSpellings() {
        #expect(FernletCryptoPurpose.Signature.householdRowV1.rawValue == "fernlet.household.row.v1")
        #expect(FernletCryptoPurpose.Signature.householdRosterV1.rawValue == "fernlet.household.roster.v1")
        #expect(FernletCryptoPurpose.Signature.householdKeyCertificateV1.rawValue == "fernlet.household.key-certificate.v1")
        #expect(FernletCryptoPurpose.KeyDerivation.householdRowKeyV1.rawValue == "fernlet.household.row-key.v1")
        #expect(FernletCryptoPurpose.KeyDerivation.householdKeyWrapV1.rawValue == "fernlet.household.key-wrap.v1")
        #expect(FernletCryptoPurpose.HMAC.householdRecordNameV1.rawValue == "fernlet.household.record-name.v1")
        #expect(FernletCryptoPurpose.AEAD.householdRowV1.rawValue == "fernlet.household.row.aead.v1")
        #expect(FernletCryptoPurpose.AEAD.householdPhotoV1.rawValue == "fernlet.household.photo.aead.v1")
        #expect(FernletCryptoPurpose.AEAD.householdKeyWrapV1.rawValue == "fernlet.household.key-wrap.aead.v1")
        #expect(FernletCryptoPurpose.Hash.householdIDV1.rawValue == "fernlet.household.id.hash.v1")
        #expect(FernletCryptoPurpose.Hash.householdStatementIDV1.rawValue == "fernlet.household.statement-id.hash.v1")
        #expect(FernletCryptoPurpose.Hash.householdRowDigestV1.rawValue == "fernlet.household.row-digest.hash.v1")
        #expect(FernletCryptoPurpose.Hash.householdKeeperV1.rawValue == "fernlet.household.keeper.hash.v1")
        #expect(FernletCryptoPurpose.Hash.householdKeyCommitmentV1.rawValue == "fernlet.household.key-commitment.hash.v1")
    }

    @Test func noHouseholdPurposeIsAPrefixOfAnother() {
        let all = ["fernlet.household.row.v1", "fernlet.household.roster.v1", "fernlet.household.key-certificate.v1",
                   "fernlet.household.row-key.v1", "fernlet.household.key-wrap.v1", "fernlet.household.record-name.v1",
                   "fernlet.household.row.aead.v1", "fernlet.household.photo.aead.v1", "fernlet.household.key-wrap.aead.v1",
                   "fernlet.household.id.hash.v1", "fernlet.household.statement-id.hash.v1",
                   "fernlet.household.row-digest.hash.v1", "fernlet.household.keeper.hash.v1",
                   "fernlet.household.key-commitment.hash.v1"]
        #expect(Set(all).count == 14)
        for one in all {
            for other in all where one != other {
                #expect(!other.hasPrefix(one), "\(one) is a prefix of \(other)")
            }
        }
    }

    @Test func eachSignaturePurposeAcceptsOnlyATranscriptThatBeginsWithItsLengthThenItsSpelling() {
        let purposes = [(FernletCryptoPurpose.Signature.householdRowV1, "fernlet.household.row.v1"),
                        (FernletCryptoPurpose.Signature.householdRosterV1, "fernlet.household.roster.v1"),
                        (FernletCryptoPurpose.Signature.householdKeyCertificateV1, "fernlet.household.key-certificate.v1")]
        for (purpose, spelling) in purposes {
            let label = Data(spelling.utf8)
            let length = Data([0, 0, 0, 0, 0, 0, 0, UInt8(label.count)])
            let transcript = length + label + Data("what is signed".utf8)
            #expect(purpose.signingBytes(transcript) == transcript, "\(spelling)")
            #expect(purpose.signingBytes(length + label) == length + label)
            // The spelling without its length, a 32-bit length, a wrong length, and nothing at all.
            #expect(purpose.signingBytes(label + Data("what is signed".utf8)) == nil)
            #expect(purpose.signingBytes(Data([0, 0, 0, UInt8(label.count)]) + label) == nil)
            #expect(purpose.signingBytes(Data([0, 0, 0, 0, 0, 0, 0, UInt8(label.count + 1)]) + label + Data([0x2e])) == nil)
            #expect(purpose.signingBytes(Data()) == nil)
            // Another household purpose's transcript.
            for (other, otherSpelling) in purposes where otherSpelling != spelling {
                #expect(other.signingBytes(transcript) == nil, "\(otherSpelling) accepted a \(spelling) transcript")
            }
        }
    }

    // MARK: - (h) Tokens

    @Test func theKnownKindTokensAreFrozen() {
        #expect(HouseholdKnownKind.allCases.map(\.rawValue) == [
            "roster", "key-wrap", "member", "recipe", "product", "food", "household-name", "sharing-setting",
            "grocery", "basic", "gym-item", "house-item", "plant", "plant-drink", "pet", "walk-line", "departed-removal",
        ])
        #expect(HouseholdKnownKind.allCases.allSatisfy { HouseholdRowKind(token: $0.rawValue)?.known == $0 })
    }

    @Test func thePartTokensAreFrozen() {
        #expect(HouseholdPart.allCases.map(\.rawValue) == ["recipes", "products", "groceries", "home-gym", "house"])
    }

    @Test func theClassOfEveryKnownKindIsFrozen() {
        let authored: Set<String> = ["roster", "key-wrap", "member", "recipe", "product", "food"]
        for kind in HouseholdKnownKind.allCases {
            #expect((kind.rowClass == .authored) == authored.contains(kind.rawValue), "\(kind.rawValue)")
        }
        #expect(HouseholdRowClass.authored.rawValue == 1)
        #expect(HouseholdRowClass.joint.rawValue == 2)
        #expect(HouseholdRowState.live.rawValue == 0)
        #expect(HouseholdRowState.cleared.rawValue == 1)
        #expect(HouseholdRowState.removed.rawValue == 2)
        #expect(HouseholdFormat.layout == 1)
        #expect(HouseholdFormat.reader == 1)
        #expect(HouseholdFormat.body == 1)
        #expect(HouseholdSealer.version == 1)
        #expect(HouseholdKnownKind.walkLine.mergeRule == .dayFlag)
        #expect(HouseholdKnownKind.allCases.filter { $0.mergeRule == .dayFlag } == [.walkLine])
    }

    @Test func theBoundsThatAreOnTheWireAreFrozen() {
        #expect(HouseholdBounds.maxBodyBytes == 65_536)
        #expect(HouseholdBounds.maxPhotoBytes == 204_800)
        #expect(HouseholdBounds.minPayloadBytes == 1_024)
        #expect(HouseholdBounds.maxPayloadBytes == 262_144)
        #expect(HouseholdBounds.maxKindBytes == 40)
        #expect(HouseholdBounds.maxHonoredStatements == 128)
        #expect(HouseholdBounds.maxAccessBytes == 1_024)
        #expect(HouseholdBounds.maxMembers == 8)
        #expect(HouseholdBounds.maxDevicesPerMember == 3)
        #expect(HouseholdBounds.stampHoldSeconds == 86_400)
    }
}
