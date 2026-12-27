import CryptoKit
import Foundation

/// Something that is worth nothing once others have seen it, and so never shows what it holds when it is printed, dumped or put in a
/// crash report's text, by itself or inside something else.
protocol Unprinted: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {}

extension Unprinted {
    public var description: String { "(not shown)" }
    public var debugDescription: String { "(not shown)" }
    public var customMirror: Mirror { Mirror(self, children: EmptyCollection<Mirror.Child>()) }
}

/// The text of a code: on its way to the coach's screen, or as the phone's camera read it.
public struct CodeText: Hashable, Sendable, Unprinted {
    /// The text itself, for the QR code alone.
    public let text: String

    public init(_ text: String) { self.text = text }
}

/// 32 random bytes that one side adds to the safety code. The phone's stay covered until the coach's have come.
public struct OneTimeNumber: Hashable, Sendable, Unprinted {
    public static let length = 32

    /// The bytes themselves, for the message alone.
    public let bytes: Data

    public init?(_ bytes: Data) {
        guard bytes.count == Self.length else { return nil }
        self.bytes = Data(bytes)
    }

    /// A new one.
    init() { bytes = SymmetricKey(size: .bits256).ownBytes }
}

extension SymmetricKey {
    /// A copy of the key's bytes. CryptoKit has no other way to them, and this is the only place in the module that asks.
    var ownBytes: Data { withUnsafeBytes { Data($0) } }
}
