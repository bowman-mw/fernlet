// SharedRecipeReviewLifecycleTests.swift
// FernletTests
//
// How the review of a recipe shared into Fernlet ends (owner report and picks 2026-12-03): a share the
// person cancelled, saved or removed never comes back, and an open review is never lost.
//
// Reproduced before the fix: a share left the inbox only after its sheet's closing animation, so a
// kill in between kept it; each launch opened the newest waiting share, so older ones came back one
// after another; another root sheet (a widget link, a notification tap, Siri, a nearby share, the
// connection inspector) took an open review's place and its share was deleted; a share held behind a
// root sheet waited for the next foreground; a review could open in the background.

import Foundation
import Testing
import AppServices
@testable import Fernlet

/// Pins the end of a shared recipe's review: the note kept beside a share (`SharedRecipeReviewNote`),
/// which share opens by itself and which wait behind the Food page's row (`SharedRecipeReviewQueue`),
/// the order "write what was saved, then remove the share", and, read from the source, the root's
/// guards that keep another sheet from taking an open review's place.
@MainActor
struct SharedRecipeReviewLifecycleTests {
    private static func temporaryInbox() -> (SharedRecipeInbox, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SharedRecipeReviewLifecycleTests-\(UUID().uuidString)", isDirectory: true)
        return (SharedRecipeInbox(directory: directory), directory)
    }

    private static func fileNames(in directory: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
    }

    // MARK: - The note beside a share

    @Test func aNoteIsKeptBesideItsRecordAndReadBack() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let record = SharedRecipeInboxRecord(urlString: "https://a.example.com/1")
        try inbox.save(record)
        #expect(inbox.reviewNote(for: record.id) == SharedRecipeReviewNote())

        let opened = Date(timeIntervalSince1970: 1_800_000_000)
        let saved = UUID()
        let note = inbox.updateReviewNote(for: record.id) { note in
            note.openedAt = opened
            note.unfinishedReadings = 1
            note.savedDishes = [.init(id: 0, name: "Lemon gnocchi"), .init(id: 2, name: "Trout toast", isPartly: true)]
            note.savedParts = [.init(dish: 2, plannedID: 1, recipeID: saved, name: "Sauce")]
        }
        #expect(note.wasOpened && note.isAnythingSaved && !note.readingGaveOut)
        #expect(inbox.reviewNote(for: record.id) == note)
        #expect(Self.fileNames(in: directory).contains(record.id.uuidString + ".review"))
        // The note is no record: the list of waiting shares is unchanged by it.
        #expect(inbox.records().map(\.id) == [record.id])
    }

    @Test func aNoteIsNeverWrittenForAShareThatHasLeftTheInbox() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let gone = UUID()
        #expect(!inbox.setReviewNote(SharedRecipeReviewNote(openedAt: Date()), for: gone))
        inbox.updateReviewNote(for: gone) { $0.unfinishedReadings += 1 }
        #expect(Self.fileNames(in: directory).isEmpty)
        #expect(inbox.reviewNote(for: gone) == SharedRecipeReviewNote())
    }

    @Test func aNoteIsBoundedWhenReadAndWhenWritten() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let record = SharedRecipeInboxRecord(text: "caption")
        try inbox.save(record)
        let longName = String(repeating: "a", count: SharedRecipeInbox.maxNotedNameCharacters + 50)
        let note = inbox.updateReviewNote(for: record.id) { note in
            note.unfinishedReadings = 99
            note.savedDishes = (0..<(SharedRecipeInbox.maxNotedRecipes + 10)).map { .init(id: $0, name: longName) }
        }
        #expect(note.unfinishedReadings == SharedRecipeInbox.maxUnfinishedReadings)
        #expect(note.readingGaveOut)
        #expect(note.savedDishes.count == SharedRecipeInbox.maxNotedRecipes)
        #expect(note.savedDishes.allSatisfy { $0.name.count == SharedRecipeInbox.maxNotedNameCharacters })

        // A note that is not one, and one over the size limit, read as empty.
        let url = directory.appendingPathComponent(record.id.uuidString + ".review")
        try Data("not a note".utf8).write(to: url)
        #expect(inbox.reviewNote(for: record.id) == SharedRecipeReviewNote())
        try Data(count: SharedRecipeInbox.maxNoteFileBytes + 1).write(to: url)
        #expect(inbox.reviewNote(for: record.id) == SharedRecipeReviewNote())
    }

    @Test func aNoteGoesWithItsShareEveryWayAShareGoes() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        // Removed: the record, its picture and its note.
        let removed = SharedRecipeInboxRecord(text: "caption")
        try inbox.save(removed, photo: Data([0xFF, 0xD8]))
        inbox.updateReviewNote(for: removed.id) { $0.openedAt = Date() }
        #expect(inbox.remove(removed.id))
        #expect(Self.fileNames(in: directory).isEmpty)

        // Evicted by the share extension, which knows nothing of notes: the note left behind is no
        // live record's file, so the next purge removes it. A live record's note stays.
        let evicted = SharedRecipeInboxRecord(text: "old")
        let live = SharedRecipeInboxRecord(text: "new")
        try inbox.save(evicted)
        try inbox.save(live)
        inbox.updateReviewNote(for: evicted.id) { $0.openedAt = Date() }
        inbox.updateReviewNote(for: live.id) { $0.openedAt = Date() }
        try FileManager.default.removeItem(at: directory.appendingPathComponent(evicted.id.uuidString + ".json"))
        inbox.purgeExpired()
        #expect(Self.fileNames(in: directory) == [live.id.uuidString + ".json", live.id.uuidString + ".review"].sorted())

        // Expired: the note goes with the record.
        let old = SharedRecipeInboxRecord(createdAt: Date(timeIntervalSinceNow: -SharedRecipeInbox.maxAge - 60), text: "week old")
        try inbox.save(old)
        inbox.updateReviewNote(for: old.id) { $0.openedAt = Date() }
        inbox.purgeExpired()
        #expect(!Self.fileNames(in: directory).contains { $0.hasPrefix(old.id.uuidString) })

        // Delete Everything: nothing is left.
        #expect(inbox.clear())
        #expect(Self.fileNames(in: directory).isEmpty)
    }

    // MARK: - Which share opens, and which wait behind the row

    @Test func onlyAShareNeverShownOpensByItselfAndTheNewestFirst() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date()
        // Three reviews left open on other days (reproduction B), and two fresh shares.
        let left = (0..<3).map { SharedRecipeInboxRecord(createdAt: now.addingTimeInterval(Double($0) - 500), text: "left \($0)") }
        let fresh = (0..<2).map { SharedRecipeInboxRecord(createdAt: now.addingTimeInterval(Double($0) - 100), text: "fresh \($0)") }
        for record in left + fresh { try inbox.save(record) }
        for record in left { SharedRecipeReviewQueue.markOpened(record.id, in: inbox) }

        var records = inbox.records()
        var notes = inbox.reviewNotes(for: records)
        #expect(SharedRecipeReviewQueue.next(in: records, notes: notes)?.id == fresh[1].id)
        #expect(SharedRecipeReviewQueue.setAside(in: records, notes: notes, showing: nil).map(\.id) == left.reversed().map(\.id))

        // The newest fresh share is shown and decided; the other fresh one opens next; then nothing does.
        SharedRecipeReviewQueue.markOpened(fresh[1].id, in: inbox)
        SharedRecipeReviewQueue.end(fresh[1].id, in: inbox, flush: {})
        records = inbox.records()
        notes = inbox.reviewNotes(for: records)
        #expect(SharedRecipeReviewQueue.next(in: records, notes: notes)?.id == fresh[0].id)
        SharedRecipeReviewQueue.markOpened(fresh[0].id, in: inbox)
        records = inbox.records()
        notes = inbox.reviewNotes(for: records)
        #expect(SharedRecipeReviewQueue.next(in: records, notes: notes) == nil)
        // The one on screen is not counted behind the row.
        #expect(SharedRecipeReviewQueue.setAside(in: records, notes: notes, showing: fresh[0].id).count == 3)
        #expect(SharedRecipeReviewQueue.setAside(in: records, notes: notes, showing: nil).first?.id == fresh[0].id)
    }

    @Test func aShareKeepsTheFirstTimeItWasShown() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let record = SharedRecipeInboxRecord(text: "caption")
        try inbox.save(record)
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        SharedRecipeReviewQueue.markOpened(record.id, in: inbox, now: first)
        SharedRecipeReviewQueue.markOpened(record.id, in: inbox, now: first.addingTimeInterval(3_600))
        #expect(inbox.reviewNote(for: record.id).openedAt == first)
    }

    // MARK: - The end of a review

    @Test func aReviewEndsBySavingFirstThenRemovingTheShareAndCanEndTwice() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let record = SharedRecipeInboxRecord(text: "caption")
        try inbox.save(record, photos: [Data([0xFF, 0xD8]), Data([0xFF, 0xD9])])
        SharedRecipeReviewQueue.markOpened(record.id, in: inbox)

        var wasThereAtFlush: [Bool] = []
        let flush = { wasThereAtFlush.append(inbox.record(id: record.id) != nil) }
        // The decision: gone at once (reproduction A removed it only after the closing animation).
        #expect(SharedRecipeReviewQueue.end(record.id, in: inbox, flush: flush))
        #expect(wasThereAtFlush == [true], "what was saved is written while the share is still there")
        #expect(Self.fileNames(in: directory).isEmpty)
        #expect(inbox.records().isEmpty)
        // The sheet's binding and its close report the same ending: nothing changes, and it is no failure.
        #expect(SharedRecipeReviewQueue.end(record.id, in: inbox, flush: flush))
        #expect(wasThereAtFlush == [true, false])
    }

    @Test func aSheetTakenDownWithItsItemStillSetLeavesTheShare() {
        let id = UUID()
        // Something was presented in the root's place: nobody decided, the share stays.
        #expect(SharedRecipeReviewQueue.closeLeavesShare(reviewed: id, stillShowing: id))
        // The person closed it (the item is cleared), or another share is already showing.
        #expect(!SharedRecipeReviewQueue.closeLeavesShare(reviewed: id, stillShowing: nil))
        #expect(!SharedRecipeReviewQueue.closeLeavesShare(reviewed: id, stillShowing: UUID()))
    }

    @Test func aShareWhoseReadingNeverCameBackTwiceIsNotReadAgain() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let record = SharedRecipeInboxRecord(urlString: "https://a.example.com/1")
        try inbox.save(record)
        // First reading starts and the app dies; second the same.
        #expect(!inbox.updateReviewNote(for: record.id) { $0.unfinishedReadings += 1 }.readingGaveOut)
        #expect(inbox.updateReviewNote(for: record.id) { $0.unfinishedReadings += 1 }.readingGaveOut)
        // A reading that comes back sets the count back.
        #expect(!inbox.updateReviewNote(for: record.id) { $0.unfinishedReadings = 0 }.readingGaveOut)
        // The share's own source is kept for the page that asks for its text.
        let source = SharedRecipeReviewSheet.source(of: SharedRecipeInboxRecord(urlString: "https://a.example.com/1?utm_source=x"))
        #expect(source.url?.absoluteString == "https://a.example.com/1")
    }

    // MARK: - The root's guards, read from the source

    private static let rootPath = "App/Fernlet/ContentView.swift"
    private static let sheetPath = "App/Fernlet/SharedRecipeReviewSheet.swift"

    /// The body of the function or computed property that starts at `signature`, up to the next
    /// member at the same indentation.
    private static func member(_ signature: String, in source: String) throws -> String {
        let start = try #require(source.range(of: signature), "\(signature) is gone")
        let rest = source[start.upperBound...]
        let end = rest.range(of: "\n    }\n")?.upperBound ?? rest.endIndex
        return String(rest[..<end])
    }

    @Test func noOtherRootSheetTakesAnOpenReviewsPlace() throws {
        let root = try RepoRoot.source(Self.rootPath)
        // A widget link, a notification tap and Siri all open their sheet here.
        let consume = try Self.member("private func consumePendingNotificationSheet() {", in: root)
        let guardLine = try #require(consume.range(of: "guard activeSheet == nil"))
        let firstAssignment = try #require(consume.range(of: "activeSheet = ."))
        #expect(guardLine.lowerBound < firstAssignment.lowerBound)
        #expect(consume[guardLine.lowerBound..<firstAssignment.lowerBound].contains("sharedRecipeReview == nil"),
                "a pending sheet must wait while a shared-recipe review is open")
        // A nearby recipe share and the connection inspector are held back the same way.
        let nearby = try Self.member("private var pendingRecipeShareBinding: Binding<PendingProximityRecipeShare?> {", in: root)
        #expect(nearby.contains("isRecipeShareHeldBack ? nil : store.recipeShareManager.pendingRecipeShares.first"))
        #expect(nearby.contains("guard newValue == nil, !isRecipeShareHeldBack, shownWorkoutShareID == nil,"))
        let held = try Self.member("private var isRecipeShareHeldBack: Bool {", in: root)
        for review in ["activeSheet != nil", "sharedRecipeReview != nil", "messagesRecipeImport != nil", "messagesWorkoutPlanImport != nil"] {
            #expect(held.contains(review), "a nearby share could take the place of a review: \(review)")
        }
        // A nearby workout's review holds edits too: a pending sheet waits for it, and it waits for the others.
        #expect(consume[guardLine.lowerBound..<firstAssignment.lowerBound].contains("shownWorkoutShareID == nil"))
        #expect(root.contains("store: store, isHeldBack: isWorkoutShareHeldBack,"))
        let inspector = try Self.member("private var connectionInspectorBinding: Binding<Bool> {", in: root)
        #expect(inspector.contains("store.showConnectionInspector && sharedRecipeReview == nil"))
        #expect(root.contains(".sheet(isPresented: connectionInspectorBinding"))
        #expect(!root.contains(".sheet(isPresented: $store.showConnectionInspector"))
    }

    @Test func aShareHeldBehindARootSheetIsAskedForWhenThatSheetCloses() throws {
        let root = try RepoRoot.source(Self.rootPath)
        let closed = try Self.member("private func handleActiveSheetDismiss() {", in: root)
        #expect(closed.contains("presentWaitingSharedRecipe()"))
        for slot in [".sheet(isPresented: connectionInspectorBinding, onDismiss: presentWaitingSharedRecipe)",
                     ".sheet(item: pendingRecipeShareBinding, onDismiss: presentWhatWaitedBehindAReview)",
                     ".sheet(item: $adjustingLoggedMeal, onDismiss: presentWaitingSharedRecipe)"] {
            #expect(root.contains(slot), "\(slot) no longer asks for a waiting share")
        }
        // And nothing opens in the background.
        let present = try Self.member("private func presentWaitingSharedRecipe() {", in: root)
        #expect(present.contains("inBackground: SharedRecipeReviewGate.appIsInBackground"))
        // The row goes when a decoy session starts, and is counted again when it ends.
        let waiting = try Self.member("private var sharedRecipesWaiting: SharedRecipesWaiting {", in: root)
        #expect(waiting.contains("count: store.duressSessionActive ? 0 : setAsideSharedRecipeCount"))
    }

    /// Of several shares in a row, the next review opened over the last one's "Meal logged" and its
    /// Undo. It waits for the strip, whose own timer or a tap ends the wait; the Food page's row is the
    /// person asking, and opens at once.
    @Test func theNextReviewWaitsForTheLoggedStrip() throws {
        let root = try RepoRoot.source(Self.rootPath)
        let present = try Self.member("private func presentWaitingSharedRecipe() {", in: root)
        #expect(present.contains("stripUp: isLoggedStripUp"))
        #expect(root.contains("private var isLoggedStripUp: Bool { mealLogNotification != nil || toastPresenter.current != nil }"))
        // The strip's going asks again, so a share that waited for it opens.
        #expect(root.contains("mealStripUp: mealLogNotification != nil, presenter: toastPresenter, onGone: presentWaitingSharedRecipe))"))
        let row = try Self.member("private func reviewSetAsideSharedRecipe() {", in: root)
        #expect(row.contains("stripUp: false"))
        // The strip is up before the next share is asked for: the logs go first as the sheet closes.
        let sheet = try RepoRoot.source(Self.sheetPath)
        let closed = try Self.member("private func closed() {", in: sheet)
        let logs = try #require(closed.range(of: "heldLogs.release(to: onMealsLogged)"))
        let asked = try #require(closed.range(of: "onDismiss()"))
        #expect(logs.lowerBound < asked.lowerBound)
    }

    @Test func theReviewEndsAtTheDecisionNotAfterTheClosingAnimation() throws {
        let root = try RepoRoot.source(Self.rootPath)
        // The sheet's item is cleared by SwiftUI at the person's own closing: the review ends there.
        let binding = try Self.member("private var sharedRecipeReviewBinding: Binding<SharedRecipeInboxRecord?> {", in: root)
        #expect(binding.contains("if newValue == nil, let ending = sharedRecipeReview { endSharedRecipeReview(ending.id) }"))
        #expect(root.contains("sharedRecipeReviewBinding, store: store"))
        // The close is the fallback, and leaves a share nobody decided about.
        let closed = try Self.member("private func handleSharedRecipeReviewDismiss() {", in: root)
        #expect(closed.contains("SharedRecipeReviewQueue.closeLeavesShare("))
        #expect(closed.contains("presentWhatWaitedBehindAReview()"))
        let waited = try Self.member("private func presentWhatWaitedBehindAReview() {", in: root)
        for next in ["consumePendingNotificationSheet()", "consumePendingMessagesRecipeImport()", "presentWaitingSharedRecipe()"] {
            #expect(waited.contains(next))
        }

        // In the review, every page's Cancel and every flow's end go through `end()`; the one
        // `dismiss()` left is the one inside it.
        let sheet = try RepoRoot.source(Self.sheetPath)
        #expect(sheet.components(separatedBy: "dismiss()").count - 1 == 1)
        let end = try Self.member("private func end() {", in: sheet)
        let ended = try #require(end.range(of: "reviewEnded()"))
        let dismissed = try #require(end.range(of: "dismiss()"))
        #expect(ended.lowerBound < dismissed.lowerBound, "the share goes before the sheet starts to close")
        #expect(sheet.components(separatedBy: "onCancel: { end() }").count - 1 == 4)
        #expect(sheet.contains("{ _ in end() }") && sheet.contains("onFinished: { _ in end() }"))
        // Ending stops every reading, the first one too, and nothing is hung on the pages' own
        // disappearing: a page changes inside the review each time a reading starts.
        let endedBody = try Self.member("private func reviewEnded() {", in: sheet)
        #expect(endedBody.contains("readings.cancelAll()"))
        #expect(!sheet.contains(".onDisappear"))
    }
}
