import AppIntents

// What the watch's cards and controls do (watch plan step 11, picks E and F). Compiled into the watch app, where both run,
// and into its widgets, which put them on a button.

/// + on the Water card, and the Water control: one bottle more.
///
/// It runs in the watch app, with Fernlet off screen, so the bottle can be handed to the iPhone at once.
struct WatchAddBottleIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a bottle of water"
    static let supportedModes: IntentModes = [.background]
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    func perform() async throws -> some IntentResult {
        _ = await WatchWater.tap(1)
        return .result()
    }
}

/// The page the Breathe control opens. An App Intent that opens an app has to say what it opens.
enum WatchBreathingPage: String, AppEnum {
    // Kept with a control people placed: never change it.
    case breathe

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Breathe"
    static let caseDisplayRepresentations: [WatchBreathingPage: DisplayRepresentation] = [.breathe: "Breathe"]
}

/// The Breathe control: opens Fernlet on slow breathing.
struct WatchOpenBreathingIntent: OpenIntent {
    static let title: LocalizedStringResource = "Breathe"
    static let supportedModes: IntentModes = [.foreground]
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @Parameter(title: "Breathe") var target: WatchBreathingPage

    init() {}

    init(target: WatchBreathingPage) { self.target = target }

    /// Runs in the watch app just before it comes on screen, so the page is asked for and the first screen opens it.
    func perform() async throws -> some IntentResult {
        await WatchDoorway.shared.ask(for: .breathe)
        return .result()
    }
}
