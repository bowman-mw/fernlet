import Foundation
import Synchronization

/// The land and water the maps draw from the two shore packs (N115, owner 2026-12-27): the full pack once it is on this
/// iPhone, else the basic one that ships in the app (Docs/World-Shore-Pack.md, "The basic pack").
///
/// The full pack is an Apple-hosted pack that can arrive minutes after a first launch, or never (offline, Low Power
/// Mode). ``adopt(full:)`` swaps it in while the app runs: every later lookup reads it, from any actor, and nothing
/// that holds this object has to be made again. The passport never reads this: it takes ``basic`` itself, so stamps are
/// the same on every iPhone whether or not the full pack came.
public nonisolated final class WorldLayeredShore: WorldShoreReading {
    /// The basic pack in the app.
    public let basic: WorldShoreMask
    private let full: Mutex<WorldShoreMask?>

    /// `basic`, with `full` over it when that is already here.
    public init(basic: WorldShoreMask, full: WorldShoreMask? = nil) {
        self.basic = basic
        self.full = Mutex(full)
    }

    /// The full pack, once adopted.
    public var fullShore: WorldShoreMask? { full.withLock { $0 } }

    /// Reads `mask` from now on, and lets the basic pack's decoded tiles go, since nothing asks for them again.
    public func adopt(full mask: WorldShoreMask) {
        full.withLock { $0 = mask }
        basic.forgetTiles()
    }

    /// The pack lookups read now.
    private var current: WorldShoreMask { fullShore ?? basic }

    public func isLand(at point: GeoPoint) -> Bool { current.isLand(at: point) }

    public func landShare(at point: GeoPoint) -> Double { current.landShare(at: point) }

    public func surface(at point: GeoPoint) -> WorldShoreSurface { current.surface(at: point) }

    public func inlandSquare(at point: GeoPoint) -> Double? { current.inlandSquare(at: point) }

    public func forgetTiles() {
        basic.forgetTiles()
        fullShore?.forgetTiles()
    }
}
