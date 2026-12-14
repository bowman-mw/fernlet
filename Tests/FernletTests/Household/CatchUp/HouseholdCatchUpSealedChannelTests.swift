// HouseholdCatchUpSealedChannelTests.swift
// The seal on every frame between two devices of a household (step 3a): its bytes, who can open what, and that
// somebody who stands between two phones and passes their frames on reads nothing that lasts.

import Combine
import CryptoKit
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold
@testable import FernletSocial
@testable import ProximityKit

/// Somebody who stands between two phones that do not hear each other: on the air for each with the other's codes,
/// and passing every frame on as it comes, both ways.
@MainActor
final class CatchUpRelay {
    private let sides: [CatchUpAirRadio]
    private var channels: [NetworkPeerChannel?] = [nil, nil]
    private var waiting: [[Data]] = [[], []]
    private var subscriptions: Set<AnyCancellable> = []

    /// Between `one` and `other`, which have their codes on the air.
    init(_ one: CatchUpPhone, _ other: CatchUpPhone, on air: CatchUpAir) {
        sides = [CatchUpAirRadio(label: "to \(one.label)", air: air), CatchUpAirRadio(label: "to \(other.label)", air: air)]
        let near = [sides[0].label: one.label, sides[1].label: other.label]
        air.isNear = { near[$0] == $1 || near[$1] == $0 }
        let phones = [one, other]
        for side in 0 ... 1 {
            sides[side].onPeerChannelReady = { [weak self] channel in self?.opened(side, channel) }
            // Somebody dialled with a code: the same code is for the other, so that one is dialled with it.
            sides[side].resolveDialer = { [weak self] code in
                guard let self, let caller = sides[side].handle(of: phones[side].up?.advertisedName ?? ""),
                      let callee = sides[1 - side].handle(of: phones[1 - side].up?.advertisedName ?? "") else { return nil }
                sides[1 - side].dial(callee, helloTag: code)
                return caller
            }
        }
        sides[0].advertise(other.codes, as: "fn-relay-0")
        sides[1].advertise(one.codes, as: "fn-relay-1")
    }

    private func opened(_ side: Int, _ channel: NetworkPeerChannel) {
        channels[side] = channel
        channel.inbound.sink { [weak self] frame in self?.pass(frame.data, to: 1 - side) }.store(in: &subscriptions)
        let early = waiting[side]
        waiting[side] = []
        for data in early { pass(data, to: side) }
    }

    private func pass(_ data: Data, to side: Int) {
        guard let channel = channels[side] else { return waiting[side].append(data) }
        // One after another: the fake air delivers at once.
        Task { try? await channel.send(data, to: channel.peer, mode: .reliable) }
    }
}

extension CatchUpPhone {
    /// The seal of this phone's line to `other`, as its radio makes it.
    func line(to other: CatchUpPhone, in household: HouseholdID) throws -> HouseholdCatchUpLineSeal {
        HouseholdCatchUpLineSeal(key: try identity.householdRadioLineKey(with: other.keys.agreement), household: household,
                                 me: keys.signing, other: other.keys.signing)
    }
}

@MainActor
@Suite(.serialized)
struct HouseholdCatchUpSealedChannelTests {
    private let household = HouseholdID(unchecked: HouseholdUnitBytes.run(0x10, 16))

    // MARK: - The bytes

    /// A frame worked out in another language from what the file's head says: frozen, or phones of two builds would hear
    /// nothing of each other.
    @Test func aFrameIsWhatTheLayoutSays() throws {
        let key = SymmetricKey(data: HouseholdUnitBytes.hex("7d6fc04258990f4e611fb772e017a9348a6f28337e9a8be820a82f050faf484e"))
        let one = HouseholdUnitBytes.run(0x60, 32), other = HouseholdUnitBytes.run(0x90, 32)
        let frame = HouseholdUnitBytes.hex("e0e1e2e3e4e5e6e7e8e9eaebe856fb9b38aec7bb822cea0ffda25e6f2fe9270981")
        #expect(HouseholdCatchUpLineSeal(key: key, household: household, me: other, other: one).open(frame) == Data("hello".utf8))
        // The key itself: X25519 of 01…20 and 41…60 under the label, by the book.
        let mine = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: HouseholdUnitBytes.run(0x01, 32))
        let theirs = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: HouseholdUnitBytes.run(0x41, 32))
        let derived = try mine.sharedSecretFromKeyAgreement(with: theirs.publicKey).hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: Data("fernlet.household.radio.line.v1".utf8), sharedInfo: Data(), outputByteCount: 32)
        #expect(derived == key)
    }

    /// The door derives that key on both sides, and never the secret the codes are made with.
    @Test func bothSidesHaveOneKey() throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, c) = (try home.phone("a"), try home.phone("b"), try home.phone("c"))
        let key = try a.identity.householdRadioLineKey(with: b.keys.agreement)
        #expect(key == (try b.identity.householdRadioLineKey(with: a.keys.agreement)))
        #expect(key != (try a.identity.householdRadioPairSecret(with: b.keys.agreement)))
        #expect(key != (try a.identity.householdRadioLineKey(with: c.keys.agreement)))
        let mine = Curve25519.KeyAgreement.PrivateKey()
        let byHand = try mine.sharedSecretFromKeyAgreement(with: try Curve25519.KeyAgreement.PublicKey(rawRepresentation: a.keys.agreement))
            .hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("fernlet.household.radio.line.v1".utf8), sharedInfo: Data(), outputByteCount: 32)
        #expect(try a.identity.householdRadioLineKey(with: mine.publicKey.rawRepresentation) == byHand)
        #expect(throws: (any Error).self) { try a.identity.householdRadioLineKey(with: Data([1, 2])) }
    }

    @Test func onlyTheOtherDeviceOfThisLineOpensAFrame() throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, c) = (try home.phone("a"), try home.phone("b"), try home.phone("c"))
        let frame = Data("who are you".utf8)
        let sealed = try a.line(to: b, in: household).seal(frame)
        #expect(sealed.count == frame.count + HouseholdCatchUpLineSeal.overhead)
        #expect(try b.line(to: a, in: household).open(sealed) == frame)
        #expect(try a.line(to: b, in: household).seal(frame) != sealed, "never the same twice")
        #expect(try a.line(to: b, in: household).open(sealed) == nil, "sent back")
        #expect(try b.line(to: a, in: .random()).open(sealed) == nil, "another household")
        #expect(try b.line(to: c, in: household).open(sealed) == nil, "not c's")
        #expect(try c.line(to: a, in: household).open(sealed) == nil, "not for c")
        for index in [0, 12, sealed.count - 1] {
            #expect(try b.line(to: a, in: household).open(HouseholdUnitBytes.flipped(sealed, at: index)) == nil)
        }
        for junk in [Data(), Data(count: 28), sealed.dropLast(), Data(count: HouseholdCatchUpLineSeal.maxFrameBytes + 1), frame] {
            #expect(try b.line(to: a, in: household).open(Data(junk)) == nil)
        }
    }

    /// The largest message there is, as ProximityKit writes it, is within what a line takes.
    @Test func theLargestMessageGetsAcross() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b) = (try home.phone("a"), try home.phone("b"))
        // Nothing a compressor could make smaller.
        var random = SystemRandomNumberGenerator()
        let most = Data((0 ..< HouseholdTodayBounds.maxMessageBytes).map { _ in UInt8.random(in: .min ... .max, using: &random) })
        let body = try a.identity.seal(HouseholdCatchUpWire.payload(most), to: b.keys.agreement, format: .wire2)
        let envelope = try ProximityIdentityEnvelope.signed(
            identityService: a.identity, senderDisplayName: "", payloadTypeToken: HouseholdCatchUpWire.token,
            payloadEncryption: .sealedTo(recipientKeyAgreementPublicKey: b.keys.agreement),
            payloadSummary: PayloadSummary(title: HouseholdCatchUpWire.title), payload: body)
        let frame = try JSONEncoder().encode(envelope)
        let sealed = try a.line(to: b, in: household).seal(frame)
        #expect(sealed.count < HouseholdCatchUpLineSeal.maxFrameBytes * 3 / 4, "\(sealed.count) bytes")
        #expect(try b.line(to: a, in: household).open(sealed) == frame)
    }

    // MARK: - On the air

    /// What would tell somebody who this is, or that it is a household's catch-up: both lasting keys and the fingerprint of
    /// each phone, the payload's token and its title, as they are, in base 64 and in hex.
    private func secrets(of phones: [CatchUpPhone]) -> [Data] {
        let keys = phones.flatMap { [$0.keys.signing, $0.keys.agreement] }
        let texts = keys.flatMap { [$0.base64EncodedString(), HouseholdUnitBytes.hex($0)] }
            + phones.map { IdentityService.fingerprint(of: $0.keys.signing) } + [HouseholdCatchUpWire.token, HouseholdCatchUpWire.title, "fernlet", "FPT2"]
        return keys + texts.map { Data($0.utf8) }
    }

    /// The secrets in `frames`. JSON writes a "/" as "\/", so each is looked for with and without.
    private func found(_ secrets: [Data], in frames: [Data]) -> Set<Data> {
        var found: Set<Data> = []
        for frame in frames {
            let plain = Data(frame.filter { $0 != 0x5c })
            for secret in secrets where frame.range(of: secret) != nil || plain.range(of: secret) != nil { found.insert(secret) }
        }
        return found
    }

    /// A stranger stands between two phones that do not hear each other, and answers each with the other's codes. The
    /// two catch up through them, and not one frame they passed on says who either is.
    @Test func whoeverPassesTheFramesOnReadsNothingThatLasts() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        try await home.live(["me", "sam"])
        let stew = try await home.cook("me", bytes: 40_000), soup = try await home.cook("sam")
        let (me, sam) = (home.the("me"), home.the("sam"))
        home.air.isNear = { _, _ in false }
        me.radio?.start()
        sam.radio?.start()
        #expect(await comesTrue { me.codes.count == 24 && sam.codes.count == 24 })
        let relay = CatchUpRelay(me, sam, on: home.air)
        #expect(await comesTrue { me.radio?.meetings.count == 1 && sam.radio?.meetings.count == 1 })
        me.radio?.tick()
        me.pass(10)
        #expect(await comesTrue { me.caughtUp.count == 1 && sam.caughtUp.count == 1 })
        #expect(await home.items("me") == [stew, soup])
        #expect(await home.items("sam") == [stew, soup])
        let frames = home.air.frames.map(\.data), all = secrets(of: [me, sam])
        #expect(frames.count > 20)
        #expect(found(all, in: frames).isEmpty)
        // And they are there to be found, inside: what a frame holds once one of the two has opened it.
        let lines = [try me.line(to: sam, in: home.household), try sam.line(to: me, in: home.household)]
        let inside = frames.compactMap { frame in lines.lazy.compactMap { $0.open(frame) }.first }
        #expect(inside.count == frames.count, "every frame, from the first one on")
        #expect(found(all, in: inside).count >= 6, "both keys of both, the token and the title")
        withExtendedLifetime(relay) {}
    }

    /// Somebody who knows a phone's public keys, and even has an envelope made for it, gets nothing to its coordinator
    /// without a private key of one of the two: what is not sealed on this line is dropped, and the catch-up goes on.
    @Test func aFrameFromAnybodyElseNeverReachesTheCoordinator() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, c) = (try home.phone("a"), try home.phone("b"), try home.phone("c"))
        let air = CatchUpAirRadio(label: "a", air: home.air)
        let raw = air.channel(for: PeerHandle(id: UUID(), displayHint: "b", discoveryInfo: nil, advertisedFingerprint: nil))
        let channel = HouseholdCatchUpSealedChannel(raw, line: try a.line(to: b, in: household))
        var heard: [InboundPeerFrame] = []
        let subscription = channel.inbound.sink { heard.append($0) }
        let envelope = Data(#"{"hello":1}"#.utf8)
        raw.receive(envelope, at: Date())
        raw.receive(try c.identity.seal(envelope, to: a.keys.agreement), at: Date())
        raw.receive(try c.line(to: a, in: household).seal(envelope), at: Date())
        raw.receive(try a.line(to: b, in: household).seal(envelope), at: Date())
        #expect(heard.isEmpty)
        let sealed = try b.line(to: a, in: household).seal(envelope)
        raw.receive(sealed, at: Date(timeIntervalSince1970: 5))
        #expect(heard.map(\.data) == [envelope])
        #expect(heard.first?.bytesReceived == sealed.count && heard.first?.receivedAt == Date(timeIntervalSince1970: 5))
        subscription.cancel()
    }
}
