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

    // MARK: - One's own, as on the map (owner, 2026-12-18)

    /// On a sick day the person's own is the map's, colour, face and all, and a housemate in the very same look stays well: nobody
    /// else's day is known here.
    @Test func onesOwnIsDrawnAsOnTheMapAndAHousematesIsNot() {
        let app = makeTestStore(), now = Date()
        app.setCompanionAppearance(.standard)
        app.setSick(true, on: app.todayKey)
        let shared = WorldCompanionLook(appearance: .standard, state: .thriving, asleep: false)
        let mine = HouseholdCompanionSprite.picture(shared, isMe: true, store: app, at: now)
        #expect(mine == WorldCompanionLook.current(store: app, at: now))
        #expect(mine.state == .sick && mine.look.body != shared.body)
        let theirs = HouseholdCompanionSprite.picture(shared, isMe: false, store: app, at: now)
        #expect(theirs.state == .thriving && theirs.look == shared && theirs.emotion == nil && !theirs.isSleeping)
        let staged = HouseholdCompanionSprite.picture(shared, isMe: true, store: nil, at: now)
        #expect(staged.look == shared, "a test scene has no store: the look it was given")
    }

    /// The day changes only what is drawn here: the look that goes to the household is the same bytes on a sick day.
    @Test func aSickDayChangesNothingThatIsShared() async throws {
        let rae = try await Self.rae(), me = await rae.runtime.session.replica.me
        #expect(await HouseholdAppRig.wait { await Self.shared(rae.runtime, me) != nil })
        let before = HouseholdRowReading.body(look: rae.app.settings.companionAppearance), shared = await Self.shared(rae.runtime, me)
        rae.app.setSick(true, on: rae.app.todayKey)
        rae.app.shareHouseholdLook()
        #expect(await HouseholdAppRig.wait { rae.app.household.lookSharing == nil })
        #expect(HouseholdRowReading.body(look: rae.app.settings.companionAppearance) == before)
        #expect(await Self.shared(rae.runtime, me) == shared)
        #expect(rae.app.household.model.people.first(where: \.isMe)?.look == rae.app.settings.companionAppearance.forFriends)
    }

    /// The house knows which of its people is the one holding the device.
    @Test func theHouseKnowsWhoIsHoldingTheDevice() async throws {
        let rae = try await Self.rae(), me = await rae.runtime.session.replica.me
        #expect(FernletStore.housePeople(rae.app.household.model).filter(\.isMe).map(\.member) == [me])
    }

    /// Every household picture goes through the one sprite, so none of them draws the person's own well on a low day again. The
    /// joining screens' companion is the exception: it stands for what the others see.
    @Test func everyHouseholdPictureUsesTheOneSprite() throws {
        let folder = "App/Fernlet/World/Household", allowed: Set = ["HouseholdCompanionSprite.swift", "HouseholdJoinArt.swift"]
        let files = try #require(FileManager.default.enumerator(at: RepoRoot.url(folder), includingPropertiesForKeys: nil))
        var scanned = 0, drawing: Set<String> = []
        for case let url as URL in files where url.pathExtension == "swift" {
            scanned += 1
            if try String(contentsOf: url, encoding: .utf8).contains("WorldCompanionSprite(") { drawing.insert(url.lastPathComponent) }
        }
        #expect(scanned > 50, "the folder moved")
        #expect(drawing == allowed, "draw with HouseholdCompanionSprite: \(drawing.subtracting(allowed).sorted())")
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
