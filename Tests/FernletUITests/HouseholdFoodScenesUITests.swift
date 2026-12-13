import XCTest

/// The products and foods screens in a household (step 2e), driven on their DEBUG scenes (`FERNLET_UI_TEST_HOUSEHOLD_FOODS`):
/// opening the page, sharing, taking out with its question, deleting, a scan that finds somebody else's, a version, and that
/// without a household none of it is there. A scene reads and keeps nothing real.
final class HouseholdFoodScenesUITests: XCTestCase {
    @MainActor
    private func open(_ scene: String) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["FERNLET_UI_TEST_HOUSEHOLD_FOODS"] = scene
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

    /// Scrolls until `element` is on the screen, clear of both ends.
    @MainActor
    private func reach(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let window = app.windows.firstMatch
        // R2: twenty swipes are longer than any of these pages.
        for _ in 0 ..< 20 {
            let frame = element.exists ? element.frame : .null
            if !frame.isNull, frame.minY > 110, frame.maxY < window.frame.maxY - 20, element.isHittable { return }
            let up = frame.isNull || frame.maxY >= window.frame.maxY - 20
            let from = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.7 : 0.35))
            let to = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.4 : 0.6))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTFail("not reached: \(element)", file: file, line: line)
    }

    /// Scrolls to `id` and taps it; a switch on its knob, not in the middle of its words.
    @MainActor
    private func tap(_ id: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id, in: app)
        XCTAssertTrue(target.waitForExistence(timeout: 20), "\(id) is not there", file: file, line: line)
        reach(target, in: app, file: file, line: line)
        if app.switches[id].exists {
            app.switches[id].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        } else {
            target.tap()
        }
    }

    @MainActor
    private func waitUntilGone(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 8), .completed, "still there: \(element)", file: file, line: line)
    }

    @MainActor
    private func isOn(_ id: String, in app: XCUIApplication) -> Bool { app.switches[id].firstMatch.value as? String == "1" }

    /// A tap on the + of a macro in the editor, as a finger makes it.
    @MainActor
    private func addOneGram(_ macro: String, in app: XCUIApplication) {
        let stepper = element("householdFood.editor.\(macro).stepper", in: app)
        reach(stepper, in: app)
        stepper.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
    }

    // MARK: - The page

    @MainActor func testTheRowInTheBookOpensThePageAndARowItsFood() {
        let app = open("f_book")
        tap("recipeBook.foods", in: app)
        XCTAssertTrue(element("householdFoods.search", in: app).waitForExistence(timeout: 8), "the page opens, and does not spin")
        XCTAssertTrue(app.buttons["householdFoods.chip.all"].isSelected)
        app.buttons["householdFoods.chip.justYou"].tap()
        XCTAssertTrue(app.buttons["householdFoods.chip.justYou"].isSelected)
        keepPicture("shelf-justyou", app)
        app.buttons["householdFoods.chip.household"].tap()
        app.buttons["Oat crunch cereal, added by Rae, Serving: 40 g"].firstMatch.tap()
        XCTAssertTrue(element("householdFood.labelDifferent", in: app).waitForExistence(timeout: 8))
        XCTAssertFalse(element("householdFood.edit", in: app).exists || element("householdFood.delete", in: app).exists, "Rae's can't be edited or deleted here")
        // And back.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("householdFoods.search", in: app).waitForExistence(timeout: 8))
    }

    @MainActor func testSearchingNarrowsTheRows() {
        let app = open("f_shelf")
        let field = element("householdFoods.search", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText("cereal")
        XCTAssertTrue(app.buttons["Oat crunch cereal, added by Sam, Serving: 45 g"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "householdFoods.row").count, 2)
        keepPicture("shelf-search", app)
        field.typeText("zzz")
        XCTAssertTrue(element("householdFoods.nothing", in: app).waitForExistence(timeout: 5))
        keepPicture("shelf-nothing", app)
    }

    /// A long shelf opens with its first rows and goes on when asked.
    @MainActor func testALongShelfGoesOnWhenAsked() {
        let app = open("f_long")
        XCTAssertTrue(app.buttons.matching(identifier: "householdFoods.row").firstMatch.waitForExistence(timeout: 20))
        XCTAssertEqual(app.buttons.matching(identifier: "householdFoods.row").count, 60)
        XCTAssertTrue(element("householdFoods.more", in: app).exists)
    }

    /// The page's own scan, by hand where there is no camera: a name, and the new food's page opens. Nothing is logged.
    @MainActor func testAddingOneByHandFromThePage() {
        let app = open("f_shelf")
        tap("householdFoods.scan", in: app)
        let byHand = app.buttons["Enter details by hand"].firstMatch
        XCTAssertTrue(byHand.waitForExistence(timeout: 10))
        byHand.tap()
        XCTAssertTrue(element("recipe.household.share", in: app).waitForExistence(timeout: 10), "the switch is under the name")
        XCTAssertTrue(isOn("recipe.household.share", in: app), "what is added by hand starts shared")
        keepPicture("shelf-byhand", app)
        let name = app.textFields.firstMatch
        name.tap()
        name.typeText("Lemon curd\n")
        app.buttons["Remember this food"].firstMatch.tap()
        let anyway = app.buttons["Remember it anyway"].firstMatch
        XCTAssertTrue(anyway.waitForExistence(timeout: 6))
        anyway.tap()
        let done = element("sheet.done", in: app)
        XCTAssertTrue(done.waitForExistence(timeout: 8))
        done.tap()
        // The new food's own page takes the scanner's place: Back is the shelf.
        XCTAssertTrue(element("householdFood.edit", in: app).waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Lemon curd"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element("householdFoods.search", in: app).waitForExistence(timeout: 8))
        XCTAssertFalse(element("scene.said", in: app).exists, "nothing was logged")
    }

    // MARK: - One food

    @MainActor func testTurningTheSwitchOffAsksFirst() {
        let app = open("f_mine")
        tap("recipe.household.share", in: app)
        XCTAssertTrue(element("householdFood.takeOut", in: app).waitForExistence(timeout: 6))
        keepPicture("un", app)
        app.buttons["Keep it shared"].firstMatch.tap()
        waitUntilGone(element("householdFood.takeOut", in: app))
        XCTAssertTrue(isOn("recipe.household.share", in: app), "kept")
        tap("recipe.household.share", in: app)
        element("householdFood.takeOut", in: app).tap()
        waitUntilGone(element("householdFood.takeOut", in: app))
        XCTAssertFalse(isOn("recipe.household.share", in: app), "taken out")
        XCTAssertFalse(element("householdFood.tag", in: app).exists, "just hers has no tag")
        // And back on, which asks nothing.
        tap("recipe.household.share", in: app)
        XCTAssertTrue(isOn("recipe.household.share", in: app))
    }

    @MainActor func testDeletingASharedOneSaysItGoesForEveryone() {
        let app = open("f_mine")
        tap("householdFood.delete", in: app)
        let yes = element("householdFood.delete.yes", in: app)
        XCTAssertTrue(yes.waitForExistence(timeout: 6))
        XCTAssertEqual(yes.label, "Delete for everyone")
        keepPicture("de1", app)
        yes.tap()
        XCTAssertTrue(element("scene.said", in: app).waitForExistence(timeout: 6), "the page closes")
        XCTAssertEqual(element("scene.said", in: app).label, "closed")
    }

    @MainActor func testDeletingOneThatIsJustYoursSaysSo() {
        let app = open("f_just")
        tap("householdFood.delete", in: app)
        let yes = element("householdFood.delete.yes", in: app)
        XCTAssertTrue(yes.waitForExistence(timeout: 6))
        XCTAssertEqual(yes.label, "Delete")
        keepPicture("de2", app)
        app.buttons["Cancel"].firstMatch.tap()
        waitUntilGone(yes)
        XCTAssertTrue(element("householdFood.delete", in: app).exists, "nothing went")
    }

    @MainActor func testLoggingFromAFoodsPage() {
        let app = open("f_rae")
        tap("householdFood.log", in: app)
        let lunch = app.buttons["Lunch"].firstMatch
        XCTAssertTrue(lunch.waitForExistence(timeout: 6))
        keepPicture("log-menu", app)
        lunch.tap()
        XCTAssertTrue(element("scene.said", in: app).waitForExistence(timeout: 6))
        XCTAssertEqual(element("scene.said", in: app).label, "logged Oat crunch cereal P4")
    }

    @MainActor func testEditingAndTheUpdateNote() {
        let app = open("f_mine")
        tap("householdFood.edit", in: app)
        let name = element("householdFood.editor.name", in: app)
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        addOneGram("protein", in: app)
        XCTAssertEqual(element("householdFood.editor.protein", in: app).value as? String, "9")
        keepPicture("n3-changed", app)
        app.buttons["Save"].firstMatch.tap()
        waitUntilGone(name)
        XCTAssertTrue(app.staticTexts["+9g"].waitForExistence(timeout: 6) || app.descendants(matching: .any)["+9g, Protein"].exists, "the page says the new number")

        let newer = open("f_newer")
        tap("householdFood.edit", in: newer)
        XCTAssertTrue(element("householdFood.update.ok", in: newer).waitForExistence(timeout: 6))
        keepPicture("nw1", newer)
    }

    @MainActor func testReportingTakesTheirFoodsAway() {
        let app = open("f_rae")
        tap("householdFood.report", in: app)
        let reason = app.buttons["Spam or scam"].firstMatch
        XCTAssertTrue(reason.waitForExistence(timeout: 6))
        keepPicture("rep", app)
        reason.tap()
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 6), "the note after it, though the food is gone")
        done.tap()
        XCTAssertTrue(element("scene.said", in: app).waitForExistence(timeout: 8))
        XCTAssertEqual(element("scene.said", in: app).label, "closed")
    }

    // MARK: - Versions and answers

    @MainActor func testAVersionFromThePage() {
        let app = open("f_rae")
        tap("householdFood.labelDifferent", in: app)
        XCTAssertTrue(element("householdFood.editor.from", in: app).waitForExistence(timeout: 8))
        keepPicture("v1-from-page", app)
        app.buttons["Save my version"].firstMatch.tap()
        waitUntilGone(element("householdFood.editor.from", in: app))
        reach(app.buttons.matching(identifier: "householdFood.version").element(boundBy: 1), in: app)
        keepPicture("versions-two", app)
    }

    @MainActor func testTheOriginalOpensAndAChangeIsAnswered() {
        let app = open("f_change2")
        tap("householdFood.seeChanges", in: app)
        let use = element("householdFood.changes.use", in: app)
        XCTAssertTrue(use.waitForExistence(timeout: 8))
        keepPicture("chg-list", app)
        use.tap()
        waitUntilGone(element("householdFood.seeChanges", in: app))
        tap("householdFood.original", in: app)
        XCTAssertTrue(element("householdFood.labelDifferent", in: app).waitForExistence(timeout: 8), "Rae's page")
    }

    @MainActor func testAChangeMadeElsewhereIsSharedOrLeft() {
        let app = open("f_own")
        tap("householdFood.shareChange", in: app)
        waitUntilGone(element("householdFood.question", in: app))
    }

    // MARK: - After a scan

    @MainActor func testAScanOfRaesSwitchesToSamsAndBack() {
        let app = open("f_scan2")
        let tag = element("howMuch.addedBy", in: app)
        XCTAssertTrue(tag.waitForExistence(timeout: 20))
        XCTAssertEqual(tag.label, "Added by Rae")
        let other = element("howMuch.savedToo", in: app)
        XCTAssertTrue(other.label.hasPrefix("Sam saved this one too, 45 g, protein 5 grams"), other.label)
        other.tap()
        XCTAssertEqual(tag.label, "Added by Sam")
        XCTAssertTrue(other.label.hasPrefix("Rae saved this one too, 40 g, protein 4 grams"), other.label)
        keepPicture("s2-switched", app)
        app.buttons["Log"].firstMatch.tap()
        XCTAssertTrue(element("scene.said", in: app).waitForExistence(timeout: 6))
        XCTAssertEqual(element("scene.said", in: app).label, "logged Oat crunch cereal P5", "Sam's numbers")
    }

    @MainActor func testTheLabelLooksDifferentGoesBackToTheAmountWithYours() {
        let app = open("f_scan1")
        tap("householdFood.labelDifferent", in: app)
        XCTAssertTrue(element("householdFood.editor.from", in: app).waitForExistence(timeout: 8))
        addOneGram("protein", in: app)
        app.buttons["Save my version"].firstMatch.tap()
        waitUntilGone(element("householdFood.editor.from", in: app))
        XCTAssertTrue(element("howMuch.savedToo", in: app).waitForExistence(timeout: 6))
        XCTAssertFalse(element("howMuch.addedBy", in: app).exists, "now the person's own")
        keepPicture("s-after-version", app)
        app.buttons["Log"].firstMatch.tap()
        XCTAssertTrue(element("scene.said", in: app).waitForExistence(timeout: 6))
        XCTAssertEqual(element("scene.said", in: app).label, "logged Oat crunch cereal P5")
    }

    @MainActor func testSearchingInARecipeSaysWhoAddedEach() {
        let app = open("f_search")
        let name = app.textFields["recipeIngredient.search"].firstMatch
        XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 20))
        if !name.exists { app.buttons["Add ingredient"].firstMatch.tap() }
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        reach(name, in: app)
        name.tap()
        name.typeText("oat crunch cereal")
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Added by Rae'")).firstMatch.waitForExistence(timeout: 15))
        let sams = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Added by Sam'")).firstMatch
        XCTAssertTrue(sams.exists)
        // The keyboard covers the rows on a small phone.
        app.toolbars.buttons.firstMatch.tap()
        reach(sams, in: app)
        keepPicture("s3", app)
    }

    // MARK: - Putting in

    @MainActor func testPuttingInWithASwitchCountsNoRecipes() {
        let app = open("f_putin")
        let go = element("household.putIn.go", in: app)
        XCTAssertTrue(go.waitForExistence(timeout: 20))
        XCTAssertEqual(go.label, "Put in 3 recipes")
        tap("household.putIn.scanned", in: app)
        XCTAssertEqual(go.label, "Put in")
        keepPicture("putin-switch", app)
        go.tap()
        XCTAssertTrue(element("scene.said", in: app).waitForExistence(timeout: 6))
        XCTAssertEqual(element("scene.said", in: app).label, "put in 3 [\"scanned\"]")
    }

    @MainActor func testSomeoneWithProductsAloneIsAskedAboutThem() {
        let app = open("f_putinfoods")
        let go = element("household.putIn.go", in: app)
        XCTAssertTrue(go.waitForExistence(timeout: 20))
        XCTAssertFalse(go.isEnabled)
        XCTAssertTrue(app.staticTexts["Choose what to put in"].exists)
        XCTAssertFalse(app.staticTexts["Put in your recipes?"].exists)
        keepPicture("putin-foods", app)
        tap("household.putIn.scanned", in: app)
        go.tap()
        XCTAssertTrue(element("scene.said", in: app).waitForExistence(timeout: 6))
        XCTAssertEqual(element("scene.said", in: app).label, "put in 0 [\"scanned\"]")
    }

    // MARK: - The book's card

    @MainActor func testASavedProductsCardOpensItsPage() {
        let app = open("f_book")
        let tile = app.buttons.matching(identifier: "recipeBook.product").firstMatch
        // The book is drawn as it scrolls: the products are not there until it has come down to them.
        XCTAssertTrue(element("recipeBook.foods", in: app).waitForExistence(timeout: 20))
        reach(tile, in: app)
        tile.tap()
        XCTAssertTrue(element("recipeBook.openProduct", in: app).waitForExistence(timeout: 6))
        keepPicture("card1", app)
        element("recipeBook.openProduct", in: app).tap()
        XCTAssertTrue(element("householdFood.log", in: app).waitForExistence(timeout: 8))
    }

    // MARK: - Without a household

    /// With no household, with products switched off here and after the duress code the board is the same empty one: no row,
    /// tag, switch or page anywhere.
    @MainActor func testWithoutAHouseholdThereIsNothingNew() {
        let book = open("f_bookoff")
        let product = book.buttons.matching(identifier: "recipeBook.product").firstMatch
        XCTAssertTrue(element("recipeBook.create", in: book).waitForExistence(timeout: 20))
        XCTAssertFalse(element("recipeBook.foods", in: book).exists, "no row")
        reach(product, in: book)
        XCTAssertTrue(book.buttons.containing(NSPredicate(format: "label CONTAINS 'added by'")).allElementsBoundByIndex.isEmpty, "no tag")
        keepPicture("d1", book)
        product.tap()
        XCTAssertTrue(element("recipeBook.holdCard", in: book).waitForExistence(timeout: 6))
        XCTAssertFalse(element("recipeBook.openProduct", in: book).exists, "today's card")

        let naming = open("f_newoff")
        XCTAssertTrue(naming.buttons["Remember this food"].waitForExistence(timeout: 20))
        XCTAssertFalse(element("recipe.household.share", in: naming).exists, "no switch")
        keepPicture("d2", naming)

        let amount = open("f_scanoff")
        XCTAssertTrue(element("howMuch.value", in: amount).waitForExistence(timeout: 20))
        for id in ["howMuch.addedBy", "howMuch.savedToo", "householdFood.labelDifferent"] {
            XCTAssertFalse(element(id, in: amount).exists, id)
        }
        keepPicture("s0", amount)
    }

    // MARK: - Accessibility

    /// Every control says what it is and can be hit, on the screens that are new.
    @MainActor func testTheNewScreensPassTheAudit() throws {
        defer { continueAfterFailure = false }
        for scene in ["f_book", "f_shelf", "f_empty", "f_rae", "f_mine", "f_later", "f_change2", "f_own", "f_scan2", "f_version", "f_edit", "f_new", "f_web", "f_putin", "f_putmore", "f_unread"] {
            let app = open(scene)
            continueAfterFailure = true
            XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 20))
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait]) { issue in
                // The page's address, as Confirm product has always shown it.
                if scene == "f_web", issue.auditType == .sufficientElementDescription, issue.element?.label.contains("northfieldmills.example") == true { return true }
                // Words are no target.
                if issue.auditType == .hitRegion, issue.element?.elementType == .staticText { return true }
                XCTFail("\(scene): \(issue.compactDescription): \(issue.element.map { "\($0)" } ?? "no element")")
                return true
            }
        }
    }
}
