import Foundation
import Testing
@testable import FernletHousehold

/// Source walls of plants and pets (household step 4b). A pet's row, a plant's drink and a walk line carry no person, no device
/// and no place: their bodies have exactly the keys designed, and the core files of step 4b name none of them in code.
@Suite struct HouseholdPetsWallTests {
    private static let core = "FernletKit/Sources/FernletHousehold"
    private static let prefixes = ["HouseholdPets", "HouseholdPlant", "HouseholdDay"]
    private static let words = ["HouseholdMemberID", "author", "signing", "device", "Device", "roster", "GeoPoint", "HomePlace",
                                "latitude", "longitude", "coordinate", "Date()"]

    /// The step's core files, by path.
    private func files() -> [String: String] {
        HouseholdUnitRepoRoot.swiftSources(under: Self.core).filter { entry in
            Self.prefixes.contains { URL(fileURLWithPath: entry.key).lastPathComponent.hasPrefix($0) }
        }
    }

    /// The words a file's code (its comments left out, and the namer's `author: nil`, which says a joint row has none) names.
    static func named(in text: String) -> [String] {
        let code = text.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .map { $0.components(separatedBy: " // ")[0].replacingOccurrences(of: "author: nil", with: "") }
            .joined(separator: "\n")
        return words.filter { code.contains($0) }
    }

    @Test func noFileOfTheStepNamesAPersonADeviceOrAPlace() {
        let files = files()
        #expect(files.count >= 7, "scanned \(files.count) core files")
        for (path, text) in files {
            #expect(Self.named(in: text).isEmpty, "\(URL(fileURLWithPath: path).lastPathComponent) names \(Self.named(in: text))")
        }
    }

    @Test func theScannerFindsAPlantedName() {
        #expect(Self.named(in: "let who = row.author\n/// the device\nlet at = GeoPoint()") == ["author", "GeoPoint"])
        #expect(Self.named(in: "rows[namer.name(kind: kind, author: nil, item: item)]").isEmpty)
    }

    @Test func theBodiesKeysAreTheOnesDesigned() throws {
        #expect(HouseholdPlantDrinkBody.Key.allCases.map(\.rawValue) == ["v", "plant", "day"])
        #expect(HouseholdPetBody.Key.allCases.map(\.rawValue) == ["v", "name", "kind", "coat", "main", "second", "ears", "eyes", "collar", "size"])
        let drink = try #require(HouseholdPlantDrinkBody(plant: .random(), day: 1).encoded())
        #expect(Set(try #require(try JSONSerialization.jsonObject(with: drink) as? [String: Any]).keys) == ["v", "plant", "day"])
        var look = HouseholdPetLook.fresh(.cat, name: "Tom")
        look.collar = 4
        let pet = try #require(HouseholdPetBody(look).encoded())
        #expect(Set(try #require(try JSONSerialization.jsonObject(with: pet) as? [String: Any]).keys)
            == ["v", "name", "kind", "coat", "main", "second", "ears", "eyes", "collar", "size"])
    }
}
