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
        XCTAssertTrue(app.staticTexts["From the planner, this week."].exists)
    }

    /// It offers the week that shows, and says which.
    @MainActor func testThePlannersButtonOffersTheWeekThatShows() {
        let app = open("g_plan1")
        let next = app.buttons["Next week"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 20))
        next.tap()
        let button = element("mealPlanner.addToGroceries", in: app)
        // R2: a week is shorter than eight swipes.
        for _ in 0 ..< 8 where !button.isHittable { app.swipeUp() }
        button.tap()
        wait("groceries.pick", in: app)
        XCTAssertTrue(app.staticTexts["From the planner, next week."].waitForExistence(timeout: 5))
        keepPicture("plan1-next", app)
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

    /// Two quick taps on Add put the dinners on once.
    @MainActor func testADoubleTapOnAddAddsOnce() {
        let app = open("g_pick")
        let button = element("groceries.pick.add", in: app)
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        button.doubleTap()
        let said = element("scene.said", in: app)
        XCTAssertTrue(said.waitForExistence(timeout: 8))
        XCTAssertEqual(said.label, "added 1x 4 4 4")
        XCTAssertFalse(app.staticTexts["added 2x 4 4 4"].waitForExistence(timeout: 2))
    }

    /// A recipe that needs one that isn't on this device has no card, and is counted as a missing one is.
    @MainActor func testARecipeThatCanNotGoOnWholeIsCounted() {
        let app = open("g_noplan")
        tap("groceries.pick.another", in: app)
        app.buttons["Friday pasta"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["1 dinner isn't counted: its recipe isn't on this iPhone."].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Friday pasta, 3 things"].exists)
    }

    /// Just you takes nothing more here: what was typed stays in the field, the line stays where it is, the sheet stays open, and
    /// each says so.
    @MainActor func testWhatJustYouCanNotTakeIsSaidAndNothingIsLost() {
        let app = open("g_nomore")
        let field = element("groceries.add", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText("3 limes\n")
        wait("groceries.refused", in: app)
        XCTAssertEqual(field.value as? String, "3 limes")
        keepPicture("nomore", app)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertFalse(element("groceries.refused", in: app).exists)
        // On a line: the middle of the list lies under the keyboard.
        line("Olive oil, 2 tbsp", in: app).swipeUp()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8), "moving the list puts the keyboard away")
        app.buttons["Move Milk to Just you"].firstMatch.tap()
        wait("groceries.refused", in: app)
        XCTAssertTrue(line("Milk, 1", in: app).exists)
        // Back to the top: the swipe above can leave the button under the title bar, where a tap doesn't reach it.
        line("Onions, 2, Turkey chili", in: app).swipeDown()
        tap("groceries.pickDinners", in: app)
        tap("groceries.pick.add", in: app)
        wait("groceries.pick.refused", in: app)
        XCTAssertTrue(element("groceries.pick.add", in: app).isEnabled, "and can be tried again")
        keepPicture("nomore-dinners", app)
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

    @MainActor func testTakingALineOffBlamesNobody() {
        let app = open("g_line")
        tap("groceries.line.takeOff", in: app)
        XCTAssertFalse(element("groceries.line.gone", in: app).waitForExistence(timeout: 2))
        XCTAssertFalse(line("Onions, 3, Turkey chili, Lentil soup", in: app).exists)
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
