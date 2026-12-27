import CryptoKit
import Foundation

/// The code the coach's screen shows: which coach's key to expect, and a secret for one use. Whoever sees the screen has the
/// secret, so it is good for five minutes and one proof.
struct PairingCode: Sendable, Unprinted {
    /// Why a scanned text is no code to pair with.
    enum Unreadable: Error, Equatable {
        /// Something else, a friend's code among them, or one that isn't whole.
        case notACoachCode
        /// A coach's code of another version.
        case otherVersion
    }

    private static let start = "fernlet-coach-pair:", part = 32, longest = 256

    let fingerprint: Data
    /// It is never sent, and only ``text`` gives it out.
    let secret: SymmetricKey

    /// With a new secret, unless a test plays somebody who picks one.
    init(for key: PublicHalf, secret: SymmetricKey = SymmetricKey(size: .bits256)) {
        fingerprint = key.fingerprint(version: PairingVersion.current)
        self.secret = secret
    }

    /// What was scanned, which is one exact text or nothing: nothing is trimmed, and no second spelling is read.
    init(scanned code: CodeText) throws(Unreadable) {
        let text = code.text
        guard text.utf8.count <= Self.longest, text.hasPrefix(Self.start) else { throw .notACoachCode }
        let parts = text.dropFirst(Self.start.count).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, Self.isVersion(parts[0]) else { throw .notACoachCode }
        guard parts[0] == String(PairingVersion.current) else { throw .otherVersion }
        guard let bytes = Self.bytes(of: parts[1]), bytes.count == 2 * Self.part else { throw .notACoachCode }
        fingerprint = Data(bytes.prefix(Self.part))
        secret = SymmetricKey(data: bytes.suffix(Self.part))
        guard Data(self.text.text.utf8) == Data(text.utf8) else { throw .notACoachCode }
    }

    /// For the screen, as a QR code.
    var text: CodeText {
        CodeText(Self.start + "\(PairingVersion.current):" + Self.letters(fingerprint + secret.ownBytes))
    }

    private static func isVersion(_ text: Substring) -> Bool {
        (1...4).contains(text.utf8.count) && text.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) } && text.first != "0"
    }

    /// Base64 in the letters that are safe in an address, without the filling at the end.
    private static func letters(_ bytes: Data) -> String {
        bytes.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }

    private static func bytes(of letters: Substring) -> Data? {
        let whole = letters.replacing("-", with: "+").replacing("_", with: "/")
        return Data(base64Encoded: whole + String(repeating: "=", count: (4 - whole.utf8.count % 4) % 4))
    }
}
