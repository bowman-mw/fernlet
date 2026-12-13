// HouseholdCatchUpWire.swift
// FernletSocial/Household
//
// What one catch-up message looks like as a sealed payload (`PayloadType.householdCatchUp`, household step 3a):
// one byte, then the core's own message as it made it (`HouseholdTodayMessage`), which says by itself what it
// is. The byte is there because a sealed payload that came without ProximityKit's frame is told from a framed
// one by its first byte: the frame's marks are 1 and 2, and the core's messages begin with their kind, 1 to 5.

import FernletDomainModel
import FernletHousehold
import Foundation

/// The wire form of a catch-up's messages. Frozen from the first build that sends one.
nonisolated enum HouseholdCatchUpWire {
    /// The first byte of every payload: "h". Neither a frame's mark nor the `{` a JSON payload begins with.
    static let mark: UInt8 = 0x68
    /// The largest payload taken, the mark included. Anything larger is refused before anybody reads it.
    static let maxBytes = HouseholdTodayBounds.maxMessageBytes + 1
    /// The title every envelope carries, outside the seal: frozen, the same for every message, never localised.
    static let title = "Catch-up"
    /// The payload's token.
    static let token = PayloadType.householdCatchUp.rawValue

    /// The payload for one of the core's messages.
    static func payload(_ message: Data) -> Data {
        var out = Data([mark])
        out.append(message)
        return out
    }

    /// The core's message in `payload`, or nil for one that is too large, empty or not marked.
    static func message(_ payload: Data) -> Data? {
        guard payload.count > 1, payload.count <= maxBytes, payload.first == mark else { return nil }
        return Data(payload.dropFirst())
    }
}
