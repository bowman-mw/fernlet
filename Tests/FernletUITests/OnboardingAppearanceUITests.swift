import XCTest

// MARK: - Onboarding appearance
//
// Walks the 8-screen onboarding flow once, capturing a labeled screenshot of each screen and
// asserting its heading + primary action button render on-screen (not clipped). Complements
// OnboardingFlowUITests (which covers behavior/branching) with a visual + layout pass.

final class OnboardingAppearanceUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    func testOnboardingScreensAppearance() throws {
        UXTestApp.forcePortrait()
        let app = XCUIApplication()
        app.launchArguments = ["-resetOnboarding"]
        // Keep the storage step deterministic (no live iCloud detection during the gallery run).
        app.launchEnvironment["FERNLET_UI_TEST_DISABLE_CLOUD_DETECTION"] = "1"
        app.launch()

        // The walk's order since 2026-12-02: Sprout says hello first, then is made the person's own. The
        // eight probe names are unchanged (they key the audit baselines); only their order and the headings moved.

        // 1 · Welcome
        try probe("Onboarding · Welcome", step: .welcome, action: app.buttons["Continue"], app: app)
        advance(app)

        // 2 · Starter customization
        try probe("Onboarding · Starter", step: .starter, action: app.buttons["Continue"], app: app)
        advance(app)

        // 3 · Lock setup
        try probe("Onboarding · Lock setup", step: .lock,
              action: app.buttons["onboarding.lock.biometrics"], app: app)
        tap("onboarding.lock.biometrics", app: app)

        // 4 · Storage choice (Continue is disabled until a card is selected)
        try probe("Onboarding · Storage choice", step: .storage,
              action: app.buttons["onboarding.storage.local"], app: app)
        tap("onboarding.storage.local", app: app)
        advance(app)

        // 5 · Goal & plan
        try probe("Onboarding · Goal", step: .goal, action: app.buttons["Continue"], app: app)
        advance(app)
        // The goal step's second page (level, interests, constraints): passed, not probed. It has no baseline yet.
        OnboardingUIStep.continuePastGoalDetails(in: app)

        // 6 · Personal details
        try probe("Onboarding · Personal details", step: .personal, action: app.buttons["Continue"], app: app)
        advance(app)

        // 7 · Dietary pattern
        try probe("Onboarding · Dietary pattern", step: .diet, action: app.buttons["Continue"], app: app)
        advance(app)

        // 8 · Permissions
        try probe("Onboarding · Permissions", step: .permissions,
              action: app.buttons["Start Fernlet"], app: app)
    }

    // MARK: - Helpers

    @MainActor
    private func probe(_ name: String, step: OnboardingUIStep, action: XCUIElement, app: XCUIApplication) throws {
        let p = UXScreenProbe(app, name, in: self)
        // The heading is looked up by its identifier and its spoken label (`OnboardingUIStep`), so
        // a probe can only pass on the step it names.
        let heading = step.heading(in: app)
        try p.assertElementOnScreen(heading, "heading \"\(step.headingLabel)\"")
            .assertElementOnScreen(action, "primary action button")
            .assertBelowStatusBarElement(heading)
            .capture()
    }

    @MainActor
    private func tap(_ identifier: String, app: XCUIApplication) {
        let button = app.buttons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: 3), "missing onboarding control \(identifier)")
        button.tap()
    }

    /// Taps the "Continue" save bar, first waiting for it to become enabled — the Storage
    /// step disables Continue until a card is selected, and the enabled state can lag the
    /// selection tap by a render.
    @MainActor
    private func advance(_ app: XCUIApplication) {
        let cont = app.buttons["Continue"]
        XCTAssertTrue(cont.waitForExistence(timeout: 5), "Continue button missing")
        let deadline = Date().addingTimeInterval(5)
        while !cont.isEnabled && Date() < deadline { usleep(100_000) }
        XCTAssertTrue(cont.isEnabled, "Continue never became enabled")
        cont.tap()
    }
}
