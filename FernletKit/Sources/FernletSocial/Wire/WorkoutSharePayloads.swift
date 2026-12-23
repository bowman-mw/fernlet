import Foundation

// `nonisolated, Sendable` for the same reason as RecipeSharePayloads.swift: the module's
// `.defaultIsolation(MainActor.self)` would otherwise block an off-main decode.
/// The `.workoutShare` wire body: format and version markers, an id, and one encoded workout packet.
///
/// The workout itself, its name included, is only inside ``packetData`` (FernletExchange's
/// `WorkoutPlanExchangePacket`, the same bytes a Messages card carries). Nothing beside it says when
/// the workout was done or when it was sent.
public nonisolated struct ProximityWorkoutSharePayload: Codable, Equatable, Identifiable, Sendable {
    /// The frozen format token.
    public static let wireFormat = "fernlet.proximity.workout"
    /// The only wire version so far. What a workout may carry is versioned inside the packet.
    public static let wireVersion = 1

    /// The largest packet a share carries: FernletExchange's `ExchangeLimits.maxMessagePacketBytes`,
    /// spelled here because this module doesn't link FernletExchange. `ProximityWorkoutShareTests`
    /// holds the two equal.
    public static let maxPacketBytes = 12 * 1024

    /// Ceiling on a received plaintext, enforced before `JSONDecoder`: ``maxPacketBytes`` is 16 KiB as
    /// base64, and the rest is a generous allowance for the four keys around it.
    public static let maxWireBytes = maxPacketBytes / 3 * 4 + 4 * 1024

    /// The format token, ``wireFormat`` in everything this build sends.
    public var format: String
    /// The wire version, ``wireVersion`` in everything this build sends.
    public var version: Int
    /// This share's id: fresh per payload, so it says nothing about the workout.
    public var id: UUID
    /// The encoded workout packet.
    public var packetData: Data

    /// A share carrying `packetData`.
    public init(id: UUID = UUID(), packetData: Data) {
        format = Self.wireFormat
        version = Self.wireVersion
        self.id = id
        self.packetData = packetData
    }

    /// The bytes that go over the wire. Slashes stay plain: base64 is full of them, and escaping each would
    /// take a packet inside ``maxPacketBytes`` past ``maxWireBytes``.
    public func wireData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return try encoder.encode(self)
    }
}

/// A received workout share awaiting the person's decision.
///
/// Held in memory by ``ProximityRecipeShareManager/pendingWorkoutShares`` (capped, rate-limited). Its
/// packet has already passed the app's own check.
public struct PendingProximityWorkoutShare: Identifiable, Equatable {
    /// The payload's id, so the same payload arriving again replaces the one that waits.
    public var id: UUID { payload.id }
    /// The sender's name, cleaned for display.
    public var senderDisplayName: String
    /// The sender's verified identity, when the transport has one.
    public var senderFingerprint: String?
    /// The name the sender showed, cleaned for display; nil when they showed none and
    /// ``senderDisplayName`` is the floor that stands in.
    public var senderShownName: String?
    /// The sender's verified signing key, when it is one they will show again; nil for a key that may have
    /// been made for that one connection, which nothing lasting is filed under. Memory only.
    public var senderSigningPublicKey: Data?
    /// When it arrived on this phone.
    public var receivedAt: Date
    /// What arrived.
    public var payload: ProximityWorkoutSharePayload

    /// A waiting share.
    public init(
        senderDisplayName: String,
        senderFingerprint: String?,
        senderShownName: String? = nil,
        senderSigningPublicKey: Data? = nil,
        receivedAt: Date,
        payload: ProximityWorkoutSharePayload
    ) {
        self.senderDisplayName = senderDisplayName
        self.senderFingerprint = senderFingerprint
        self.senderShownName = senderShownName
        self.senderSigningPublicKey = senderSigningPublicKey
        self.receivedAt = receivedAt
        self.payload = payload
    }
}
