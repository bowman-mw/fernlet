// HouseholdUnitFrozenBytesTests.swift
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

// WHY THIS SUITE IS NOT NAMED "...GoldenTests" YET. `CIGateSelectorBoundaryTests.everyWireGoldenSuiteIsGated`
// demands every suite so named on a gated line of the S3 wall workflow, with a floor measured on a
// Mac. These bytes are not on any wire yet: nothing in the app uses the household core, and no
// phone signs or opens them. Before the first build that does (household step 2e), rename this suite
// to `HouseholdGoldenTests`, put it on the crypto-goldens line with its measured floor, and add its
// row to Tests/suite-inventory.tsv. From then on a failing vector is a format decision, never
// re-pinned from Swift's output.

import CryptoKit
import FernletCrypto
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdUnitFrozenBytesTests {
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
        static let addedBody = """
            02a0a1a2a3a4a5a6a7a8a9aaabacadaeaf79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad0496\
            645869aff450549732cbaaed5e5df9b30a6da31cb0e5742bad5ad4a1a768f1a67b0000000b7368656c662d746f6b656e\
            02e0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff0040303132333435363738393a3b3c\
            3d3e3f404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c\
            6d6e6f
            """
        static let firstPhoneMemberID = "f10b273ed35a12159d860267c60840ba"
        static let consentTranscript = """
            000000000000001b6665726e6c65742e686f757365686f6c642e726f737465722e7631101112131415161718191a1b1c\
            1d1e1f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeafa0a1a2a3a4a5a6a7a8a9aaabac\
            adaeaf79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad0496645869aff450549732cbaaed5e5d\
            f9b30a6da31cb0e5742bad5ad4a1a768f1a67b0000000b7368656c662d746f6b656e000001a3185c5000000000030102\
            03040506070802e0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff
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
            a3185c5000000000030102030405060708000000000004736f75700040b3dbfe48b8d84d2cb4cd5a1181b2df3e235932\
            f5ae9b9931a8676f9963b942f62d344711261d48329f0cadc7ec9b3d307ebb35c6c1ecb8b881e81ad7555e7107
            """
        static let certificate = """
            0100000007c0c1c2c3c4c5c6c7c8c9cacbcccdcecf101112131415161718191a1b1c1d1e1fa0a1a2a3a4a5a6a7a8a9aa\
            abacadaeaf79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664000001a3185c5000000000\
            030102030405060708cf968a8309a0c745feab4cbf993a63a400263c8cfbfa288e7b0583aaf1447fc830a2dd5611634d\
            2bab3df6f2f88e368939c3aeb72d946bdbb31c5cc5778bf0dc00405f9af2fae49693734aebcf37219b9010f9dc24f9f2\
            ffe2d6fd3e89e1a937e53b76eeb638ebf1152cb3bee5cc3d8df48f79bb0dade7ec4873670ab762fa494b0c
            """
        static let sealedRow = """
            01c0c1c2c3c4c5c6c7c8c9cacbcccdcecfa9eab64da914a41304f131041f72b19892425a7ae6ee43897f1b2a4eafade7\
            c893f946daf11aeb86685e2d44d25feaba3d9509e38ec933bfbf6b96f3311f3f1bb1229c214ad28366957d5f0d90df05\
            09a08cb6e9a6b4bcdfabb95057f0858dd4219e5a395b1b92eb91b20ee75020345bc5c66d2640b3165944a25b7a67a099\
            f0e2fe10f8455394048c42239a2f59eb99c279a4c2e9108b156ec2b7da8d68ed01b914f40eb9d5d4425ffb1afe1df29e\
            b74bcbe19dbea6d1bb3b5f0441b8b0a2addbe709e897df561b6a7566c3aaee558d4ad19268397196f32c750bdbbab0c9\
            a2664e54b3e61883085ab0f5e8bdf150a2ff50a794aaac3d8db81d689e8439141d01284ccecb3358e2b9aa5b702652dd\
            8168c76cbd6b8f490f31196555dce173424340f24e656ce55880e36f30ca5f1bf77b65bdc314b0d6d9d694debb66ff4a\
            ca5caae33654142124d95338dd08af9e00ff4dbca9258135da0ebadee7e45bf28e32056282d57e70a04f040ba60b4876\
            203d8b9b5927b39093193fdc6d60ca34bdf29b176c770a51b3d7ea270fa290dc88d9262c7d8161ce6c02e3fde1693d62\
            a7002ebf5be7546624af03e0e441db7a17407bfe24e3ee2438d356f5fb1fc5c83c0875d38e478772dcc3a9ed9ea0532a\
            883aeac811812aba130d6ede6a486937f47ddbf22ea614b1cf210e6153d6c059281ca2349f06b0fdfca8703c7365430b\
            2cb1388027426c2c36ae888859bddb21454c3ad98817a33ac20ac67ba33bc984e3e06cfeb0c235897c03b02524dfd7a3\
            2d65699b5071776a50e5a49f622165f9147110fec9f76c10bd1bdf39a994cb5d3e120c24f77282d639f2cf6df35c694a\
            b35bbd323351a81890c2c9c856aba1a35ba3b0e97cc6ab7a7f573f77588b0fe558ed3eec90b0475be277820c74882f16\
            b9a90a8bcc7dad1280137269d5ab1e3363251e268f8c4b91cc907ff1d7a5ad01ffb039f689626752562ca7cfc3340348\
            34e9f67914fcfdbdafee7e582d78d082adb516a22794761709bdc573aa4a5d617796d654e0dd61e0ca2f6fd31945e1cd\
            a0af3ca4a2c0ad47b75d881f28fa829529fcdac5b63b00384adfa0a48ddccdd8154d07ee297857672a348ff4ae9c2fbe\
            3271adda9075f209c30fab24b93bc8fbdfbdea6ac2f11f2cef282104eba96be0650aa74a082f987045469a6c0c3381bc\
            e3687ce28320fe8a2c6035c4d8be36c678eeef0c845ee49cb6373df65cfa7a9ea7f5c6cfa0cdc32c6a048746ed0ab97d\
            da52aad346a8a9416333526713fc1f4232e3a30e65e955e09d0b1140e30db4435b18215be2145bf48831d8c1339ab864\
            66e8812a478afbb866bee356a1583e159cb5012cf767018863ef05551cd4a1689c160dee92b4f86d54c5fe43d3215a77\
            66a84ccf8e2e652024e5da5abe670608
            """
        static let sealedPhoto = """
            01c0c1c2c3c4c5c6c7c8c9cacbcccdcecf4fce0b61abd3463a58047eb2c6ccf44348110051e73b4d2f63059e14619dca\
            43134dda99c320a336c3883944139fcbfe9153dd00b0348fe34400af3dc8e948426250ec8b8a70ffb552aee79f36d1c3\
            76d4ceefde34711af2f63d2cad81aafba31a239513935e0f46566e20d2216331285dcb7e402694879eb655ead201f381\
            be1510dfd05ba822387e1b1447409e59afb0bd30cccd1f6dc5e4ea790b221bb6e8f22b0c2d2c953cdf43a8bf50e24600\
            3bae44cf5fe30d1bd011a002bba17a52ae37807f98117c061fb2a136ec3563f56c18d0ec0e02b800c007109489d5fee9\
            4387f4b51a22c7f81202eb59e3bda45d7c6432f14de836ff7caa929200674961eb1b980e29aa4cbf184264844fabc992\
            fcfa3e7767a49a7cf962d46fb2176ceef7279e52bc2d340ea4d5684fd6264d23a8fc4748f735abe5b3ca4379a7b2f72c\
            996b3fa058d9ca59b3605fb98d3848abc662e246e56689822eed25ea04922662a6e775f0f1aef3af14d150155c54f639\
            7943425a49f1b608e2c131a8fd3680de62ec6df45d09be5c3ccf48072cad220799398b29e6801cbc5291d8cc23c7426c\
            f8860588ea8eb88f90ff798374242077150d09f4f1991cc5edd954a0c123f1877b1c9632dbccd8d9fefbc5dcf90cf5b0\
            5f3660ce6cc82e38a32bf0c2f76dec5e6d6e5fd66fc6d6daec914e68154b93a80d1772b0eeb6719a7693959f459fe2b4\
            26bb3dfea3aa4de6758f3b8de28c08d10939c06ab3e4001abb5a35f1f6530d3428dfd9cbe04c52a17318a8b4617f38c0\
            05a427b3dbdd11f3a49657ba6a890600439002c8a9cfac6358695e065c8537969f016fe6e60498ad4905bf4c4f32bbe4\
            cd7bbc38865b10d9e93dcc77468f32630b66d9d85e838eed2551e229a22d74d1b37a0c43680bfb269411fe1b7fad19df\
            0b69716ee12b07e3e9d14a2474dd3381414d0d8576465e96e0641dfe5e0855d19e639b1d4e78d0e0365f74fafa4ffd6d\
            7279a9c25f0f32b1c83c2681addbd97265cf325411d01943a51e55c06847fb7cce24fe599391f81f0d8c522c24c2ff03\
            85a535964168beec6d16525d1c428947c118e6ccc6b670f7b2e7ce47bea4812f4e62fd87f4e7dc2fdd5f308e720b15ab\
            0d7b0f26c3d8bb6ce9b5a3c4ffb353147fe5dc9557ef2300e98df94f70c7e96e6c8f4f44351824d2ccc0ecb3b2099e86\
            c363ec3213788b31107d5b3c4ac13896b4096b799f63d1db58fba7352ee870f5eae7a7b14521b40e4565ab740f264495\
            5f3b85359536dc88ffeccb4d3e92798bb313f1ee7326e2c06e4310779ac41900848b479ce36bf0ac9eeb1658eea86616\
            1601d8b62d21dde8be7c72f0a9af9382ef9083b4417c2c1986c6e0f89b89e3ec3d6faf3b392bac5f98be95c29217c0e2\
            0bd2fc2cb3e9c95af6f08c9f12f894ed
            """
        static let wrapBody = """
            000000eb0100000007c0c1c2c3c4c5c6c7c8c9cacbcccdcecf101112131415161718191a1b1c1d1e1fa0a1a2a3a4a5a6\
            a7a8a9aaabacadaeaf79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664000001a3185c50\
            00000000030102030405060708cf968a8309a0c745feab4cbf993a63a400263c8cfbfa288e7b0583aaf1447fc830a2dd\
            5611634d2bab3df6f2f88e368939c3aeb72d946bdbb31c5cc5778bf0dc00405f9af2fae49693734aebcf37219b9010f9\
            dc24f9f2ffe2d6fd3e89e1a937e53b76eeb638ebf1152cb3bee5cc3d8df48f79bb0dade7ec4873670ab762fa494b0c79\
            b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad0496649d84722db72613b79ed9732b076edaab2d\
            0b66f000b3db721e21a5fa2b8c21240000003c51c4d90eb576939d27b8c074922d328902014417273950dbaf99008d58\
            8a7369dfb5cb35a7a2f21b155cc97bd0581e01ff3509d936e5800de43cc29c
            """
        static let ring = """
            010001000000eb0100000007c0c1c2c3c4c5c6c7c8c9cacbcccdcecf101112131415161718191a1b1c1d1e1fa0a1a2a3\
            a4a5a6a7a8a9aaabacadaeaf79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664000001a3\
            185c5000000000030102030405060708cf968a8309a0c745feab4cbf993a63a400263c8cfbfa288e7b0583aaf1447fc8\
            30a2dd5611634d2bab3df6f2f88e368939c3aeb72d946bdbb31c5cc5778bf0dc00405f9af2fae49693734aebcf37219b\
            9010f9dc24f9f2ffe2d6fd3e89e1a937e53b76eeb638ebf1152cb3bee5cc3d8df48f79bb0dade7ec4873670ab762fa49\
            4b0c707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f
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

    @Test func theMemberIdOfAFixedFirstPhone() throws {
        let phone = try Fixed.signingKey().publicKey.rawRepresentation
        #expect(HouseholdMemberID(firstPhone: phone).hex == Frozen.firstPhoneMemberID)
        // Written out: SHA-256 over the household-id label behind a 64-bit length, then the byte 02
        // and the signing key, each behind a 32-bit length; the first 16 bytes.
        var message = Data([0, 0, 0, 0, 0, 0, 0, 28]) + Data("fernlet.household.id.hash.v1".utf8)
        message += Data([0, 0, 0, 1, 0x02]) + Data([0, 0, 0, 32]) + phone
        #expect(hex(Data(SHA256.hash(data: message).prefix(16))) == Frozen.firstPhoneMemberID)
    }

    /// A device's own row (step 2c): its item is a digest of the device's signing key, inner tag 03 under
    /// the household id label, and its body is one byte saying what the device is.
    @Test func theItemAndBodyOfADevicesOwnRow() {
        let key = Data(repeating: 0x11, count: 32)
        #expect(HouseholdDeviceRow.item(for: key).hex == "4e641e073b25d5f3cdc43ec620ee95e1")
        var message = Data([0, 0, 0, 0, 0, 0, 0, 28]) + Data("fernlet.household.id.hash.v1".utf8)
        message += Data([0, 0, 0, 1, 0x03]) + Data([0, 0, 0, 32]) + key
        #expect(hex(Data(SHA256.hash(data: message).prefix(16))) == "4e641e073b25d5f3cdc43ec620ee95e1")
        #expect(HouseholdDeviceKind.allCases.map(\.rawValue) == [0, 1, 2])
        #expect(HouseholdDeviceRow.body(.iPad) == Data([2]))
        #expect(HouseholdDeviceRow.kind(of: Data([9])) == .unknown)
        #expect(HouseholdKnownKind.device.part == nil)
    }

    /// The codes that add one's own device (step 2c): their head, steps, life and the account digest. A
    /// code is shown by one build and read by another (an iPad a release behind), so these are on the wire.
    @Test func theDeviceCodesHeadStepsLifeAndAccountDigest() throws {
        #expect(HouseholdDeviceCode.version == 1)
        #expect([HouseholdDeviceCode.Step.offer, .request, .consent, .keys, .again].map(\.rawValue) == [1, 2, 3, 4, 5])
        #expect(HouseholdDeviceCode.lifeSeconds == 300)
        #expect(HouseholdDeviceCode.numberByteCount == 16)
        #expect(HouseholdDeviceCodePieces.version == 1)
        #expect(HouseholdDeviceCodePieces.pieceBytes == 700)
        #expect(HouseholdDeviceCodePieces.headerBytes == 37)
        let number = Data(repeating: 0x22, count: 16)
        let keys = try #require(HouseholdDeviceKeys(signing: Data(repeating: 0x33, count: 32), agreement: Data(repeating: 0x44, count: 32)))
        let offer = HouseholdDeviceCode.offerDigest(number: number, account: "_acc-sam", keys: keys)
        #expect(hex(offer) == "b148612020cd51562621bb2eaae8c85f83c06e6dcb62608533c4444eae90b37d")
        let request = HouseholdDeviceCode.requestDigest(number: number, account: "_acc-sam", newDevice: keys.signing)
        #expect(hex(request) == "2ba526d4abada3ea2347a13c0cc80012ef32cf4bb0877da2cf1179ddfb51061a")
        #expect(HouseholdDeviceCode.head(.keys, number: Data(repeating: 0x22, count: 16)) == Data([1, 4]) + Data(repeating: 0x22, count: 16))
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
                                          member: Fixed.author, keys: keys, access: Fixed.access, stamp: Fixed.stamp,
                                          after: Fixed.ended)
        #expect(hex(request.consentTranscript) == Frozen.consentTranscript)
        // An `added` body: type 2, the member, the two keys, the access token, the endings relied on, the consent.
        #expect(hex(HouseholdStatementBody.added(request, consent: HouseholdUnitBytes.run(0x30, 64))) == Frozen.addedBody)
        #expect(Frozen.addedBody.hasPrefix("02" + Fixed.author.hex + Frozen.signingPublicKey + Frozen.agreementPublicKey))
        #expect(Frozen.addedBody.hasSuffix("0040" + hex(HouseholdUnitBytes.run(0x30, 64))))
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

    @Test func theHouseholdsPurposeSpellings() {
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
        // Step 2b: the names of a person's own zones, and the drawer.
        #expect(FernletCryptoPurpose.KeyDerivation.householdDrawerKeyV1.rawValue == "fernlet.household.drawer-key.v1")
        #expect(FernletCryptoPurpose.HMAC.householdZoneNameV1.rawValue == "fernlet.household.zone-name.v1")
        #expect(FernletCryptoPurpose.HMAC.householdDrawerRecordNameV1.rawValue == "fernlet.household.drawer-record-name.v1")
        #expect(FernletCryptoPurpose.AEAD.householdDrawerRowV1.rawValue == "fernlet.household.drawer-row.aead.v1")
    }

    @Test func noHouseholdPurposeIsAPrefixOfAnother() {
        let all = ["fernlet.household.row.v1", "fernlet.household.roster.v1", "fernlet.household.key-certificate.v1",
                   "fernlet.household.row-key.v1", "fernlet.household.key-wrap.v1", "fernlet.household.record-name.v1",
                   "fernlet.household.row.aead.v1", "fernlet.household.photo.aead.v1", "fernlet.household.key-wrap.aead.v1",
                   "fernlet.household.id.hash.v1", "fernlet.household.statement-id.hash.v1",
                   "fernlet.household.row-digest.hash.v1", "fernlet.household.keeper.hash.v1",
                   "fernlet.household.key-commitment.hash.v1", "fernlet.household.drawer-key.v1",
                   "fernlet.household.zone-name.v1", "fernlet.household.drawer-record-name.v1",
                   "fernlet.household.drawer-row.aead.v1"]
        #expect(Set(all).count == 18)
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
            "grocery", "basic", "gym-item", "house-item", "plant", "plant-drink", "pet", "walk-line", "departed-removal", "device",
            "member-look",
        ])
        #expect(HouseholdKnownKind.allCases.allSatisfy { HouseholdRowKind(token: $0.rawValue)?.known == $0 })
    }

    @Test func thePartTokensAreFrozen() {
        #expect(HouseholdPart.allCases.map(\.rawValue) == ["recipes", "products", "groceries", "home-gym", "house"])
    }

    @Test func theClassOfEveryKnownKindIsFrozen() {
        let authored: Set<String> = ["roster", "key-wrap", "member", "recipe", "product", "food", "device", "member-look"]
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
