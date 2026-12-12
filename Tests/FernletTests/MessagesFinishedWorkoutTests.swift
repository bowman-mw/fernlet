//
//  MessagesFinishedWorkoutTests.swift
//  FernletTests
//
//  Finished workouts in Fernlet's iMessage app (owner's picks, 2026-12-12): the last two weeks, listed
//  with their day and sent without it, never with weights there; planned workouts keep their notes and
//  lose their weights; and the one workout card the iMessage app and Move both send.
//

import Foundation
import Messages
import Testing
import FernletDomainModel
import FernletExchange
import FernletFoundation
@testable import Fernlet

@MainActor
struct MessagesFinishedWorkoutTests {

    // MARK: What the app publishes

    /// Today and the 13 days before, newest first, ahead of the planned ones, each with its readable
    /// lines. A run and a workout from the 14th day back are not there.
    @Test func thePublisherListsTheLastTwoWeeksNewestFirst() throws {
        let store = makeTestStore()
        let today = FernletDate.dayKey(for: Date())
        try Self.log("Two weeks ago", daysAgo: 14, in: store)
        try Self.log("Oldest", daysAgo: 13, in: store)
        try Self.log("Yesterday", daysAgo: 1, in: store)
        try Self.log("Morning", daysAgo: 0, at: 100, in: store)
        try Self.log("Evening", daysAgo: 0, at: 200, in: store)
        try Self.log("A run", daysAgo: 0, exercises: "easy laps", in: store)
        store.planWorkout(Self.planned(), date: today)

        let catalog = try Self.published(from: store)
        #expect(catalog.workouts.map(\.card.title) == ["Evening", "Morning", "Yesterday", "Oldest", "Leg day"])
        #expect(catalog.workouts.map(\.isFinished) == [true, true, true, true, false])
        #expect(catalog.workouts.first?.dayKey == today)
        #expect(catalog.workouts.first?.packet.sharedWorkout?.lines == ["Bench press - 3 x 8"])
    }

    /// No weight, note or day reaches a finished entry's packet or card, whatever the sheet's switch says.
    @Test func aPublishedFinishedWorkoutHoldsNoWeightNoteOrDay() throws {
        let store = makeTestStore()
        store.settings.workoutShareIncludesWeights = true
        try Self.log("Push day", daysAgo: 2, in: store)
        let entry = try #require(try Self.published(from: store).workouts.first)
        #expect(entry.isFinished && entry.scheduledStartDayKey == nil)
        #expect(!entry.packet.includesWeights && !entry.packet.includesNotes)
        let sent = try FinishedWorkoutShareTests.words(in: entry.packet)
            + String(decoding: try JSONEncoder().encode(entry.card), as: UTF8.self)
        for secret in ["185", "tight", entry.dayKey, "band stuff"] {
            #expect(!sent.contains(secret), "\(secret) is in what would be sent")
        }
    }

    /// A line in the person's own words stays out of the list, which says that one did and never which.
    @Test func theListSaysWhenLinesAreLeftOut() throws {
        let store = makeTestStore()
        try Self.log("Push day", daysAgo: 0, in: store)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("messages-left-out-\(UUID().uuidString)", isDirectory: true)
        let publisher = FernletMessagesCatalogPublisher(directory: directory)
        let file = FernletMessagesCatalogFileStore(directory: directory)
        let today = FernletDate.dayKey(for: Date())
        var workout = try #require(store.loadDay(for: today).workouts.first)
        for (extra, isLeftOut) in [("", false), ("\nEasy walk - 20 min, left knee sore", true)] {
            workout.exercises = "Bench press - 3 x 8" + extra
            #expect(store.updateWorkout(workout, date: today))
            #expect(publisher.publish(from: store))
            let catalog = try #require(try file.read())
            #expect(catalog.workouts.first?.leavesLinesOut == isLeftOut)
            #expect(!String(decoding: try catalog.encodedData(), as: UTF8.self).contains("knee"))
        }
    }

    /// A second publish reads the workout as it is now: an edit shows, and a removed one is gone.
    @Test func aLaterPublishFollowsAnEditAndARemoval() throws {
        let store = makeTestStore()
        let today = FernletDate.dayKey(for: Date())
        try Self.log("Push day", daysAgo: 0, in: store)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("messages-finished-\(UUID().uuidString)", isDirectory: true)
        let publisher = FernletMessagesCatalogPublisher(directory: directory)
        let file = FernletMessagesCatalogFileStore(directory: directory)
        #expect(publisher.publish(from: store))
        #expect(try file.read()?.workouts.map(\.card.title) == ["Push day"])

        var workout = try #require(store.loadDay(for: today).workouts.first)
        workout.exercises = "Overhead press - 4 x 6"
        #expect(store.updateWorkout(workout, date: today))
        #expect(publisher.publish(from: store))
        #expect(try file.read()?.workouts.first?.packet.sharedWorkout?.lines == ["Overhead press - 4 x 6"])

        #expect(store.removeWorkout(id: workout.id, date: today))
        #expect(publisher.publish(from: store))
        #expect(try file.read()?.workouts.isEmpty == true)
    }

    /// Thirty finished at most, so the planned workouts keep their room.
    @Test func finishedWorkoutsAreBounded() throws {
        let store = makeTestStore()
        for index in 0...FernletMessagesCatalogLimits.maxFinishedWorkouts {
            try Self.log("Workout \(index)", daysAgo: index % 3, at: Double(index), in: store)
        }
        store.planWorkout(Self.planned(), date: FernletDate.dayKey(for: Date()))
        let workouts = try Self.published(from: store).workouts
        #expect(workouts.filter(\.isFinished).count == FernletMessagesCatalogLimits.maxFinishedWorkouts)
        #expect(workouts.filter { !$0.isFinished }.map(\.card.title) == ["Leg day"])
    }

    /// A planned workout keeps its notes and its day, and loses the weight written in its line.
    @Test func aPlannedWorkoutKeepsItsNotesAndLosesItsWeights() throws {
        let store = makeTestStore()
        let today = FernletDate.dayKey(for: Date())
        store.planWorkout(Self.planned(), date: today)
        let entry = try #require(try Self.published(from: store).workouts.first)
        #expect(entry.packet.includesNotes && !entry.isFinished)
        #expect(entry.scheduledStartDayKey == today)
        #expect(entry.packet.sharedWorkout?.notes == "go easy on the knee")
        #expect(entry.packet.sharedWorkout?.lines == ["Squat - 5 x 5"])
        #expect(try !FinishedWorkoutShareTests.words(in: entry.packet).contains("225"))
    }

    // MARK: What an entry refuses

    @Test func anEntryRefusesWeightsAndAFinishedOneRefusesNotesOrADay() throws {
        let share = try #require(FinishedWorkoutShare(FinishedWorkoutShareTests.pushDay()))
        let weighted = try share.packet(including: share.readableIDs, includesWeights: true)
        let dated = try WorkoutPlanExchangePacket(plan: ExchangeWorkoutPlanBuilder.oneDayPlan(
            from: Self.planned(notes: ""), dayKey: Self.dayKey))
        var noted = try share.packet(including: share.readableIDs, includesWeights: false).plan
        noted.days[0].sessions[0].notes = "tight"
        let trainer = try ExchangeMessageEnvelopeV2Tests.goldenWorkoutPacket()

        for packet in [weighted, dated, try WorkoutPlanExchangePacket(plan: noted), trainer] {
            #expect(throws: ExchangePacketError.invalidPayload) {
                try FernletMessagesWorkoutCatalogEntry(dayKey: Self.dayKey, packet: packet, isFinished: true)
            }
        }
        #expect(throws: ExchangePacketError.invalidPayload, "nor does a planned one carry weights") {
            try FernletMessagesWorkoutCatalogEntry(dayKey: Self.dayKey, packet: weighted)
        }
    }

    /// The rules hold when a catalog is read, not only when it is made: a planned entry marked finished
    /// in the file still has its day on its card, and is refused.
    @Test func anEditedCatalogIsRefused() throws {
        let plannedPacket = try WorkoutPlanExchangePacket(plan: ExchangeWorkoutPlanBuilder.oneDayPlan(
            from: Self.planned(), dayKey: Self.dayKey))
        let data = try FernletMessagesCatalog(
            recipes: [], workouts: [FernletMessagesWorkoutCatalogEntry(dayKey: Self.dayKey, packet: plannedPacket)]
        ).encodedData()
        let edited = try Self.editingFirstWorkout(of: data) { $0["finished"] = true }
        #expect(throws: ExchangePacketError.invalidPayload) { try FernletMessagesCatalog.decode(edited) }
    }

    /// A catalog an earlier build wrote has no finished key: it reads, as planned workouts, and this
    /// build still writes none for them.
    @Test func aCatalogWithoutTheNewKeyStillReads() throws {
        let packet = try WorkoutPlanExchangePacket(plan: ExchangeWorkoutPlanBuilder.oneDayPlan(
            from: Self.planned(), dayKey: Self.dayKey))
        let data = try FernletMessagesCatalog(
            recipes: [], workouts: [FernletMessagesWorkoutCatalogEntry(dayKey: Self.dayKey, packet: packet)]
        ).encodedData()
        #expect(!String(decoding: data, as: UTF8.self).contains("\"finished\""))
        let read = try #require(try FernletMessagesCatalog.decode(data).workouts.first)
        #expect(!read.isFinished && read.scheduledStartDayKey == Self.dayKey)
    }

    /// A finished entry comes back from the file as it went in, its day for the list included.
    @Test func aFinishedEntryRoundTrips() throws {
        let entry = try Self.finishedEntry()
        let catalog = try FernletMessagesCatalog(recipes: [], workouts: [entry])
        #expect(try FernletMessagesCatalog.decode(catalog.encodedData()).workouts == [entry])
    }

    // MARK: The list

    /// Four in the compact panel, some of each kind, and the picked one always among them.
    @Test func theCompactPanelShowsSomeOfEachAndThePickedOne() throws {
        let finished = try (0..<5).map { _ in try Self.finishedEntry() }
        let planned = try (0..<5).map { _ in try Self.plannedEntry() }
        let both = try FernletMessagesCatalog(recipes: [], workouts: finished + planned)
        #expect(FernletMessagesWorkoutPicker.compactEntries(in: both) == Array(finished.prefix(2) + planned.prefix(2)))
        #expect(FernletMessagesWorkoutPicker.compactEntries(in: both, selected: finished[4].selection)
                == [finished[0], finished[4], planned[0], planned[1]])
        let one = try FernletMessagesCatalog(recipes: [], workouts: finished + [planned[0]])
        #expect(FernletMessagesWorkoutPicker.compactEntries(in: one) == Array(finished.prefix(3)) + [planned[0]])
        let none = try FernletMessagesCatalog(recipes: [], workouts: planned)
        #expect(FernletMessagesWorkoutPicker.compactEntries(in: none) == Array(planned.prefix(4)))
    }

    /// Two entries that shared an id would still be picked apart.
    @Test func aPickIsOneEntryEvenIfAnIDRepeats() throws {
        let share = try #require(FinishedWorkoutShare(FinishedWorkoutShareTests.pushDay()))
        let packet = try share.packet(including: share.readableIDs, includesWeights: false)
        let finished = try FernletMessagesWorkoutCatalogEntry(dayKey: Self.dayKey, packet: packet, isFinished: true)
        let planned = try FernletMessagesWorkoutCatalogEntry(dayKey: Self.dayKey, packet: packet)
        #expect(finished.packet.originContentID == planned.packet.originContentID)
        #expect(finished.selection != planned.selection)
    }

    /// "Yesterday", "Today" and "Tomorrow", then the month and day, in the reader's language.
    @Test func theListSaysTheDayInWords() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let now = Date(timeIntervalSince1970: 1_797_000_000) // 2026-12-11
        func label(_ key: String, _ language: String) -> String {
            FernletMessagesWorkoutDay.label(for: key, now: now, timeZone: utc, locale: Locale(identifier: language))
        }
        #expect(label("2026-12-10", "en_US") == "Yesterday")
        #expect(label("2026-12-11", "en_US") == "Today")
        #expect(label("2026-12-12", "en_US") == "Tomorrow")
        #expect(label("2026-12-08", "en_US") == "Dec 8")
        #expect(label("2026-12-10", "es_ES") == "Ayer")
        #expect(label("2026-12-08", "es_ES") == "8 dic")
        #expect(label("not a day", "en_US") == "not a day")
    }

    // MARK: The card

    /// A finished workout's card says its exercises, and that weights go only when they do. It has no
    /// day in its words, its envelope or its packet.
    @Test func aFinishedCardSaysItsExercisesAndNoDay() throws {
        let share = try #require(FinishedWorkoutShare(FinishedWorkoutShareTests.pushDay()))
        for includesWeights in [false, true] {
            let packet = try share.packet(including: share.readableIDs, includesWeights: includesWeights)
            let message = try FernletMessagesCard.workoutMessage(for: packet, scheduledStartDayKey: nil)
            let layout = try #require(message.layout as? MSMessageTemplateLayout)
            let count = FernletMessagesCardCopy.exerciseCount(2)
            #expect(layout.caption == "Push day")
            #expect(layout.subcaption == (includesWeights ? FernletMessagesCardCopy.workoutSubtitleWithWeights(summary: count) : count))
            let words = [layout.caption, layout.subcaption, layout.trailingCaption, layout.trailingSubcaption, message.summaryText]
            #expect(!words.compactMap { $0 }.contains { $0.contains("2026") || $0.contains("185") })

            let envelope = try ExchangeMessageEnvelope.decode(messageURL: #require(message.url))
            #expect(envelope.scheduledStartDayKey == nil && envelope.card.scheduledStartDayKey == nil)
            guard case .workoutPlan(let received) = try envelope.validatedPayload() else {
                Issue.record("The card did not open as a workout.")
                return
            }
            #expect(received == packet)
            #expect(try !FinishedWorkoutShareTests.words(in: received).contains("2026"))
        }
    }

    /// A planned workout's card keeps its day, its count and "Notes included".
    @Test func aPlannedCardKeepsItsText() throws {
        let entry = try Self.plannedEntry()
        let message = try FernletMessagesCard.workoutMessage(for: entry.packet, scheduledStartDayKey: entry.scheduledStartDayKey)
        let layout = try #require(message.layout as? MSMessageTemplateLayout)
        #expect(layout.subcaption == FernletMessagesCardCopy.workoutSubtitleWithNotes(
            summary: "\(Self.dayKey) · \(FernletMessagesCardCopy.workoutCount(1))"))
        #expect(try ExchangeMessageEnvelope.decode(messageURL: #require(message.url)).scheduledStartDayKey == Self.dayKey)
    }

    /// A trainer's plan, which is not one workout's lines, still counts its workouts.
    @Test func aTrainersPlanCountsItsWorkouts() throws {
        let packet = try ExchangeMessageEnvelopeV2Tests.goldenWorkoutPacket()
        let card = try ExchangeCardMetadata.workoutPlan(from: packet)
        #expect(FernletMessagesCard.workoutContents(of: packet, card: card) == FernletMessagesCardCopy.workoutCount(1))
    }

    // MARK: Fixtures

    private static let dayKey = "2026-10-18"

    /// Logs a workout with a weight, a note and a line of the person's own, `daysAgo` days back.
    private static func log(
        _ name: String, daysAgo: Int, at seconds: Double = 0,
        exercises: String = "Bench press - 3 x 8 @ 185 lb\nband stuff till shoulder felt ok", in store: FernletStore
    ) throws {
        let key = try #require(FernletStore.dayKey(startingOn: FernletDate.dayKey(for: Date()), offsetBy: -daysAgo))
        let start = try #require(FernletDate.date(fromDayKey: key))
        store.addWorkout(Workout(name: name, type: .upper, exercises: exercises, rpe: nil, notes: "a bit tight",
                                 duration: nil, intensity: .moderate, completedAt: start.addingTimeInterval(seconds)), date: key)
    }

    private static func planned(notes: String = "go easy on the knee") -> PlannedWorkout {
        PlannedWorkout(name: "Leg day", split: .lower, source: .user, exercises: "Squat - 5 x 5 @ 225 lb",
                       notes: notes, duration: 40)
    }

    private static func plannedEntry() throws -> FernletMessagesWorkoutCatalogEntry {
        try FernletMessagesWorkoutCatalogEntry(dayKey: dayKey, packet: WorkoutPlanExchangePacket(
            plan: ExchangeWorkoutPlanBuilder.oneDayPlan(from: planned(), dayKey: dayKey)))
    }

    private static func finishedEntry() throws -> FernletMessagesWorkoutCatalogEntry {
        let share = try #require(FinishedWorkoutShare(FinishedWorkoutShareTests.pushDay()))
        return try FernletMessagesWorkoutCatalogEntry(
            dayKey: dayKey, packet: share.packet(including: share.readableIDs, includesWeights: false), isFinished: true)
    }

    /// What the app writes for `store`, read back as the iMessage app reads it.
    private static func published(from store: FernletStore) throws -> FernletMessagesCatalog {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("messages-finished-\(UUID().uuidString)", isDirectory: true)
        #expect(FernletMessagesCatalogPublisher(directory: directory).publish(from: store))
        return try #require(try FernletMessagesCatalogFileStore(directory: directory).read())
    }

    /// `data`, a catalog, with its first workout changed by `edit`.
    private static func editingFirstWorkout(of data: Data, _ edit: (inout [String: Any]) -> Void) throws -> Data {
        var catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var workouts = try #require(catalog["workouts"] as? [[String: Any]])
        edit(&workouts[0])
        catalog["workouts"] = workouts
        return try JSONSerialization.data(withJSONObject: catalog)
    }
}
