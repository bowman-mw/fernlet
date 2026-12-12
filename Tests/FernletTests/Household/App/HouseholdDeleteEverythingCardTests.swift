import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// Delete Everything's household card (`del1`), read from the screens' model: shown only while this device is
/// in a household, with what this person put in and whether another device of theirs is in.
@Suite struct HouseholdDeleteEverythingCardTests {
    @Test func theCardSaysWhatStaysAndOnWhichDevice() throws {
        #expect(HouseholdScreenModel.notInOne(device: .iPhone, canMeetPeople: true).deleteEverythingCard == nil)
        var page = try #require(HouseholdTestScenes.fixture(named: "page"))
        page.counts.recipesPutIn = 9
        page.counts.productsPutIn = 17
        let card = try #require(page.deleteEverythingCard)
        #expect(card.recipesPutIn == 9 && card.versionsAndProductsPutIn == 17 && card.title == page.title)
        #expect(page.isInAHousehold && card.hasAnotherOwnDeviceIn == page.hasAnotherOwnDeviceIn)
        let devices = try #require(HouseholdTestScenes.fixture(named: "devices"))
        let withIPad = try #require(devices.deleteEverythingCard)
        #expect(withIPad.hasAnotherOwnDeviceIn && withIPad.anotherOwnDevice == .iPad)
        var alone = page
        alone.myDevices = Array(page.myDevices.prefix(1))
        #expect(alone.deleteEverythingCard?.hasAnotherOwnDeviceIn == false && alone.deleteEverythingCard?.anotherOwnDevice == nil)
        var out = page
        out.standing = .out(.takenOut)
        #expect(out.deleteEverythingCard == nil && !out.isInAHousehold)
    }

    @Test func aDeviceWithoutItsKeysIsStillInOne() {
        var model = HouseholdScreenModel.notInOne(device: .iPhone, canMeetPeople: true)
        model.standing = .needsKeys
        #expect(model.isInAHousehold && model.deleteEverythingCard?.recipesPutIn == 0)
    }
}
