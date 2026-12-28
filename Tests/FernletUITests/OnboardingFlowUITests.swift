import XCTest
import FernletDomainModel

/// The eight onboarding steps in the order a first run meets them (the walk, 2026-12-02: Sprout says
/// hello first, then is made the person's own), with what XCUITest finds each one by. Shared by every UI suite that
/// walks onboarding, so the order and the headings are written down once.
///
/// Every step's heading carries the identifier ``headingIdentifier``; what tells the steps apart is
/// its spoken label. Where Sprout speaks, the name tag and the line are one element ("Sprout says:
/// …", with the default name); "Make Sprout yours" is in the app's own voice, so its label is the plain title.
///
/// The goal step has a second page (level, interests, constraints) with the same count; a walk passes
/// it with ``continuePastGoalDetails(in:timeout:file:line:)`` after the goal page's Continue.
enum OnboardingUIStep: Int, CaseIterable {
    case welcome, starter, lock, storage, goal, personal, diet, permissions

    /// The goal step's second page: its container identifier.
    static let goalDetailsIdentifier = "onboarding.goal.details"
    /// The goal step's second page: its heading as VoiceOver and XCUITest read it.
    static let goalDetailsHeadingLabel = "Sprout says: How should movement fit your life?"

    /// The heading of the goal step's second page.
    @MainActor
    static func goalDetailsHeading(in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND label == %@", headingIdentifier, goalDetailsHeadingLabel)
        ).firstMatch
    }

    /// Waits for the goal step's second page and taps its Continue: call it right after the goal page's own.
    @MainActor
    static func continuePastGoalDetails(in app: XCUIApplication, timeout: TimeInterval = 4,
                                        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(goalDetailsHeading(in: app).waitForExistence(timeout: timeout),
                      "the goal step never showed its second page", file: file, line: line)
        XCTAssertTrue(app.descendants(matching: .any)[goalDetailsIdentifier].firstMatch.exists,
                      "the goal step's second page carries no \(goalDetailsIdentifier)", file: file, line: line)
        app.buttons["Continue"].tap()
    }

    /// The identifier every step's heading carries (`OnboardingScreenContainer`).
    static let headingIdentifier = "onboarding.heading"
    /// The "3 of 8" chip over the map (`OnboardingPanelCountChip`).
    static let countIdentifier = "onboarding.step"
    /// The Back chip over the map (`OnboardingBackButton`); absent on the first step.
    static let backIdentifier = "onboarding.back"

    /// What is on screen in place of an expected step, for a failure message. A `-resetOnboarding`
    /// launch that opens Home, or the already-set-up screen (a Fernlet passcode left on the
    /// simulator), is a launch-state fault, not a step out of order, and the message says which.
    @MainActor
    static func showingInstead(in app: XCUIApplication) -> String {
        if app.buttons["world.statusPlate"].firstMatch.exists {
            return "Home is showing, so this launch did not open onboarding"
        }
        if app.buttons["onboarding.existingSetup.new"].firstMatch.exists {
            return "the already-set-up screen is showing, so a Fernlet passcode exists on this simulator"
        }
        let heading = app.staticTexts[headingIdentifier].firstMatch
        return heading.exists ? "the heading reads \"\(heading.label)\"" : "no onboarding heading is showing"
    }

    /// The step's container identifier.
    var screenIdentifier: String {
        switch self {
        case .starter: "onboarding.starter"
        case .welcome: "onboarding.welcome"
        case .lock: "onboarding.lock"
        case .storage: "onboarding.storage"
        case .goal: "onboarding.goal"
        case .personal: "onboarding.personal"
        case .diet: "onboarding.diet"
        case .permissions: "onboarding.permissions"
        }
    }

    /// The heading as VoiceOver and XCUITest read it, with the default companion name.
    var headingLabel: String {
        switch self {
        case .starter: "Make Sprout yours"
        case .welcome: "Sprout says: Hi, I'm Sprout. Welcome to Fernlet."
        case .lock: "Sprout says: Want a lock on your private spaces?"
        case .storage: "Sprout says: Let's pick a home for your logs."
        case .goal: "Sprout says: Which way suits you?"
        case .personal: "Sprout says: A little about you."
        case .diet: "Sprout says: How do you like to eat?"
        case .permissions: "Sprout says: Ready when you are."
        }
    }

    /// The count chip's text on this step: "1 of 8" … "8 of 8".
    var countLabel: String { "\(rawValue + 1) of \(Self.allCases.count)" }

    /// This step's heading: the one static text with the heading identifier and this step's label.
    @MainActor
    func heading(in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND label == %@", Self.headingIdentifier, headingLabel)
        ).firstMatch
    }

    /// The count chip while it shows this step's count.
    @MainActor
    func countChip(in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND label == %@", Self.countIdentifier, countLabel)
        ).firstMatch
    }

    /// Waits for this step: its heading, and something carrying its container identifier.
    ///
    /// - Returns: The heading, for a caller that goes on to measure it.
    @MainActor
    @discardableResult
    func waitUntilShowing(in app: XCUIApplication, timeout: TimeInterval = 4,
                          file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let shown = heading(in: app)
        XCTAssertTrue(shown.waitForExistence(timeout: timeout),
                      "onboarding never showed step \(rawValue + 1), \"\(headingLabel)\": \(Self.showingInstead(in: app))",
                      file: file, line: line)
        XCTAssertTrue(app.descendants(matching: .any)[screenIdentifier].firstMatch.exists,
                      "\"\(headingLabel)\" is showing, but nothing carries \(screenIdentifier)", file: file, line: line)
        return shown
    }
}

final class OnboardingFlowUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testFullHappyPathThroughAllEightScreens() throws {
        let app = launchOnboardingApp()

        // Sprout says hello first; the step has no Back, because there is nowhere to go back to.
        show(.welcome, app: app, timeout: Self.firstStepTimeout)
        XCTAssertFalse(app.buttons[OnboardingUIStep.backIdentifier].exists, "step 1 drew a Back chip")
        app.buttons["Continue"].tap()

        show(.starter, app: app)
        XCTAssertTrue(app.buttons[OnboardingUIStep.backIdentifier].exists, "step 2 has no Back chip")
        app.buttons["Continue"].tap()

        show(.lock, app: app)
        tapButton("onboarding.lock.biometrics", app: app)

        chooseStorage("Just on this device", app: app)
        continueFromGoal(app)
        continueFromPersonalDetails(app)
        continueFromDiet(app)
        finishPermissions(app)

        // Home is the World map; its status plate is the first control it hands over.
        XCTAssertTrue(app.buttons["world.statusPlate"].firstMatch.waitForExistence(timeout: 10),
                      "onboarding did not finish on Home")

        // A finished run stamps the store's own completion witness, which `-resetOnboarding` cannot
        // drop (it runs before the store loads). The launch gate sets that witness aside on a reset
        // launch (`OnboardingLaunchGate.Evidence.launchedToStartOver`); without that, every walk that
        // ran after this test opened Home, and which tests failed depended on their order.
        app.terminate()
        let again = launchOnboardingApp()
        show(.welcome, app: again, timeout: Self.firstStepTimeout)
    }

    @MainActor
    func testSkipLockPathCompletesOnboarding() throws {
        let app = launchOnboardingApp()

        continueToLockStep(app)
        tapButton("onboarding.lock.skip", app: app)

        chooseStorage("Just on this device", app: app)
        finishRemainingScreens(app)

        // Home is the World map; its status plate is the first control it hands over.
        XCTAssertTrue(app.buttons["world.statusPlate"].firstMatch.waitForExistence(timeout: 10),
                      "onboarding did not finish on Home")
    }

    @MainActor
    func testICloudSelectionContinuesFlow() throws {
        let app = launchOnboardingApp()

        continueToLockStep(app)
        tapButton("onboarding.lock.biometrics", app: app)

        chooseStorage("Sync to iCloud", app: app)
        show(.goal, app: app)
    }

    @MainActor
    func testLocalOnlySelectionContinuesFlow() throws {
        let app = launchOnboardingApp()

        continueToLockStep(app)
        tapButton("onboarding.lock.biometrics", app: app)

        chooseStorage("Just on this device", app: app)
        show(.goal, app: app)
    }

    @MainActor
    func testExistingDataRestorePathUsesDetectedSummary() throws {
        let app = launchOnboardingApp(existingCloudData: true)

        continueToLockStep(app)
        tapButton("onboarding.lock.biometrics", app: app)

        XCTAssertTrue(app.staticTexts["Restore from iCloud"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '7 meal logs'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '3 journal entries'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '2 workouts'")).firstMatch.exists)
    }

    /// The first step also waits out the launch overlay.
    private static let firstStepTimeout: TimeInterval = 8

    @MainActor
    private func launchOnboardingApp(existingCloudData: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetOnboarding"]
        app.launchEnvironment["FERNLET_UI_TEST_DISABLE_CLOUD_DETECTION"] = existingCloudData ? "0" : "1"
        if existingCloudData {
            app.launchEnvironment["FERNLET_UI_TEST_EXISTING_CLOUD_DATA"] = "1"
            app.launchEnvironment["FERNLET_UI_TEST_MEAL_LOGS"] = "7"
            app.launchEnvironment["FERNLET_UI_TEST_JOURNAL_ENTRIES"] = "3"
            app.launchEnvironment["FERNLET_UI_TEST_WORKOUTS"] = "2"
        }
        app.launch()
        return app
    }

    /// Asserts `step` is the one showing: its heading (so its words), its container, and its place in
    /// the count ("3 of 8").
    @MainActor
    private func show(_ step: OnboardingUIStep, app: XCUIApplication, timeout: TimeInterval = 2,
                      file: StaticString = #filePath, line: UInt = #line) {
        step.waitUntilShowing(in: app, timeout: timeout, file: file, line: line)
        XCTAssertTrue(step.countChip(in: app).waitForExistence(timeout: 2),
                      "\"\(step.headingLabel)\" does not show \(step.countLabel)", file: file, line: line)
    }

    /// Sprout's hello, then Make Sprout yours, to the lock step.
    @MainActor
    private func continueToLockStep(_ app: XCUIApplication) {
        show(.welcome, app: app, timeout: Self.firstStepTimeout)
        app.buttons["Continue"].tap()
        show(.starter, app: app)
        app.buttons["Continue"].tap()
        show(.lock, app: app)
    }

    @MainActor
    private func chooseStorage(_ title: String, app: XCUIApplication) {
        show(.storage, app: app, timeout: 4)
        let identifier = title == "Sync to iCloud" ? "onboarding.storage.icloud" : "onboarding.storage.local"
        tapButton(identifier, app: app)
        app.buttons["Continue"].tap()
    }

    @MainActor
    private func tapButton(_ identifier: String, app: XCUIApplication) {
        let button = app.buttons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: 2))
        button.tap()
    }

    @MainActor
    private func continueFromGoal(_ app: XCUIApplication) {
        show(.goal, app: app)
        app.buttons["Continue"].tap()
        // The step's second page keeps the count and asks level, interests and constraints.
        XCTAssertTrue(OnboardingUIStep.goal.countChip(in: app).exists, "the goal step's second page changed the count")
        OnboardingUIStep.continuePastGoalDetails(in: app)
    }

    @MainActor
    private func continueFromPersonalDetails(_ app: XCUIApplication) {
        show(.personal, app: app)
        app.buttons["Continue"].tap()
    }

    @MainActor
    private func continueFromDiet(_ app: XCUIApplication) {
        // The personal step's Continue waits for Apple's age answer, which took about 3 seconds here (2026-12-27).
        show(.diet, app: app, timeout: 8)
        app.buttons["Continue"].tap()
        // The step's second page keeps the count and asks about downloaded maps; either answer moves on.
        let standard = app.buttons["onboarding.maps.standard"]
        XCTAssertTrue(standard.waitForExistence(timeout: 4), "the eating step's second page never showed")
        XCTAssertTrue(OnboardingUIStep.diet.countChip(in: app).exists, "the eating step's second page changed the count")
        standard.tap()
    }

    /// "Start Fernlet" slides the paper away before the app takes over (about half a second, none
    /// with Reduce Motion), so the caller's wait for Home covers the slide.
    @MainActor
    private func finishPermissions(_ app: XCUIApplication) {
        show(.permissions, app: app)
        app.buttons["Start Fernlet"].tap()
    }

    @MainActor
    private func finishRemainingScreens(_ app: XCUIApplication) {
        continueFromGoal(app)
        continueFromPersonalDetails(app)
        continueFromDiet(app)
        finishPermissions(app)
    }
}
