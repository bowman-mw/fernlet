import FernletDomainModel
import FernletUI
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// The household page's screens (household step 2c, spec section 15): their test scenes, their words (the approved
/// English, verbatim), the readings they make of the screen model, and the household's words on today's Block,
/// Report and Delete everything.
@MainActor
@Suite struct HouseholdPageScreensTests {
    // MARK: - Test scenes

    @Test func everyPageSceneDrawsAndOnlyThose() {
        for name in HouseholdPageTestScenes.names {
            #expect(HouseholdPageTestScenes.scene(named: name) != nil, "scene \(name) has nothing to draw")
        }
        #expect(HouseholdPageTestScenes.scene(named: "no such scene") == nil)
        #expect(Set(HouseholdPageTestScenes.names).count == HouseholdPageTestScenes.names.count)
        let sam = HouseholdTestScenes.sam
        #expect(HouseholdPageTestScenes.scene(named: "bl1")?.opening == .person(sam, .block))
        #expect(HouseholdPageTestScenes.scene(named: "takeout2")?.model.people.count == 2)
        #expect(HouseholdPageTestScenes.scene(named: "o_keys")?.needsKeys == true)
        #expect(HouseholdPageTestScenes.scene(named: "o_dev")?.model.thisDevice == .iPad)
        #expect(HouseholdPageTestScenes.scene(named: "rmdev")?.model.mayRemoveThisDevice == true)
        #expect(HouseholdPageTestScenes.scene(named: "notes-waiting")?.model.notice == .changesWaiting(3))
    }

    /// "When you're close" (step 3a) is on the page only where the model has its switch: in no build yet.
    @Test func thePagesOwnSceneHasNoCatchUpSwitchUntilTheBuildDoes() {
        #expect(HouseholdPageTestScenes.scene(named: "page")?.model.catchUpIsOn == nil)
        #expect(HouseholdPageTestScenes.scene(named: "page-close")?.model.catchUpIsOn == true)
        #expect(HouseholdPageTestScenes.scene(named: "page-close-off")?.model.catchUpIsOn == false)
    }

    // MARK: - Words

    @Test func theWordsAreTheApprovedEnglish() {
        #expect(String(localized: HouseholdPageCopy.noICloudTitle("iPhone")) == "No iCloud on this iPhone")
        #expect(String(localized: HouseholdPageCopy.newDevice(adder: "Rae", owner: "Sam")) == "Rae added a new device for Sam")
        #expect(String(localized: HouseholdPageCopy.caughtUpNote("Sam"))
            == "Last caught up is when your device last met one of Sam's. It says nothing about when Sam uses Fernlet.")
        #expect(String(localized: HouseholdPageCopy.otherAccountLineWithDevice("iPhone", other: "iPad", household: "Maple Street"))
            == "Maple Street is still on your iPad. Sign back in here to go on, or forget it on this iPhone and remove the iPhone on your iPad.")
        #expect(String(localized: HouseholdPageCopy.takeOutLine("Sam"))
            == "For someone who has moved away. It's the same as Sam leaving: what Sam put in stays, with Sam's name, and Sam keeps a copy of every recipe.")
        #expect(String(localized: HouseholdPageCopy.blockHousehold("Sam", household: "Maple Street"))
            == "In Maple Street, what Sam put in stops showing on your devices, and nothing new from you reaches Sam. Sam keeps what was already shared. Lists the rest of you share may look different to each of you.")
        #expect(String(localized: HouseholdPageCopy.reportLine("Sam", household: "Maple Street"))
            == "Reporting Sam blocks them, in Maple Street too, and flags what they shared on your device. The report stays on your device.")
        #expect(String(localized: HouseholdPageCopy.removeLine("iPad", other: "iPhone", household: "Maple Street"))
            == "Maple Street stays on your iPhone. This iPad forgets it, and nothing of yours leaves the household.")
        #expect(String(localized: HouseholdPageCopy.removeLater("iPhone", other: "iPad"))
            == "You can remove this iPhone once the iPad has opened the household.")
        #expect(String(localized: HouseholdPageCopy.recipesPutIn(9)) == "Recipes you put in · 9")
        #expect(String(localized: HouseholdPageCopy.copyRecipes(15)) == "Copy 15 recipes to my book")
        #expect(String(localized: HouseholdPageCopy.changesWaitingTitle(3)) == "3 changes are waiting")
        #expect(String(localized: HouseholdPageCopy.staysWith("Maple Street")) == "Stays with Maple Street")
        #expect(String(localized: HouseholdPageCopy.whenClose) == "When you're close")
        #expect(String(localized: HouseholdPageCopy.catchUpInPerson) == "Catch up in person")
        #expect(String(localized: HouseholdPageCopy.catchUpInPersonDetail)
            == "Passes dishes and leftovers between your devices while Fernlet is open")
    }

    @Test func everyPageKeyIsAHouseholdPageKey() {
        let resources = [HouseholdPageCopy.noneTitle, HouseholdPageCopy.housePicture, HouseholdPageCopy.partsNote,
                         HouseholdPageCopy.dateLine, HouseholdPageCopy.limitsLine, HouseholdPageCopy.reportNameLine,
                         HouseholdPageCopy.leaveLine, HouseholdPageCopy.carryOnAlone, HouseholdPageCopy.deleteOthers,
                         HouseholdPageCopy.thisDevice("iPhone"), HouseholdPageCopy.blockTitle("Sam"),
                         HouseholdPageCopy.leaveNamed("Maple Street"), HouseholdPageCopy.notOpenedTitle("iPad")]
        for resource in resources {
            #expect(resource.key.hasPrefix("household.page."), "\(resource.key)")
        }
    }

    @Test func aDeviceIsNamedByItsKind() {
        #expect(HouseholdPageCopy.deviceWord(.iPhone) == "iPhone" && HouseholdPageCopy.deviceWord(.iPad) == "iPad")
        #expect(HouseholdPageCopy.deviceWord(.unknown) == "device" && HouseholdPageCopy.deviceName(.unknown) == "Device")
    }

    // MARK: - Readings

    @Test func lastCaughtUpSaysTodayAWeekdayOrADate() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 18)))
        let earlier = now.addingTimeInterval(-3 * 3_600)
        #expect(HouseholdPageFormat.caughtUp(earlier, now: now, calendar: calendar)?.key == HouseholdPageCopy.caughtUpToday.key)
        #expect(HouseholdPageFormat.caughtUp(now.addingTimeInterval(-3 * 86_400), now: now, calendar: calendar)?.key
            == "household.page.who.caughtUp")
        #expect(HouseholdPageFormat.caughtUp(now.addingTimeInterval(-30 * 86_400), now: now, calendar: calendar)?.key
            == "household.page.who.caughtUp")
        #expect(HouseholdPageFormat.caughtUp(nil, now: now) == nil)
    }

    @Test func aPersonRowSaysBlockedBeforeWhenTheyMet() throws {
        let page = HouseholdTestScenes.page(now: Date())
        let sam = try #require(page.people.last)
        let blocked = HouseholdPerson(member: sam.member, name: sam.name, look: nil, isMe: false, lastCaughtUp: Date(), isBlocked: true)
        #expect(HouseholdPageFormat.detail(blocked, now: Date())?.key == HouseholdPageCopy.blocked.key)
        let me = try #require(page.people.first)
        #expect(HouseholdPageFormat.detail(me, now: Date()) == nil)
        let unnamed = HouseholdPerson(member: sam.member, name: nil, look: nil, isMe: false, lastCaughtUp: nil, isBlocked: false)
        #expect(HouseholdPageFormat.name(unnamed) == "Someone")
    }

    @Test func twoDevicesOfOneKindAreToldApartByTheDayTheyWereAdded() {
        let added = Date(timeIntervalSince1970: 1_800_000_000)
        let phone = HouseholdDevice(signingKey: Data([1]), kind: .iPhone, isThisDevice: true, hasOpened: true, addedAt: added)
        let other = HouseholdDevice(signingKey: Data([2]), kind: .iPhone, isThisDevice: false, hasOpened: true, addedAt: added)
        let pad = HouseholdDevice(signingKey: Data([3]), kind: .iPad, isThisDevice: false, hasOpened: false, addedAt: added)
        #expect(HouseholdPageFormat.deviceName(pad, among: [phone, pad]) == "iPad")
        #expect(HouseholdPageFormat.deviceName(other, among: [phone, other]).hasPrefix("iPhone added "))
    }

    @Test func theOtherDeviceIsOneThatHasOpenedTheHousehold() {
        var model = HouseholdTestScenes.page(now: Date())
        let added = Date()
        model.myDevices = [HouseholdDevice(signingKey: Data([1]), kind: .iPhone, isThisDevice: true, hasOpened: true, addedAt: added),
                           HouseholdDevice(signingKey: Data([2]), kind: .iPhone, isThisDevice: false, hasOpened: false, addedAt: added),
                           HouseholdDevice(signingKey: Data([3]), kind: .iPad, isThisDevice: false, hasOpened: true, addedAt: added)]
        #expect(model.otherDevice?.kind == .iPad && model.otherWord == "iPad")
        #expect(model.householdWord == "Maple Street")
        model.title = .household
        #expect(model.householdWord == "Household")
        model.myDevices = Array(model.myDevices.prefix(1))
        #expect(model.otherDevice == nil && model.otherWord == "device")
    }

    @Test func aStandingRaisesItsDialogOnce() {
        #expect(HouseholdStandingDialog(.out(.takenOut)) == .out(.takenOut))
        #expect(HouseholdStandingDialog(.out(.leftOnAnotherDevice)) == .out(.leftOnAnotherDevice))
        #expect(HouseholdStandingDialog(.out(.removedElsewhere)) == .out(.removedElsewhere))
        #expect(HouseholdStandingDialog(.out(.leftHere)) == nil && HouseholdStandingDialog(.out(.removedHere)) == nil)
        #expect(HouseholdStandingDialog(.ownThingsGone) == .gone)
        #expect(HouseholdStandingDialog(.nobodyFound(askingToLeave: true)) == .nobody)
        #expect(HouseholdStandingDialog(.nobodyFound(askingToLeave: false)) == nil)
        #expect(HouseholdStandingDialog(.active) == nil && HouseholdStandingDialog(.noHousehold) == nil)
    }

    // MARK: - Delete everything, block and report

    @Test func deleteEverythingNamesWhatStaysOnlyInAHousehold() throws {
        #expect(HouseholdDeleteStays(model: .notInOne(device: .iPhone, canMeetPeople: true)) == nil)
        let stays = try #require(HouseholdDeleteStays(model: HouseholdTestScenes.page(now: Date())))
        #expect(stays.household == "Maple Street" && stays.recipesPutIn == 9 && stays.productsPutIn == 17)
        #expect(stays.otherDevice == "iPad")
        var alone = HouseholdTestScenes.page(now: Date())
        alone.myDevices = Array(alone.myDevices.prefix(1))
        #expect(HouseholdDeleteStays(model: alone)?.otherDevice == nil)
    }

    @Test func aReportTakesTheHouseholdsWordsOnlyForAPersonWhoLivesWithYou() throws {
        let person = try #require(PeerReportSubject.person(signingPublicKey: Data([7]), displayName: "Sam"))
        #expect(person.household == nil)
        #expect(person.livingWith("Maple Street").household == "Maple Street")
        #expect(person.livingWith(nil).household == nil)
        let photo = try #require(PeerReportSubject.photo(Self.photo, senderKey: Data([8])))
        #expect(photo.livingWith("Maple Street").household == nil)
        let sam = HouseholdTestScenes.sam
        let housemate = PeerReportSubject.housemate(sam, displayName: "Sam", household: "Maple Street")
        #expect(housemate.signingPublicKey == sam.bytes && housemate.household == "Maple Street" && housemate.content == .person)
    }

    @Test func subPagesGoBackToHouseholdNotTheHouseholdsName() {
        let plate = FernletPlateNavigation(rootTitle: "Settings")
        plate.show(id: UUID(), title: "Maple Street", backTitle: "Household", pop: {})
        #expect(plate.topBackTitle == "Settings")
        plate.show(id: UUID(), title: "Sam", pop: {})
        #expect(plate.top?.title == "Sam" && plate.topBackTitle == "Household")
    }

    /// A photo from a friend, for the report subject.
    private static let photo = FriendPhotoPayload(imageData: Data([1]), senderName: "Sam")
}
