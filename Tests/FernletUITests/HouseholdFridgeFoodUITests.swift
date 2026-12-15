import XCTest

/// The real Food page in a household (household step 4d): the table's row and the fridge's, one section, each opening its page.
/// Driven on the DEBUG household scene `table` (`FERNLET_UI_TEST_HOUSEHOLD`), whose staged boards read and keep nothing real.
final class HouseholdFridgeFoodUITests: XCTestCase {
    @MainActor
    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @MainActor
    private func keepPicture(_ name: String, _ app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "food-" + name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// Food shows "The table" and "Fridge" under today's tray, and the fridge's row opens the fridge.
    @MainActor func testFoodHasTheTableAndTheFridge() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = UXTestApp.launch(extraEnvironment: ["FERNLET_UI_TEST_HOUSEHOLD": "table"])
        let ask = element("table.ask", in: app)
        XCTAssertTrue(ask.waitForExistence(timeout: 40))
        element("table.ask.notNow", in: app).tap()
        XCTAssertTrue(ask.waitForNonExistence(timeout: 8))
        app.buttons["Food"].firstMatch.tap()
        let fridge = element("food.fridge", in: app), table = element("food.table", in: app)
        XCTAssertTrue(fridge.waitForExistence(timeout: 20))
        // R2: Food is shorter than eight swipes.
        for _ in 0 ..< 8 where !(fridge.isHittable && table.isHittable) { app.swipeUp() }
        XCTAssertTrue(table.isHittable)
        keepPicture("rows", app)
        fridge.tap()
        XCTAssertTrue(element("fridge.page", in: app).waitForExistence(timeout: 10))
        keepPicture("fridge", app)
    }

    /// Log meal in a household (owner change 2026-12-15): Fridge where Recent stood, and no Recent. It opens the fridge's tubs (e7).
    @MainActor func testLogMealHasTheFridgeInsteadOfRecent() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = UXTestApp.launch(extraEnvironment: ["FERNLET_UI_TEST_HOUSEHOLD": "table"])
        let ask = element("table.ask", in: app)
        XCTAssertTrue(ask.waitForExistence(timeout: 40))
        element("table.ask.notNow", in: app).tap()
        XCTAssertTrue(ask.waitForNonExistence(timeout: 8))
        app.buttons["Food"].firstMatch.tap()
        element("food.logMeal", in: app).tap()
        let fridge = element("meal.fridge", in: app)
        XCTAssertTrue(fridge.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Recent"].exists, "Recent is not shown in a household")
        keepPicture("e7", app)
        fridge.tap()
        XCTAssertTrue(element("fridge.pick", in: app).waitForExistence(timeout: 10))
        keepPicture("e7-list", app)
    }

    /// With no household Log meal's Recent is today's, and there is no Fridge.
    @MainActor func testWithoutAHouseholdRecentIsTodays() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = UXTestApp.launch()
        app.buttons["Food"].firstMatch.tap()
        let log = element("food.logMeal", in: app)
        XCTAssertTrue(log.waitForExistence(timeout: 40))
        log.tap()
        XCTAssertTrue(app.buttons["Recent"].waitForExistence(timeout: 20))
        XCTAssertFalse(element("meal.fridge", in: app).exists)
        keepPicture("recent", app)
    }
}
