import XCTest

/// The shared table's screens (step 3b), driven on their DEBUG scenes (`FERNLET_UI_TEST_HOUSEHOLD_TABLE`): the line on the strip
/// turning, the ways in, taking off and bringing back, amounts from None, the question about yesterday, and the one about having
/// had it twice. A scene reads and keeps nothing real.
final class HouseholdTableScenesUITests: XCTestCase {
    @MainActor
    private func open(_ scene: String) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["FERNLET_UI_TEST_HOUSEHOLD_TABLE"] = scene
        app.launch()
        return app
    }

    @MainActor
    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @MainActor
    private func tap(_ id: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id, in: app)
        XCTAssertTrue(target.waitForExistence(timeout: 20), "\(id) is not there", file: file, line: line)
        // R2: no page here is longer than eight swipes.
        for _ in 0 ..< 8 where !target.isHittable { app.swipeUp() }
        target.tap()
    }

    @MainActor
    private func wait(text: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let found = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 20), "\(text) is not there", file: file, line: line)
    }

    @MainActor func testTakeOffTurnsTheLineAndPutOnTheTableTurnsItBack() {
        let app = open("t_c1")
        wait(text: "On the table for Maple Street", in: app)
        tap("table.line.action", in: app)
        wait(text: "Just your dinner", in: app)
        XCTAssertTrue(element("mealToast.undo", in: app).exists, "the meal is still logged, with its Undo")
        tap("table.line.action", in: app)
        wait(text: "On the table for Maple Street", in: app)
    }

    @MainActor func testAfterTheDuressCodeTheStripIsTodays() {
        let app = open("t_b4")
        XCTAssertTrue(element("mealToast.undo", in: app).waitForExistence(timeout: 20))
        XCTAssertFalse(element("table.line", in: app).exists)
    }

    @MainActor func testAllDoneShowsTheLineOnceTheDishIsOn() {
        let app = open("t_c4")
        wait(text: "On the table for Maple Street", in: app)
        XCTAssertTrue(element("cookingMode.logMeal", in: app).exists)
        XCTAssertFalse(element("table.line", in: open("t_c0")).waitForExistence(timeout: 4))
    }

    @MainActor func testTheCardOnFoodOpensTheTableAndADish() {
        let app = open("t_p4")
        tap("food.table", in: app)
        XCTAssertTrue(element("table.scene", in: app).waitForExistence(timeout: 10))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Garlic bread, Cooked today")).firstMatch.tap()
        wait(text: "The recipe is here while the dish is.", in: app)
        tap("table.dishPage.report", in: app)
        tap("table.report.go", in: app)
        XCTAssertTrue(element("table.rule", in: app).waitForExistence(timeout: 10), "the dish is gone, and its page with it")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Garlic bread,")).firstMatch.exists)
    }

    @MainActor func testAllEatenCanBeUndone() {
        let app = open("t_o1")
        let bread = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Garlic bread,")).firstMatch
        XCTAssertTrue(bread.waitForExistence(timeout: 20))
        let all = app.buttons.matching(identifier: "table.dish.allEaten")
        XCTAssertEqual(all.count, 2)
        all.element(boundBy: 1).tap()
        XCTAssertTrue(element("tableToast.undo", in: app).waitForExistence(timeout: 10))
        keepPicture("o1", app)
        tap("tableToast.undo", in: app)
        XCTAssertTrue(bread.waitForExistence(timeout: 10))
    }

    @MainActor func testAskingIsAnsweredByEitherButton() {
        var app = open("t_a2")
        wait(text: "Mike is here", in: app)
        tap("table.ask.notNow", in: app)
        XCTAssertTrue(element("table.ask", in: app).waitForNonExistence(timeout: 8))
        app = open("t_a2")
        tap("table.ask.see", in: app)
        tap("table.amounts.done", in: app)
        XCTAssertTrue(element("table.ask", in: app).waitForNonExistence(timeout: 8), "Done with None isn't asked again")
    }

    @MainActor func testAnAmountGoesUpFromNoneAndBack() {
        let app = open("t_h1")
        let plus = app.buttons["Increase"].firstMatch
        XCTAssertTrue(element("table.amounts.done", in: app).waitForExistence(timeout: 20))
        let stepper = app.descendants(matching: .any).matching(identifier: "amount.stepper").firstMatch
        XCTAssertTrue(stepper.waitForExistence(timeout: 8))
        XCTAssertEqual(stepper.value as? String, "None")
        if plus.exists { plus.tap() } else { stepper.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
        XCTAssertTrue(element("table.amounts.add", in: app).waitForExistence(timeout: 8))
        XCTAssertEqual(stepper.value as? String, "¼ serving")
        tap("table.amounts.add", in: app)
        XCTAssertTrue(element("table.amounts", in: app).waitForNonExistence(timeout: 8))
    }

    @MainActor func testYesterdaysDishAsksWhen() {
        let app = open("t_h3")
        tap("table.amounts.today", in: app)
        XCTAssertTrue(element("table.amounts.today", in: app).isSelected)
        XCTAssertFalse(element("table.amounts.yesterday", in: app).isSelected)
    }

    @MainActor func testHavingItTwiceIsAskedOnce() {
        let app = open("t_d2")
        wait(text: "This is in your day twice. Did you have it twice?", in: app)
        XCTAssertEqual(app.buttons.matching(identifier: "table.dish.remove").count, 2)
        tap("table.dish.keepBoth", in: app)
        XCTAssertTrue(element("table.dish.keepBoth", in: app).waitForNonExistence(timeout: 8))
    }

    @MainActor
    private func keepPicture(_ name: String, _ app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "scene-" + name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// Alone with two devices, the switch is there; what lies under the fold of the household's page is photographed too.
    @MainActor func testTheSwitchIsThereForSomebodyAloneWithTwoDevices() {
        for scene in ["t_d4", "t_s1"] {
            let app = open(scene)
            let catchUp = element("household.catchUp", in: app)
            // R2: the page is shorter than eight swipes.
            for _ in 0 ..< 8 where !(catchUp.exists && catchUp.isHittable) { app.swipeUp() }
            XCTAssertTrue(catchUp.isHittable, scene)
            XCTAssertEqual(element("household.table", in: app).exists, scene == "t_s1", "alone there is no table")
            keepPicture(scene, app)
        }
    }

    /// The app itself on Rae's phone, with the card on Home, and gone from everywhere once it is answered there.
    @MainActor func testTheCardShowsOnTheRealHome() {
        let app = UXTestApp.launch(extraEnvironment: ["FERNLET_UI_TEST_HOUSEHOLD": "table"])
        XCTAssertTrue(element("table.ask", in: app).waitForExistence(timeout: 40))
        keepPicture("a1", app)
        tap("table.ask.see", in: app)
        XCTAssertTrue(element("table.amounts.done", in: app).waitForExistence(timeout: 10))
        app.buttons["Cancel"].firstMatch.tap()
        tap("table.ask.notNow", in: app)
        XCTAssertTrue(element("table.ask", in: app).waitForNonExistence(timeout: 8))
    }
}
