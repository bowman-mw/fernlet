import CoreGraphics
import FernletDomainModel
import FernletSocial
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// Everyone's own companion in the household (owner, 2026-12-17): the shared look's row, who writes it and when, and the house's room
/// on whole screen pixels with nobody cut at its edges.
@MainActor
@Suite struct HouseholdLooksTests {
    private static let pear = CompanionAppearance(bodyStyle: .pear, accessory: .flower, clothing: .scarf, sideItem: .mug)

    /// Mike and Rae in one household, Rae's phone a store.
    private static func rae() async throws -> (app: FernletStore, house: SimHouse, runtime: HouseholdRuntime) {
        let house = SimHouse()
        await house.advance(Date().timeIntervalSince(await house.now))
        try await house.foundHousehold(["mike", "rae"])
        let phone = await house.phone("rae")
        let app = HouseholdAppRig.store(identity: phone.identity, cloud: house.cloud, client: "rae-app", member: phone.member)
        let runtime = try await HouseholdAppRig.open("rae", of: house, in: app)
        await HouseholdAppRig.wait { app.household.model.people.count == 2 }
        return (app, house, runtime)
    }

    /// The look `person` shares, as Rae's phone holds it.
    private static func shared(_ runtime: HouseholdRuntime, _ person: HouseholdMemberID) async -> CompanionAppearance? {
        HouseholdRowReading.memberLooks(in: await runtime.session.replica)[person]?.look
    }

    @Test func aLookGoesInAndOutAndAStrangeOneIsRefused() throws {
        let body = try #require(HouseholdRowReading.body(look: Self.pear))
        #expect(HouseholdRowReading.look(from: body) == Self.pear.forFriends)
        #expect(body == HouseholdRowReading.body(look: Self.pear), "the same look is the same bytes")
        #expect(HouseholdRowReading.look(from: Data("not a look".utf8)) == nil)
        #expect(HouseholdRowReading.look(from: Data(count: HouseholdJoinPerson.maxLookBytes + 1)) == nil)
    }

    @Test func anExistingHouseholdGetsThisPersonsLookAndAChangeFollows() async throws {
        let rae = try await Self.rae(), me = await rae.runtime.session.replica.me
        #expect(await HouseholdAppRig.wait { await Self.shared(rae.runtime, me) == rae.app.settings.companionAppearance.forFriends })
        rae.app.setCompanionAppearance(Self.pear)
        #expect(await HouseholdAppRig.wait { await Self.shared(rae.runtime, me) == Self.pear.forFriends })
        #expect(await HouseholdAppRig.wait { rae.app.household.model.people.first(where: \.isMe)?.look == Self.pear.forFriends })
    }

    @Test func aHousematesSharedLookIsDrawn() async throws {
        let rae = try await Self.rae(), mike = await rae.house.phone("mike")
        let body = try #require(HouseholdRowReading.body(look: Self.pear))
        try await mike.session.put(.memberLook, item: HouseholdRowReading.memberItem(mike.member), body: body, now: Date())
        await rae.house.refreshAll(rounds: 2)
        await rae.runtime.refresher.pulledDown()
        #expect(await HouseholdAppRig.wait { rae.app.household.model.people.first { !$0.isMe }?.look == Self.pear.forFriends })
    }

    @Test func aDecoySharesNothing() async throws {
        let rae = try await Self.rae(), me = await rae.runtime.session.replica.me
        await HouseholdAppRig.wait { await Self.shared(rae.runtime, me) != nil }
        let before = await Self.shared(rae.runtime, me)
        rae.app.duressSessionActive = true
        rae.app.householdLookChanged()
        rae.app.shareHouseholdLook(changedHere: true)
        #expect(rae.app.household.lookSharing == nil)
        #expect(await Self.shared(rae.runtime, me) == before)
        rae.app.duressSessionActive = false
    }

    // MARK: - The room

    /// On every iPhone's width and both screen scales, a room pixel is a whole number of the screen's, and everybody and every pet
    /// is inside what shows.
    @Test func everybodyStandsInsideTheRoomOnWholePixels() {
        let layout = HouseholdHouseRoomLayout(accessibilitySize: false)
        for width in [320.0, 343, 361, 370, 388, 398, 408, 700] {
            for scale in [2.0, 3.0] {
                let view = HouseholdHouseRoomView(size: CGSize(width: width, height: width * 0.7), displayScale: scale, layout: layout, frame: 4)
                let pixels = view.cell * scale
                #expect(abs(pixels - pixels.rounded()) < 0.001, "\(width) at \(scale)")
                #expect(view.cell * 100 >= width, "no gap at the sides")
                for foot in layout.people {
                    let kept = view.kept(feet: foot)
                    #expect(kept.x - 10 >= view.shown.minX && kept.x + 10 <= view.shown.maxX, "\(width) at \(scale)")
                }
                for foot in layout.pets {
                    let pet = view.petFrame(columns: 16, rows: 14, size: 0.85, foot: foot)
                    #expect(view.shown.insetBy(dx: -0.001, dy: -0.001).contains(pet), "\(width) at \(scale): \(pet)")
                    let pixel = pet.width / 16 * pixels
                    #expect(abs(pixel - pixel.rounded()) < 0.001, "a pet's pixel is whole: no grid lines")
                }
            }
        }
    }

    /// A change made here is shown for a while, and a housemate's alone isn't moved in under the person's finger.
    @Test func onlyWhatWasDoneHereMovesTheHouse() {
        var own = HouseholdOwnChange()
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(!own.isShowing(at: now))
        own.made(at: now)
        #expect(own.isShowing(at: now) && own.isShowing(at: now + HouseholdOwnChange.window - 1))
        #expect(!own.isShowing(at: now + HouseholdOwnChange.window))
    }
}
