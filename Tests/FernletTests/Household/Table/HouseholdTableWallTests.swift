import Foundation
import Testing

/// Source walls of the shared table (household step 3b). What a person said about a dish is in their own drawer and on no way to
/// a housemate; a dish is on the board and on no way to iCloud. The one file that has both at hand is the desk's, and these
/// tests are what keeps it at that.
@Suite struct HouseholdTableWallTests {
    private static let folder = "FernletKit/Sources/FernletHousehold"

    private func core(_ starting: String...) -> [String: String] {
        let sources = HouseholdUnitRepoRoot.swiftSources(under: Self.folder)
        #expect(sources.count >= 60, "scanned \(sources.count) files")
        return sources.filter { source in starting.contains { URL(fileURLWithPath: source.key).lastPathComponent.hasPrefix($0) } }
    }

    private func named(_ sources: [String: String], _ word: String) -> Set<String> {
        Set(sources.filter { $0.value.contains(word) }.map { URL(fileURLWithPath: $0.key).lastPathComponent })
    }

    /// The answers' file knows neither the board nor a today row, and a dish's body knows nothing of the drawer or of an answer.
    @Test func aDishAndAnAnswerAreTwoFilesThatDoNotKnowEachOther() {
        let answers = core("HouseholdDishAnswers"), body = core("HouseholdDishBody")
        #expect(answers.count == 1 && body.count == 1)
        #expect(named(answers, "HouseholdToday").isEmpty && named(answers, "onWrote").isEmpty)
        for word in ["HouseholdDrawer", "HouseholdDishAnswer", "HouseholdTableMeal", "HouseholdTableSaid", "HouseholdToday"] { #expect(named(body, word).isEmpty, "\(word)") }
    }

    /// Nothing that passes from phone to phone, fills a shelf or seals a row names an answer, a meal of one, or the table.
    @Test func nothingOfWhatTravelsNamesAnAnswer() {
        let travelling = core("HouseholdToday", "HouseholdReplica", "HouseholdRow", "HouseholdSealing", "HouseholdSession", "HouseholdRefresher")
        #expect(travelling.count >= 22, "scanned \(travelling.count) files")
        for word in ["HouseholdDishAnswer", "HouseholdTable", "HouseholdDishWord", "dishAnswer"] { #expect(named(travelling, word).isEmpty, "\(word)") }
    }

    /// The drawer's door for an answer is the table's alone.
    @Test func onlyTheTableTouchesTheAnswers() {
        let sources = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources")
        #expect(named(sources, ".dishAnswer") == ["HouseholdDishAnswers.swift", "HouseholdDrawerRow.swift", "HouseholdTableDesk.swift"])
        let app = HouseholdUnitRepoRoot.swiftSources(under: "App/Fernlet")
        #expect(app.count >= 200 && named(app, ".dishAnswer").isEmpty)
    }

    /// Nor does a file of the table name what fills a shelf or a carrier.
    @Test func theTableNamesNoShelfAndNoCarrier() {
        let table = core("HouseholdTable", "HouseholdDish")
        #expect(table.count == 7, "scanned \(table.count) files")
        for word in ["HouseholdTransporting", "HouseholdSealedRecord", "HouseholdOutbox", "HouseholdLastingRow", "HouseholdDrawerCarrying", "CloudKit", "CKRecord",
                     "session.put(", "session.edit", "session.send"] {
            #expect(named(table, word).isEmpty, "\(word)")
        }
    }

    /// The radio is told of a dish or a word about one, in the one place that writes them, and never of an answer.
    @Test func theRadioIsToldOnlyWhereTheBoardIsWritten() throws {
        let acts = try #require(HouseholdUnitRepoRoot.source(Self.folder + "/HouseholdTableDesk+Acts.swift"))
        #expect(acts.components(separatedBy: "onWrote?()").count == 2)
        let desk = try #require(HouseholdUnitRepoRoot.source(Self.folder + "/HouseholdTableDesk.swift"))
        #expect(!desk.contains("onWrote?()") && !desk.contains("today.put") && !desk.contains("today.say"))
    }

    /// What is written into a dish has no place for who had some of it. Step 4d added `fromMeal`.
    @Test func aBodysKeysAreTheSevenThereAre() throws {
        let body = try #require(HouseholdUnitRepoRoot.source(Self.folder + "/HouseholdDishBody.swift"))
        #expect(body.contains("case cookedAt, yield, fromMeal, copy\n") && body.components(separatedBy: "\n        case ").count == 2)
    }

    @Test func theScannerFindsAPlantedName() {
        #expect(named(["/x/HouseholdTodayBoard.swift": "take(_ answer: HouseholdDishAnswer)"], "HouseholdDishAnswer") == ["HouseholdTodayBoard.swift"])
    }
}
