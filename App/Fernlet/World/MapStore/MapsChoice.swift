import Foundation

/// The answer to "Download better maps?" (owner, 2026-12-27), from setup or Settings.
///
/// Only ``download`` ever reaches the map host: without it there is no ``MapStoreClient``, so nothing can be asked for.
/// Frozen tokens.
nonisolated enum MapsChoice: String, CaseIterable, Sendable {
    /// Not answered yet. Counts as standard maps.
    case notAsked
    /// "Use standard maps".
    case standard
    /// "Download maps".
    case download
}
