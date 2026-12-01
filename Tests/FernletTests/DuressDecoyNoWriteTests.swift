// DuressDecoyNoWriteTests.swift
// FernletTests
//
// State-map gaps 1–3 (2026-11-30): the duress decoy persists NOTHING (Docs/FernletSpecificationV3.md,
// Duress PIN). Before this round a decoy journal entry was sealed into the real day, an edit re-sealed
// over the real entry and a delete removed it; a decoy worry was sealed into the real box and grew the
// real lifetime count; a decoy progress photo was saved into the real timeline.
//
// The owner's picks the tests also pin: the journal is "believably empty" (no real entry, date or
// feeling shows) while the decoy's own writes live in memory until it ends; the Worry box and the
// progress-photo strip do the same.

import CryptoKit
import Foundation
import Testing
import FernletDomainModel
import FernletFoundation
import FernletLock
import FernletPersistence
import LocalPersistence
import PrivateMediaStore
import PrivateStoreCore
import PrivateMemoryStore
#if canImport(UIKit)
import UIKit
#endif
@testable import Fernlet

// MARK: - Journal

@MainActor
@Suite(.serialized)
struct DuressDecoyJournalNoWriteTests {

    private func makeStore(_ name: String) -> (store: FernletStore, url: URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(name)-\(UUID().uuidString).json")
        let store = FernletStore(repository: LocalFernletRepository(fileURL: url),
                                 sensitiveVisibilityDefaults: uniqueSensitiveVisibilityDefaults(),
                                 photoDocumentsDirectory: uniquePhotoDirectory())
        return (store, url)
    }

    /// A real tag-only check-in from before the decoy: tag-only entries are never sealed, so the test
    /// needs no keychain to own a real entry.
    private func seedRealCheckIn(_ store: FernletStore) -> JournalEntry {
        store.logQuickMood(.bright)
        return store.day.journals.last!
    }

    private func yesterdayKey(from store: FernletStore) -> String {
        let today = FernletDate.date(fromDayKey: store.todayKey) ?? Date()
        return FernletDate.dayKey(for: Calendar.current.date(byAdding: .day, value: -1, to: today)!)
    }

    /// The core rule: a decoy entry — written, checked in, or back-dated — reaches no day record,
    /// no recent strip and no memory, and is not on disk after a save.
    @Test func decoyJournalWritesNeverReachTheRealDayOrTheDisk() {
        let (store, url) = makeStore("decoy-journal-writes")
        let real = seedRealCheckIn(store)
        let memoriesBefore = store.memories.count
        let yesterday = yesterdayKey(from: store)

        store.duressSessionActive = true
        store.addJournal(text: "A decoy entry long enough to make a memory if it were real", tag: .good)
        store.logQuickMood(.tired)
        store.addJournal(text: "Back-dated decoy entry", tag: .hard, date: yesterday)

        #expect(store.day.journals.map(\.id) == [real.id], "a decoy entry reached the real day")
        #expect(!store.previousJournals.contains { $0.text.contains("decoy") })
        #expect(store.memories.count == memoriesBefore, "a decoy entry minted a Core Memory")
        #expect(store.loadDay(for: yesterday).journals.isEmpty, "a back-dated decoy entry reached the past day")

        store.flushPendingSnapshotSave()
        let saved = LocalFernletRepository(fileURL: url).loadSnapshot(todayKey: store.todayKey)
        #expect(saved.day.journals.map(\.id) == [real.id], "a decoy entry was saved to disk")
    }

    /// "Believable empty": while the decoy is open no surface seam returns a real entry, date or
    /// feeling — only the decoy's own.
    @Test func theDecoyShowsOnlyItsOwnEntries() {
        let (store, _) = makeStore("decoy-journal-reads")
        _ = seedRealCheckIn(store)

        store.duressSessionActive = true
        #expect(store.todayJournals.isEmpty)
        #expect(store.visiblePreviousJournals.isEmpty)
        #expect(store.loadDayWithDecryptedJournals(for: store.todayKey).journals.isEmpty)
        #expect(store.journalMasked(store.day).journals.isEmpty)

        store.addJournal(text: "Only the decoy's", tag: .good)
        #expect(store.todayJournals.map(\.text) == ["Only the decoy's"])
        #expect(store.visiblePreviousJournals.map(\.text) == ["Only the decoy's"])
        #expect(store.loadDayWithDecryptedJournals(for: store.todayKey).journals.map(\.text) == ["Only the decoy's"])
    }

    /// Edit and delete in a decoy reach only the decoy's own entries: the real entry is neither
    /// re-sealed nor removed, even when its id is handed in directly.
    @Test func decoyEditAndDeleteNeverReachTheRealEntry() {
        let (store, _) = makeStore("decoy-journal-edit")
        let real = seedRealCheckIn(store)

        store.duressSessionActive = true
        store.updateJournal(real, text: "Overwritten by the decoy", tag: .hard, date: store.todayKey)
        store.deleteJournal(real, date: store.todayKey)

        let kept = store.day.journals.first { $0.id == real.id }
        #expect(kept != nil, "a decoy delete removed the real entry")
        #expect(kept?.text == "" && kept?.tag == .bright && kept?.isQuickMood == true,
                "a decoy edit changed the real entry")

        store.addJournal(text: "Decoy draft", tag: .good)
        let mine = store.todayJournals[0]
        store.updateJournal(mine, text: "Decoy edited", tag: .tired, date: store.todayKey)
        #expect(store.todayJournals.map(\.text) == ["Decoy edited"])
        store.deleteJournal(store.todayJournals[0], date: store.todayKey)
        #expect(store.todayJournals.isEmpty)
    }

    /// The mood row's one-tap rule holds inside the decoy: a second tap retags today's check-in in
    /// place rather than adding another.
    @Test func decoyQuickMoodRetagsItsOwnCheckInInPlace() {
        let (store, _) = makeStore("decoy-quick-mood")
        store.duressSessionActive = true
        store.logQuickMood(.good)
        store.logQuickMood(.tired)
        #expect(store.todayJournals.count == 1)
        #expect(store.todayJournals.first?.tag == .tired)
        #expect(store.day.journals.isEmpty)
    }

    /// Both edges drop the decoy's entries: the real passcode brings back exactly the real journal,
    /// and a second decoy starts empty.
    @Test func leavingTheDecoyDropsItsEntriesAndRestoresTheRealJournal() {
        let (store, _) = makeStore("decoy-journal-edges")
        let real = seedRealCheckIn(store)

        store.duressSessionActive = true
        store.addJournal(text: "Gone when the decoy ends", tag: .good)
        store.duressSessionActive = false
        #expect(store.todayJournals.map(\.id) == [real.id])
        #expect(store.decoyJournal.count == 0)

        store.duressSessionActive = true
        #expect(store.todayJournals.isEmpty, "a second decoy saw the first one's entries")
    }

    /// `ContentView` re-mirrors the flag on every lock-state change, so a re-lock inside one decoy
    /// sets it true again: that is not an edge, and the decoy keeps what it wrote.
    @Test func reMirroringTheFlagInsideOneDecoyKeepsItsEntries() {
        let (store, _) = makeStore("decoy-journal-remirror")
        store.duressSessionActive = true
        store.addJournal(text: "Still here after a re-lock", tag: .good)
        store.duressSessionActive = true
        #expect(store.todayJournals.map(\.text) == ["Still here after a re-lock"])
    }

    /// Today's score reads the same seam, so the decoy's own mood counts there and the real one does not.
    @Test func todaysScoreReadsTheDecoyMoodNotTheRealOne() {
        let (store, _) = makeStore("decoy-score")
        store.duressSessionActive = true
        let empty = store.score
        store.logQuickMood(.bright)
        #expect(store.score != empty, "the decoy's own check-in should count in its score")
        #expect(store.day.journals.isEmpty)
    }
}

// MARK: - DecoyJournal value

struct DecoyJournalTests {
    @Test func anIdTheDecoyDidNotWriteIsOutOfReach() {
        var journal = DecoyJournal()
        let stranger = JournalEntry(text: "real", tag: .good)
        #expect(journal.replace(stranger, on: "2026-11-30") == false)
        journal.remove(id: stranger.id, on: "2026-11-30")
        #expect(journal.count == 0)
    }

    @Test func recentIsNewestFirstAcrossDays() {
        var journal = DecoyJournal()
        let older = JournalEntry(text: "older", tag: .good, date: Date(timeIntervalSince1970: 1_000))
        let newer = JournalEntry(text: "newer", tag: .good, date: Date(timeIntervalSince1970: 2_000))
        journal.append(older, on: "2026-11-29")
        journal.append(newer, on: "2026-11-30")
        #expect(journal.recent(limit: 10).map(\.text) == ["newer", "older"])
        #expect(journal.recent(limit: 1).map(\.text) == ["newer"])
    }

    @Test func theDecoyJournalIsBounded() {
        var journal = DecoyJournal()
        for _ in 0..<DecoyJournal.maxEntries {
            journal.append(JournalEntry(text: "x", tag: .good), on: "2026-11-30")
        }
        #expect(journal.append(JournalEntry(text: "one too many", tag: .good), on: "2026-11-30") == false)
        #expect(journal.count == DecoyJournal.maxEntries)
    }
}

// MARK: - Worry box

@MainActor
struct DuressDecoyWorryBoxNoWriteTests {

    private static let hub = FernletLockState.unlocked(scope: .privateHub)

    private func makeService() -> (WorryBoxService, WorryNarrativeRepository, UserDefaults, SymmetricKey) {
        let repository = WorryNarrativeRepository(controller: PrivatePersistenceController(inMemory: true))
        let defaults = UserDefaults(suiteName: "decoy-worry-\(UUID().uuidString)")!
        let service = WorryBoxService(repository: repository, defaults: defaults)
        let key = SymmetricKey(size: .bits256)
        service.updateActivation(lockState: Self.hub, contentKey: key)
        return (service, repository, defaults, key)
    }

    /// A decoy worry is never sealed and never grows the real count; the decoy shows only its own
    /// box and count, and leaving it brings the real box back untouched.
    @Test func aDecoyWorryIsNeverSealedAndNeverCounted() throws {
        let (service, repository, defaults, key) = makeService()
        try service.addWorry("The real worry")
        let realCount = service.lifetimeLetGoCount

        service.setDecoy(true)
        #expect(service.worries.isEmpty, "the decoy showed a real worry")
        #expect(service.lifetimeLetGoCount == 0, "the decoy showed the real count")

        try service.addWorry("A decoy worry")
        #expect(service.worries.map(\.text) == ["A decoy worry"])
        #expect(service.lifetimeLetGoCount == 1)
        #expect(try repository.worries(contentKey: key).map(\.text) == ["The real worry"], "a decoy worry was sealed")
        #expect(defaults.integer(forKey: "worryBox.lifetimeLetGoCount") == realCount, "the decoy grew the real count")

        service.setDecoy(false)
        #expect(service.worries.map(\.text) == ["The real worry"])
        #expect(service.lifetimeLetGoCount == realCount)
    }

    /// Release in a decoy reaches only the decoy's own worries — a real id is out of reach.
    @Test func aDecoyReleaseNeverDeletesARealWorry() throws {
        let (service, repository, _, key) = makeService()
        try service.addWorry("The real worry")
        let realID = service.worries[0].id

        service.setDecoy(true)
        #expect(service.release(realID))
        #expect(try repository.worries(contentKey: key).map(\.id) == [realID], "a decoy release deleted a real worry")
    }
}

// MARK: - Progress photos

@MainActor
@Suite(.serialized)
struct DuressDecoyProgressPhotoNoWriteTests {

    private func makeStore() -> (FernletStore, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("decoy-photos-\(UUID().uuidString).json")
        let photos = uniquePhotoDirectory()
        let store = FernletStore(repository: LocalFernletRepository(fileURL: url),
                                 sensitiveVisibilityDefaults: uniqueSensitiveVisibilityDefaults(),
                                 photoDocumentsDirectory: photos)
        return (store, photos)
    }

    #if canImport(UIKit)
    private func samplePhoto() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).jpegData(withCompressionQuality: 0.8) { context in
            UIColor.systemGreen.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
    }

    /// Both capture paths keep a decoy photo in memory only: it shows on the decoy's strip, nothing
    /// is written under the photo directory, and it is gone — with nothing in the real timeline —
    /// once the decoy ends.
    @Test func aDecoyProgressPhotoNeverReachesTheRealTimeline() throws {
        let (store, photos) = makeStore()
        store.duressSessionActive = true

        let picked = try #require(store.addProgressPhoto(data: samplePhoto(), capturedAt: Date()))
        let image = try #require(UIImage(data: samplePhoto()))
        let taken = try #require(store.addProgressPhoto(image))
        #expect(Set(store.progressPhotoRecords().map(\.id)) == [picked.id, taken.id])
        #expect(store.progressPhotoData(for: picked.id) != nil)

        store.updateProgressPhotoCaption(id: picked.id, caption: "decoy caption")
        #expect(store.progressPhotoRecords().first { $0.id == picked.id }?.caption == "decoy caption")
        store.deleteProgressPhoto(id: taken.id)
        #expect(store.progressPhotoRecords().map(\.id) == [picked.id])

        let written = (try? FileManager.default.subpathsOfDirectory(atPath: photos.path)) ?? []
        #expect(written.isEmpty, "a decoy photo reached disk: \(written)")

        store.duressSessionActive = false
        #expect(!store.progressPhotoRecords().contains { $0.id == picked.id }, "a decoy photo reached the real timeline")
        store.duressSessionActive = true
        #expect(store.progressPhotoRecords().isEmpty, "a second decoy saw the first one's photos")
    }
    #endif

    /// Like the real store, the decoy refuses bytes that are not an image.
    @Test func theDecoyStripRefusesNonImageBytes() {
        var strip = DecoyProgressPhotos()
        #expect(strip.add(Data("not an image".utf8), capturedAt: Date()) == nil)
        #expect(strip.records.isEmpty)
    }
}

/// State-map risk `progress-photo-index#1` at the store seam: the unreadable-timeline question and
/// "Start a new timeline" act on the real timeline only, never in a decoy (which must change nothing
/// on disk), and the new timeline then takes photos.
@MainActor
@Suite(.serialized)
struct ProgressPhotoNewTimelineStoreTests {
    @Test func aNewTimelineIsStartedOnlyOutsideTheDecoy() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("new-timeline-\(UUID().uuidString).json")
        let photos = uniquePhotoDirectory()
        let store = FernletStore(repository: LocalFernletRepository(fileURL: url),
                                 sensitiveVisibilityDefaults: uniqueSensitiveVisibilityDefaults(),
                                 photoDocumentsDirectory: photos)
        let timeline = OwnPhotoCorpusLayout.progressPhotosDirectory(in: photos)
        try FileManager.default.createDirectory(at: timeline, withIntermediateDirectories: true)
        let unreadable = Data(repeating: 0x3C, count: 256)
        try unreadable.write(to: timeline.appendingPathComponent(OwnPhotoCorpusLayout.progressIndexFileName))
        #expect(store.progressPhotoTimelineIsUnreadable())

        store.duressSessionActive = true
        #expect(!store.progressPhotoTimelineIsUnreadable(), "the decoy never offers a new timeline")
        #expect(!store.startNewProgressPhotoTimeline(), "the decoy must not move the real timeline")
        store.duressSessionActive = false
        let stillThere = try Data(contentsOf: timeline.appendingPathComponent(OwnPhotoCorpusLayout.progressIndexFileName))
        #expect(stillThere == unreadable)

        #expect(store.startNewProgressPhotoTimeline())
        #expect(!store.progressPhotoTimelineIsUnreadable())
    }

    /// The Move tab routes this one refusal to the "Start a new timeline" alert.
    @Test func theMoveTabOffersANewTimeline() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("App/Fernlet/MoveView.swift"), encoding: .utf8)
        #expect(source.contains("if let retry, store.progressPhotoTimelineIsUnreadable() {"))
        #expect(source.contains("Button(\"Start a new timeline\") { startNewTimeline() }"))
        #expect(source.contains("guard store.startNewProgressPhotoTimeline(), let retry else {"))
    }
}
