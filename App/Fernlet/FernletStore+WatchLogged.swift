import DiaryStore
import FernletDomainModel
import FernletFoundation
import Foundation
import HealthKitGateway

/// What saves a finished breathing session to Apple Health, behind its own switches (`HealthKitService`).
protocol WatchMindfulSaving {
    func saveMindfulSession(start: Date, end: Date) async throws
}

extension HealthKitService: WatchMindfulSaving {}

/// What the person logged on the watch, taken in once each (watch plan step 11, picks C, H and I).
///
/// The watch sends everything it still holds, again and again, until the list names it as had; every id taken is kept in
/// ``WatchDesk``, so one that comes twice, or after a relaunch, counts once.
///
/// - **Nothing is answered before it is on disk.** The count a list holds and the ids beside it agree only then, so while a
///   message is taken in, and after a save that failed, no list goes (``WatchPhoneLink/holdsList``).
/// - **A bottle** is added to or taken from the day it was tapped, between 0 and 30. Its id is noted first: one lost to a
///   crash in between beats one counted twice, as with the widgets' own taps.
/// - **A feeling** is filed as ``logQuickMood(_:)`` would have filed it at the moment it was tapped (``WatchFeelingRule``).
///   Filing one twice changes nothing, so its id is noted once it is saved.
/// - **A breathing session** counts once in the milestones and goes to Apple Health through the gate the iPhone's own
///   sessions pass. A closed gate is an answer; a save that failed is tried again when the watch sends it again. Its id is
///   noted once that is settled, so one cut off by a crash is not lost.
/// - **In a decoy** a bottle is taken, as a widget's tap is there (`processPendingWidgetActions()` puts it on the real day
///   too). A feeling or a breathing session is left alone without a word: the watch is not told it was taken, so it keeps
///   it, and sends it once the decoy is over.
extension FernletStore {
    /// Takes in a ``WatchLink/Kind/logged`` message, and tells the watch what this iPhone has by now.
    func takeLoggedFromWatch(_ body: WatchLoggedBody, now: Date = Date()) {
        guard !deleteAllInProgress, body.isSound else { return }
        watchLink.isTaking = true
        refreshCurrentDayIfNeeded(now: now)
        // What came before is in memory alone: it is written now, also when nothing here is new.
        if watchLink.hasUnsaved { scheduleSnapshotSave() }
        // The iPhone's own widget shows its taps before they are counted: publishing without them would take them back.
        if hasUndrainedWidgetActions { processPendingWidgetActions() }
        var had = takeWater(body.water ?? [], now: now)
        if !duressSessionActive {
            had += takeFeelings(body.feelings ?? [], now: now)
            had += takeBreaths(body.breaths ?? [], now: now)
        }
        // On disk before the watch hears of it and deletes its own.
        watchLink.hasUnsaved = !flushPendingSnapshotSave()
        watchLink.isTaking = false
        guard !watchLink.hasUnsaved else {
            FernletAuditLog.log("watch.logged.notSaved")
            return
        }
        // All of one message together, so the list names every one of them. Nothing is written when they were known.
        _ = watchLink.change { desk in
            let before = desk
            desk.noteTaken(had)
            return desk != before
        }
        sendListToWatch()
    }

    /// Whether `dayKey` is a day to file on: `true` for today or before, `false` for no day at all, and nil for the day
    /// after today, which this iPhone's clock has yet to reach: the watch sends it again.
    private func isDue(_ dayKey: String, now: Date) -> Bool? {
        guard FernletDate.date(fromDayKey: dayKey) != nil else { return false }
        if dayKey <= todayKey { return true }
        return dayKey == FernletDate.dayKey(for: now.addingTimeInterval(86_400)) ? nil : false
    }

    /// Counts the taps that are new, and returns the ids of all this iPhone has by now.
    private func takeWater(_ taps: [WatchWaterTap], now: Date) -> [UUID] {
        let come = taps.filter { isDue($0.dayKey, now: now) != nil }
        guard !come.isEmpty, let desk = watchLink.open() else { return [] }
        let unknown = come.filter { !desk.has($0.id) }
        guard unknown.isEmpty || watchLink.change({ $0.noteTaken(unknown.map(\.id)); return true }) else { return [] }
        let new = unknown.filter { isDue($0.dayKey, now: now) == true }
        var notKept: [UUID] = []
        for (dayKey, taps) in Dictionary(grouping: new, by: \.dayKey).sorted(by: { $0.key < $1.key }) {
            let bottles = WatchWaterTap.bottles(loadDay(for: dayKey).bottleCount, after: taps)
            diary.setBottleCount(bottles, date: dayKey)
            // A day gone by is written at once, and when it could not be, its taps come again.
            if loadDay(for: dayKey).bottleCount != bottles { notKept += taps.map(\.id) }
        }
        if !notKept.isEmpty, !watchLink.change({ $0.forgetTaken(notKept) }) { FernletAuditLog.log("watch.water.notForgotten") }
        return come.map(\.id).filter { !notKept.contains($0) }
    }

    // MARK: Feelings

    /// Files the feelings that are new, and returns the ids of all this iPhone has by now.
    private func takeFeelings(_ feelings: [WatchFeeling], now: Date) -> [UUID] {
        guard let desk = watchLink.open() else { return [] }
        return feelings.filter { feeling in
            if desk.has(feeling.id) { return true }
            guard let due = isDue(feeling.dayKey, now: now) else { return false }
            // A feeling of a newer watch than this iPhone knows, or of no day, is let go.
            guard due, let tag = FeelingTag(rawValue: feeling.tag) else { return true }
            return file(feeling, tag)
        }.map(\.id)
    }

    /// Files a feeling on its day. False when it could not be written.
    private func file(_ feeling: WatchFeeling, _ tag: FeelingTag) -> Bool {
        let entries = loadDay(for: feeling.dayKey).journals
        switch WatchFeelingRule.place(of: feeling, among: entries, changedAt: { watchLink.desk?.checkInChange(of: $0) }) {
        case .leave: return true
        case .change(let place):
            watchLink.noteCheckIn(entries[place].id, at: feeling.at)
            guard entries[place].tag != tag else { return true }
            return change(entries[place], to: tag, on: feeling.dayKey)
        case .insert(let place):
            return insert(JournalEntry(id: feeling.id, text: "", tag: tag, date: feeling.at, isQuickMood: true), at: place, on: feeling.dayKey)
        }
    }

    private func change(_ entry: JournalEntry, to tag: FeelingTag, on dayKey: String) -> Bool {
        var updated = entry
        updated.tag = tag
        let written = diary.mutateDay(date: dayKey) { day in
            if let index = day.journals.lastIndex(where: { $0.id == entry.id }) { day.journals[index] = updated }
        }
        guard written else { return false }
        if let index = previousJournals.firstIndex(where: { $0.id == entry.id }) { previousJournals[index] = updated }
        diary.rescoreSavedDay(for: dayKey)
        return true
    }

    private func insert(_ entry: JournalEntry, at place: Int, on dayKey: String) -> Bool {
        guard diary.mutateDay(date: dayKey, { $0.journals.insert(entry, at: min(place, $0.journals.count)) }) else { return false }
        diary.rescoreSavedDay(for: dayKey)
        guard dayKey == todayKey else { return true }
        let recent = previousJournals.firstIndex { $0.date <= entry.date } ?? previousJournals.count
        previousJournals.insert(entry, at: recent)
        previousJournals = Array(previousJournals.prefix(30))
        return true
    }

    // MARK: Breathing

    /// Counts the sessions that are new and offers them to Apple Health. Returns the ids of those already settled.
    private func takeBreaths(_ breaths: [WatchBreath], now: Date) -> [UUID] {
        guard !breaths.isEmpty, let desk = watchLink.open() else { return [] }
        var settled: [UUID] = []
        for breath in breaths {
            // One that makes no sense, or ends in a time to come, is let go.
            guard !desk.has(breath.id), let done = breath.session, done.end <= now.addingTimeInterval(Self.watchClockSlack) else {
                settled.append(breath.id)
                continue
            }
            guard watchLink.savingBreaths.insert(breath.id).inserted else { continue }
            // Counted once by its id, however often it is tried.
            recordMilestoneEvent(.breathing, ref: breath.id.uuidString)
            Task { await saveWatchBreath(breath.id, done) }
        }
        return settled
    }

    /// How far the watch's clock may run ahead of this iPhone's, in seconds.
    private static let watchClockSlack: TimeInterval = 300

    /// Offers the session to Apple Health, and tells the watch it can let it go once that is settled.
    private func saveWatchBreath(_ id: UUID, _ done: DateInterval) async {
        do {
            try await watchLink.mindful?.saveMindfulSession(start: done.start, end: done.end)
        } catch HealthKitServiceError.sharingTurnedOff, HealthKitServiceError.healthDataUnavailable {
            // Not shared: as with a session on this iPhone, nothing is saved and nothing said.
        } catch {
            FernletAuditLog.log("watch.mindfulSessionWriteFailed", context: ["error": String(describing: error)])
            watchLink.savingBreaths.remove(id)
            return
        }
        // Not there: Fernlet was erased meanwhile, and this id is of the pairing before.
        guard watchLink.savingBreaths.remove(id) != nil else { return }
        if !watchLink.change({ $0.noteTaken(later: id); return true }) { FernletAuditLog.log("watch.breath.notNoted") }
        sendListToWatch()
    }
}
