import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// The household's DEBUG test scenes and its Settings route, which a release build has since households
/// were switched on (household steps 2c and 2e).
@MainActor
@Suite struct HouseholdFoundationTests {
    // MARK: - Test scenes

    @Test func everyTestSceneDrawsAndOnlyThose() {
        for name in HouseholdTestScenes.names {
            #expect(HouseholdTestScenes.fixture(named: name) != nil, "scene \(name) has no fixture")
        }
        #expect(HouseholdTestScenes.fixture(named: "no such scene") == nil)
        let page = HouseholdTestScenes.fixture(named: "page")
        #expect(page?.title == .named("Maple Street") && page?.people.map(\.name) == ["Mike", "Rae", "Sam"])
        #expect(HouseholdTestScenes.fixture(named: "nouwb")?.canMeetPeople == false)
        #expect(HouseholdTestScenes.fixture(named: "nohh")?.tileTitle == nil)
        #expect(HouseholdTestScenes.fixture(named: "rp2")?.title == .household)
        #expect(HouseholdTestScenes.fixture(named: "o_left")?.standing == .out(.leftOnAnotherDevice))
        #expect(HouseholdTestScenes.fixture(named: "alone")?.isAlone == true)
        #expect(HouseholdTestScenes.fixture(named: "alone")?.counts.othersRecipes == 15)
        #expect(HouseholdTestScenes.fixture(named: "devices")?.myDevices.last?.hasOpened == false)
    }

    @Test func aStagedSceneIsNotReplacedUntilForgotten() {
        let state = HouseholdState()
        guard let fixture = HouseholdTestScenes.fixture(named: "news") else { return }
        state.stage(fixture)
        state.showNone(device: .iPhone, canMeetPeople: true)
        #expect(state.isStaged && state.model == fixture)
        state.closeLine("added:fixture")
        #expect(state.model.lines.isEmpty)
        state.forget()
        #expect(!state.isStaged && state.model.standing == .noHousehold)
    }

    // MARK: - The Settings route

    @Test func theHouseholdRouteIsFoundInADebugBuildInEnglishAndSpanish() {
        #expect(SettingsSearchIndex.results(for: "household").contains { $0.route == .household })
        #expect(SettingsSearchIndex.results(for: "roommates").contains { $0.route == .household })
        let spanish = InputLanguages([.spanish])
        #expect(SettingsSearchIndex.results(for: "hogar", languages: spanish).contains { $0.route == .household })
        #expect(SettingsTileArt.sprite(for: .household) == YourSpacesSprites.house)
    }

    /// The page is listed by one switch, `HouseholdBuild.isInSettings`: in a release build that is whether households are
    /// switched on, and the search and both ways into the page ask it.
    @Test func theTileAndTheSearchEntryStayOutOfReleaseBuilds() throws {
        let account = try RepoRoot.source("FernletKit/Sources/FernletDomainModel/HouseholdAccount.swift")
        #expect(account.contains(/isInSettings: Bool \{\s+#if DEBUG\s+true\s+#else\s+isSwitchedOn\s+#endif/), "a release build lists it only once switched on")
        #expect(HouseholdBuild.isSwitchedOn, "switched on (step 2e)")
        let index = try RepoRoot.source("App/Fernlet/SettingsSearchIndex.swift")
        #expect(index.contains("if entry.route == .household, !HouseholdBuild.isInSettings, !met.contains(.householdHere) { return false }"),
                "release search would find the household before step 2e")

        // Every link to the page in the sheet, and every use of its tile, is the first thing inside the question.
        let lines = try RepoRoot.source("App/Fernlet/SettingsSheet.swift").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let tile = try #require(lines.firstIndex(of: "private var householdTile: some View {"))
        var links = 0
        for (place, line) in lines.enumerated() where place > 0 && place != tile && place != tile + 1 {
            // The tile's own link (the line after its declaration) is asked about where the tile is drawn.
            guard line.contains("SettingsRoute.household)") || line.contains(/\bhouseholdTile\b/) else { continue }
            links += 1
            #expect(lines[place - 1].hasPrefix("if store.listsHouseholdInSettings {"), "reached without asking: \(line)")
        }
        #expect(links == 2, "the hub's tile and the list's row")
    }
}
