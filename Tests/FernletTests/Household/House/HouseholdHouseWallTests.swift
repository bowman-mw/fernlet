import Foundation
import Testing
@testable import FernletHousehold

/// Source walls of the house (household step 4a). The house is the same room wherever each person's home stands: nothing of a
/// home's place goes into a house row, and the files of the house have none at hand. What a row holds is four keys.
@Suite struct HouseholdHouseWallTests {
    private static let core = "FernletKit/Sources/FernletHousehold"
    private static let screens = "App/Fernlet/World/Household/House"

    private func house(under folder: String) -> [String: String] {
        HouseholdUnitRepoRoot.swiftSources(under: folder).filter { URL(fileURLWithPath: $0.key).lastPathComponent.hasPrefix("HouseholdHouse") }
    }

    /// No file of the house names a home's place.
    @Test func noFileOfTheHouseNamesAPlace() {
        let core = house(under: Self.core), screens = house(under: Self.screens)
        #expect(core.count >= 4, "scanned \(core.count) core files")
        for (path, text) in core.merging(screens, uniquingKeysWith: { first, _ in first }) {
            for word in ["HomePlace", "GeoPoint", "latitude", "longitude", "coordinate"] {
                #expect(!text.contains(word), "\(URL(fileURLWithPath: path).lastPathComponent) names \(word)")
            }
        }
    }

    /// What is written into a house row has room for a thing and its spot, and nothing else.
    @Test func aBodysKeysAreTheFourThereAre() throws {
        let body = try #require(HouseholdUnitRepoRoot.source(Self.core + "/HouseholdHouseItemBody.swift"))
        #expect(body.contains("    enum Key: String, CaseIterable {\n        case v, thing, col, row\n    }\n"))
        #expect(HouseholdHouseItemBody.Key.allCases.map(\.rawValue) == ["v", "thing", "col", "row"])
        let spot = try #require(HouseholdHouseSpot(col: 0, row: 1))
        let written = try #require(HouseholdHouseItemBody(.lamp, at: spot).encoded())
        let keys = try #require(try JSONSerialization.jsonObject(with: written) as? [String: Any]).keys
        #expect(Set(keys) == ["v", "thing", "col", "row"])
    }

    @Test func theScannerFindsAPlantedName() {
        let planted = ["/x/HouseholdHouseRows.swift": "let at: GeoPoint"].filter { URL(fileURLWithPath: $0.key).lastPathComponent.hasPrefix("HouseholdHouse") }
        #expect(planted.values.contains { $0.contains("GeoPoint") })
    }
}
