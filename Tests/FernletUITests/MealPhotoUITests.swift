//
//  MealPhotoUITests.swift
//  FernletUITests
//
//  Meal photos read by the iPhone's own AI (owner, 2026-12-12), driven with the DEBUG stand-in reader
//  (`FERNLET_UI_TEST_MEAL_PHOTO`): the model never runs in the simulator. Each screen is kept as a
//  screenshot attachment.
//

import XCTest

/// Log meal with a photo and Check this meal for what the photo showed.
final class MealPhotoUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The question, the sheet, a tick taken off and put on, and Log meal waiting for one tick.
    @MainActor
    func testTheNamedPhotoIsCheckedTickByTick() throws {
        let app = launch(scene: "named")
        let field = app.descendants(matching: .any)["mealComposer.search"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        XCTAssertEqual(field.label, "What do you call it?")
        field.tap()
        field.typeText("Sunday curry\n")
        XCTAssertTrue(app.buttons["Identify from photo"].waitForExistence(timeout: 5), "Return must not log the name")
        capture("1-log-meal")
        app.buttons["Identify from photo"].tap()
        XCTAssertTrue(app.staticTexts["Check this meal"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.textFields["Meal name"].value as? String, "Sunday curry")
        capture("2-check")

        let logMeal = app.buttons["Log meal"]
        XCTAssertTrue(logMeal.isEnabled)
        for _ in 0..<3 { try tick(isOn: true, in: app).tap() }
        XCTAssertFalse(logMeal.isEnabled, "nothing ticked, nothing to log")
        capture("3-nothing-ticked")
        try tick(isOn: false, in: app).tap()
        XCTAssertTrue(logMeal.isEnabled)

        app.buttons["Discard"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Sunday curry", "Discard keeps the name")
        XCTAssertTrue(app.buttons["Remove this photo"].exists, "Discard keeps the photo")
    }

    /// A food the reader was guessing at opens unticked, says so, and Add an item opens the search.
    @MainActor
    func testAnUnsureFoodWaitsForATick() throws {
        let app = launch(scene: "ramen")
        try identify(in: app)
        XCTAssertEqual(app.textFields["Meal name"].value as? String, "Ramen with meat sauce")
        let unsure = app.switches.matching(NSPredicate(format: "label CONTAINS 'Not sure'")).firstMatch
        for _ in 0..<8 where !(unsure.exists && unsure.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(unsure.exists)
        capture("4-not-sure")
        unsure.tap()
        XCTAssertTrue(unsure.waitForNonExistence(timeout: 5))
        let add = app.buttons["mealReview.addItem"]
        for _ in 0..<6 where !add.isHittable { app.swipeUp(velocity: .slow) }
        add.tap()
        XCTAssertTrue(app.textFields["mealCorrection.catalogSearch"].waitForExistence(timeout: 5))
        capture("5-add-an-item")
    }

    /// An empty plate says so under the button and opens nothing; taking the photo off stops a read.
    @MainActor
    func testNoFoodAndAStoppedRead() throws {
        var app = launch(scene: "empty")
        XCTAssertTrue(app.buttons["Identify from photo"].waitForExistence(timeout: 30))
        app.buttons["Identify from photo"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["mealComposer.photoNotice"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Check this meal"].exists)
        capture("6-no-food")

        app = launch(scene: "slow")
        XCTAssertTrue(app.buttons["Identify from photo"].waitForExistence(timeout: 30))
        app.buttons["Identify from photo"].tap()
        XCTAssertTrue(app.buttons["Identifying..."].waitForExistence(timeout: 5))
        capture("7-identifying")
        app.buttons["Remove this photo"].tap()
        let field = app.descendants(matching: .any)["mealComposer.search"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.label, "What did you eat?")
        XCTAssertFalse(app.buttons["Identifying..."].exists)
    }

    /// An iPhone whose model can't read pictures keeps the question it had.
    @MainActor
    func testOtherPhonesKeepTodaysSheet() throws {
        let app = launch(scene: "unable")
        let field = app.descendants(matching: .any)["mealComposer.search"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        XCTAssertEqual(field.label, "What did you eat?")
        XCTAssertTrue(app.buttons["Identify from photo"].exists)
        capture("8-other-phones")
    }

    /// The two screens in dark mode, for the eye.
    @MainActor
    func testDarkMode() throws {
        let app = launch(scene: "ramen", isDark: true)
        capture("dark-log-meal")
        try identify(in: app)
        capture("dark-check-1")
        for page in 2...4 {
            app.swipeUp()
            capture("dark-check-\(page)")
        }
    }

    /// The two screens in Spanish, at the largest text size and at the default one, for the eye.
    @MainActor
    func testSpanishAndLargeText() throws {
        let looks: [(name: String, language: String, size: String?)] = [
            ("es", "es", nil), ("es-MX", "es-MX", nil), ("en-AX3", "en", "UICTContentSizeCategoryAccessibilityXL"),
            ("es-AX3", "es", "UICTContentSizeCategoryAccessibilityXL")
        ]
        for look in looks {
            let app = launch(scene: "ramen", language: look.language, size: look.size)
            let identify = app.buttons[look.language == "en" ? "Identify from photo" : "Identificar con foto"]
            XCTAssertTrue(identify.waitForExistence(timeout: 30))
            capture("9-\(look.name)-log-meal")
            for _ in 0..<6 where !identify.isHittable { app.swipeUp(velocity: .slow) }
            identify.tap()
            XCTAssertTrue(app.buttons["mealReview.discard"].waitForExistence(timeout: 15))
            capture("9-\(look.name)-check-1")
            for page in 2...5 {
                app.swipeUp()
                capture("9-\(look.name)-check-\(page)")
            }
        }
    }

    // MARK: - Helpers

    /// Launches on Log meal with a photo on it and `scene`'s stand-in reader.
    @MainActor
    private func launch(scene: String, language: String = "en", size: String? = nil, isDark: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-completeOnboarding", "-AppleLanguages", "(\(language))"]
        // Settings' own Appearance choice, which wins over the simulator's.
        if isDark { app.launchArguments += ["-fernletAppearanceMode", "dark"] }
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        app.launchEnvironment["FERNLET_UI_TEST_SEED_DEMO"] = "1"
        app.launchEnvironment["FERNLET_UI_TEST_WEB_LOOKUP"] = "1"
        app.launchEnvironment["FERNLET_UI_TEST_OPEN_SHEET"] = "meal"
        app.launchEnvironment["FERNLET_UI_TEST_MEAL_PHOTO"] = scene
        app.launch()
        settle(app)
        return app
    }

    /// Waits for Log meal's sheet to stop rising: a tap on it before then can land beside the button.
    @MainActor
    private func settle(_ app: XCUIApplication) {
        let field = app.descendants(matching: .any)["mealComposer.search"].firstMatch
        guard field.waitForExistence(timeout: 30) else { return }
        var last = CGRect.null
        for _ in 0..<20 where field.frame != last {
            last = field.frame
            Thread.sleep(forTimeInterval: 0.4)
        }
    }

    @MainActor
    private func identify(in app: XCUIApplication) throws {
        let button = app.buttons["Identify from photo"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssertTrue(app.staticTexts["Check this meal"].waitForExistence(timeout: 15))
    }

    /// The first food whose tick is `isOn`, scrolled to.
    @MainActor
    private func tick(isOn: Bool, in app: XCUIApplication) throws -> XCUIElement {
        let ticks = app.switches.matching(NSPredicate(format: "value == %@", isOn ? "1" : "0"))
        let first = ticks.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        for _ in 0..<6 where !first.isHittable { app.swipeUp(velocity: .slow) }
        return first
    }

    @MainActor
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
