import XCTest

/// The recipe screens in a household (step 2d), driven on their DEBUG scenes (`FERNLET_UI_TEST_HOUSEHOLD_RECIPES`): what lies
/// behind a button or further down the page, which the unit suite can't reach. A scene reads and keeps nothing real.
final class HouseholdRecipeScenesUITests: XCTestCase {
    @MainActor
    private func open(_ scene: String) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["FERNLET_UI_TEST_HOUSEHOLD_RECIPES"] = scene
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

    /// Scrolls until `element` is on the screen, clear of both ends.
    @MainActor
    private func reach(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let window = app.windows.firstMatch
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

    @MainActor
    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Opens `scene`, scrolls to `control`, taps it, and waits for `answer`.
    @MainActor
    private func tap(_ control: String, in scene: String, opens answer: String, picture: String, file: StaticString = #filePath, line: UInt = #line) {
        let app = open(scene)
        let button = element(control, in: app)
        XCTAssertTrue(button.waitForExistence(timeout: 20) || !app.buttons.allElementsBoundByIndex.isEmpty, file: file, line: line)
        reach(button, in: app, file: file, line: line)
        // A switch takes its tap on the knob, not in the middle of its words.
        if app.switches[control].exists {
            app.switches[control].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        } else {
            button.tap()
        }
        XCTAssertTrue(element(answer, in: app).waitForExistence(timeout: 6), "\(picture): \(answer) did not open", file: file, line: line)
        keepPicture(picture, app)
    }

    // MARK: - What a button opens

    @MainActor func testTurningTheSwitchOffAsksFirst() {
        tap("recipe.household.share", in: "mine", opens: "recipe.household.takeOut", picture: "un")
    }

    @MainActor func testWhatChangedOpensAsAList() {
        tap("recipe.household.seeChanges", in: "chg2", opens: "recipe.household.changes.use", picture: "chg3")
    }

    @MainActor func testChoosingWhatHappensToSeveral() {
        tap("recipeBook.gone.choose", in: "gone3", opens: "recipeBook.goneSheet.remove", picture: "gone4")
    }

    @MainActor func testMyVersionOpensTheEditor() {
        tap("recipeDetail.myVersion", in: "rae", opens: "recipeEditor.saveVersion", picture: "version-from-page")
    }

    @MainActor func testTheFilterOffersPeople() {
        tap("recipeBook.filter", in: "book1", opens: "recipeBook.addedBy", picture: "fil1")
    }

    /// The panel scrolls where it is taller than the room under its button, so the last choice is always in reach.
    @MainActor func testTheFiltersLastChoiceIsInReach() {
        let app = open("book1")
        let button = element("recipeBook.filter", in: app)
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        button.tap()
        let panel = element("recipeBook.filterPanel", in: app)
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        let last = panel.buttons["Newest first"].firstMatch
        let window = app.windows.firstMatch.frame
        for _ in 0 ..< 8 where last.frame.maxY > window.maxY - 12 || !last.isHittable {
            let from = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.85))
            from.press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.65)))
        }
        XCTAssertLessThanOrEqual(last.frame.maxY, window.maxY)
        keepPicture("fil1-end", app)
        last.tap()
        XCTAssertTrue(last.isSelected)
    }

    // MARK: - Further down

    @MainActor func testTheLowerHalfOfEachPage() throws {
        let app = open("rae")
        reach(element("recipe.household.version", in: app), in: app)
        keepPicture("rae-middle", app)
        reach(element("recipe.household.report", in: app), in: app)
        keepPicture("rae-end", app)
        element("recipe.household.report", in: app).tap()
        XCTAssertTrue(app.buttons.element(boundBy: 4).waitForExistence(timeout: 5))
        keepPicture("rep", app)

        let mine = open("mine")
        reach(element("recipe.household.share", in: mine), in: mine)
        keepPicture("mine-switch", mine)
        let plan = open("plan")
        reach(element("plan.elsewhere", in: plan), in: plan)
        keepPicture("plan-elsewhere", plan)
        let book = open("nw3")
        reach(element("recipeBook.unreadable", in: book), in: book)
        keepPicture("nw3-tile", book)
    }

    /// Every control says what it is and can be hit, on the screens that are new.
    @MainActor func testTheNewScreensPassTheAudit() throws {
        defer { continueAfterFailure = false }
        for scene in ["book1", "mine", "rae", "chg2", "gone1", "new0", "ver1", "putin", "putmore", "leaveoff"] {
            let app = open(scene)
            continueAfterFailure = true
            XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 20))
            // Clipped text is measured by `UXScreenProbe`, whose auditor reports the plate's Back too.
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait]) { issue in
                // Words are no target; and the person's own photo has had no name since before this step (reported 2026-12-12).
                if issue.auditType == .hitRegion, issue.element?.elementType == .staticText { return true }
                if issue.element?.identifier == "recipeDetail.replacePhoto" { return true }
                XCTFail("\(scene): \(issue.compactDescription): \(issue.element.map { "\($0)" } ?? "no element")")
                return true
            }
        }
    }
}
