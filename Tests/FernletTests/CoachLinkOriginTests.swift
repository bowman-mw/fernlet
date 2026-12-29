import CryptoKit
@testable import FernletCoachLink
import FernletCoachPairing
import FernletDomainModel
import Foundation
import Testing

/// Who a link is from and for whom, by the coach's signature on it. **The saved link is never changed.**
struct CoachLinkOriginTests {
    private static let sam = CoachLinkSamples.coachID, alex = CoachLinkSamples.id(0xAD), jo = CoachLinkSamples.id(0xAE)

    private static func key(_ seed: UInt8) throws -> Curve25519.Signing.PrivateKey { try .init(rawRepresentation: Data(repeating: seed, count: 32)) }

    private static func known(_ seed: UInt8 = 2, id: UUID = sam, myID: UUID? = alex) throws -> CoachLinkKnownCoach {
        CoachLinkKnownCoach(id: id, key: try key(seed).publicKey.rawRepresentation, myID: myID)
    }

    /// What the phone reads of a link that `seed`'s coach signed for `addressee`.
    private static func read(for addressee: UUID? = alex, _ content: CoachLinkContent = .plan(CoachLinkSamples.plan), signedBy seed: UInt8? = 2) throws -> CoachLink {
        let link = CoachLink(id: CoachLinkSamples.id(9), made: CoachLinkSamples.made, coach: CoachLinkSamples.coach, addressee: addressee, content: content)
        let url = try CoachLinkWriter.url(for: link, signedBy: try seed.map { CoachLastingKey(try key($0)) })
        return try CoachLinkReader.read(url, now: CoachLinkSamples.made)
    }

    @Test("A signed link is the coach's, and says whom it is for")
    func whoseItIs() throws {
        for content in [CoachLinkContent.plan(CoachLinkSamples.plan), .recipe(CoachLinkSamples.recipe)] {
            let link = try Self.read(content)
            #expect(link.addressee == Self.alex && link.content == content)
            #expect(try link.origin(among: [Self.known(7, id: Self.jo), Self.known()]) == .yours(coach: Self.sam))
            #expect(try link.origin(among: [Self.known(myID: Self.jo)]) == .someoneElses(coach: Self.sam))
            #expect(try link.origin(among: [Self.known(myID: nil)]) == .cannotTellWhose(coach: Self.sam))
            #expect(try Self.read(for: nil, content).origin(among: [Self.known()]) == .anyones(coach: Self.sam))
        }
    }

    @Test("A link is nobody's without a good signature by the coach it names")
    func nobodysLinks() throws {
        #expect(try Self.read(signedBy: nil).origin(among: [Self.known()]) == .nobodyKnown)
        #expect(try Self.read(signedBy: 3).origin(among: [Self.known()]) == .nobodyKnown, "someone else's key")
        #expect(try Self.read().origin(among: []) == .nobodyKnown)
        // The coach has a new key since, and the old one counts no more.
        #expect(try Self.read().origin(among: [Self.known(5)]) == .nobodyKnown)
        // A coach the phone knows signs as themselves with another coach's id in the link.
        #expect(try Self.read(signedBy: 7).origin(among: [Self.known(), Self.known(7, id: Self.jo)]) == .nobodyKnown)
    }

    @Test("Nothing in a signed link can be changed, whether this version reads it or not")
    func changes() throws {
        let link = CoachLink(id: CoachLinkSamples.id(9), made: CoachLinkSamples.made, coach: CoachLinkSamples.coach, addressee: Self.alex, content: .plan(CoachLinkSamples.plan))
        let data = try CoachLinkWriter.checkedDocument(for: link, signedBy: CoachLastingKey(try Self.key(2))), text = String(decoding: data, as: UTF8.self)
        #expect(try CoachLinkDocument.link(from: data, kind: .plan).origin(among: [Self.known()]) == .yours(coach: Self.sam))
        for (old, new) in [(Self.alex.uuidString, Self.jo.uuidString), ("Goblet squat", "Back squat"), ("\"Sam\"", "\"Sal\""), ("{\"coach\"", "{\"added\":1,\"coach\""), ("\"version\":1", "\"version\": 1")] {
            try #require(text.contains(old))
            let changed = Data(text.replacingOccurrences(of: old, with: new).utf8)
            #expect(try CoachLinkDocument.link(from: changed, kind: .plan).origin(among: [Self.known(), Self.known(myID: Self.jo)]) == .nobodyKnown, "\(new)")
        }
        // A field from later, signed with the rest, does no harm.
        let open = text.replacing(/"proof":"[^"]*"/, with: "\"proof\":\"\"").replacingOccurrences(of: "{\"coach\"", with: "{\"added\":1,\"coach\"")
        let signature = try #require(LinkSignature.make(over: Data(open.utf8), by: CoachLastingKey(try Self.key(2)))).base64EncodedString()
        let written = signature.replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
        let later = Data(open.replacingOccurrences(of: "\"proof\":\"\"", with: "\"proof\":\"\(written)\"").utf8)
        #expect(try CoachLinkDocument.link(from: later, kind: .plan).origin(among: [Self.known()]) == .yours(coach: Self.sam))
    }

    @Test("A proof that is no signature, or stands there twice, is a broken link")
    func brokenProofs() throws {
        let link = CoachLink(made: CoachLinkSamples.made, coach: CoachLinkSamples.coach, content: .plan(CoachLinkSamples.plan))
        let text = String(decoding: try CoachLinkWriter.checkedDocument(for: link, signedBy: CoachLastingKey(try Self.key(2))), as: UTF8.self)
        let field = String(try #require(text.firstMatch(of: /"proof":"[^"]*"/)).output)
        for bad in ["\"proof\":\"\"", "\"proof\":\"abc\"", field.replacingOccurrences(of: "\"proof\":", with: "\"proof\": "), field + "," + field, "\"x\":{" + field + "}," + field] {
            #expect(throws: CoachLinkReadFailure.incomplete, "\(bad)") { try CoachLinkDocument.link(from: Data(text.replacingOccurrences(of: field, with: bad).utf8), kind: .plan) }
        }
    }

    @Test("Only a link that names its coach by id can be signed")
    func whatCanBeSigned() throws {
        for coach in [nil, CoachLinkCoach(name: "Sam")] {
            let plan = CoachPlan(planID: CoachLinkSamples.id(1), title: "Plan", coachDisplayName: "", days: CoachLinkSamples.plan.days)
            let link = CoachLink(coach: coach, content: .plan(plan))
            #expect(throws: CoachLinkMakeFailure.notSigned) { try CoachLinkWriter.url(for: link, signedBy: CoachLastingKey(try Self.key(2))) }
            #expect(throws: Never.self) { try CoachLinkWriter.url(for: link) }
        }
    }

    @Test("The address and the signature cost little of a link's room")
    func room() throws {
        let made = CoachLinkSamples.made, plain = CoachLink(made: made, coach: CoachLinkSamples.coach, content: .plan(CoachLinkSamples.plan))
        let signed = CoachLink(id: plain.id, made: made, coach: CoachLinkSamples.coach, addressee: Self.alex, content: plain.content)
        let more = try CoachLinkWriter.url(for: signed, signedBy: CoachLastingKey(try Self.key(2))).absoluteString.count - CoachLinkWriter.url(for: plain).absoluteString.count
        #expect((100...200).contains(more), "\(more)")
    }

    @Test("A saved signed link still opens and is still the coach's")
    func savedLink() throws {
        let link = try CoachLinkReader.read(try #require(URL(string: CoachLinkFixtures.signedPlan)), now: CoachLinkSamples.made)
        #expect(link.addressee == Self.alex && link.content == .plan(CoachLinkSamples.plan))
        #expect(try link.origin(among: [Self.known()]) == .yours(coach: Self.sam))
    }

    // MARK: The link with a new receiving key

    private static func notice() throws -> NewKeyNotice {
        let key = try #require(ReceivingKey(Data(repeating: 0x77, count: ReceivingKey.length)))
        let standing = try #require(CoachStanding(coach: sam, edition: 2, receivingKey: key.bytes, removedDevices: []))
        return try NewKeyNotice(of: standing, signedBy: CoachLastingKey(try Self.key(2)))
    }

    @Test("A new key's notice goes as a link of its own, in both forms")
    func keyLinks() throws {
        let notice = try Self.notice(), url = try #require(CoachKeyLink.url(for: notice)), address = url.absoluteString
        #expect(address.hasPrefix("https://fernlet.com/coach-key/#v1.") && address.count < 1_900)
        #expect(try !CoachLinkReader.isCoachLink(url) && CoachKeyLink.isKeyLink(url) && !CoachKeyLink.isKeyLink(#require(URL(string: CoachLinkFixtures.plan))))
        for form in ["https://fernlet.com/coach-key/#", "https://fernlet.com/coach-key#", "fernlet://coach-key/#", "fernlet://coach-key#"] {
            #expect(try CoachKeyLink.read(try #require(URL(string: form + address.components(separatedBy: "#")[1]))) == notice)
        }
        // Many signatures: Messages has to find each of them whole.
        for _ in 0..<50 { #expect(CoachKeyLink.url(for: try Self.notice()) != nil) }
    }

    @Test("A key link that is cut, changed or newer is told apart")
    func brokenKeyLinks() throws {
        let address = try #require(CoachKeyLink.url(for: try Self.notice())).absoluteString
        for (text, failure) in [(String(address.dropLast()), CoachLinkReadFailure.incomplete), (address.replacingOccurrences(of: "#v1.", with: "#v2."), .needsUpdate),
                                (address.replacingOccurrences(of: "coach-key", with: "plan"), .notACoachLink), ("https://fernlet.com/coach-key/", .incomplete)] {
            #expect(throws: failure, "\(text.prefix(40))") { try CoachKeyLink.read(try #require(URL(string: text))) }
        }
        let newer = CoachLinkPacking.text(for: Data("FK".utf8) + [0, 2])
        #expect(throws: CoachLinkReadFailure.needsUpdate) { try CoachKeyLink.read(try #require(URL(string: "fernlet://coach-key/#v1." + newer))) }
    }
}
