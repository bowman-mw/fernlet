import Foundation
import Testing

/// Source walls of the fridge (household step 4d). A Mine tub is in the person's own drawer and on no way to a housemate: nothing
/// that passes from phone to phone names it, and the one file that writes it writes nothing of it on the board.
@Suite struct HouseholdFridgeWallTests {
    private static let folder = "FernletKit/Sources/FernletHousehold"

    private func named(_ sources: [String: String], _ word: String) -> Set<String> {
        Set(sources.filter { $0.value.contains(word) }.map { URL(fileURLWithPath: $0.key).lastPathComponent })
    }

    private func core(_ starting: String...) -> [String: String] {
        let sources = HouseholdUnitRepoRoot.swiftSources(under: Self.folder)
        #expect(sources.count >= 60, "scanned \(sources.count) files")
        return sources.filter { source in starting.contains { URL(fileURLWithPath: source.key).lastPathComponent.hasPrefix($0) } }
    }

    /// Nothing that passes from phone to phone, fills a shelf or seals a row names a Mine tub or the fridge.
    @Test func nothingOfWhatTravelsNamesAMineTub() {
        let travelling = core("HouseholdToday", "HouseholdReplica", "HouseholdRow", "HouseholdSealing", "HouseholdSession", "HouseholdRefresher")
        #expect(travelling.count >= 22, "scanned \(travelling.count) files")
        for word in ["mineTub", "HouseholdMineTub", "HouseholdFridge", "HouseholdTub"] { #expect(named(travelling, word).isEmpty, "\(word)") }
    }

    /// The drawer's door for a Mine tub is the fridge's alone, in the core, and the app has none.
    @Test func onlyTheFridgeTouchesAMineTub() {
        let sources = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources")
        #expect(named(sources, ".mineTub") == ["HouseholdDrawerRow.swift", "HouseholdFridgeReading.swift", "HouseholdTableDesk+Fridge.swift", "HouseholdTableDesk.swift"])
        #expect(named(sources, "HouseholdMineTubBody(") == ["HouseholdFridgeReading.swift", "HouseholdTableDesk+Fridge.swift"])
        let app = HouseholdUnitRepoRoot.swiftSources(under: "App/Fernlet")
        #expect(app.count >= 200 && named(app, ".mineTub").isEmpty && named(app, "HouseholdMineTubBody").isEmpty)
    }

    /// A Mine tub's body knows neither the board nor a today row; and on the Mine path the board hears only the cook's "off".
    @Test func theMinePathWritesNothingOfTheTubOnTheBoard() throws {
        let body = try #require(HouseholdUnitRepoRoot.source(Self.folder + "/HouseholdFridgeMineBody.swift"))
        for word in ["HouseholdToday", "today.", "onWrote"] { #expect(!body.contains(word), "\(word)") }
        let acts = try #require(HouseholdUnitRepoRoot.source(Self.folder + "/HouseholdTableDesk+Fridge.swift"))
        let keepMine = try #require(Self.function("keepMine", in: acts)), makeMine = try #require(Self.function("makeMine", in: acts))
        for path in [keepMine, makeMine] {
            #expect(!path.contains("today.put") && !path.contains("today.say") && !path.contains("putDish") && !path.contains(".fridge, key") && !path.contains("share("))
        }
        #expect(keepMine.contains("to: .off") && makeMine.contains("to: .off") && !keepMine.contains(".gone, key"))
        #expect(acts.components(separatedBy: "today.put(").count == 2, "one place writes a dish: putDish")
    }

    /// Owner 2026-12-15 (option B): of all states only "fridge" may carry a body, the tub's copy, held to the states' own limit.
    @Test func onlyAFridgeStateCarriesABodyAndItIsBounded() throws {
        let row = try #require(HouseholdUnitRepoRoot.source(Self.folder + "/HouseholdTodayRow.swift"))
        #expect(row.contains("case .dishState: return bodyCount == 0 || (value == HouseholdTodayDishState.fridge.rawValue && bodyCount <= HouseholdTodayBounds.maxStateBodyBytes)"))
        let body = try #require(HouseholdUnitRepoRoot.source(Self.folder + "/HouseholdDishBody.swift"))
        let bounds = try #require(HouseholdUnitRepoRoot.source(Self.folder + "/HouseholdTodayBounds.swift"))
        #expect(body.contains("static let maxCopyBytes = 16 * 1024") && bounds.contains("public static let maxStateBodyBytes = 16 * 1024"))
    }

    /// Nor does a file of the fridge name what fills a shelf or a carrier.
    @Test func theFridgeNamesNoShelfAndNoCarrier() {
        let fridge = core("HouseholdFridge", "HouseholdTableDesk+Fridge")
        #expect(fridge.count == 4, "scanned \(fridge.count) files")
        for word in ["HouseholdTransporting", "HouseholdSealedRecord", "HouseholdOutbox", "HouseholdLastingRow", "HouseholdDrawerCarrying", "CloudKit",
                     "CKRecord", "session.put(", "session.edit", "session.send", ".dishAnswer"] {
            #expect(named(fridge, word).isEmpty, "\(word)")
        }
    }

    /// The body of one function of a source, from its `func` line to the next one at the same depth.
    private static func function(_ name: String, in source: String) -> String? {
        guard let start = source.range(of: "func \(name)(") else { return nil }
        let rest = source[start.lowerBound...]
        let end = rest.dropFirst().range(of: "\n    /// ")?.lowerBound ?? rest.endIndex
        return String(rest[..<end])
    }

    @Test func theScannerFindsAPlantedName() throws {
        #expect(named(["/x/HouseholdTodayBoard.swift": "put(.mineTub, item: x)"], "mineTub") == ["HouseholdTodayBoard.swift"])
        let planted = "    private func keepMine() {\n        today.say(x)\n    }\n\n    /// Next.\n    func other() {}"
        #expect(Self.function("keepMine", in: planted)?.contains("today.") == true && Self.function("keepMine", in: planted)?.contains("other") == false)
    }
}
