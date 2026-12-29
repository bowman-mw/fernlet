import Foundation

/// The coach's signature on a text link. What the link's text is, `FernletCoachLink` says.
public enum LinkSignature {
    /// Of what is signed.
    static let version = 1
    public static let length = WireLength.signature

    /// Nil when the key can't sign.
    public static func make(over text: Data, by key: CoachLastingKey) -> Data? {
        do throws(PairingEnding) { return try key.own.sign(PairingText(.link, version: version).adding(text)) } catch { return nil }
    }

    /// - Parameter coachKey: ``PairedCoach/key`` of the coach the link says it is from, as this phone saved it at the pairing.
    public static func isGood(_ signature: Data, over text: Data, by coachKey: Data) -> Bool {
        PublicHalf(coachKey)?.signed(PairingText(.link, version: version).adding(text), by: signature) ?? false
    }
}
