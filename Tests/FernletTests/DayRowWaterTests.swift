// DayRowWaterTests.swift
// FernletTests
//
// Water tapped on two devices adds up (two-device losses, 2026-12-03). Each test plays devices that
// each hold only the rows they have received, so a save can be made before the other device's has
// arrived; `exchange` is what iCloud does between them.

import Foundation
import Testing
@testable import CloudKitSync
import FernletDomainModel
import FernletFoundation

@Suite
struct DayRowWaterTests {
    private static let key = "2026-12-03"
    private static let start: Double = 1_800_000_000

    // MARK: - Two devices of this build

    @Test func tapsOnBothDevicesAddUpBeforeEitherHasTheOthers() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.tap(2, at: 0)
        ipad.receive(phone)
        try phone.tap(3, at: 10)
        try ipad.tap(1, at: 20)
        try exchange(&phone, &ipad)
        #expect(try totals(phone, ipad) == [6, 6])
    }

    @Test func theFirstTapsOfTheDayAddUpToo() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.tap(2, at: 0)
        try ipad.tap(1, at: 5)
        try exchange(&phone, &ipad)
        #expect(try totals(phone, ipad) == [3, 3])
    }

    @Test func tapsTakenBackAreTakenFromTheTotal() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.tap(5, at: 0)
        ipad.receive(phone)
        try ipad.tap(-2, at: 10)
        try phone.tap(1, at: 11)
        try exchange(&phone, &ipad)
        #expect(try totals(phone, ipad) == [4, 4])
    }

    /// Both devices take the same last bottle away: the total is nothing, never less, and the next tap
    /// on either is one bottle.
    @Test func theTotalNeverGoesUnderNothing() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.tap(1, at: 0)
        ipad.receive(phone)
        try phone.tap(-1, at: 10)
        try ipad.tap(-1, at: 11)
        try exchange(&phone, &ipad)
        #expect(try totals(phone, ipad) == [0, 0])
        ipad.reload()
        try ipad.save(at: 15)
        #expect(try totals(ipad) == [0], "a copy nobody touched")
        try ipad.tap(1, at: 20)
        try exchange(&phone, &ipad)
        #expect(try totals(phone, ipad) == [1, 1])
    }

    @Test func threeDevicesAddUp() throws {
        var phone = Device("phone"), ipad = Device("ipad"), old = Device("old phone")
        try phone.tap(1, at: 0)
        try ipad.tap(2, at: 1)
        try old.tap(4, at: 2)
        try exchange(&phone, &ipad)
        try ipad.tap(1, at: 10)
        try exchange(&ipad, &old)
        try phone.tap(-1, at: 12)
        try exchange(&phone, &old)
        try exchange(&phone, &ipad)
        #expect(try totals(phone, ipad, old) == [7, 7, 7])
    }

    // MARK: - Copies held in memory

    /// A stale copy that nobody touched, saved again and again because other things are logged: this
    /// device's bottles do not move, and what the other device tapped stays.
    @Test func aStaleCopySavedAgainChangesNothing() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.tap(2, at: 0)
        ipad.receive(phone)
        try ipad.tap(1, at: 5)
        let bottles = try #require(try ipad.ownRow()?.water)
        // The phone taps on; the iPad receives it but its copy of the day is not reloaded.
        try phone.tap(3, at: 10)
        ipad.receive(phone)
        for second in [20.0, 30, 40] {
            ipad.log("Soup \(second)")
            try ipad.save(at: second)
            #expect(try ipad.ownRow()?.water == bottles)
            #expect(try totals(ipad) == [6])
        }
    }

    /// A stale copy that IS tapped moves the total by the taps, not to the number it shows.
    @Test func aStaleCopysTapIsAddedToWhatIsTrueNow() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.tap(2, at: 0)
        ipad.receive(phone)
        ipad.reload()
        try phone.tap(3, at: 10)
        ipad.receive(phone)
        try ipad.tap(1, at: 20, reloading: false)
        #expect(try totals(ipad) == [6])
        try ipad.tap(1, at: 30, reloading: false)
        #expect(try totals(ipad) == [7])
        ipad.reload()
        try ipad.tap(-1, at: 40)
        #expect(try totals(ipad) == [6])
    }

    /// A device that only looked writes no water of its own, and no row at all for a day of nothing else.
    @Test func aDeviceThatOnlyLookedWritesNoWater() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.tap(2, at: 0)
        ipad.receive(phone)
        ipad.reload()
        try ipad.save(at: 10)
        #expect(try ipad.ownRow() == nil)
        ipad.log("Soup")
        try ipad.save(at: 20)
        let row = try #require(try ipad.ownRow())
        #expect(row.water == nil && row.stamps["water"] == nil && row.day.bottleCount == 0)
        #expect(try totals(ipad) == [2])
    }

    @Test func aRowSavedAgainUnchangedHasTheSameBytes() throws {
        var phone = Device("phone")
        try phone.tap(3, at: 0)
        let before = phone.rows["phone"]?.data
        try phone.save(at: 10)
        phone.reload()
        try phone.save(at: 20)
        #expect(phone.rows["phone"]?.data == before)
    }

    /// Down to nothing and up again, over a relaunch of a day with nothing else on it.
    @Test func aDayOfNoWaterCanBeTappedAgain() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.tap(3, at: 0)
        ipad.receive(phone)
        try ipad.tap(-3, at: 10)
        phone.receive(ipad)
        #expect(try totals(phone, ipad) == [0, 0])
        phone.reload()
        try phone.save(at: 20)
        #expect(try totals(phone) == [0], "an empty copy nobody touched")
        try phone.tap(2, at: 30)
        try exchange(&phone, &ipad)
        #expect(try totals(phone, ipad) == [2, 2])
    }

    /// The rows are gone from under a copy: its total is kept, and a tap is added to it.
    @Test func theLastCopysTotalIsKept() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.tap(4, at: 0)
        ipad.receive(phone)
        ipad.reload()
        ipad.rows = [:]
        var kept = ipad
        try kept.save(at: 10)
        #expect(try totals(kept) == [4])
        try ipad.tap(1, at: 10, reloading: false)
        #expect(try totals(ipad) == [5])
        // The phone's row turns up again after all: nothing is counted twice.
        try exchange(&phone, &kept)
        #expect(try totals(phone, kept) == [4, 4])
        phone = Device("phone", rows: phone.rows.filter { $0.key == "phone" })
        try exchange(&phone, &ipad)
        #expect(try totals(phone, ipad) == [5, 5])
    }

    // MARK: - Older builds, and the day of the update

    /// Each device had counted water itself before the update and tapped once after it.
    @Test(arguments: [false, true]) func theDayOfTheUpdateAddsUp(_ eachHadTheOthersOldRow: Bool) throws {
        var a = Device("A"), b = Device("B")
        try a.oldBuild(3, at: 10)
        try b.oldBuild(2, at: 5)
        if eachHadTheOthersOldRow { try exchange(&a, &b) }
        try a.tap(1, at: 20)
        try b.tap(1, at: 21)
        try exchange(&a, &b)
        // Two whole totals from older builds keep the newest, as they always did; the taps add up on it.
        #expect(try totals(a, b) == [5, 5])
    }

    @Test func oldRowsAloneReadAsTheyAlwaysDid() throws {
        var a = Device("A"), b = Device("B")
        try a.oldBuild(3, at: 10)
        try b.oldBuild(2, at: 15)
        try exchange(&a, &b)
        #expect(try totals(a, b) == [2, 2])
        try b.oldBuild(0, at: 20)
        a.receive(b)
        #expect(try totals(a, b) == [0, 0], "a removal is a total of nothing")
    }

    /// The iPad still has an older build: the total it writes after hearing of the phone's taps has
    /// them in it, so they are not added again.
    @Test func anOlderBuildsNewerTotalStands() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.tap(3, at: 0)
        ipad.receive(phone)
        try ipad.oldBuild(4, at: 10)
        phone.receive(ipad)
        #expect(try totals(phone) == [4])
        phone.log("Soup")
        try phone.save(at: 15)
        #expect(try totals(phone) == [4], "a copy from before it, saved again")
        try phone.tap(1, at: 20, reloading: false)
        #expect(try totals(phone) == [5], "and tapped")
        phone.log("Toast")
        try phone.save(at: 25)
        #expect(try totals(phone) == [5])
        phone.reload()
        try phone.tap(1, at: 30)
        #expect(try totals(phone) == [6])
    }

    /// What the phone taps after an older build wrote its total is added to it, though the phone had not
    /// heard of it; what it tapped before is in it already.
    @Test func tapsAfterAnOlderBuildsTotalAddUp() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.tap(3, at: 0)
        ipad.receive(phone)
        try ipad.oldBuild(4, at: 10)
        try phone.tap(3, at: 20)
        phone.receive(ipad)
        #expect(try totals(phone) == [7])
        try phone.tap(1, at: 30)
        try exchange(&phone, &ipad)
        #expect(try totals(phone, ipad) == [8, 8])
        try phone.tap(-2, at: 40)
        try exchange(&phone, &ipad)
        #expect(try totals(phone, ipad) == [6, 6])
    }

    /// Two devices that each hear of the older build's total while the other is tapping: no bottle is
    /// counted twice.
    @Test func anOlderBuildsTotalHeardOfLateIsNotCountedTwice() throws {
        var phone = Device("phone"), ipad = Device("ipad"), old = Device("old phone")
        try phone.tap(2, at: 10)
        try old.oldBuild(1, at: 13)
        try phone.tap(1, at: 19)
        ipad.receive(old)
        ipad.receive(phone)
        phone.receive(old)
        try phone.tap(2, at: 27)
        try ipad.tap(1, at: 28)
        try exchange(&phone, &ipad)
        // 1 in the old total, and 1 + 2 + 1 after it; the phone's first 2 may be in it.
        #expect(try totals(phone, ipad) == [5, 5])
    }

    /// An older build that logs a meal copies the phone's water into its own row, stamp and all. That
    /// copy is not a newer total.
    @Test func anOlderBuildsCopyOfTheTotalHidesNothing() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.tap(3, at: 0)
        ipad.receive(phone)
        ipad.oldBuildCopiesWater(of: "phone", at: 10)
        try phone.tap(2, at: 20)
        try exchange(&phone, &ipad)
        #expect(try totals(phone, ipad) == [5, 5])
        #expect(try phone.oldBuildTotal() == 5, "and an older build shows the newest total")
    }

    /// What an older build shows once this device has tapped: the newest whole total.
    @Test func anOlderBuildShowsTheTotal() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.tap(2, at: 0)
        ipad.receive(phone)
        try ipad.tap(1, at: 10)
        #expect(try ipad.oldBuildTotal() == 3)
        ipad.reload()
        try ipad.tap(-3, at: 20)
        #expect(try ipad.oldBuildTotal() == 0)
    }

    /// The same stored day (the old one-record history) moved into rows by both devices is one total.
    @Test func aStoredDayMovedIntoRowsByBothDevicesIsNotAddedUp() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        let stored = try RowPayloadCoders.makeEncoder().encode(FernletDay(date: Self.key, bottleCount: 4))
        let day = try RowPayloadCoders.makeDecoder().decode(FernletDay.self, from: stored)
        phone.copy = day
        ipad.copy = day
        try phone.save(at: 0)
        try ipad.save(at: 1)
        try exchange(&phone, &ipad)
        #expect(try totals(phone, ipad) == [4, 4])
        try phone.save(at: 5)
        phone.reload()
        try phone.tap(1, at: 10)
        try ipad.tap(1, at: 11)
        try exchange(&phone, &ipad)
        #expect(try totals(phone, ipad) == [6, 6])
    }

    /// Two copies of one device's row (a duplicate record) count its bottles once.
    @Test func aDuplicateRowIsCountedOnce() throws {
        var phone = Device("phone")
        try phone.tap(3, at: 0)
        phone.rows["phone again"] = phone.rows["phone"]
        #expect(try totals(phone) == [3])
    }

    // MARK: - What is stored

    @Test func theCountIsStoredUnderItsFrozenKeys() throws {
        var phone = Device("phone"), ipad = Device("ipad")
        try phone.oldBuild(2, at: 0)
        ipad.receive(phone)
        ipad.reload()
        try ipad.tap(3, at: 10)
        let data = try #require(ipad.rows["ipad"]?.data)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let water = try #require(json["syncWater"] as? [String: Any])
        #expect(Set(water.keys) == ["a", "t", "d", "c", "s", "m"])
        #expect((water["m"] as? [[String: Any]])?.first.map { Set($0.keys) } == ["t", "a"])
        #expect(water["a"] as? Int == 3 && water["c"] as? Int == 2 && water["d"] as? String == "phone")
        #expect(json["bottleCount"] as? Int == 5 && json["syncFormat"] as? Int == 1)

        let row = try RowPayloadCoders.makeDecoder().decode(DayRowPayload.self, from: data)
        let again = try RowPayloadCoders.makeEncoder().encode(row)
        #expect(again == data, "the row round-trips")
        #expect(try RowPayloadCoders.makeDecoder().decode(FernletDay.self, from: data).bottleCount == 5,
                "an older build reads a plain day")
    }

    /// A count without the two later fields, and one no person could have tapped, still read.
    @Test func aSparseOrDamagedCountStillReads() throws {
        let sparse = Data(#"{"a":2,"t":5,"d":"A","c":1}"#.utf8)
        let count = try JSONDecoder().decode(DayWaterCount.self, from: sparse)
        #expect(count == DayWaterCount(adds: 2, base: DayWaterBase(at: 5, by: "A", count: 1), seen: 3,
                                        marks: [DayWaterMark(at: 5, adds: 2)]))

        var phone = Device("phone")
        let huge = DayWaterCount(adds: .max, base: .none, seen: 1, marks: [])
        let row = DayRowPayload(day: FernletDay(date: Self.key, bottleCount: .max),
                                stamps: ["water": DayElementStamp(at: 1, by: "phone")], water: huge)
        phone.rows["phone"] = Row(updatedAt: 1, data: try RowPayloadCoders.makeEncoder().encode(row))
        phone.rows["other"] = phone.rows["phone"]
        #expect(try totals(phone).first ?? 0 > 0)
        phone.reload()
        try phone.tap(1, at: 5)
    }

    /// The marks a row keeps are bounded, and folding the oldest ones adds nothing twice.
    @Test func theMarksAreBounded() throws {
        var phone = Device("phone")
        for tap in 1...60 { try phone.tap(1, at: Double(tap)) }
        let count = try #require(try phone.ownRow()?.water)
        #expect(count.adds == 60 && count.marks.count == DayWaterCount.maxMarks)
        func after(_ seconds: Double) -> Int {
            count.counted(on: DayWaterBase(at: Self.start + seconds, by: "old", count: 0))
        }
        #expect(after(0) == 60, "a total from before all of them")
        #expect(after(50.5) == 10 && after(60) == 0)
        #expect(after(2) <= 58)
    }

    // MARK: - Any order

    /// Three devices tap, save, reload and exchange at random. Whatever happened, they end with the
    /// same total; that total is every tap (only plus taps here); and neither the order of the rows nor
    /// a save of a copy nobody touched changes it.
    @Test(arguments: 1...40) func randomTapsAlwaysAddUp(_ seed: UInt64) throws {
        var random = SeededRandom(seed: seed)
        var devices = [Device("A"), Device("B"), Device("C")]
        var tapped = 0
        for step in 1...60 {
            let who = random.below(3), other = (who + 1 + random.below(2)) % 3
            switch random.below(4) {
            case 0:
                let count = 1 + random.below(2)
                tapped += count
                try devices[who].tap(count, at: Double(step), reloading: random.below(2) == 0)
            case 1: devices[who].receive(devices[other])
            case 2: devices[who].reload()
            default:
                let before = try totals(devices[who])
                devices[who].log("Meal \(step)")
                try devices[who].save(at: Double(step))
                #expect(try totals(devices[who]) == before, "a save without a tap moved the water")
            }
        }
        for who in 0..<3 { for other in 0..<3 where who != other { devices[who].receive(devices[other]) } }
        #expect(try totals(devices[0], devices[1], devices[2]) == [tapped, tapped, tapped])
        let views = try devices[0].views()
        for rotation in 0..<views.count {
            let turned = Array(views[rotation...] + views[..<rotation])
            #expect(DayWater.merge(turned) == DayWater.merge(Array(views.reversed())))
        }
    }

    // MARK: - Fixtures

    /// One device's stored row: its date and its payload.
    private struct Row {
        var updatedAt: Double
        var data: Data
    }

    /// One device: the rows it has received (its own included, keyed by device) and the copy of the day
    /// its app holds in memory.
    private struct Device {
        let name: String
        var rows: [String: Row]
        var copy = FernletDay(date: DayRowWaterTests.key)

        init(_ name: String, rows: [String: Row] = [:]) {
            self.name = name
            self.rows = rows
        }

        func views() throws -> [DayRowView] {
            try rows.sorted { $0.key < $1.key }.map { key, row in
                let payload = try RowPayloadCoders.makeDecoder().decode(DayRowPayload.self, from: row.data)
                let updatedAt = Date(timeIntervalSince1970: row.updatedAt)
                return payload.format == 0
                    ? DayRowView.legacy(day: payload.day, updatedAt: updatedAt, tiebreak: key)
                    : DayRowView.stamped(payload: payload, updatedAt: updatedAt, tiebreak: key)
            }
        }

        func merged() throws -> DayMerge? {
            DayRowMerge.merge(date: DayRowWaterTests.key, rows: try views())
        }

        func ownRow() throws -> DayRowPayload? {
            try rows[name].map { try RowPayloadCoders.makeDecoder().decode(DayRowPayload.self, from: $0.data) }
        }

        /// The app reads the day again.
        mutating func reload() {
            copy = (try? merged())?.day ?? FernletDay(date: DayRowWaterTests.key)
        }

        mutating func log(_ meal: String) {
            copy.meals.append(Meal(name: meal, mealType: .lunch, macros: Macros(protein: 1, carbs: 1, fat: 1),
                                   quality: .good, confidence: "high", note: "", source: "manual"))
        }

        /// `count` taps on this device's copy (read again first unless it is meant to be stale), saved.
        mutating func tap(_ count: Int, at seconds: Double, reloading: Bool = true) throws {
            if reloading { reload() }
            copy.bottleCount = max(0, copy.bottleCount + count)
            try save(at: seconds)
        }

        /// Saves the copy as `DayRecordRepository.upsert` does.
        mutating func save(at seconds: Double) throws {
            let now = DayRowWaterTests.start + seconds
            let own = try ownRow().map {
                DayRowView.stamped(payload: $0, updatedAt: Date(timeIntervalSince1970: rows[name]?.updatedAt ?? 0), tiebreak: name)
            }
            let payload = try DayRowMerge.ownRow(incoming: copy, own: own, merged: try merged(), deviceKey: name, now: now)
            guard !payload.stamps.isEmpty || own != nil else { return }
            let data = try RowPayloadCoders.makeEncoder().encode(payload)
            guard data != rows[name]?.data else { return }
            rows[name] = Row(updatedAt: now, data: data)
        }

        /// Takes the rows of `other` that are newer than the ones held, as iCloud brings them.
        mutating func receive(_ other: Device) {
            for (key, row) in other.rows where key != name && row.updatedAt > (rows[key]?.updatedAt ?? 0) {
                rows[key] = row
            }
        }

        /// An older build on this device writes the day's whole total.
        mutating func oldBuild(_ total: Int, at seconds: Double) throws {
            let now = DayRowWaterTests.start + seconds
            let stamp = DayElementStamp(at: now, by: name, removed: total == 0)
            let payload = DayRowPayload(day: FernletDay(date: DayRowWaterTests.key, bottleCount: total), stamps: ["water": stamp])
            rows[name] = Row(updatedAt: now, data: try RowPayloadCoders.makeEncoder().encode(payload))
        }

        /// An older build on this device saves a day whose water it only read from `device`'s row.
        mutating func oldBuildCopiesWater(of device: String, at seconds: Double) {
            let decoder = RowPayloadCoders.makeDecoder()
            guard let row = rows[device], var payload = try? decoder.decode(DayRowPayload.self, from: row.data) else { return }
            payload.water = nil
            guard let data = try? RowPayloadCoders.makeEncoder().encode(payload) else { return }
            rows[name] = Row(updatedAt: DayRowWaterTests.start + seconds, data: data)
        }

        /// What an older build reads: the plain total of the newest water stamp.
        func oldBuildTotal() throws -> Int {
            let entries = try views().compactMap { view in view.stamps["water"].map { ($0, view.day.bottleCount) } }
            guard let newest = entries.max(by: { $1.0.beats($0.0) }) else { return 0 }
            return newest.0.removed ? 0 : newest.1
        }
    }

    /// Both devices have each other's rows.
    private func exchange(_ left: inout Device, _ right: inout Device) throws {
        left.receive(right)
        right.receive(left)
    }

    /// The total each device reads.
    private func totals(_ devices: Device...) throws -> [Int] {
        try devices.map { try $0.merged()?.day.bottleCount ?? 0 }
    }

    /// A repeatable source of choices.
    private struct SeededRandom {
        private var state: UInt64

        init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }

        mutating func below(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
    }
}
