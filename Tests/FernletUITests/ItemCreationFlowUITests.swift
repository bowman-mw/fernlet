import XCTest

/// Item creation now splits in two: the editor is just the drawing (with a "Next" bar), and NAMING +
/// shop-listing move to a follow-up confirmation screen. This drives the path to the editor (the
/// customization sheet is opened via a launch hook — its real entry is a long-press XCUITest can't send)
/// and asserts the name/shop controls are NO LONGER on the editor and that it leads to a Next step.
///
/// Reaching the confirmation screen (Next is disabled while the canvas is blank) uses the
/// `FERNLET_UI_TEST_SEED_STUDIO_CANVAS` DEBUG hook, which opens the editor pre-painted, so these
/// tests do not depend on drawing. Painting itself, with synthesized strokes, is
/// `CreationStudioCanvasUITests`' job.
final class ItemCreationFlowUITests: XCTestCase {
    @MainActor
    func testNameAndShopAreOffTheEditorAndLeadToNext() throws {
        let app = launchToStudioEditor(seedCanvas: false)

        // Editor: the canvas is here, but the name + shop controls are NOT — they moved to the
        // confirmation step. Instead the editor leads onward with a "Next" bar.
        XCTAssertTrue(app.descendants(matching: .any)["studio.canvas"].waitForExistence(timeout: 20),
                      "editor canvas did not render")
        XCTAssertFalse(app.textFields["studio.confirm.name"].exists, "name field must NOT be on the editor screen")
        XCTAssertFalse(app.descendants(matching: .any)["studio.confirm.listToggle"].exists,
                       "shop listing must NOT be on the editor screen")
        XCTAssertTrue(app.buttons["Next"].waitForExistence(timeout: 10),
                      "editor should lead to a Next step, not save directly")

        try UXScreenProbe(app, "Studio · Editor (name/shop moved off)", in: self).capture()
    }

    /// A listing refused by the name gate must TELL the user, from the screen they are actually looking at.
    /// The alert used to hang off the editor — by then the covered middle of the nav stack — so "Save to
    /// closet" read as inert while the item was quietly saved-but-unlisted.
    @MainActor
    func testFlaggedNameShowsAlertOnTheConfirmationScreen() throws {
        let app = launchToStudioEditor(seedCanvas: true)

        let next = app.buttons["Next"]
        XCTAssertTrue(next.waitForExistence(timeout: 20), "Next bar not found")
        XCTAssertTrue(next.isEnabled, "seeded canvas should enable Next")
        next.tap()

        // Confirmation step: name it something the shop gate blocks, then ask to list it.
        let nameField = app.textFields["studio.confirm.name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 6), "confirmation screen did not push")
        nameField.tap()
        // Resign the keyboard and let it finish leaving, so the following taps are aimed at the settled
        // layout rather than the keyboard-compressed one.
        nameField.typeText("shitty hat\n")
        waitForKeyboardToDismiss(in: app)

        let listToggle = app.switches["studio.confirm.listToggle"].firstMatch
        XCTAssertTrue(listToggle.waitForExistence(timeout: 10), "shop listing toggle not found")
        if listToggle.value as? String != "1" { listToggle.tap() }

        let save = app.buttons["Save to closet"]
        XCTAssertTrue(save.waitForExistence(timeout: 10), "save bar not found")
        save.tap()

        // The refusal must surface here, on the topmost screen — not be swallowed by the covered editor.
        // The framed prompt (Game feel item 2): its paper is `fernletPrompt`, its title a plain text. The
        // paper carries the modal trait, which XCUITest reports as an Alert and not an Other, so it is
        // looked up by identifier alone, whatever type this Xcode gives it.
        let alert = app.descendants(matching: .any)["fernletPrompt"].firstMatch
        XCTAssertTrue(app.staticTexts["Pick a friendlier name"].waitForExistence(timeout: 6),
                      "flagged-name alert must present on the confirmation screen")

        try UXScreenProbe(app, "Studio · Confirmation (flagged name)", in: self).capture()

        alert.buttons["OK"].tap()

        // Dismissing leaves the user on the confirmation screen so they can rename and retry.
        XCTAssertTrue(nameField.waitForExistence(timeout: 4),
                      "should stay on the confirmation screen to rename and retry")
    }

    /// Saving must leave the user in the CLOSET, looking at the thing they just made — not on Home
    /// with the whole customization sheet gone.
    ///
    /// The studio is pushed inside that sheet and "Save to closet" is tapped from the confirmation
    /// step, one push above the studio. From there the studio's environment `dismiss` no longer
    /// pops: it degrades to dismissing the nearest presentation — the sheet — so a save dropped the
    /// user on Home and the new item was never seen. Both entry points are covered here (the
    /// "Design a new item" row and, on the way back out, an existing item's row), because both were
    /// broken and the push mechanism was never the cause.
    @MainActor
    func testSavingPopsBackToTheWardrobeAndKeepsTheSheetUp() {
        let app = launchToStudioEditor(seedCanvas: true)

        saveFromTheEditor(in: app)

        // Back in the closet — the passport is still open (the Wardrobe is pushed inside it) and the
        // studio is gone. Since the game-feel closet (2026-12-02) the Wardrobe draws its own wooden plate
        // in the passport, titled like every World plate, in place of the system navigation bar.
        XCTAssertTrue(designButton(in: app).waitForExistence(timeout: 10),
                      "saving should pop back to the Wardrobe, not dismiss the sheet")
        let plateTitle = app.staticTexts["world.panel.title"]
        XCTAssertTrue(plateTitle.exists && plateTitle.label == "Wardrobe",
                      "the Wardrobe's own plate should be on screen after saving")
        XCTAssertFalse(app.descendants(matching: .any)["studio.canvas"].exists,
                       "the studio should have been popped off the stack")

        // The saved item is in the closet, which is the whole point of landing here.
        guard let saved = waitForButton(in: app, labelContaining: "designed by you", timeout: 10) else {
            XCTFail("the item just saved is not in the closet")
            return
        }

        // The edit entry point exits through the same seam: a tap now wears an item, so the long press's
        // Edit drawing opens the saved item, and saving it again must land back in the closet.
        saved.press(forDuration: 1.2)
        let edit = app.buttons["Edit drawing"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "the long press should offer Edit drawing")
        edit.tap()
        XCTAssertTrue(app.descendants(matching: .any)["studio.canvas"].waitForExistence(timeout: 20),
                      "Edit drawing should push the item's editor")
        saveFromTheEditor(in: app)

        XCTAssertTrue(designButton(in: app).waitForExistence(timeout: 10),
                      "saving an EDITED item should pop back to the Wardrobe too")
    }

    /// The closet's way into the Studio: a plus tile (`closet.design.<type>`) or, in an empty closet,
    /// "Design your first item" (`closet.design.first`).
    @MainActor
    private func designButton(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'closet.design.'")).firstMatch
    }

    // MARK: - Helpers

    /// Editor → "Next" → "Save to closet", with no name and no listing: the shortest path through the
    /// two-step save.
    @MainActor
    private func saveFromTheEditor(in app: XCUIApplication) {
        let next = app.buttons["Next"]
        XCTAssertTrue(next.waitForExistence(timeout: 20), "Next bar not found")
        next.tap()

        let save = app.buttons["Save to closet"]
        XCTAssertTrue(save.waitForExistence(timeout: 10), "confirmation screen did not push")
        save.tap()
    }

    /// Drives page 1 of Sprout's passport (opened by the launch hook; round 7 replaced the customization sheet with
    /// it) → the Wardrobe button → the closet's first plus tile (or "Design your first item").
    @MainActor
    private func launchToStudioEditor(seedCanvas: Bool) -> XCUIApplication {
        UXTestApp.forcePortrait()
        let app = XCUIApplication()
        app.launchArguments = ["-completeOnboarding"]
        app.launchEnvironment["FERNLET_UI_TEST_SEED_DEMO"] = "1"
        app.launchEnvironment["FERNLET_UI_TEST_OPEN_CUSTOMIZE"] = "1"
        if seedCanvas { app.launchEnvironment["FERNLET_UI_TEST_SEED_STUDIO_CANVAS"] = "1" }
        app.launch()

        // The Wardrobe is a button on the passport's page 1 (the book is full height: no sheet to expand).
        let wardrobe = app.buttons["passport.sprout.wardrobe"]
        XCTAssertTrue(wardrobe.waitForExistence(timeout: 30), "the passport did not open on page 1 with a Wardrobe button")
        for _ in 0..<6 where !wardrobe.isHittable { app.swipeUp() }
        wardrobe.tap()

        let design = designButton(in: app)
        guard design.waitForExistence(timeout: 10) else {
            XCTFail("no way into the Creation Studio found in the closet")
            return app
        }
        design.tap()

        // Don't hand back an app that hasn't arrived yet: every caller's first assertion is about the
        // editor, and without this a slow push reads as a content failure rather than a slow push.
        _ = app.descendants(matching: .any)["studio.canvas"].waitForExistence(timeout: 20)

        return app
    }

    /// Blocks until the software keyboard is gone, plus a beat for the layout to settle behind it.
    @MainActor
    private func waitForKeyboardToDismiss(in app: XCUIApplication) {
        let deadline = Date().addingTimeInterval(5)
        while app.keyboards.count > 0, Date() < deadline {
            usleep(200_000)
        }
        usleep(700_000)
    }

    /// Waits for a button whose label contains `text`, re-resolving the query on every poll and scrolling
    /// while it looks. Two distinct flakes made the naive wait unreliable here:
    ///
    ///  * `waitForExistence` on a cached `.firstMatch` of a predicate query does NOT re-resolve once it
    ///    has missed, so it reported "not found" for an element plainly present a moment later.
    ///  * The customization sheet opens at either the half or the full detent. At half, its lower rows
    ///    are off-screen and absent from the accessibility hierarchy, so no amount of *waiting* finds
    ///    them — the sheet has to be scrolled/expanded first.
    ///
    /// The initial settle window keeps the first swipe from landing before the sheet is up.
    @MainActor
    private func waitForButton(in app: XCUIApplication,
                               labelContaining text: String,
                               timeout: TimeInterval) -> XCUIElement? {
        let predicate = NSPredicate(format: "label CONTAINS[c] %@", text)
        let start = Date()
        let deadline = start.addingTimeInterval(timeout)
        var swipes = 0
        repeat {
            let element = app.buttons.matching(predicate).firstMatch
            if element.exists { return element }
            if Date().timeIntervalSince(start) > 3, swipes < 8 {
                app.swipeUp()
                swipes += 1
            } else {
                usleep(200_000)
            }
        } while Date() < deadline
        return nil
    }
}
