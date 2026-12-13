// LookingBackCardUITests.swift
// FernletUITests
//
// Home's looking-back card (owner, 2026-12-13): it shows closed, says a page exists and never what is on
// it, and opens the Journal book at that day behind Private's own unlock. A cancelled unlock forgets it.

import XCTest

/// The card's road from Home through Private's unlock to the page, and the two ways it is not taken.
final class LookingBackCardUITests: XCTestCase {
    /// Words of the seeded page (`FernletStore.seedLookBackPage`).
    private static let words = "Walked home the long way"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Launches on the Today panel with a page from a year ago, and no passcode.
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-completeOnboarding"]
        app.launchEnvironment = [
            "FERNLET_UI_TEST_SEED_DEMO": "1", "FERNLET_UI_TEST_LOOK_BACK": "1",
            "FERNLET_UI_TEST_RESET_APP_LOCK": "1", "FERNLET_UI_TEST_WORLD_PANEL": "today"
        ]
        app.launch()
        return app
    }

    /// Scrolls Home until the card can be tapped.
    @MainActor
    private func card(in app: XCUIApplication) -> XCUIElement {
        let card = app.buttons["home.lookBack"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 60), "the card is not on Home")
        for _ in 0..<12 where !card.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(card.isHittable, "the card could not be scrolled into view")
        return card
    }

    @MainActor
    private func text(_ words: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    @MainActor
    private func keep(_ name: String, of app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testTheCardOpensThePageBehindPrivatesOwnUnlock() {
        let app = launch()
        let card = card(in: app)
        XCTAssertFalse(text(Self.words, in: app).exists, "Home shows the entry's words")
        keep("look-back-home", of: app)
        card.tap()

        let unlock = app.buttons["lock.tapGate.unlock"].firstMatch
        XCTAssertTrue(unlock.waitForExistence(timeout: 10), "Private did not ask for its unlock")
        XCTAssertFalse(text(Self.words, in: app).exists, "the locked Private shows the entry's words")
        unlock.tap()

        XCTAssertTrue(text(Self.words, in: app).waitForExistence(timeout: 15), "the journal did not turn to the page")
        XCTAssertTrue(app.descendants(matching: .any)["journal.lookBackRibbon"].firstMatch.exists, "the page wears no ribbon")
        sleep(2)
        keep("look-back-page", of: app)
    }

    /// Leaving Private without unlocking forgets the page: the next visit opens on today.
    @MainActor
    func testACancelledUnlockForgetsThePage() {
        let app = launch()
        card(in: app).tap()
        let unlock = app.buttons["lock.tapGate.unlock"].firstMatch
        XCTAssertTrue(unlock.waitForExistence(timeout: 10))
        let close = app.buttons["world.panel.close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Private has no way out")
        close.tap()

        let privateSlot = app.buttons["world.item.personal"].firstMatch
        XCTAssertTrue(privateSlot.waitForExistence(timeout: 10), "the map's item bar is back")
        privateSlot.tap()
        XCTAssertTrue(unlock.waitForExistence(timeout: 10))
        unlock.tap()
        XCTAssertTrue(app.descendants(matching: .any)["screen.journal"].firstMatch.waitForExistence(timeout: 15))
        sleep(2)
        XCTAssertFalse(app.descendants(matching: .any)["journal.lookBackRibbon"].exists, "the forgotten page opened anyway")
        XCTAssertFalse(text(Self.words, in: app).exists)
    }

    @MainActor
    func testPuttingTheCardAway() {
        let app = launch()
        let card = card(in: app)
        app.buttons["home.lookBack.dismiss"].firstMatch.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "the ✕ left the card up")
    }
}
