import XCTest

/// The groceries screens in a household (step 3c), driven on their DEBUG scenes (`FERNLET_UI_TEST_HOUSEHOLD_GROCERIES`): the
/// doors, ticking, the basket and Carry it in now, picking dinners with the question, a line's sheet with what happened to it
/// meanwhile, typing, the basics, and that without a household the book has today's List. A scene reads and keeps nothing real.
final class HouseholdGroceryScenesUITests: XCTestCase {
    @MainActor
    private func open(_ scene: String) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["FERNLET_UI_TEST_HOUSEHOLD_GROCERIES"] = scene
        // Another language or text size for pictures; none in an ordinary run.
        let extra = ProcessInfo.processInfo.environment["HOUSEHOLD_SCENE_ARGUMENTS"] ?? ""
        app.launchArguments = extra.split(separator: " ").map(String.init)
        app.launch()
        return app
    }

    @MainActor
    private func keepPicture(_ name: String, _ app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "scene-" + name
        picture.lifetime = .keepAlways
        add(picture)
    }

    @MainActor
    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @MainActor
    private func tap(_ id: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id, in: app)
        XCTAssertTrue(target.waitForExistence(timeout: 20), "\(id) is not there", file: file, line: line)
        target.tap()
    }

    @MainActor
    private func wait(_ id: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element(id, in: app).waitForExistence(timeout: 20), "\(id) is not there", file: file, line: line)
    }

    /// A line of the list by what VoiceOver hears.
    @MainActor
    private func line(_ spoken: String, in app: XCUIApplication) -> XCUIElement { app.buttons[spoken].firstMatch }

    // MARK: - The doors

    @MainActor func testTheBooksThirdButtonIsGroceriesInAHousehold() {
        let app = open("g_book")
        tap("recipeBook.groceries", in: app)
        XCTAssertTrue(line("Onions, 3, Turkey chili, Lentil soup", in: app).waitForExistence(timeout: 10), "the shared list opens")
    }

    @MainActor func testWithGroceriesOffTheBookHasTodaysList() {
        let app = open("g_swl")
        let list = app.buttons["List"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 20))
        XCTAssertFalse(element("recipeBook.groceries", in: app).exists)
        list.tap()
        wait("screen.shoppingList", in: app)
    }

    @MainActor func testThePlannersButtonOpensWhichDinners() {
        let app = open("g_plan1")
        let button = element("mealPlanner.addToGroceries", in: app)
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        // R2: a week is shorter than eight swipes.
        for _ in 0 ..< 8 where !button.isHittable { app.swipeUp() }
        keepPicture("plan1", app)
        button.tap()
        wait("groceries.pick", in: app)
    }

    // MARK: - Ticking and the basket

    @MainActor func testTickingDropsIntoTheBasketAndPutBackBringsItBack() {
        let app = open("g_list")
        let milk = line("Milk, 1", in: app)
        XCTAssertTrue(milk.waitForExistence(timeout: 20))
        milk.tap()
        wait("groceries.basket.everyones", in: app)
        XCTAssertFalse(milk.exists)
        tap("groceries.basket.everyones", in: app)
        let inIt = app.buttons["Milk, 1, Put back"].firstMatch
        XCTAssertTrue(inIt.waitForExistence(timeout: 8))
        inIt.tap()
        XCTAssertTrue(milk.waitForExistence(timeout: 8), "it is on the list again, and the empty sheet is gone")
    }

    @MainActor func testCarryItInLeavesWhatIsOpenAndSomethingCanBePutBack() {
        let app = open("g_stuck")
        tap("groceries.basket.everyones", in: app)
        XCTAssertTrue(app.staticTexts["Saffron stays on the list."].waitForExistence(timeout: 8))
        tap("groceries.basket.carry", in: app)
        XCTAssertTrue(app.staticTexts["The basket is empty. 1 thing is still on the list."].waitForExistence(timeout: 8))
        XCTAssertTrue(line("Saffron, 1 pinch, Lentil soup", in: app).exists)
        tap("groceries.putSomethingBack", in: app)
        let turkey = app.buttons["Ground turkey, 1 lb, Put back"].firstMatch
        XCTAssertTrue(turkey.waitForExistence(timeout: 8))
        turkey.tap()
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(line("Ground turkey, 1 lb, Turkey chili", in: app).waitForExistence(timeout: 8))
    }

    @MainActor func testTheLastTickFinishesTheList() {
        let app = open("g_stuck")
        let saffron = line("Saffron, 1 pinch, Lentil soup", in: app)
        XCTAssertTrue(saffron.waitForExistence(timeout: 20))
        saffron.tap()
        XCTAssertTrue(app.staticTexts["That's everything."].waitForExistence(timeout: 8))
        XCTAssertTrue(app.images["Sprout carries the basket home"].exists)
    }

    // MARK: - Adding

    @MainActor func testADinnerThatIsOnTheListIsAskedAbout() {
        let app = open("g_again")
        let chili = app.buttons["Turkey chili, Monday · 5 things, On the list"].firstMatch
        XCTAssertTrue(chili.waitForExistence(timeout: 20))
        XCTAssertFalse(chili.isSelected, "it starts without a tick")
        XCTAssertTrue(app.buttons["Add 2"].exists)
        chili.tap()
        wait("groceries.again.leave", in: app)
        keepPicture("twice", app)
        tap("groceries.again.leave", in: app)
        XCTAssertFalse(chili.isSelected)
        chili.tap()
        tap("groceries.again.add", in: app)
        XCTAssertTrue(chili.waitForExistence(timeout: 5) && chili.isSelected)
        XCTAssertTrue(app.buttons["Add 3"].exists)
    }

    @MainActor func testPickingAnotherRecipeAddsItsCard() {
        let app = open("g_noplan")
        tap("groceries.pick.another", in: app)
        let bread = app.buttons["Banana bread"].firstMatch
        XCTAssertTrue(bread.waitForExistence(timeout: 8))
        keepPicture("recipe-picker", app)
        bread.tap()
        XCTAssertTrue(app.buttons["Banana bread, 2 things"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Add 1 dinner"].exists)
        keepPicture("picked", app)
    }

    @MainActor func testTypingAddsToTheLitSide() {
        let app = open("g_blist")
        let field = element("groceries.add", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        XCTAssertTrue(element("groceries.side.mine", in: app).isSelected, "with the basics it starts on Me")
        field.tap()
        field.typeText("2 cups milk")
        XCTAssertTrue(element("groceries.side.everyones", in: app).isSelected, "milk is one of the basics")
        keepPicture("typing", app)
        field.typeText("\n")
        XCTAssertTrue(line("Milk, 2 cups", in: app).waitForExistence(timeout: 8))
        field.typeText("3 limes\n")
        XCTAssertTrue(line("Limes, 3", in: app).waitForExistence(timeout: 8))
    }

    // MARK: - A line

    @MainActor func testHoldingALineOpensItAndItsChangeIsSaved() {
        let app = open("g_list")
        let turkey = line("Ground turkey, 1 lb, Turkey chili", in: app)
        XCTAssertTrue(turkey.waitForExistence(timeout: 20))
        turkey.press(forDuration: 0.9)
        wait("groceries.lineSheet", in: app)
        let name = element("groceries.line.name", in: app)
        name.tap()
        name.typeText(" thighs")
        tap("groceries.line.save", in: app)
        XCTAssertTrue(line("Ground turkey thighs, 1 lb, Turkey chili", in: app).waitForExistence(timeout: 8), "and the hold ticked nothing")
    }

    @MainActor func testWhatHappenedMeanwhileIsSaid() {
        let ticked = open("g_two1")
        wait("groceries.line.ticked", in: ticked)
        XCTAssertFalse(element("groceries.line.save", in: ticked).exists)
        tap("groceries.line.putBack", in: ticked)
        XCTAssertTrue(line("Milk, 1", in: ticked).waitForExistence(timeout: 8))
        let gone = open("g_two2")
        wait("groceries.line.gone", in: gone)
        tap("groceries.line.leave", in: gone)
        XCTAssertFalse(line("Milk, 1", in: gone).waitForExistence(timeout: 2))
    }

    @MainActor func testTheFirstArrowWithSyncOffSaysWhereItWent() {
        let app = open("g_me2")
        let arrow = app.buttons["Move Onions to Just you"].firstMatch
        XCTAssertTrue(arrow.waitForExistence(timeout: 20))
        arrow.tap()
        XCTAssertTrue(app.staticTexts["Onions are on this iPhone's list only"].waitForExistence(timeout: 8)
            || app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Onions are on this iPhone's list only")).firstMatch.exists)
        keepPicture("me3", app)
        app.buttons["Close"].firstMatch.tap()
        app.buttons["Move Ground turkey to Just you"].firstMatch.tap()
        XCTAssertFalse(element("groceries.syncNote", in: app).waitForExistence(timeout: 2), "it is said once")
    }

    // MARK: - The basics, and leaving

    @MainActor func testBasicsAreAddedAndTakenOff() {
        let app = open("g_bset")
        tap("household.share.basicsRow", in: app)
        let eggs = app.buttons["Eggs"].firstMatch
        XCTAssertTrue(eggs.waitForExistence(timeout: 8))
        eggs.tap()
        XCTAssertTrue(app.buttons["Eggs, a basic"].waitForExistence(timeout: 5))
        app.buttons["Milk, a basic"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Milk"].waitForExistence(timeout: 5), "it is offered again")
    }

    @MainActor func testLeavingOffersTheListAsText() {
        let app = open("g_leave")
        let row = element("household.leave.justYou", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
        XCTAssertTrue(NSPredicate(format: "label CONTAINS %@", "Copied. Paste it in Notes").evaluate(with: row))
        keepPicture("leave2", app)
    }

    @MainActor func testWhilePausedNothingCanBeChanged() {
        let app = open("g_pause")
        wait("groceries.paused", in: app)
        XCTAssertFalse(element("groceries.add", in: app).exists || element("groceries.pickDinners", in: app).exists || element("groceries.move", in: app).exists)
        XCTAssertFalse(line("Milk, 1", in: app).isEnabled)
    }
}
