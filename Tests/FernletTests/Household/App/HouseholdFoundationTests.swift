import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// The household's DEBUG test scenes and its Settings route, which stays DEBUG only until step 2e
/// (household step 2c).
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

    @Test func theRouteTheTileAndTheSearchEntryStayOutOfReleaseBuilds() throws {
        let index = try RepoRoot.source("App/Fernlet/SettingsSearchIndex.swift")
        let releaseFilter = try #require(index.range(of: "#if !DEBUG"))
        let filterEnd = try #require(index.range(of: "#endif", range: releaseFilter.upperBound ..< index.endIndex))
        #expect(index[releaseFilter.upperBound ..< filterEnd.lowerBound].contains("entry.route == .household"),
                "release search would find the household before step 2e")
        let sheet = try RepoRoot.source("App/Fernlet/SettingsSheet.swift")
        // Every place the sheet names the household's route or tile sits inside a DEBUG region.
        var depth = 0
        var debugOpen = false
        for line in sheet.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if") {
                depth += 1
                debugOpen = trimmed == "#if DEBUG"
            } else if trimmed.hasPrefix("#else") {
                debugOpen = false
            } else if trimmed.hasPrefix("#endif") {
                depth -= 1
                debugOpen = false
            }
            // The route is `.household` as a whole word: `store.householdDeleteStays` (Delete everything's card, nil
            // with no household) and `\.householdSafety` (Friends & Blocks' words) are not the route or the tile.
            let route = trimmed.range(of: #"\.household(?![A-Za-z0-9_])"#, options: .regularExpression) != nil
            let names = route || trimmed.contains("householdTile") || trimmed.contains("HouseholdPlaceholderPage")
            if names, !trimmed.hasPrefix("case .household:"), !trimmed.hasPrefix("//") {
                #expect(debugOpen && depth > 0, "outside a DEBUG region: \(trimmed)")
            }
        }
    }
}
