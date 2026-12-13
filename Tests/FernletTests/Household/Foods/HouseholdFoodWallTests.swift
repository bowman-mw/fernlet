import Foundation
import Testing

/// Only acts publish, for products and foods as for recipes (`HouseholdActsOnlyWallTests`): a `product` or `food` row is written
/// in one file, which is handed acts and never anybody's foods, and only the desk hands it any.
@Suite struct HouseholdFoodWallTests {
    private static func sources(in directory: String) throws -> [(path: String, text: String)] {
        let files = try #require(FileManager.default.enumerator(at: RepoRoot.url(directory), includingPropertiesForKeys: nil))
        var out: [(String, String)] = []
        for case let url as URL in files where url.pathExtension == "swift" {
            out.append((url.lastPathComponent, try String(contentsOf: url, encoding: .utf8)))
        }
        #expect(out.count > 10, "a wall that looks at nothing holds nothing")
        return out
    }

    private static func holds(_ pattern: String, _ text: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }

    @Test func aFoodRowIsWrittenInOneFile() throws {
        let writes = #"\b(put|remove|draftAuthored|draftOwn|draftRemoval)\(\s*(\.product|\.food|kind\.row)\b"#
        let all = try Self.sources(in: "FernletKit/Sources/FernletHousehold") + Self.sources(in: "App/Fernlet")
        #expect(all.filter { Self.holds(writes, $0.text) }.map(\.path) == ["HouseholdFoodPublishing.swift"])
        #expect(all.filter { $0.text.contains(".carryOutFood(") }.map(\.path) == ["HouseholdFoodDesk.swift"])
        let publishing = try RepoRoot.source("FernletKit/Sources/FernletHousehold/HouseholdFoodPublishing.swift")
        #expect(!publishing.contains("HouseholdFoodBookReading") && !publishing.contains("ownFoods"), "it is handed acts, never the person's foods")
    }

    /// The mark of a copy a recipe took has one reader: nobody looks for the tag by hand.
    @Test func theCopyMarkIsReadInOnePlace() throws {
        for directory in ["FernletKit/Sources", "App/Fernlet"] {
            for source in try Self.sources(in: directory) where source.path != "HouseholdFoodCopy.swift" {
                #expect(!source.text.contains(#""household-copy"#), "\(source.path)")
            }
        }
    }
}
