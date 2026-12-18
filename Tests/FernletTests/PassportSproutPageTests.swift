import FernletDomainModel
import Foundation
import SwiftUI
import Testing
import UIKit
import WorldMapStore
@testable import Fernlet

/// Page 1 of Sprout's passport (World-Passport-Spec §4, `ps-sprout`, `ps-sprout-home`, `ps-parity`, §9 decoy):
/// every action the close-up, Customize and the shop offered is reachable from the page, the two machine lines,
/// the decoy's fresh passport, the care and feeling words, and the slot summaries the Wardrobe shows.
@MainActor
struct PassportSproutPageTests {
    /// A Portland reading, away from any home.
    nonisolated static let point = GeoPoint(45.5205, -122.6255)

    static func status(score: Double = 0.85, gold: Int = 1) -> WorldStatus {
        WorldStatus.make(score: score, goldHearts: gold, macros: MacroTotals(protein: 45, carbs: 200, fat: 30),
                         targets: NutritionTargets(calories: 2_000, protein: 90, carbs: 230, fat: 65, fiber: 30,
                                                   sodiumLimit: 2_300, saturatedFatLimit: 20),
                         bottles: 3, bottleTarget: 4)
    }

    nonisolated static let dressed = CompanionAppearance(bodyStyle: .pear, accessory: .flower, clothing: .scarf, sideItem: .mug)

    static func model(place: WorldCloseUpPlace = .away(point), minutes: Int? = 52, decoy: Bool = false,
                      appearance: CompanionAppearance = dressed) -> PassportSproutModel {
        PassportSproutModel.make(name: "Sprout", feeling: "Thriving · happy", state: .thriving, appearance: appearance,
                                 status: status(), listed: 3, coins: 25, friendShopMinutes: minutes,
                                 place: place, counts: PassportSproutCounts(countries: 6, continents: 3, oceans: 2, seas: 2),
                                 isDecoy: decoy)
    }

    // MARK: ps-parity

    /// Away from a home with the shops open, every close-up, Customize and shop action but Manage is on page 1.
    @Test func everyActionAwayHasItsHome() {
        let offered = Set(Self.model().actions)
        for row in PassportSproutParity.all where !row.actions.contains(.manageHomes) {
            #expect(Set(row.actions).isSubset(of: offered), "\(row.item) lost its home on page 1")
        }
    }

    /// At a home or the hotel, Manage takes This is home's place; the rest stay.
    @Test func atAHomeManageIsThere() {
        for place in [WorldCloseUpPlace.home(name: "Home"), .hotel(name: "Ace")] {
            let offered = Self.model(place: place).actions
            #expect(offered.contains(.manageHomes))
            #expect(!offered.contains(.thisIsHome))
            for row in PassportSproutParity.all where !row.actions.contains(.thisIsHome) {
                #expect(Set(row.actions).isSubset(of: Set(offered)), "\(row.item) lost its home at \(place)")
            }
        }
    }

    /// The gold Friend shops row is only there for the hour after a session; with no reading, no home row.
    @Test func friendShopsAndTheHomeRowFollowTheirRules() {
        #expect(!Self.model(minutes: nil).actions.contains(.friendShops))
        let unknown = Self.model(place: .unknown).actions
        #expect(!unknown.contains(.thisIsHome) && !unknown.contains(.manageHomes))
        #expect(unknown.last == .appColors)
        #expect(Self.model().actions.first == .pet)
    }

    /// "Open Maple Street" is there wherever the person is, where there is a house here, and never in a decoy.
    @Test func theHouseholdsButtonIsThereEverywhereButInADecoy() {
        func model(_ place: WorldCloseUpPlace, household: String?, decoy: Bool = false) -> PassportSproutModel {
            PassportSproutModel.make(name: "Sprout", feeling: "Thriving", state: .thriving, appearance: Self.dressed, status: Self.status(),
                                     listed: 0, coins: 0, friendShopMinutes: nil, place: place, household: household,
                                     counts: PassportSproutCounts(countries: 0, continents: 0, oceans: 0, seas: 0), isDecoy: decoy)
        }
        for place in [WorldCloseUpPlace.away(Self.point), .home(name: "Home"), .hotel(name: "Ace"), .unknown] {
            #expect(model(place, household: "Maple Street").actions.contains(.openHousehold), "\(place)")
            #expect(!model(place, household: nil).actions.contains(.openHousehold), "\(place)")
            #expect(!model(place, household: "Maple Street", decoy: true).actions.contains(.openHousehold), "\(place)")
        }
        #expect(PassportSproutCopy.openHousehold("Maple Street") == "Open Maple Street")
    }

    /// With the household's button the page still fits the book without scrolling, away from home and at it, in English and
    /// Spanish. With `FERNLET_PASSPORT_SHOTS` set (a folder), each is kept as a picture there.
    @Test func withTheHouseholdsButtonThePageStillFits() async throws {
        let phone = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        defer { unsetenv("FERNLET_UI_TEST_PASSPORT_PLACE") }
        for (place, language, name) in [("away", "en", "away"), ("home:Home", "en", "home"), ("away", "es", "away_es")] {
            setenv("FERNLET_UI_TEST_PASSPORT_PLACE", place, 1)
            let store = makeTestStore()
            store.household.showHouse(HouseholdHouseFixtures.board())
            let window = UIWindow(windowScene: phone)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 812)
            window.rootViewController = UIHostingController(
                rootView: PassportSproutHarness(store: store).environment(\.locale, Locale(identifier: language)))
            window.isHidden = false
            defer { window.isHidden = true }
            try await Task.sleep(for: .milliseconds(900))
            window.layoutIfNeeded()
            var waiting: [UIView] = [window], scrolls = false
            // R2: each view of the window once.
            while let view = waiting.popLast() {
                if let scroll = view as? UIScrollView, scroll.bounds.height > 300, scroll.contentSize.height > scroll.bounds.height + 1 { scrolls = true }
                waiting += view.subviews
            }
            #expect(!scrolls, "\(name): page 1 no longer fits the book")
            guard let folder = ProcessInfo.processInfo.environment["FERNLET_PASSPORT_SHOTS"], !folder.isEmpty else { continue }
            let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            try picture.pngData()?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("passport_\(name).png"))
        }
    }

    // MARK: The machine-readable lines

    @Test func machineLinesAreFortyFourFilledCharacters() {
        let lines = Self.model().machineLines
        #expect(lines == ["P<FRNSPROUT" + String(repeating: "<", count: 33),
                          "FRN<C006<K03<O02<S02" + String(repeating: "<", count: 24)])
        #expect(lines.allSatisfy { $0.count == PassportMachineLines.width })
    }

    @Test func theNameFieldFoldsAndFills() {
        #expect(PassportMachineLines.nameField("Sprout") == "SPROUT")
        #expect(PassportMachineLines.nameField("Ñoño Pé-pé!") == "NONO<PE<PE")
        #expect(PassportMachineLines.nameField("  Moss  ") == "MOSS")
        #expect(PassportMachineLines.nameField("🌱") == "")
        let long = PassportMachineLines.lines(name: String(repeating: "A", count: 80), counts: .zero)[0]
        #expect(long.count == 44 && long.hasPrefix("P<FRNAAAA"))
    }

    @Test func theCountsFieldClampsItsDigits() {
        #expect(PassportMachineLines.countsField(.zero) == "FRN<C000<K00<O00<S00")
        #expect(PassportMachineLines.countsField(PassportSproutCounts(countries: 194, continents: 7, oceans: 5, seas: 140))
                == "FRN<C194<K07<O05<S99")
    }

    // MARK: Decoy (§9)

    /// A decoy is a fresh passport: Sprout as it first looked, nothing listed, 0 coins, every count 0, no friend
    /// shops and no home row, whatever the person's own page holds.
    @Test func aDecoyShowsAFreshPassport() {
        let decoy = Self.model(place: .home(name: "Home"), decoy: true)
        #expect(decoy.appearance == .standard)
        #expect(decoy.listed == 0 && decoy.coins == 0 && decoy.counts == .zero)
        #expect(decoy.friendShopMinutes == nil && decoy.place == .unknown)
        #expect(decoy.machineLines[1].hasPrefix("FRN<C000<K00<O00<S00<"))
        #expect(PassportSproutCopy.listed(decoy.listed, of: 6) == "Nothing listed")
    }

    /// A decoy's Wardrobe shows the fresh passport's look (§9): the standard companion, nothing equipped.
    @Test func aDecoyWardrobeShowsTheFreshLook() {
        let hat = CustomizationItem(name: "My hat", slot: .hat, texture: ItemGridTexture(cols: 1, rows: 1, palette: ["#000000"], pixels: [0]),
                                    designer: ItemDesigner(id: UUID()))
        let decoy = CustomizeSlotSummary.all(appearance: Self.dressed, equipped: [hat], isDecoy: true)
        #expect(decoy.map(\.value) == [CompanionBodyStyle.circle.label, CompanionHairStyle.none.label, CompanionEyes.round.label,
                                       CompanionPattern.plain.label, CompanionAccessory.sprout.label, CompanionClothing.none.label,
                                       CompanionSideItem.none.label, CompanionBackground.none.label])
        #expect(decoy.map(\.isEmpty) == [false, true, false, true, false, true, true, true])
    }

    /// Page 1 holds less (owner 2026-11-18): the slot buttons live in the Wardrobe, so page 1 offers none of them.
    @Test func page1LeavesTheSlotsToTheWardrobe() {
        #expect(Array(Self.model().actions.prefix(4)) == [.pet, .wardrobe, .creationStudio, .yourShop])
    }

    /// The thought bubble keeps the room of every pet reaction, so a reaction never moves the page (owner 2026-11-18).
    @Test func theBubbleReservesEveryReactionLine() {
        let lines = WorldCloseUpReaction.lines(name: "Sprout")
        for response in [PetInteractionGovernor.Response.bounce, .settling, .calmIdle(showsSettledLine: true)] {
            let line = WorldCloseUpReaction.make(for: response, name: "Sprout").line
            #expect(line.map { lines.contains($0) } == true, "\(response) says a line the bubble does not reserve")
        }
        #expect(PassportSproutLine.reservedLines >= 2)
    }

    // MARK: Words

    @Test func careSaysThePercentAndTheGoldHearts() {
        #expect(PassportSproutCopy.spokenCare(percent: 92, goldHearts: 1) == "Care 92 percent, one gold heart from a friend.")
        #expect(PassportSproutCopy.spokenCare(percent: 75, goldHearts: 0) == "Care 75 percent.")
        #expect(PassportSproutCopy.spokenCare(percent: 100, goldHearts: 2) == "Care 100 percent, 2 gold hearts from friends.")
    }

    @Test func feelingIsTheStateThenAWord() {
        let look = WorldCompanionLook(body: 0x5E844D)
        func text(_ emotion: CompanionEmotion?) -> String {
            PassportSproutFeeling.text(of: WorldCompanionNow(state: .thriving, look: look, pose: WorldCompanionPose(), emotion: emotion))
        }
        #expect(text(.happy) == "Thriving · happy")
        #expect(text(.frazzled) == "Thriving · a little frazzled")
        #expect(text(nil) == CompanionState.thriving.displayName)
        #expect(text(.asleep) == CompanionEmotion.asleep.displayName)
        #expect(PassportSproutCopy.photoLabel(name: "Sprout", state: "Thriving") == "Sprout, Thriving.")
    }

    @Test func shopWordsReadAsTheMockup() {
        #expect(PassportSproutCopy.listed(3, of: 6) == "3 of 6 listed")
        #expect(PassportSproutCopy.friendShopsOpen(minutes: 52) == "Open · 52 min left")
        #expect(PassportSproutCopy.friendShopsSpoken(minutes: 52) == "Friend shops, open, 52 minutes left")
        // One minute is singular (owner's pick SHOP-passport, 2026-12-01): the catalog's plural forms.
        #expect(PassportSproutCopy.friendShopsOpen(minutes: 1) == "Open · 1 min left")
        #expect(PassportSproutCopy.friendShopsSpoken(minutes: 1) == "Friend shops, open, 1 minute left")
        #expect(PassportSproutCopy.yourShopSpoken(listed: "3 of 6 listed", coins: 25) == "Your shop, 3 of 6 listed, 25 coins")
        #expect(PassportSproutCopy.wearingHeader(name: "Sprout") == "What Sprout's wearing")
    }

    // MARK: The shared slot summaries

    /// The Wardrobe's What Sprout's wearing shows each slot's value: the built-in, or an equipped design folded in.
    @Test func slotSummariesNameWhatIsWorn() {
        let dressed = CustomizeSlotSummary.all(appearance: Self.dressed, equipped: [], isDecoy: false)
        #expect(dressed.map(\.slot) == CustomizeSlot.allCases)
        #expect(dressed.map(\.value) == [CompanionBodyStyle.pear.label, CompanionHairStyle.none.label, CompanionEyes.round.label,
                                         CompanionPattern.plain.label, CompanionAccessory.flower.label, CompanionClothing.scarf.label,
                                         CompanionSideItem.mug.label, CompanionBackground.none.label])
        let hat = CustomizationItem(name: "My hat", slot: .hat, texture: ItemGridTexture(cols: 1, rows: 1, palette: ["#000000"], pixels: [0]),
                                    designer: ItemDesigner(id: UUID()))
        let bare = CompanionAppearance(accessory: .none)
        let summary = CustomizeSlotSummary.make(.accessory, appearance: bare, equipped: [hat])
        #expect(summary.value == "My hat" && !summary.isEmpty)
        #expect(CustomizeSlotSummary.make(.clothing, appearance: bare, equipped: [hat]).isEmpty)
    }
}
