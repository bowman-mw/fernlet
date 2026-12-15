import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// Which of the person's homes is the household's (household step 4a), the file that remembers it, and who is drawn in the house:
/// plain rules, without a store.
struct HouseholdHouseHomeTests {
    private static let home = UUID(uuid: (0xB1, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 1))
    private static let cabin = UUID(uuid: (0xB1, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 2))

    // MARK: - The rule

    @Test func noHomeIsNoHouseOnTheMap() {
        #expect(HouseholdHouseHome(homes: [], picked: nil) == .none)
        #expect(HouseholdHouseHome(homes: [], picked: Self.home) == .none)
        #expect(!HouseholdHouseHome.none.opens(Self.home))
    }

    @Test func oneHomeIsThatOneWhateverWasPicked() {
        #expect(HouseholdHouseHome(homes: [Self.home], picked: nil) == .home(Self.home))
        #expect(HouseholdHouseHome(homes: [Self.home], picked: Self.cabin) == .home(Self.home), "a pick that went is no pick")
    }

    @Test func twoHomesAskUntilOneIsPicked() {
        let asks = HouseholdHouseHome(homes: [Self.home, Self.cabin], picked: nil)
        #expect(asks == .asks([Self.home, Self.cabin]) && asks.opens(Self.home) && asks.opens(Self.cabin) && asks.home == nil)
        let picked = HouseholdHouseHome(homes: [Self.home, Self.cabin], picked: Self.cabin)
        #expect(picked == .home(Self.cabin) && picked.opens(Self.cabin) && !picked.opens(Self.home))
    }

    @Test func aPickedHomeThatWasDeletedAsksAgain() {
        let other = UUID()
        #expect(HouseholdHouseHome(homes: [Self.home, other], picked: Self.cabin) == .asks([Self.home, other]))
    }

    // MARK: - The file

    @Test func theRecordReadsWithoutItsKeysAndIsWrittenOnlyWithAHome() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hh-house-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let place = HouseholdPlace(folder: folder)
        #expect(try JSONDecoder().decode(HouseholdHouseRecord.self, from: Data("{}".utf8)) == HouseholdHouseRecord(household: ""))
        #expect(place.saveHouse(HouseholdHouseRecord(household: "ab")) && !FileManager.default.fileExists(atPath: place.houseFile.path))
        let record = HouseholdHouseRecord(household: "ab", home: Self.home)
        #expect(place.saveHouse(record) && FileManager.default.fileExists(atPath: place.houseFile.path))
        guard case .record(let read) = place.readHouse() else {
            Issue.record("the record was not read back")
            return
        }
        #expect(read == record)
        // Nothing of the home but its id.
        let text = String(decoding: try Data(contentsOf: place.houseFile), as: UTF8.self)
        #expect(Set(try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]).keys) == ["household", "home"])
        #expect(place.removeHouse() && place.removeHouse())
        if case .missing = place.readHouse() {} else { Issue.record("the file is still there") }
    }

    @Test func aDamagedFileIsUndecodable() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hh-house-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let place = HouseholdPlace(folder: folder)
        try Data("{\"home\":7".utf8).write(to: place.houseFile)
        if case .undecodable = place.readHouse() {} else { Issue.record("a damaged file was read") }
    }

    // MARK: - Who is drawn

    private static func person(_ byte: UInt8, blocked: Bool = false, me: Bool = false) -> HouseholdPerson {
        HouseholdPerson(member: HouseholdMemberID(unchecked: Data(repeating: byte, count: 32)), name: "P\(byte)", look: nil, isMe: me,
                        lastCaughtUp: nil, isBlocked: blocked)
    }

    @Test func everyoneIsDrawnInTheOrderTheyJoinedAndABlockedPersonIsNot() {
        let rae = Self.person(1, me: true), sam = Self.person(2, blocked: true), mike = Self.person(3)
        var model = HouseholdScreenModel()
        model.people = [rae, mike, sam]
        model.joinedOrder = [mike.member, sam.member, rae.member]
        #expect(FernletStore.housePeople(model).map(\.member) == [mike.member, rae.member])
    }
}
