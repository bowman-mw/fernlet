// DayRowMergeTests.swift
// FernletTests
//
// G9-1 (Docs/G9-Data-Integrity-Recovery-Plan-2026-11-15.md, Part 1): two devices over one store, each
// writing its own `DayRecord` row per day. Each test plays the phone ("A") and the iPad ("B") with two
// `DayRecordRepository`s over ONE in-memory controller, which is what CloudKit makes of two devices
// once their rows have synced.

import Testing
import CoreData
import Foundation
@testable import CloudKitSync
import FernletDomainModel
import FernletPersistence
import FernletFoundation

@MainActor
@Suite(.serialized)
struct DayRowMergeTests {
    private let key = "2026-11-15"
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func bothDevicesLoggingTheSameDayKeepBothEntries() throws {
        let (a, b, context) = devices()
        let breakfast = makeMeal("Breakfast"), lunch = makeMeal("Lunch")
        #expect(a.upsert([write(FernletDay(date: key, meals: [breakfast]), at: 0)]))
        #expect(b.upsert([write(FernletDay(date: key, meals: [lunch]), at: 10)]))
        let day = try #require(a.loadAll()[key])
        #expect(Set(day.meals.map(\.id)) == [breakfast.id, lunch.id])
        #expect(rowCount(context) == 2, "each device writes its own row")
    }

    @Test func aDeletionIsNotUndoneByTheOtherDevicesCopy() throws {
        let (a, b, _) = devices()
        let toast = makeMeal("Toast"), soup = makeMeal("Soup")
        #expect(a.upsert([write(FernletDay(date: key, meals: [toast]), at: 0)]))
        var onB = try #require(b.loadAll()[key])
        onB.meals.append(soup)
        #expect(b.upsert([write(onB, at: 10)]))
        var onA = try #require(a.loadAll()[key])
        onA.meals.removeAll { $0.id == toast.id }
        #expect(a.upsert([write(onA, at: 20)]))
        #expect(try #require(a.loadAll()[key]).meals.map(\.id) == [soup.id])
        // B re-saves its stale copy (still holding the toast, unchanged): the deletion stands.
        #expect(b.upsert([write(onB, at: 30)]))
        #expect(try #require(b.loadAll()[key]).meals.map(\.id) == [soup.id])
    }

    @Test func aStaleCopyNeverDeletesWhatItNeverSaw() throws {
        let (a, b, _) = devices()
        let toast = makeMeal("Toast"), soup = makeMeal("Soup")
        #expect(a.upsert([write(FernletDay(date: key, meals: [toast]), at: 0)]))
        let staleOnA = try #require(a.loadAll()[key])
        var onB = try #require(b.loadAll()[key])
        onB.meals.append(soup)
        #expect(b.upsert([write(onB, at: 10)]))
        #expect(a.upsert([write(staleOnA, at: 20)]))
        #expect(Set(try #require(a.loadAll()[key]).meals.map(\.id)) == [toast.id, soup.id])
    }

    @Test func anEmptiedDayStaysEmptyAndKeepsItsRow() throws {
        let (a, b, context) = devices()
        let toast = makeMeal("Toast")
        #expect(a.upsert([write(FernletDay(date: key, meals: [toast], bottleCount: 2), at: 0)]))
        let onB = try #require(b.loadAll()[key])
        #expect(b.upsert([write(onB, at: 10)]))
        var onA = try #require(a.loadAll()[key])
        onA.meals = []
        onA.bottleCount = 0
        #expect(a.upsert([write(onA, at: 20)]))
        #expect(a.loadAll()[key] == nil, "an emptied day reads absent")
        #expect(rowCount(context) == 2, "the emptied day's row holds its tombstones")
        #expect(b.upsert([write(onB, at: 30)]))
        #expect(b.loadAll()[key] == nil, "the other device's stale copy brought the day back")
    }

    @Test func aLaterEditBeatsAStaleResave() throws {
        let (a, b, _) = devices()
        var toast = makeMeal("Toast")
        #expect(a.upsert([write(FernletDay(date: key, meals: [toast]), at: 0)]))
        let staleOnA = try #require(a.loadAll()[key])
        toast.name = "Toast with jam"
        var onB = try #require(b.loadAll()[key])
        onB.meals = [toast]
        #expect(b.upsert([write(onB, at: 10)]))
        #expect(a.upsert([write(staleOnA, at: 20)]))
        #expect(try #require(a.loadAll()[key]).meals.map(\.name) == ["Toast with jam"])
    }

    @Test func anEditWinsEvenWhenThisDevicesClockIsBehind() throws {
        let (a, b, _) = devices()
        var toast = makeMeal("Toast")
        #expect(b.upsert([write(FernletDay(date: key, meals: [toast]), at: 100)]))
        var onA = try #require(a.loadAll()[key])
        toast.name = "Rye toast"
        onA.meals = [toast]
        #expect(a.upsert([write(onA, at: 0)]), "A's clock reads earlier than B's stamp")
        #expect(try #require(b.loadAll()[key]).meals.map(\.name) == ["Rye toast"])
    }

    @Test func aDayWithNothingToRecordWritesNoRow() {
        let (a, _, context) = devices()
        #expect(a.upsert([write(FernletDay(date: key), at: 0)]))
        #expect(rowCount(context) == 0)
    }

    @Test func anUnchangedResaveDoesNotRewriteTheRow() throws {
        let (a, _, context) = devices()
        #expect(a.upsert([write(FernletDay(date: key, bottleCount: 3), at: 0)]))
        let before = try #require(rawRecords(context).first?.value(forKey: "payloadData") as? Data)
        let loaded = try #require(a.loadAll()[key])
        #expect(a.upsert([write(loaded, at: 50)]))
        #expect(rawRecords(context).first?.value(forKey: "payloadData") as? Data == before)
    }

    @Test func aLegacyRowsEntryCanBeDeleted() throws {
        let (a, _, context) = devices()
        let toast = makeMeal("Toast"), soup = makeMeal("Soup")
        insertLegacyRow(FernletDay(date: key, meals: [toast, soup]), updatedAt: t0, in: context)
        try context.save()
        var onA = try #require(a.loadAll()[key])
        onA.meals.removeAll { $0.id == toast.id }
        #expect(a.upsert([write(onA, at: 20)]))
        #expect(try #require(a.loadAll()[key]).meals.map(\.id) == [soup.id])
        #expect(rowCount(context) == 2, "the legacy row is left in place")
    }

    @Test func aNewerFormatOwnRowIsLeftAlone() throws {
        let (a, _, context) = devices()
        let record = NSEntityDescription.insertNewObject(forEntityName: "DayRecord", into: context)
        let newer = Data(#"{"date":"\#(key)","bottleCount":4,"syncFormat":2,"syncStamps":{}}"#.utf8)
        record.setValue(key, forKey: "dateKey")
        record.setValue("A", forKey: "deviceKey")
        record.setValue(newer, forKey: "payloadData")
        record.setValue(t0, forKey: "updatedAt")
        try context.save()
        #expect(try #require(a.loadAll()[key]).bottleCount == 4, "a newer-format row still reads as legacy")
        #expect(a.upsert([write(FernletDay(date: key, bottleCount: 9), at: 20)]))
        #expect(record.value(forKey: "payloadData") as? Data == newer, "a newer-format row was rewritten")
    }

    @Test func theRowPayloadStillDecodesAsAPlainDay() throws {
        // An un-updated build decodes the row as a bare `FernletDay` and ignores the sync keys.
        var day = FernletDay(date: key, bottleCount: 2)
        day.loadedSync = LoadedDaySync(
            day: day, elements: ["water": LoadedSyncElement(at: 1, by: "A")],
            water: LoadedWaterTotal(total: 2, newest: LoadedSyncElement(at: 1, by: "A"))
        )
        #expect(day.loadedSyncKeys == ["water"])
        let payload = DayRowPayload(day: day, stamps: ["water": DayElementStamp(at: 1, by: "A")])
        let data = try RowPayloadCoders.makeEncoder().encode(payload)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("syncFormat") && json.contains("syncStamps"))
        #expect(!json.contains("loadedSync") && !json.contains("isDecodedCopy"),
                "in-memory bookkeeping reached a synced row")
        let plain = try RowPayloadCoders.makeDecoder().decode(FernletDay.self, from: data)
        #expect(plain.bottleCount == 2)
        let round = try RowPayloadCoders.makeDecoder().decode(DayRowPayload.self, from: data)
        #expect(round.format == DayRowPayload.currentFormat)
        #expect(round.stamps["water"] == DayElementStamp(at: 1, by: "A"))
    }

    @Test func deleteAllForgetsThisInstallsDeviceKey() throws {
        let controller = PersistenceController(inMemory: true)
        let repo = DayRecordRepository(controller: controller)
        #expect(repo.upsert([write(FernletDay(date: key, bottleCount: 1), at: 0)]))
        let first = try #require(rawRecords(controller.container.viewContext).first?.value(forKey: "deviceKey") as? String)
        #expect(controller.localDefaults.data(forKey: "fernlet.sync.dayRowDeviceKey") == Data(first.utf8))
        #expect(repo.deleteAll())
        #expect(controller.localDefaults.data(forKey: "fernlet.sync.dayRowDeviceKey") == nil)
        #expect(repo.upsert([write(FernletDay(date: key, bottleCount: 1), at: 0)]))
        let second = rawRecords(controller.container.viewContext).first?.value(forKey: "deviceKey") as? String
        #expect(second != nil && second != first, "the wipe kept the old device key")
    }

    // MARK: - A copy held in memory while the other device changed the day (2026-12-03)

    /// B holds a copy of the day while A changes each kind of entry, and then B logs something else:
    /// what A did stands, and B's own row holds A's version, never the stale one.
    @Test func whatTheOtherDeviceChangedStandsForEveryKindOfEntry() throws {
        let (a, b, context) = devices()
        let start = everyKind()
        #expect(a.upsert([write(start, at: 0)]))
        var onB = try #require(b.load(dateKeys: [key])[key])
        var onA = try #require(a.load(dateKeys: [key])[key])
        onA.meals[0].name = "Toast with jam"
        onA.workouts[0].notes = "Easy"
        onA.plannedWorkouts[0].notes = "Moved"
        onA.journals[0].tag = .tired
        onA.plannedMeals = [PlannedMealEntry(recipeID: start.plannedRecipeIDs[0], mealType: .dinner)]
        onA.sleep?.note = "Woke early"
        #expect(a.upsert([write(onA, at: 10)]))
        onB.hygiene.insert(.shower)
        #expect(b.upsert([write(onB, at: 20)]))

        let rows = try rawRecords(context).filter { $0.value(forKey: "deviceKey") as? String == "B" }.map { try payload(of: $0) }
        let merged = try #require(a.loadAll()[key])
        for day in [merged, try #require(rows.first).day] {
            #expect(day.meals.map(\.name) == ["Toast with jam"])
            #expect(day.workouts.map(\.notes) == ["Easy"])
            #expect(day.plannedWorkouts.map(\.notes) == ["Moved"])
            #expect(day.journals.map(\.tag) == [.tired])
            #expect(day.plannedMeals?.map(\.mealType) == [.dinner])
            #expect(day.sleep?.note == "Woke early")
            #expect(day.hygiene.contains(.shower))
        }
    }

    /// The same, A removing each kind of entry.
    @Test func whatTheOtherDeviceRemovedStaysRemovedForEveryKindOfEntry() throws {
        let (a, b, _) = devices()
        #expect(a.upsert([write(everyKind(), at: 0)]))
        var onB = try #require(b.load(dateKeys: [key])[key])
        var onA = try #require(a.load(dateKeys: [key])[key])
        onA = emptied(onA)
        #expect(a.upsert([write(onA, at: 10)]))
        onB.meals.append(makeMeal("Soup"))
        #expect(b.upsert([write(onB, at: 20)]))
        #expect(b.upsert([write(onB, at: 30)]), "and at every later save")

        let day = try #require(a.loadAll()[key])
        #expect(day.meals.map(\.name) == ["Soup"])
        #expect(day.workouts.isEmpty && day.plannedWorkouts.isEmpty && day.journals.isEmpty)
        #expect(day.plannedRecipeIDs.isEmpty && (day.plannedMeals ?? []).isEmpty)
        #expect(day.hygiene.isEmpty && day.unknownHygieneTokens.isEmpty && day.completedPersonalCareTaskIDs.isEmpty)
        #expect(day.sleep == nil)
    }

    /// A meal logged a moment ago has a finer date in memory than in its row: it must not look changed.
    @Test func aMealLoggedHereIsNotBroughtBackByThisDevicesNextSave() throws {
        let (a, b, _) = devices()
        var toast = makeMeal("Toast")
        toast.loggedAt = t0.addingTimeInterval(0.43)
        var onA = FernletDay(date: key, meals: [toast])
        #expect(a.upsert([write(onA, at: 1)]))
        var onB = try #require(b.load(dateKeys: [key])[key])
        onB.meals = []
        #expect(b.upsert([write(onB, at: 10)]))
        onA.meals.append(makeMeal("Soup"))
        #expect(a.upsert([write(onA, at: 20)]))
        #expect(try #require(a.loadAll()[key]).meals.map(\.name) == ["Soup"])
    }

    /// An edit and then the edit undone, each saved: the undo is the person's too, though it is back to
    /// what this copy was handed.
    @Test func anEditPutBackIsALaterEdit() throws {
        let (a, b, _) = devices()
        #expect(a.upsert([write(FernletDay(date: key, meals: [makeMeal("Toast")]), at: 0)]))
        var onB = try #require(b.load(dateKeys: [key])[key])
        onB.meals[0].name = "Toast with jam"
        #expect(b.upsert([write(onB, at: 10)]))
        onB.meals[0].name = "Toast"
        #expect(b.upsert([write(onB, at: 20)]))
        #expect(try #require(a.loadAll()[key]).meals.map(\.name) == ["Toast"])
    }

    /// A tick taken off and put back, each saved, though the other device had taken it off as well.
    @Test(arguments: [false, true]) func aTickPutBackStays(_ theOtherDeviceTookItOffToo: Bool) throws {
        let (a, b, _) = devices()
        #expect(a.upsert([write(FernletDay(date: key, hygiene: [.floss]), at: 0)]))
        var onB = try #require(b.load(dateKeys: [key])[key])
        if theOtherDeviceTookItOffToo {
            var onA = try #require(a.load(dateKeys: [key])[key])
            onA.hygiene = []
            #expect(a.upsert([write(onA, at: 5)]))
        }
        onB.hygiene = []
        #expect(b.upsert([write(onB, at: 10)]))
        onB.hygiene = [.floss]
        #expect(b.upsert([write(onB, at: 20)]))
        #expect(try #require(a.loadAll()[key]).hygiene == [.floss])
    }

    /// B took a tick off; A put it back later; B's next save of the same copy is not a second removal.
    @Test func aRemovalIsRecordedOnce() throws {
        let (a, b, _) = devices()
        #expect(a.upsert([write(FernletDay(date: key, hygiene: [.floss]), at: 0)]))
        var onB = try #require(b.load(dateKeys: [key])[key])
        onB.hygiene = []
        #expect(b.upsert([write(onB, at: 10)]))
        var onA = try #require(a.load(dateKeys: [key])[key])
        onA.hygiene = [.floss]
        #expect(a.upsert([write(onA, at: 20)]))
        onB.meals.append(makeMeal("Soup"))
        #expect(b.upsert([write(onB, at: 30)]))
        #expect(try #require(a.loadAll()[key]).hygiene == [.floss])
    }

    /// The same the other way round: the phone puts back what it logged first, after hearing that the
    /// iPad took it off and before saving anything else, so its own row still holds the first tick.
    @Test func aTickPutBackAfterTheOtherDeviceTookItOffStays() throws {
        let (a, b, _) = devices()
        #expect(a.upsert([write(FernletDay(date: key, hygiene: [.floss]), at: 0)]))
        var onB = try #require(b.load(dateKeys: [key])[key])
        onB.hygiene = []
        #expect(b.upsert([write(onB, at: 10)]))
        var onA = try #require(a.load(dateKeys: [key])[key])
        #expect(onA.hygiene.isEmpty)
        onA.hygiene = [.floss]
        #expect(a.upsert([write(onA, at: 20)]))
        #expect(try #require(b.loadAll()[key]).hygiene == [.floss])
        // B takes it off again; A's next save of the same copy does not put it back once more.
        var again = try #require(b.load(dateKeys: [key])[key])
        again.hygiene = []
        #expect(b.upsert([write(again, at: 30)]))
        onA.meals.append(makeMeal("Soup"))
        #expect(a.upsert([write(onA, at: 40)]))
        #expect(try #require(b.loadAll()[key]).hygiene.isEmpty)
    }

    /// The phone's row still lists a tick the iPad took off; the phone's copy was read after that, so it
    /// does not hold it. The iPad puts it back, and the phone's next save is not a removal of it.
    @Test func aCopyReadAfterARemovalDoesNotRemoveWhatCameBack() throws {
        let (a, b, _) = devices()
        #expect(a.upsert([write(FernletDay(date: key, hygiene: [.floss]), at: 0)]))
        var onB = try #require(b.load(dateKeys: [key])[key])
        onB.hygiene = []
        #expect(b.upsert([write(onB, at: 10)]))
        var onA = try #require(a.load(dateKeys: [key])[key])
        onB.hygiene = [.floss]
        #expect(b.upsert([write(onB, at: 20)]))
        onA.meals.append(makeMeal("Soup"))
        #expect(a.upsert([write(onA, at: 30)]))
        #expect(try #require(b.loadAll()[key]).hygiene == [.floss])
    }

    /// Every row is gone (a store that lost them): the copy in memory is the last one, so it is kept,
    /// and with the stamp it had, so it does not outrank a removal that turns up again.
    @Test func theLastCopyLeftIsKeptWithItsOwnStamp() throws {
        let (a, b, context) = devices()
        let toast = makeMeal("Toast")
        #expect(a.upsert([write(FernletDay(date: key, meals: [toast]), at: 0)]))
        let onB = try #require(b.load(dateKeys: [key])[key])
        #expect(a.delete(dateKeys: [key]))
        #expect(b.upsert([write(onB, at: 20)]))
        #expect(try #require(b.loadAll()[key]).meals.map(\.id) == [toast.id])
        let row = try payload(of: try #require(rawRecords(context).first))
        #expect(row.stamps["meal:\(toast.id)"] == DayElementStamp(at: t0.timeIntervalSince1970, by: "A"))
    }

    /// An emptied day is absent from the history, and a read of that one day hands out an empty copy
    /// that knows what it was handed.
    @Test func anEmptiedDayReadAloneIsAnEmptyCopy() throws {
        let (a, _, _) = devices()
        #expect(a.upsert([write(FernletDay(date: key, bottleCount: 2), at: 0)]))
        var day = try #require(a.load(dateKeys: [key])[key])
        day.bottleCount = 0
        #expect(a.upsert([write(day, at: 10)]))
        #expect(a.loadAll()[key] == nil)
        let emptied = try #require(a.load(dateKeys: [key])[key])
        #expect(!emptied.hasLoggedContent)
        #expect(emptied.loadedSync?.water.total == 0)
        #expect(a.load(dateKeys: ["2026-11-16"])["2026-11-16"] == nil, "a day with no row is absent")
    }

    @Test func anEntryIsReplacedInItsPlace() {
        var day = FernletDay(date: key, meals: [makeMeal("One"), makeMeal("Two"), makeMeal("Three")])
        var changed = day
        changed.meals[1].name = "Two again"
        DayRowMerge.replaceElement("meal:\(day.meals[1].id)", in: &day, from: changed)
        #expect(day.meals.map(\.name) == ["One", "Two again", "Three"])
        DayRowMerge.replaceElement("meal:\(day.meals[0].id)", in: &day, from: nil)
        #expect(day.meals.map(\.name) == ["Two again", "Three"])
        DayRowMerge.replaceElement("meal:\(UUID())", in: &day, from: changed)
        #expect(day.meals.map(\.name) == ["Two again", "Three"])
    }

    // MARK: - Helpers

    /// A day with one entry of every kind the merge knows but water.
    private func everyKind() -> FernletDay {
        let recipe = UUID()
        var day = FernletDay(
            date: key, meals: [makeMeal("Toast")],
            workouts: [Workout(name: "Run", type: .cardio, exercises: "", rpe: nil, notes: "", duration: 20, intensity: .moderate)],
            plannedWorkouts: [PlannedWorkout(name: "Legs", split: .legs, source: .user, notes: "", duration: 30)],
            journals: [JournalEntry(text: "", tag: .good)],
            sleep: SleepLog(hours: 7, quality: .good, note: ""), hygiene: [.floss],
            completedPersonalCareTaskIDs: ["stretch"], plannedRecipeIDs: [recipe],
            plannedMeals: [PlannedMealEntry(recipeID: recipe, mealType: .lunch)]
        )
        day.unknownHygieneTokens = ["newer-item"]
        return day
    }

    /// `day` with every entry taken out, as a person taking out each one would leave it.
    private func emptied(_ day: FernletDay) -> FernletDay {
        var day = day
        day.meals = []
        day.workouts = []
        day.plannedWorkouts = []
        day.journals = []
        day.sleep = nil
        day.hygiene = []
        day.unknownHygieneTokens = []
        day.completedPersonalCareTaskIDs = []
        day.plannedRecipeIDs = []
        day.plannedMeals = []
        return day
    }

    private func payload(of record: NSManagedObject) throws -> DayRowPayload {
        let data = try #require(record.value(forKey: "payloadData") as? Data)
        return try RowPayloadCoders.makeDecoder().decode(DayRowPayload.self, from: data)
    }

    private func devices() -> (DayRecordRepository, DayRecordRepository, NSManagedObjectContext) {
        let controller = PersistenceController(inMemory: true)
        return (DayRecordRepository(controller: controller, deviceKey: "A"),
                DayRecordRepository(controller: controller, deviceKey: "B"),
                controller.container.viewContext)
    }

    private func write(_ day: FernletDay, at seconds: TimeInterval) -> DayRecordUpsert {
        DayRecordUpsert(day: day, updatedAt: t0.addingTimeInterval(seconds))
    }

    private func rawRecords(_ context: NSManagedObjectContext) -> [NSManagedObject] {
        (try? context.fetch(NSFetchRequest<NSManagedObject>(entityName: "DayRecord"))) ?? []
    }

    private func rowCount(_ context: NSManagedObjectContext) -> Int {
        rawRecords(context).count
    }

    private func insertLegacyRow(_ day: FernletDay, updatedAt: Date, in context: NSManagedObjectContext) {
        let record = NSEntityDescription.insertNewObject(forEntityName: "DayRecord", into: context)
        record.setValue(day.date, forKey: "dateKey")
        record.setValue(try? RowPayloadCoders.makeEncoder().encode(day), forKey: "payloadData")
        record.setValue(updatedAt, forKey: "updatedAt")
    }

    private func makeMeal(_ name: String) -> Meal {
        Meal(name: name, mealType: .lunch, macros: Macros(protein: 10, carbs: 20, fat: 5), quality: .good,
             confidence: "high", note: "", source: "manual")
    }
}
