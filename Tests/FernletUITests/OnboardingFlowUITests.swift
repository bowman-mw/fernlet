import XCTest
import FernletDomainModel

/// The eight onboarding steps in the order a first run meets them (the walk, 2026-12-02: Sprout is
/// made first, then says hello), with what XCUITest finds each one by. Shared by every UI suite that
/// walks onboarding, so the order and the headings are written down once.
///
/// Every step's heading carries the identifier ``headingIdentifier``; what tells the steps apart is
/// its spoken label. Where Sprout speaks, the name tag and the line are one element ("Sprout says:
/// …", with the default name); the first step is in the app's own voice, so its label is the plain title.
enum OnboardingUIStep: Int, CaseIterable {
    case starter, welcome, lock, storage, goal, personal, diet, permissions

    /// The identifier every step's heading carries (`OnboardingScreenContainer`).
    static let headingIdentifier = "onboarding.heading"
    /// The "3 of 8" chip over the map (`OnboardingPanelCountChip`).
    static let countIdentifier = "onboarding.step"
    /// The Back chip over the map (`OnboardingBackButton`); absent on the first step.
    static let backIdentifier = "onboarding.back"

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
                      "onboarding never showed step \(rawValue + 1), \"\(headingLabel)\"", file: file, line: line)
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

        // Sprout is made first; the step has no Back, because there is nowhere to go back to.
        show(.starter, app: app, timeout: Self.firstStepTimeout)
        XCTAssertFalse(app.buttons[OnboardingUIStep.backIdentifier].exists, "step 1 drew a Back chip")
        app.buttons["Continue"].tap()

        show(.welcome, app: app)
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

    /// Make Sprout yours, then Sprout's hello, to the lock step.
    @MainActor
    private func continueToLockStep(_ app: XCUIApplication) {
        show(.starter, app: app, timeout: Self.firstStepTimeout)
        app.buttons["Continue"].tap()
        show(.welcome, app: app)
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
    }

    @MainActor
    private func continueFromPersonalDetails(_ app: XCUIApplication) {
        show(.personal, app: app)
        app.buttons["Continue"].tap()
    }

    @MainActor
    private func continueFromDiet(_ app: XCUIApplication) {
        show(.diet, app: app)
        app.buttons["Continue"].tap()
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
