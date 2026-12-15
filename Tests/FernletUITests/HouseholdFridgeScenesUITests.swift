import XCTest

/// The fridge's screens (household step 4d), driven on their DEBUG scenes (`FERNLET_UI_TEST_HOUSEHOLD_FRIDGE`): Put away on the
/// table and its strip, Eat from the fridge and from Log meal's list, Gone and its Undo, Leftovers' question, and changing a tub
/// to anyone's. A scene reads and keeps nothing real.
final class HouseholdFridgeScenesUITests: XCTestCase {
    @MainActor
    private func open(_ scene: String) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["FERNLET_UI_TEST_HOUSEHOLD_FRIDGE"] = scene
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

    @MainActor
    private func said(_ text: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let found = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'scene.said' AND label == %@", text)).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 20), "the scene never heard \(text)", file: file, line: line)
    }

    @MainActor func testPutAwayMakesATubAndSaysSo() {
        let app = open("fr_u1")
        wait(text: "Put away makes it a tub in the fridge.", in: app)
        tap("table.dish.putAway", in: app)
        said("put away", in: app)
        wait(text: "In the fridge", in: app)
        XCTAssertTrue(element("fridgeToast.undo", in: app).exists, "Undo is on the strip")
    }

    @MainActor func testATubIsOneStopAndEatAddsIt() {
        let app = open("fr_f1")
        let tub = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Lentil soup, 4 days old, last day, Cooked by Sam")).firstMatch
        XCTAssertTrue(tub.waitForExistence(timeout: 20), "the last day is said in words")
        // Eat and Gone are the row's own actions to VoiceOver; its page has them as buttons.
        tub.tap()
        tap("fridge.tubPage.eat", in: app)
        wait(text: "Only you see your amount.", in: app)
        tap("fridge.eat.add", in: app)
        said("ate 1 serving Lunch", in: app)
    }

    @MainActor func testGoneCanBeUndone() {
        let app = open("fr_y3")
        tap("fridge.tub", in: app)
        tap("fridge.tubPage.gone", in: app)
        said("gone", in: app)
        tap("fridgeToast.undo", in: app)
        said("back", in: app)
    }

    @MainActor func testLeftoversAsksMineOrAnyones() {
        let app = open("fr_u3")
        tap("tray.meal.leftovers", in: app)
        wait(text: "Put the rest in the fridge?", in: app)
        wait(text: "Mine stays only in your fridge.", in: app)
        tap("leftovers.anyones", in: app)
        said("anyone's", in: app)
    }

    @MainActor func testATubGoneWhileOpenSaysSo() {
        let app = open("fr_e5")
        XCTAssertTrue(element("fridge.eat.gone", in: app).waitForExistence(timeout: 20))
        wait(text: "You can still add what you had.", in: app)
    }

    @MainActor func testMineCanBeMadeAnyones() {
        let app = open("fr_e6")
        tap("fridge.tubPage.makeAnyones", in: app)
        XCTAssertTrue(element("fridge.tubPage.makeMine", in: app).waitForExistence(timeout: 10), "now it is anyone's, and one's own")
    }

    @MainActor func testLogMealListOpensEat() {
        let app = open("fr_e7")
        tap("fridge.tub", in: app)
        tap("fridge.eat.add", in: app)
        said("ate 1 serving Lunch", in: app)
    }
}
