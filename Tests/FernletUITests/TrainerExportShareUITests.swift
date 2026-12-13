import XCTest

// MARK: - Trainer / nutritionist export share control
//
// The trainer summary is a PLAINTEXT file (workouts, nutrition, injury notes, and — when opted in — sickness
// days and wellbeing scores) that must be deleted the moment sharing finishes, so it goes through the
// `UIActivityViewController`-backed `ActivityShareView`, never `ShareLink`, which has no completion callback.
// This suite pins that one press opens that sheet, and that finishing runs the cleanup seam.
//
// The route is the MOVE PANEL (the Move tab before the World look), not Settings: the trainer screen moved there on 2026-08-12 when it
// gained its import half (a plan coming back belongs beside the plans). This suite drives the real
// route rather than a launch hook, so it also pins that relocation — if the card ever drifts back
// into Settings, or off Move, these tests fail rather than silently testing a screen nobody can
// reach.

final class TrainerExportShareUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// One press opens the share sheet (owner, 2026-12-12): the button used to prepare only, then ask for a
    /// second press under a label that read as loading. Cancelling runs `onFinish`, which deletes the plaintext
    /// summary, and the screen never claims a cancelled share was "Shared".
    @MainActor
    func testOnePressOpensTheShareSheetAndCancellingLeavesNothingShared() {
        let app = launchToTrainerScreen()
        element("trainer.prepare", in: app).tap()

        // The activity sheet is hosted inside this screen's own sheet, so its chrome is in-process.
        // By its identifier: the Move panel's plate ✕ (`world.panel.close`) is also labelled "Close".
        let close = app.buttons["header.closeButton"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 8), "one press did not open the system share sheet")
        close.tap()

        // Hittable, not merely present: that also pins the share sheet actually going away rather than
        // sitting over a screen that happens to have re-rendered underneath it.
        let prepare = element("trainer.prepare", in: app)
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: prepare)
        XCTAssertEqual(XCTWaiter().wait(for: [hittable], timeout: 8), .completed, "the share sheet did not dismiss")
        XCTAssertEqual(prepare.label, "Prepare summary", "a cancelled share must not read as shared")
        XCTAssertFalse(app.staticTexts["Shared — the file has been removed from Fernlet."].exists)
    }

    // MARK: - Helpers

    /// Move panel → Share → the trainer screen, with its one button on screen.
    @MainActor
    private func launchToTrainerScreen() -> XCUIApplication {
        let app = UXTestApp.launch()

        let move = app.buttons["world.item.move"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 15), "the item bar has no Move slot")
        move.tap()

        // The "Share" header pill, which replaced "Suggest" on 2026-08-12. In the header, so it
        // needs no scrolling — but keep the id-based lookup: the label is deliberately short and
        // could plausibly be reworded.
        let openTrainer = element("move.trainerShare", in: app)
        XCTAssertTrue(openTrainer.waitForExistence(timeout: 10), "the Share pill never rendered in the Move header")
        XCTAssertTrue(openTrainer.isHittable, "the Share pill is not tappable")
        openTrainer.tap()

        XCTAssertTrue(element("trainer.prepare", in: app).waitForExistence(timeout: 5), "the share button never appeared")
        return app
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    /// Inertia-free scroll until `target` is hittable and clear of the sheet's top/bottom chrome —
    /// the same press-drag-hold shape `SettingsAppearanceUITests` uses, because `swipeUp()`'s
    /// deceleration keeps moving rows after hittability is sampled.
    @MainActor
    private func scrollTo(_ target: XCUIElement, in app: XCUIApplication) -> XCUIElement {
        let window = app.windows.firstMatch
        let topClear: CGFloat = 150
        let bottomClear: CGFloat = 170

        for _ in 0..<14 {
            if target.exists, target.isHittable {
                let frame = target.frame
                let bounds = window.frame
                if frame.minY > bounds.minY + topClear && frame.maxY < bounds.maxY - bottomClear { return target }
            }
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
            let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.25)
        }
        return target
    }
}
