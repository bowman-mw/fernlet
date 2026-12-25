import Foundation

/// Whether Fernlet opens coach links.
///
/// Off, a link reaches only the polite refusal page: it is not read, and nothing is stored. A decoy session
/// behaves exactly as off, which ``CoachLinkReceiver`` sees to. There is no sending side, on or off.
nonisolated enum CoachLinksFeature {
    /// What every shipping build does. This constant is the whole Release answer.
    static let isOnInShippingBuilds = false

    #if DEBUG
    /// The launch argument that turns links on in a debug build.
    static let launchArgument = "-coachLinksOn"

    /// A test's own answer, for the task it is set in and no other.
    @TaskLocal static var testOverride: Bool?

    /// Whether links open here.
    static var isOn: Bool {
        testOverride ?? (isOnInShippingBuilds || ProcessInfo.processInfo.arguments.contains(launchArgument))
    }
    #else
    /// Whether links open here.
    static var isOn: Bool { isOnInShippingBuilds }
    #endif
}
