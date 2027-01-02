import Foundation

/// Whether the iPhone downloads the Apple Watch's topographic map and sends the watch the ground round it (watch plan, step
/// 10c).
///
/// Off, neither Apple nor the map host is asked for any of it, nothing kept of it is opened, and the watch is sent only what
/// it was before (`FernletStore+WatchTopo.swift`). On in shipping builds since
/// 2027-01-01 (the owner's word), once the watch drew the map and the privacy policy said what a square tells the map host
/// (`WatchTopoWallTests`).
nonisolated enum WatchTopoFeature {
    /// What every shipping build does. This constant is the whole Release answer.
    static let isOnInShippingBuilds = true

    #if DEBUG
    /// The launch argument that turned the downloads on in a debug build while the switch was off; it changes nothing now.
    static let launchArgument = "-watchTopoOn"

    /// A test's own answer, for the task it is set in and no other.
    @TaskLocal static var testOverride: Bool?

    /// Whether topographic squares are asked for here.
    static var isOn: Bool {
        testOverride ?? (isOnInShippingBuilds || ProcessInfo.processInfo.arguments.contains(launchArgument))
    }
    #else
    /// Whether topographic squares are asked for here.
    static var isOn: Bool { isOnInShippingBuilds }
    #endif
}
