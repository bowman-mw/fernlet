import Foundation

/// The soft-lumped edge of the clearing drawn round a home or the hotel (owner pick D1, 2026-12-01): in
/// place of a perfect circle, the reach from the house varies with direction between ``minReach`` and
/// ``maxReach`` of the radius, in three or four broad lobes.
///
/// The edge is a sum of a few sine harmonics whose phases and amplitudes come from the place's own id, so a
/// place's shape is the same on every launch and every device, forever. It is drawn only, never written
/// into the fog, and only round homes and hotels: a kept restaurant's or gym's clearing stays a circle.
public nonisolated struct LumpyClearing: Equatable, Sendable {
    /// The least reach, as a share of the radius.
    public static let minReach = 0.75
    /// The most reach, as a share of the radius.
    public static let maxReach = 1.25

    /// One harmonic: `lobes` bumps round the circle, `amplitude` deep, turned by `phase` radians.
    public struct Harmonic: Equatable, Sendable {
        public let lobes: Int
        public let amplitude: Double
        public let phase: Double
    }

    /// The harmonics summed for the edge: a main one of three or four lobes and two gentler ones.
    public let harmonics: [Harmonic]

    /// The shape seeded by `id`'s bytes (never Swift's per-launch hash, so it never changes).
    public init(id: UUID) {
        var random = SplitMix64(seed: id.stableSeed)
        let main = random.next() % 2 == 0 ? 3 : 4
        let minor = main == 3 ? 5 : 2
        harmonics = [
            Harmonic(lobes: main, amplitude: 0.11 + 0.05 * random.unit(), phase: 2 * .pi * random.unit()),
            Harmonic(lobes: minor, amplitude: 0.03 + 0.03 * random.unit(), phase: 2 * .pi * random.unit()),
            Harmonic(lobes: main + 3, amplitude: 0.01 + 0.02 * random.unit(), phase: 2 * .pi * random.unit()),
        ]
    }

    /// The reach toward `angle` (radians), as a share of the radius, within ``minReach`` ... ``maxReach``.
    public func reach(toward angle: Double) -> Double {
        var sum = 1.0
        for harmonic in harmonics {
            sum += harmonic.amplitude * sin(Double(harmonic.lobes) * angle + harmonic.phase)
        }
        return min(max(sum, Self.minReach), Self.maxReach)
    }

}

extension UUID {
    /// A 64-bit seed from the id's sixteen bytes (FNV-1a): the same on every launch and every device, unlike
    /// Swift's per-launch `hashValue`. What the map seeds a place's lumps and building colours from.
    public var stableSeed: UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        let bytes = uuid
        for byte in [bytes.0, bytes.1, bytes.2, bytes.3, bytes.4, bytes.5, bytes.6, bytes.7,
                     bytes.8, bytes.9, bytes.10, bytes.11, bytes.12, bytes.13, bytes.14, bytes.15] {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}

/// A small, fixed pseudo-random sequence (SplitMix64): the same seed gives the same numbers everywhere.
nonisolated struct SplitMix64 {
    private var state: UInt64

    /// A sequence starting from `seed`.
    init(seed: UInt64) {
        state = seed
    }

    /// The next 64 bits.
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// The next number in 0 ..< 1.
    mutating func unit() -> Double {
        Double(next() >> 11) / Double(UInt64(1) << 53)
    }
}

extension MercatorHexGrid {
    /// The most rings a lumpy clearing reaches (a 1 km home at 1.25 reaches about 71 rings at 60° north).
    public static let maxLumpyRings = 96

    /// The cells drawn clear round a home or hotel at `point`: within `metres` × the `shape`'s reach in each
    /// direction (D1, soft lumps). Every loop is bounded by ``maxLumpyRings``.
    public static func lumpyDisc(around point: GeoPoint, radius metres: Double, shape: LumpyClearing) -> [HexCell] {
        let middle = cell(containing: point)
        guard point.isValid, metres.isFinite, metres > 0 else { return [middle] }
        let baseUnits = metres * WebMercator.unitsPerMetre(at: point.latitude)
        let farUnits = baseUnits * LumpyClearing.maxReach
        let reach = Int(min((farUnits / (radius * 1.5)).rounded(.up), Double(maxLumpyRings))) + 1
        let origin = WebMercator.unit(point)
        var found = [middle]
        for dq in -reach...reach {
            for dr in -reach...reach where dq != 0 || dr != 0 {
                let candidate = HexCell(q: middle.q + dq, r: middle.r + dr)
                let centre = centre(of: candidate)
                let dx = centre.x - origin.x, dy = origin.y - centre.y
                let distance = (dx * dx + dy * dy).squareRoot()
                guard distance <= farUnits else { continue }
                if distance <= baseUnits * shape.reach(toward: atan2(dy, dx)) { found.append(candidate) }
            }
        }
        return found
    }
}
