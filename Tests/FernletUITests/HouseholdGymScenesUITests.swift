import XCTest

/// The home gym's screens in a household (step 3d), driven on their DEBUG scenes (`FERNLET_UI_TEST_HOUSEHOLD_GYM`): the switch on, with
/// either question, and off, both ways; a place from the household's card; somebody else's change while the list is open; the question
/// about today's plan; the note after leaving; and that without a household none of it is there. A scene reads and keeps nothing real.
final class HouseholdGymScenesUITests: XCTestCase {
    @MainActor
    private func open(_ scene: String) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["FERNLET_UI_TEST_HOUSEHOLD_GYM"] = scene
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

    /// Scrolls until `element` is on the screen, clear of both ends (the save bar is at the lower one).
    @MainActor
    private func reach(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let window = app.windows.firstMatch
        // R2: twenty-five swipes are longer than any of these pages.
        for _ in 0 ..< 25 {
            let frame = element.exists ? element.frame : .null
            if !frame.isNull, frame.minY > 110, frame.maxY < window.frame.maxY - 110, element.isHittable { return }
            let up = frame.isNull || frame.maxY >= window.frame.maxY - 110
            let from = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.7 : 0.35))
            let to = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.4 : 0.6))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTFail("not reached: \(element)", file: file, line: line)
    }

    /// Taps `id` once it is there; a switch on its knob, not in the middle of its words.
    @MainActor
    private func tap(_ id: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id, in: app)
        XCTAssertTrue(target.waitForExistence(timeout: 20), "\(id) is not there", file: file, line: line)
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
    private func isOn(_ app: XCUIApplication) -> Bool { app.switches["household.gym.switch"].firstMatch.value as? String == "1" }

    /// What the scene's store has once the sheet is closed: "own 5 list 9+7 on places 2".
    @MainActor
    private func saved(_ app: XCUIApplication) -> String {
        tapSave(app)
        let line = element("scene.saved", in: app)
        XCTAssertTrue(line.waitForExistence(timeout: 8))
        return line.label
    }

    @MainActor
    private func tapSave(_ app: XCUIApplication) { app.buttons["Save location"].firstMatch.tap() }

    /// The tile of a piece of equipment.
    @MainActor
    private func tile(_ name: String, in app: XCUIApplication) -> XCUIElement { app.buttons[name].firstMatch }

    // MARK: - On

    @MainActor func testTheFirstPutsTheirListIn() {
        let app = open("h1")
        tap("household.gym.switch", in: app)
        let mine = element("household.gym.putIn.mine", in: app)
        XCTAssertTrue(mine.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Maple Street's home gym is empty. Put in what you ticked here: 5 things and 4 weights. Anyone here can change it after that."].exists)
        keepPicture("h2-asked", app)
        // Cancel changes nothing.
        element("household.gym.cancel", in: app).tap()
        waitUntilGone(mine)
        XCTAssertFalse(isOn(app))
        tap("household.gym.switch", in: app)
        XCTAssertTrue(mine.waitForExistence(timeout: 8))
        mine.tap()
        waitUntilGone(mine)
        XCTAssertTrue(isOn(app))
        XCTAssertTrue(element("household.gym.everyone", in: app).waitForExistence(timeout: 6))
        XCTAssertEqual(saved(app), "own 5 list 5+4 on places 2")
    }

    @MainActor func testUseItAddsTheOneThingOnlyWhenTicked() {
        let app = open("h13")
        tap("household.gym.switch", in: app)
        let box = element("household.gym.use.add", in: app)
        XCTAssertTrue(box.waitForExistence(timeout: 8))
        XCTAssertFalse(box.isSelected, "not ticked to begin with")
        XCTAssertTrue(box.label.contains("Add 1 thing you have that it doesn't") && box.label.contains("Pull-up bar"), box.label)
        box.tap()
        XCTAssertTrue(box.isSelected)
        keepPicture("h3-ticked", app)
        element("household.gym.use.yes", in: app).tap()
        waitUntilGone(box)
        XCTAssertTrue(isOn(app))
        XCTAssertTrue(app.staticTexts["10 selected"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertEqual(saved(app), "own 5 list 10+7 on places 2", "the person's own list is as it was")
    }

    /// Both lists are empty: nothing to ask.
    @MainActor func testTwoEmptyListsAskNothing() {
        let app = open("h_empty")
        tap("household.gym.switch", in: app)
        XCTAssertTrue(element("household.gym.notice.empty", in: app).waitForExistence(timeout: 8))
        XCTAssertTrue(isOn(app))
        XCTAssertFalse(element("fernletPrompt", in: app).exists)
    }

    // MARK: - Off

    @MainActor func testTurningItOffBringsTheOwnListBack() {
        let app = open("h6")
        XCTAssertTrue(app.staticTexts["9 selected"].firstMatch.waitForExistence(timeout: 20))
        tap("household.gym.switch", in: app)
        let keep = element("household.gym.own.no", in: app)
        XCTAssertTrue(keep.waitForExistence(timeout: 8))
        keepPicture("h11-asked", app)
        keep.tap()
        waitUntilGone(keep)
        XCTAssertTrue(isOn(app), "kept")
        tap("household.gym.switch", in: app)
        element("household.gym.own.yes", in: app).tap()
        XCTAssertTrue(app.staticTexts["5 selected"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(isOn(app))
        XCTAssertEqual(saved(app), "own 5 list 9+7 off places 2")
    }

    @MainActor func testAPlaceWithoutAListKeepsACopy() {
        let app = open("h_alone")
        tap("household.gym.switch", in: app)
        let yes = element("household.gym.stop.yes", in: app)
        XCTAssertTrue(yes.waitForExistence(timeout: 8))
        keepPicture("h12-asked", app)
        yes.tap()
        waitUntilGone(yes)
        XCTAssertFalse(isOn(app))
        XCTAssertTrue(app.staticTexts["9 selected"].firstMatch.exists, "the copy, not what the sheet had read before")
        XCTAssertEqual(saved(app), "own 9 list 9+7 off places 2")
    }

    // MARK: - The list

    /// Ticking changes the household's list alone, and only once it is saved.
    @MainActor func testTickingIsSavedToTheHouseholdsListAlone() {
        let app = open("h6")
        let treadmill = tile("Treadmill", in: app)
        XCTAssertTrue(treadmill.waitForExistence(timeout: 20))
        reach(treadmill, in: app)
        treadmill.tap()
        XCTAssertTrue(app.staticTexts["10 selected"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertEqual(saved(app), "own 5 list 10+7 on places 2")
    }

    @MainActor func testSomebodyElsesChangeComesInAndMineStays() {
        let app = open("h15")
        let treadmill = tile("Treadmill", in: app)
        XCTAssertTrue(treadmill.waitForExistence(timeout: 20))
        reach(treadmill, in: app)
        treadmill.tap()
        element("scene.rae", in: app).tap()
        let notice = element("household.gym.notice.changed", in: app)
        XCTAssertTrue(notice.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Weight bench was taken off. What you've changed is still here."].exists
            || app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Weight bench was taken off. What you've changed is still here.")).firstMatch.exists)
        XCTAssertTrue(treadmill.isSelected, "mine")
        keepPicture("h15-changed", app)
        app.buttons["Close"].firstMatch.tap()
        waitUntilGone(notice)
        XCTAssertEqual(saved(app), "own 5 list 9+7 on places 2", "the bench is off, the treadmill on")
    }

    @MainActor func testPausedTheListCantBeChanged() {
        let app = open("h17")
        XCTAssertTrue(element("household.gym.notice.paused", in: app).waitForExistence(timeout: 20))
        XCTAssertFalse(tile("Treadmill", in: app).isEnabled)
        tap("household.gym.switch", in: app)
        XCTAssertTrue(element("household.gym.own.yes", in: app).waitForExistence(timeout: 8), "it may still go off")
    }

    // MARK: - From the card

    @MainActor func testAPlaceFromTheCardBecomesTheHouseholdsOnSave() {
        let app = open("h5")
        tap("household.gym.card", in: app)
        XCTAssertTrue(app.staticTexts["9 selected"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(isOn(app))
        // Only looked at: Back forgets it.
        element("workout.location.back", in: app).tap()
        XCTAssertTrue(element("workout.location.add", in: app).waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons.matching(identifier: "workout.location.card").count, 1)
        element("workout.location.add", in: app).tap()
        tap("household.gym.card", in: app)
        XCTAssertTrue(app.staticTexts["9 selected"].firstMatch.waitForExistence(timeout: 8))
        tapSave(app)
        XCTAssertTrue(element("workout.location.back", in: app).waitForNonExistence(timeout: 8))
    }

    @MainActor func testTheSavedPlaceSaysWhoseListItUses() {
        let app = open("h4")
        let cards = app.buttons.matching(identifier: "workout.location.card")
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(cards.element(boundBy: 0).label.contains("Maple Street") && cards.element(boundBy: 0).label.contains("9 items"), cards.element(boundBy: 0).label)
        XCTAssertFalse(cards.element(boundBy: 1).label.contains("Maple Street"))
    }

    // MARK: - Today's plan, and after leaving

    @MainActor func testTheQuestionIsAnsweredOnce() {
        for answer in ["household.gym.plan.update", "household.gym.plan.keep"] {
            let app = open("h10")
            let button = element(answer, in: app)
            XCTAssertTrue(button.waitForExistence(timeout: 20))
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "The weight bench isn't in the home gym now")).firstMatch.exists)
            button.tap()
            waitUntilGone(button)
        }
    }

    @MainActor func testTheNoteAfterLeavingCloses() {
        let app = open("h18")
        let note = element("household.gym.left", in: app)
        XCTAssertTrue(note.waitForExistence(timeout: 20))
        app.buttons["Close"].firstMatch.tap()
        waitUntilGone(note)
        XCTAssertTrue(element("workout.location.card", in: app).exists)
    }

    // MARK: - Without a household

    @MainActor func testWithoutAHouseholdNothingOfItIsThere() {
        for scene in ["h0", "h19"] {
            let app = open(scene)
            let first = element(scene == "h0" ? "workout.location.isActive" : "workout.location.card", in: app)
            XCTAssertTrue(first.waitForExistence(timeout: 20))
            XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'household.'")).count, 0, scene)
            XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Maple Street' OR label CONTAINS[c] 'household'")).count, 0, scene)
        }
    }

    // MARK: - Accessibility

    @MainActor func testTheNewScreensPassTheAudit() throws {
        for scene in ["h1", "h3", "h4", "h5", "h6", "h7", "h9", "h10", "h12", "h16", "h17", "h18", "h_units"] {
            let app = open(scene)
            let ready = scene == "h9" ? "workout.space.change" : scene == "h10" ? "household.gym.plan" : ["h3", "h12"].contains(scene) ? "fernletPrompt"
                : ["h4", "h18"].contains(scene) ? "workout.location.card" : scene == "h5" ? "household.gym.card" : "household.gym.switch"
            XCTAssertTrue(element(ready, in: app).waitForExistence(timeout: 20), scene)
            keepPicture(scene, app)
            // Clipped text is measured by `UXScreenProbe`, whose auditor reports the plate's Back too.
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait]) { issue in
                // Text that isn't a control has no hit region to be too small.
                if issue.auditType == .hitRegion, issue.element?.elementType == .staticText { return true }
                return false
            }
        }
    }
}
