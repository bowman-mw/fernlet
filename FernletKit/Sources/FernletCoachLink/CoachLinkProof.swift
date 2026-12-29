import FernletCoachPairing
import FernletExchange
import Foundation

/// The coach's signature on a link, and what it is over.
///
/// It stands in the document as `proof`, base64url without filling. Signed is the whole document as it was sent, with nothing between the quotes of `proof`. So
/// what is checked is what was written, the parts this version doesn't know among it.
public nonisolated struct CoachLinkProof: Equatable, Sendable {
    let signature: Data
    /// The document without the signature.
    let text: Data

    /// The proof written as `value` in `document`. Nil when it is no signature, or isn't there exactly once.
    init?(_ value: String, in document: Data) {
        guard let signature = try? ExchangeMessageWireV2.base64URLDecoded(value), signature.count == LinkSignature.length, Self.written(signature) == value else { return nil }
        let field = Data(Self.field(value).utf8)
        guard let place = document.range(of: field), document.range(of: field, in: place.upperBound..<document.endIndex) == nil else { return nil }
        self.signature = signature
        text = document[..<place.lowerBound] + Data(Self.field("").utf8) + document[place.upperBound...]
    }

    /// What stands in `document` once it is signed. Nil when the key can't sign.
    static func text(for document: CoachLinkDocument, by key: CoachLastingKey) -> String? {
        var open = document
        open.proof = ""
        guard let text = try? open.encoded(), let signature = LinkSignature.make(over: text, by: key) else { return nil }
        return written(signature)
    }

    private static func written(_ signature: Data) -> String { ExchangeMessageWireV2.base64URLEncoded(signature) }
    /// A quote inside a text is written with a backslash before it, so this can't stand in a name or a note.
    private static func field(_ value: String) -> String { "\"proof\":\"\(value)\"" }
}

/// A coach this phone was paired with, as far as links are concerned.
public nonisolated struct CoachLinkKnownCoach: Equatable, Sendable {
    /// The coach's id, which they said at a hand-over.
    public let id: UUID
    /// The coach's public signing key, from the pairing.
    public let key: Data
    /// What this coach calls the trainee whose phone this is. Nil until a hand-over has said it.
    public let myID: UUID?

    public init(id: UUID, key: Data, myID: UUID?) { (self.id, self.key, self.myID) = (id, key, myID) }
}

/// Who a link is from and whom it is for, as far as this phone can tell.
///
/// All of a coach's devices sign with the same key, so a link made on a device that the coach has taken off since still counts: nothing in it says which
/// device it was. After the coach was paired again with a new key, a link signed with the old one is from ``nobodyKnown``.
public nonisolated enum CoachLinkOrigin: Equatable, Sendable {
    /// From this coach, and made for the trainee whose phone this is.
    case yours(coach: UUID)
    /// From this coach, and made for no one in particular.
    case anyones(coach: UUID)
    /// From this coach, and made for another trainee.
    case someoneElses(coach: UUID)
    /// From this coach and made for one trainee, and this phone hasn't been told yet what the coach calls this one.
    case cannotTellWhose(coach: UUID)
    /// Not signed, not by a coach this phone has, or not by the one it names.
    case nobodyKnown
}

public nonisolated extension CoachLink {
    /// - Parameter coaches: Every coach this phone was paired with and has the id of.
    func origin(among coaches: [CoachLinkKnownCoach]) -> CoachLinkOrigin {
        guard let proof, let id = coach?.id,
              let from = coaches.first(where: { $0.id == id && LinkSignature.isGood(proof.signature, over: proof.text, by: $0.key) }) else { return .nobodyKnown }
        guard let addressee else { return .anyones(coach: id) }
        guard let mine = from.myID else { return .cannotTellWhose(coach: id) }
        return addressee == mine ? .yours(coach: id) : .someoneElses(coach: id)
    }
}
