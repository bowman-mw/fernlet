import CryptoKit
import FernletDomainModel
import FernletFoundation
import Foundation
import PrivateMemoryStore
import Testing
@testable import Fernlet

// Home's looking-back card (owner, 2026-12-13). Home is not behind the lock (CAP-2), so the card may know
// that a page exists and nothing more; the page opens in Private, after its own unlock.

private extension SymmetricKey {
    /// The key these tests open the journal with.
    static let lookBackKey = SymmetricKey(data: Data(repeating: 0x5A, count: 32))
}

private func day(_ key: String) throws -> Date {
    let parts = key.split(separator: "-").compactMap { Int($0) }
    return try #require(Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)))
}

struct LookBackWindowTests {
    @Test func eachWindowIsTheSameDateThatManyMonthsAgo() throws {
        let today = try day("2026-12-13")
        #expect(LookBackWindow.allCases.map { $0.dayKey(from: today) } == ["2025-12-13", "2026-06-13", "2026-09-13"])
    }

    /// "A year ago today" is the date, not 365 days: the two part after a leap day.
    @Test func aYearAgoIsTheSameDateAcrossALeapDay() throws {
        #expect(LookBackWindow.yearAgo.dayKey(from: try day("2028-03-01")) == "2027-03-01")
        #expect(LookBackWindow.yearAgo.dayKey(from: try day("2028-02-29")) == "2027-02-28")
        #expect(LookBackWindow.threeMonthsAgo.dayKey(from: try day("2026-05-31")) == "2026-02-28")
    }
}

@MainActor
struct LookBackPageTests {
    private let now = Date()

    private func key(_ window: LookBackWindow) throws -> String { try #require(window.dayKey(from: now)) }

    /// A store with one written page `window` ago and the journal closed again.
    private func storeWithPage(_ window: LookBackWindow, text: String = "kept words") throws -> FernletStore {
        let store = makeTestStore(date: now)
        store.activateSealedJournals(contentKey: .lookBackKey)
        store.addJournal(text: text, tag: .good, date: try key(window))
        store.deactivateSealedJournals()
        return store
    }

    @Test func aClosedJournalStillSaysThePageExistsAndOpensNoWords() throws {
        let store = try storeWithPage(.yearAgo)
        let page = try #require(store.lookBackPage(now: now))
        #expect(page == LookBackPage(window: .yearAgo, dayKey: try key(.yearAgo)))
        #expect(store.loadDay(for: page.dayKey).journals.first?.text == "", "asking opened the words")
    }

    @Test func theOldestMomentComesFirst() throws {
        let store = try storeWithPage(.threeMonthsAgo)
        #expect(store.lookBackPage(now: now)?.window == .threeMonthsAgo)
        store.activateSealedJournals(contentKey: .lookBackKey)
        store.addJournal(text: "older", tag: .quiet, date: try key(.sixMonthsAgo))
        store.deactivateSealedJournals()
        #expect(store.lookBackPage(now: now)?.window == .sixMonthsAgo)
    }

    @Test func noPageNoCard() {
        #expect(makeTestStore(date: now).lookBackPage(now: now) == nil)
    }

    @Test func aDeletedEntryTakesItsCardWithIt() throws {
        let store = try storeWithPage(.yearAgo)
        let dayKey = try key(.yearAgo)
        let entry = try #require(store.loadDay(for: dayKey).journals.first)
        store.deleteJournal(entry, date: dayKey)
        #expect(store.lookBackPage(now: now) == nil)
    }

    /// The day row came from another device and the words did not: the card would open a page that cannot
    /// be read, so there is none.
    @Test func anEntryWhoseWordsNeverReachedThisIPhoneIsNoPage() throws {
        let (store, _, narratives) = makeTestStoreWithRepositories(date: now)
        let dayKey = try key(.yearAgo)
        store.addJournal(text: "from here", tag: .good, date: dayKey)
        let entry = try #require(store.loadDay(for: dayKey).journals.first)
        #expect(store.hasWrittenJournalPage(on: dayKey), "precondition: written here, sealed under the device key")
        try narratives.delete(id: entry.id)
        #expect(store.loadDay(for: dayKey).journals.count == 1, "the day still lists the entry")
        #expect(store.lookBackPage(now: now) == nil)
    }

    /// A one-tap mood check-in has no words to read.
    @Test func aQuickMoodIsNoPage() throws {
        let store = makeTestStore(date: now)
        store.logQuickMood(.good)
        #expect(!store.hasWrittenJournalPage(on: store.todayKey))
        store.addJournal(text: "words", tag: .good)
        #expect(store.hasWrittenJournalPage(on: store.todayKey))
    }

    @Test func aDecoyShowsNoCardAndTheRealSessionGetsItBack() throws {
        let store = try storeWithPage(.yearAgo)
        store.duressSessionActive = true
        #expect(store.lookBackPage(now: now) == nil)
        store.duressSessionActive = false
        #expect(store.lookBackPage(now: now) != nil)
    }

    @Test func theGentleRemindersSwitchTurnsItOff() throws {
        let store = try storeWithPage(.yearAgo)
        store.settings.gentleRemindersEnabled = false
        #expect(store.lookBackPage(now: now) == nil)
    }
}

@MainActor
struct LookBackRequestTests {
    private let page = LookBackPage(window: .yearAgo, dayKey: "2025-12-13")

    @Test func theJournalTakesTheRequestOnce() {
        let store = makeTestStore(date: Date())
        store.requestLookBack(page)
        #expect(store.takeLookBackRequest(isDecoy: false) == page)
        #expect(store.takeLookBackRequest(isDecoy: false) == nil, "a later visit to Private starts on today")
    }

    /// The lock knows of a decoy a moment before the store does; either one drops the request for good.
    @Test func unlockingIntoADecoyForgetsTheRequest() {
        let store = makeTestStore(date: Date())
        store.requestLookBack(page)
        #expect(store.takeLookBackRequest(isDecoy: true) == nil)
        #expect(store.takeLookBackRequest(isDecoy: false) == nil)

        store.requestLookBack(page)
        store.duressSessionActive = true
        #expect(store.lookBackRequest == nil)
        store.requestLookBack(page)
        #expect(store.lookBackRequest == nil, "a decoy asks for nothing")
    }
}

struct LookBackScheduleTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func after(days: Double) -> Date { start.addingTimeInterval(days * 86_400) }

    @Test func itShowsAllDayAndThenRestsAWeek() {
        var schedule = AmbientReminderSchedule()
        #expect(schedule.mayLookBack(dayKey: "d0", now: start))
        schedule.recordLookBack(dayKey: "d0", now: start)
        #expect(schedule.mayLookBack(dayKey: "d0", now: after(days: 0.4)), "it stays for its day")
        schedule.recordLookBack(dayKey: "d0", now: after(days: 0.4))
        #expect(!schedule.mayLookBack(dayKey: "d1", now: after(days: 1)))
        #expect(!schedule.mayLookBack(dayKey: "d6", now: after(days: 6)))
        #expect(schedule.mayLookBack(dayKey: "d7", now: after(days: 7)), "the same weekday, counted from the first showing")
    }

    @Test func puttingItAwayLastsItsWeek() {
        var schedule = AmbientReminderSchedule()
        schedule.recordLookBack(dayKey: "d0", now: start)
        schedule.hideLookBack(now: start)
        #expect(!schedule.mayLookBack(dayKey: "d0", now: after(days: 0.1)))
        #expect(schedule.mayLookBack(dayKey: "d7", now: after(days: 7)))
    }

    /// The Gentle reminders switch promises "never more than two a day"; this card is one of them.
    @Test func itSharesTheTwoADayLimit() {
        var schedule = AmbientReminderSchedule()
        schedule.recordLookBack(dayKey: "d0", now: start)
        let chosen = schedule.choose(from: [.forgottenMeal, .forgottenWorkout], dayKey: "d0", now: start)
        #expect(chosen == [.forgottenMeal])

        var full = AmbientReminderSchedule()
        _ = full.choose(from: [.forgottenMeal, .forgottenWorkout], dayKey: "d0", now: start)
        #expect(!full.mayLookBack(dayKey: "d0", now: start))
        #expect(full.mayLookBack(dayKey: "d1", now: after(days: 1)))
    }
}

/// CAP-2 and the route, as source walls: what a unit test cannot reach through the views.
struct LookBackWallTests {
    @Test func homeNeverReadsJournalText() throws {
        for file in ["App/Fernlet/AmbientCards.swift", "App/Fernlet/LookingBack.swift",
                     "App/Fernlet/World/Private/LookingBackViews.swift"] {
            let source = AmbientRemindersSealedBoundaryTests.code(try RepoRoot.source(file))
            for name in ["loadDayWithDecryptedJournals", "narratives(", "contentKey", "SymmetricKey", ".journals"] {
                #expect(!source.contains(name), "\(file) names \(name)")
            }
        }
    }

    @Test func leavingPrivateOrLockingDropsThePage() throws {
        let content = try RepoRoot.source("App/Fernlet/ContentView.swift")
        #expect(content.contains("if newTab != .personal { store.lookBackRequest = nil }"))
        let journal = try RepoRoot.source("App/Fernlet/JournalView.swift")
        let start = try #require(journal.range(of: "private func closeBookForLock()"))
        let end = try #require(journal.range(of: "// MARK: Reading"))
        #expect(journal[start.lowerBound..<end.lowerBound].contains("lookBack = nil"))
    }
}
