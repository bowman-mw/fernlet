import Foundation

/// Whether Fernlet meets a coach's device nearby: looks for one, pairs with it and takes what it hands over.
///
/// Off, no radio starts and no page about a coach is reached. A decoy session behaves exactly as off, which
/// whoever starts a meeting sees to.
nonisolated enum CoachMeetingFeature {
    /// What every shipping build does. This constant is the whole Release answer.
    static let isOnInShippingBuilds = false

    #if DEBUG
    /// The launch argument that turns meetings on in a debug build.
    static let launchArgument = "-coachMeetingOn"

    /// A test's own answer, for the task it is set in and no other.
    @TaskLocal static var testOverride: Bool?

    /// Whether a coach can be met here.
    static var isOn: Bool {
        testOverride ?? (isOnInShippingBuilds || ProcessInfo.processInfo.arguments.contains(launchArgument) || UITestSupport.coachMeetScene != nil)
    }
    #else
    /// Whether a coach can be met here.
    static var isOn: Bool { isOnInShippingBuilds }
    #endif
}
