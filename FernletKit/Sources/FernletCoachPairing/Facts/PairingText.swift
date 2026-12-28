import CryptoKit
import Foundation

/// What a piece of text to sign or prove is for. Each use has its own words, so nothing made for one use, by one side or by
/// Fernlet's friends, holds for another. **A word here is never changed.**
enum PairingUse: String, CaseIterable {
    // The phone.
    case phoneAsks = "phone-asks"
    case phoneCommits = "phone-commits"
    case phoneProof = "phone-proof"
    case phoneSaysSame = "phone-says-same"
    case phoneKeyFromThrowaway = "phone-key-from-throwaway"
    case phoneKeyFromItself = "phone-key-from-itself"
    // The coach.
    case coachAccepts = "coach-accepts"
    case coachSigns = "coach-signs"
    case coachSaysSame = "coach-says-same"
    case coachHasKey = "coach-has-key"
    // Worked out, never sent as a proof.
    case proofKey = "proof-key"
    case safetyCodeKey = "safety-code-key"
    case safetyCode = "safety-code"
    case keyFingerprint = "key-fingerprint"
    case comeBack = "come-back"
}

/// What a text is for that outlives the meeting. As with ``PairingUse``, each use has its own words and none of them is ever changed.
enum KeptUse: String, CaseIterable {
    /// The coach signs a text link.
    case link = "link|coach-signs"
    /// The coach signs the news of a new receiving key.
    case newKey = "receiving-key|coach-signs"
    /// The phone signs a check-in.
    case checkIn = "check-in|phone-signs"
    // Worked out, never signed.
    case keyNumber = "receiving-key|number"
    case checkInLock = "check-in|lock"
}

/// Bytes to sign, prove or hash. Every part comes with its length, so two different lists of parts never give the same bytes.
/// The first two parts say what they are for and in which version.
struct PairingText {
    private(set) var bytes = Data()

    init(_ use: PairingUse, version: Int) { self.init("fernlet-coach|pairing|\(use.rawValue)", version: version) }

    /// For a hand-over. Its words start differently, so nothing made for one holds for the other.
    init(_ use: HandOverUse, version: Int) { self.init("fernlet-coach|hand-over|\(use.rawValue)", version: version) }

    /// For something that is kept or sent by itself, outside any meeting.
    init(_ use: KeptUse, version: Int) { self.init("fernlet-coach|\(use.rawValue)", version: version) }

    private init(_ use: String, version: Int) {
        add(Data(use.utf8))
        add(Data(String(version).utf8))
    }

    private mutating func add(_ part: Data) {
        bytes.append(contentsOf: WireBytes.number(part.count, in: 8))
        bytes.append(part)
    }

    func adding(_ parts: Data...) -> PairingText {
        var all = self
        for part in parts { all.add(part) }
        return all
    }

    var hash: Data { Data(SHA256.hash(data: bytes)) }
}

/// The version of the pairing rules. Both devices must have the same one: there is no agreeing on a lower one, which someone in between
/// could push for.
public enum PairingVersion {
    public static let current = 1
}
