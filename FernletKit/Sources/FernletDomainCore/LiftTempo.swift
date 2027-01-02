// LiftTempo.swift
// FernletDomainCore
//
// How fast each part of a rep goes, as an imported plan writes it (owner, 2026-12-21 and 12-22, roadmap N15):
// "3-1-1-0" is three seconds lowering, one held at the stretched end, one lifting and none at the top.
//
// The value and its written form. Reading one out of a plan's line stays in FernletDomainModel (`LiftTempo.swift`).

import Foundation

/// A lift's tempo: the seconds of its four parts, in the order a plan writes them.
public nonisolated struct LiftTempo: Hashable, Sendable {
    /// One part's length.
    public enum Part: Hashable, Sendable {
        case seconds(Int)
        /// "X": as fast as you can. It lasts one second, and shows its word with no number.
        case fast

        /// How long it lasts.
        public var length: Int {
            switch self {
            case .seconds(let count): count
            case .fast: 1
            }
        }

        fileprivate var written: String {
            switch self {
            case .seconds(let count): String(count)
            case .fast: "X"
            }
        }
    }

    /// The longest one part may be. A longer one is not a tempo Fernlet reads.
    public static let longestPart = 10

    /// Lowering, always written first whichever half the lift begins with.
    public let lowering: Part
    /// The pause at the stretched end, in seconds.
    public let stretched: Int
    public let lifting: Part
    /// The pause at the top, in seconds.
    public let top: Int

    /// Nil for a part out of range, or when nothing moves.
    public init?(lowering: Part, stretched: Int, lifting: Part, top: Int) {
        let allowed = 0...Self.longestPart
        guard allowed.contains(lowering.length), allowed.contains(stretched), allowed.contains(lifting.length),
              allowed.contains(top), lowering.length + lifting.length > 0 else { return nil }
        self.lowering = lowering
        self.stretched = stretched
        self.lifting = lifting
        self.top = top
    }

    /// The tempo of four written parts ("3", "1", "X", "0"), or nil. Only the two halves can be "X".
    package init?(parts: [Substring]) {
        guard parts.count == 4, let stretched = Int(parts[1]), let top = Int(parts[3]),
              let lowering = Self.part(parts[0]), let lifting = Self.part(parts[2]) else { return nil }
        self.init(lowering: lowering, stretched: stretched, lifting: lifting, top: top)
    }

    /// The tempo written as ``text``, or nil.
    public init?(text: String) {
        self.init(parts: text.split(separator: "-", omittingEmptySubsequences: false))
    }

    private static func part(_ text: Substring) -> Part? {
        text.uppercased() == "X" ? .fast : Int(text).map(Part.seconds)
    }

    /// "3-1-X-0", the same in every language.
    public var text: String { "\(lowering.written)-\(stretched)-\(lifting.written)-\(top)" }

    /// The tempo as a plan's line keeps it. FROZEN: read back from saved plans, never translated.
    public var token: String { "tempo \(text)" }
}
