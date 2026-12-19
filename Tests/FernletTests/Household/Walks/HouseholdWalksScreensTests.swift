import FernletDomainModel
import FernletUI
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Fernlet

/// Walks together on screen (household step 4c): every drawn scene draws and fits the smallest phone, the card's rows are the
/// drawings' rows in the drawings' order, and the words are the drawings' ones.
@MainActor
@Suite struct HouseholdWalksScreensTests {
    typealias Fix = HouseholdWalksFixtures

    private func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }

    // MARK: - Scenes

    @Test func everyDrawnSceneIsThere() {
        let names = HouseholdWalksTestScenes.names
        #expect(Set(names).count == names.count && names.allSatisfy { $0.hasPrefix("walks_") })
        for name in names where !["walks_j4", "walks_j5", "walks_j6"].contains(name) {
            #expect((Fix.card(name) != nil) != (Fix.start(name) != nil), "\(name): a card or the question, never both")
        }
        #expect(Fix.bar("walks_j4") != nil && Fix.bar("walks_j5") != nil)
        #expect(Set(names).isDisjoint(with: HouseholdPetsTestScenes.names))
    }

    /// On the smallest phone, light, AX3, dark and Spanish, every scene comes up and nothing on it is wider than the screen. With
    /// `FERNLET_WALKS_SHOTS` set (a folder), each is also kept as a picture there, to compare with the drawings.
    @Test(arguments: HouseholdWalksTestScenes.names) func everySceneFitsAcrossTheSmallestPhone(_ name: String) async throws {
        let phone = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let looks: [(DynamicTypeSize, Bool, String?, String)] = [(.large, false, nil, ""), (.accessibility3, false, nil, "_ax3"),
                                                                 (.large, true, nil, "_dark"), (.large, false, "es", "_es")]
        for (size, dark, language, suffix) in looks {
            let window = UIWindow(windowScene: phone)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 812)
            window.overrideUserInterfaceStyle = dark ? .dark : .light
            var host = AnyView(HouseholdWalksTestSceneHost(name: name).worldDesignLanguage().environment(\.dynamicTypeSize, size))
            if let language { host = AnyView(host.environment(\.locale, Locale(identifier: language))) }
            window.rootViewController = UIHostingController(rootView: host)
            window.isHidden = false
            defer { window.isHidden = true }
            try await Task.sleep(for: .milliseconds(700))
            window.layoutIfNeeded()
            let widest = Self.views(in: window).map { $0.convert($0.bounds, to: window).maxX }.max() ?? 0
            #expect(widest <= 375 + 1, "\(name)\(suffix): \(widest) pt wide")
            Self.keep(window, as: "\(name)\(suffix)")
        }
    }

    /// Every view in `window` that draws.
    private static func views(in window: UIWindow) -> [UIView] {
        var found: [UIView] = [], waiting: [UIView] = [window]
        // R2: each view of the window once.
        while let view = waiting.popLast() {
            if view !== window, view.bounds.width > 0, !view.isHidden { found.append(view) }
            waiting += view.subviews
        }
        return found
    }

    /// Keeps a picture of `window` in `FERNLET_WALKS_SHOTS`, when it is set.
    private static func keep(_ window: UIWindow, as name: String) {
        guard let folder = ProcessInfo.processInfo.environment["FERNLET_WALKS_SHOTS"], !folder.isEmpty else { return }
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        do { try picture.pngData()?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")) } catch { Issue.record(error) }
    }

    // MARK: - The card

    @Test func beforeAWalkTheCardOffersWalksToJoinAndNeverTheSwitch() throws {
        let j3 = try #require(Fix.card("walks_j3"))
        #expect(j3.heading == .walkers(["Mike"]) && j3.options.first == .joinWalk(Fix.mike) && j3.options[1] == .walkTogether)
        #expect(!j3.options.contains { WorldWalkTogether.isSwitch($0) }, "whether people may join is asked after the walk is chosen (owner, 2026-12-17)")
        let k1 = try #require(Fix.card("walks_k1"))
        #expect(k1.options.prefix(2) == [.joinWalk(Fix.mike), .joinWalk(Fix.sam)])
        #expect(k1.options.enumerated().map { WorldQuickStartCardView.leads($1, at: $0) } == [true, true, false, false],
                "every walk to join is framed, as drawn")
        #expect(WorldQuickStartCopy.heading(k1.heading) == "Mike and Sam are walking")
        #expect(WorldQuickStartCopy.heading(j3.heading) == "Mike is on a walk")
        // The comma before "and" is the region's: a simulator made on a Mac set to Canadian English writes none.
        let three = ["Mike", "Sam", "Rae"]
        #expect(HouseholdWalksCopy.heading(three, locale: Locale(identifier: "en_US")) == "Mike, Sam, and Rae are walking")
        #expect(HouseholdWalksCopy.heading(three, locale: Locale(identifier: "en_CA")) == "Mike, Sam and Rae are walking")
        #expect(WorldQuickStartCopy.heading(.walkers(three)) == HouseholdWalksCopy.heading(three, locale: .current),
                "the card lists them as the phone's own region does")
        let m1 = try #require(Fix.card("walks_m1"))
        #expect(m1.options == [.walkTogether, .friendsNearby], "living alone, no hangout: today's card")
        let k3 = try #require(Fix.card("walks_k3"))
        #expect(k3.walkNote == .gone("Mike") && k3.heading == .walk)
    }

    @Test func onYourWalkTheWalksAreAddedAndTheCameraStaysBelow() throws {
        var context = Fix.context(WorldWalksTogether(offers: [Fix.mike]), walking: true)
        context.soloCameraAvailable = true
        let card = try #require(WorldQuickStart.card(for: context))
        #expect(card.heading == .walking && card.options == [.walkWith(Fix.mike), .soloCamera, .friendsNearby])
        #expect(card.walkNote == .keepsGoing("Mike"))
        var alone = Fix.context(WorldWalksTogether(), walking: true)
        #expect(WorldQuickStart.card(for: alone)?.options == [.friendsNearby], "a hangout can begin on the way")
        alone.canMeetFriends = false
        #expect(WorldQuickStart.card(for: alone) == nil, "nothing to join, no camera, no friends: no card")
        var decoy = Fix.context(WorldWalksTogether(offers: [Fix.mike], ownWalk: Fix.letJoin(true)))
        decoy.isDecoy = true
        #expect(WorldQuickStart.card(for: decoy)?.options == [.walkTogether], "the duress code: today's card (m4)")
    }

    /// Owner, 2026-12-17: people can be let in later, from Friends nearby on the walking card.
    @Test func onYourWalkFriendsNearbyOpensItAndThenTheSwitchClosesIt() throws {
        let shut = try #require(Fix.card("walks_n1"))
        #expect(shut.heading == .walking && shut.options == [.openWalk], "one Friends nearby, which opens the walk")
        let open = try #require(Fix.card("walks_n2"))
        #expect(open.options == [.friendsNearby, .letPeopleJoin(Fix.letJoin(true))])
        #expect(WorldQuickStartCopy.title(.openWalk) == "Friends nearby")
        #expect(WorldQuickStartCopy.detail(.openWalk) == "Let people close by join your walk")
        #expect(WorldQuickStartOptionRow.identifier(for: .openWalk) == "openWalk")
    }

    @Test func everyWalkChoiceAsksFirstAndNothingElseDoes() {
        #expect(WorldWalkStart(.walkTogether)?.decidesByPace == true && WorldWalkStart(.loopFromDoor(metres: 900))?.decidesByPace == true)
        #expect(WorldWalkStart(.walkTogether)?.kind == .walk && WorldWalkStart(.runSavedLine(metres: 900))?.kind == .run)
        #expect(WorldWalkStart(.walkSavedLine(metres: 900))?.decidesByPace == false && WorldWalkStart(.runSavedLine(metres: 900))?.decidesByPace == false)
        #expect(WorldWalkStart(.joinWalk(Fix.mike)) == nil, "joining somebody starts straight away")
        #expect(WorldWalkStart(.friendsNearby) == nil && WorldWalkStart(.openWalk) == nil)
    }

    @Test func theWordsAreTheDrawings() {
        #expect(WorldQuickStartCopy.title(.joinWalk(Fix.mike)) == "Join Mike's walk")
        #expect(WorldQuickStartCopy.detail(.joinWalk(Fix.mike)) == "Close by now")
        #expect(WorldQuickStartCopy.title(.walkWith(Fix.mike)) == "Walk with Mike")
        #expect(WorldQuickStartCopy.title(.letPeopleJoin(Fix.letJoin(true))) == "Let people join")
        #expect(WorldQuickStartCopy.detail(.letPeopleJoin(Fix.letJoin(true))) == "Maple Street, and friends in your hangout")
        #expect(WorldQuickStartCopy.detail(.letPeopleJoin(Fix.letJoin(true, catchUp: false)))
            == "Friends in your hangout. Catch up in person is off, so Maple Street can't see it.")
        #expect(plain(HouseholdWalksCopy.notCloseBy("Mike")) == "Mike's walk isn't close by anymore")
        #expect(plain(HouseholdWalksCopy.startYourOwn) == "You can start your own.")
        #expect(plain(HouseholdWalksCopy.keepsGoing("Mike")) == "Yours keeps going. Mike is added to it.")
        #expect(plain(HouseholdWalksCopy.cameToo("Rae")) == "Rae came too!")
        #expect(plain(HouseholdWalksCopy.with(["Rae"])) == "With Rae")
        #expect(plain(HouseholdWalksCopy.endingYours("Mike")) == "Ending yours doesn't end Mike's.")
        #expect(WorldQuickStartOptionRow.identifier(for: .joinWalk(Fix.mike)) == "joinWalk")
    }

    @Test func cameTooStandsThirtySeconds() {
        let at = Date(timeIntervalSince1970: 1_000_000)
        let line = HouseholdWalkCameToo(name: "Rae", at: at)
        #expect(line.stands(at: at) && line.stands(at: at + 29) && !line.stands(at: at + 30) && !line.stands(at: at - 1))
    }
}
