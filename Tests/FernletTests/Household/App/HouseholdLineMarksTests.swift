import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// The small parts under the household's screen model (household step 2c): the line marks and their file,
/// the place the household lives on this device, and the device kind.
@Suite struct HouseholdLineMarksTests {
    // MARK: - Line marks

    @Test func aLineIsMarkedWhenFirstShownAndStaysClosedOnceClosed() {
        var marks = HouseholdLineMarks()
        let seen = Date(timeIntervalSince1970: 1_800_000_000)
        let lines: [HouseholdLine] = [.newDevice(id: "added:a", adder: "Rae", owner: "Sam"), .sharesBasics(id: "basics:1-1")]
        let firstTime = marks.noteShown(lines, now: seen)
        let again = marks.noteShown(lines, now: seen.addingTimeInterval(60))
        #expect(firstTime)
        #expect(!again, "a line already marked is not marked again")
        #expect(marks.marks["added:a"] == HouseholdLineMark(firstSeen: seen, adder: "Rae", owner: "Sam"))
        marks.close(["added:a"], now: seen)
        #expect(marks.isClosed("added:a") && !marks.isClosed("basics:1-1"))
        marks.close(["added:never-shown"], now: seen)
        #expect(marks.isClosed("added:never-shown"), "a line can be marked seen before it ever shows")
    }

    @Test func marksAreBounded() {
        var marks = HouseholdLineMarks()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let many = (0 ..< HouseholdLineMarks.maxMarks + 10).map { HouseholdLine.sharesBasics(id: "basics:\($0)") }
        for (index, line) in many.enumerated() {
            _ = marks.noteShown([line], now: start.addingTimeInterval(Double(index)))
        }
        #expect(marks.marks.count == HouseholdLineMarks.maxMarks)
        #expect(marks.marks["basics:0"] == nil, "the oldest go first")
        #expect(marks.marks["basics:\(HouseholdLineMarks.maxMarks + 9)"] != nil)
    }

    @Test func theMarksFileLivesOnlyInTheHouseholdsFolderAndGoesWithIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("household-place-\(UUID().uuidString)")
        let place = HouseholdPlace(folder: folder)
        var marks = HouseholdLineMarks()
        marks.close(["added:a"], now: Date())
        #expect(!place.saveMarks(marks), "no household folder: nothing is written, and no folder is made")
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(!place.storeExists)
        #expect(place.saveMarks(marks))
        #expect(place.loadMarks() == marks)
        #expect(place.removeMarks())
        #expect(place.loadMarks() == HouseholdLineMarks())
        #expect(place.removeMarks(), "removing what is gone is done")
    }

    @Test func thePlaceIsTheStoresOwn() {
        #expect(HouseholdPlace.folderName == HouseholdLocalStore.folderName)
        #expect(HouseholdPlace.storeFileName == HouseholdLocalStore.storeFileName)
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        #expect(HouseholdPlace.standard?.folder == support?.appendingPathComponent("Household", isDirectory: true))
    }

    @Test func theDeviceKindComesFromTheHardwareModel() {
        #expect(HouseholdDeviceKind.kind(ofModel: "iPhone17,1") == .iPhone)
        #expect(HouseholdDeviceKind.kind(ofModel: "iPad16,3") == .iPad)
        #expect(HouseholdDeviceKind.kind(ofModel: "arm64") == .unknown)
        #expect(HouseholdDeviceKind.current != .unknown, "the simulator names its model")
        #expect(!HouseholdCoreStubs.canMeetPeople(.iPad))
    }
}
