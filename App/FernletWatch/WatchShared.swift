import Foundation
import FernletDomainModel
import FernletFoundation
import os

/// What the watch app shares with its widgets (watch plan step 11): the iPhone's latest list, the bottles tapped here that
/// the iPhone has not counted yet, and where the workout on this watch stands. In one small file in the watch's own App
/// Group (``WatchSharedFile``), and nothing else is: a feeling or a breathing session stays in the watch app's own files
/// (``WatchKeptLog``), since a widget has no use for it.
///
/// Compiled into the iPhone app, whose tests run it, the watch app and the watch's widgets. Pure values: no clock.
nonisolated struct WatchShared: Codable, Hashable, Sendable {
    /// The pairing all of it belongs to (``WatchContext/linkID``); nil until the iPhone has spoken.
    var linkID: UUID?
    var list: WatchList?
    /// The bottles the iPhone has not said it counted, oldest first.
    private(set) var taps: [WatchWaterTap] = []
    /// Where the workout on this watch stands; nil before the watch app first said.
    var workout: WatchWorkoutNow?

    // MARK: Water

    /// Bottles on `dayKey` as the watch shows them: the iPhone's number, and the taps it does not hold yet.
    func bottles(on dayKey: String) -> Int {
        WatchWaterTap.bottles(list?.dayKey == dayKey ? list?.bottles ?? 0 : 0, after: taps.filter { $0.dayKey == dayKey })
    }

    /// Whether a bottle has not reached the iPhone: "Waiting for your iPhone".
    var isWaitingForPhone: Bool { !taps.isEmpty }

    /// Adds a tap. False when it changes nothing (− at 0, + at the most a day holds), or when too many wait already.
    mutating func add(_ tap: WatchWaterTap) -> Bool {
        let before = bottles(on: tap.dayKey)
        guard taps.count < WatchLoggedBody.mostTaps, !taps.contains(where: { $0.id == tap.id }),
              WatchWaterTap.bottles(before, after: [tap]) != before else { return false }
        taps.append(tap)
        return true
    }

    // MARK: From the iPhone

    /// Takes in the iPhone's latest list, and lets the taps it counts go in the same breath.
    mutating func take(_ body: WatchListBody) {
        list = body.list
        let got = Set(body.got ?? [])
        taps.removeAll { got.contains($0.id) }
    }

    /// Clears what belongs to a day that is over by the watch's own clock.
    mutating func startDay(_ dayKey: String) {
        list = list?.startingDay(dayKey)
        if workout?.done != nil, workout?.done?.dayKey != dayKey { workout?.done = nil }
    }

    /// What the faces, cards and the Today page show at `date`. The one reader: it knows the day, the night and midnight.
    func today(at date: Date, calendar: Calendar = .current) -> WatchToday {
        WatchToday(self, at: date, calendar: calendar)
    }
}

/// Everything step 11's pieces and pages show, at one moment.
nonisolated struct WatchToday: Hashable, Sendable {
    /// The companion's own name; nil when it has none, so "Sprout".
    let name: String?
    /// How it looks; nil draws the plain one.
    let look: WatchSproutLook?
    /// How it is doing: one of the Lock Screen widget's five. Nil when nothing is known yet today.
    let state: CompanionState?
    /// Asleep, which says nothing about the day and goes before ``state``.
    let isAsleep: Bool
    let bottles: Int
    let target: Int
    /// "Waiting for your iPhone": a bottle has not reached it.
    let isWaitingForPhone: Bool
    let workout: WatchNextWorkout
    let bedtime: WatchBedtime
    /// How Fernlet addresses the person, for the words that need it.
    let address: TermOfAddress

    init(_ shared: WatchShared, at date: Date, calendar: Calendar = .current) {
        let dayKey = FernletDate.dayKey(for: date), list = shared.list?.startingDay(dayKey)
        name = list?.name
        look = list?.look
        state = list?.state.flatMap(CompanionState.init(rawValue:))
        bedtime = WatchBedtime(list)
        isAsleep = bedtime.isAsleep(at: date, calendar: calendar)
        bottles = shared.bottles(on: dayKey)
        target = list?.target ?? WatchList.standardTarget
        isWaitingForPhone = shared.isWaitingForPhone
        workout = WatchNextWorkout.now(shared.workout, list: list, dayKey: dayKey)
        address = list?.address == WatchList.feminine ? .feminine : .masculine
    }

    /// When any of this next changes with nothing new from the iPhone, soonest first: midnight, falling asleep, waking.
    /// For a widget's timeline.
    static func changes(_ shared: WatchShared, after date: Date, calendar: Calendar = .current) -> [Date] {
        let midnight = calendar.nextDate(after: date, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime)
        return (WatchBedtime(shared.list).changes(after: date, calendar: calendar) + [midnight].compactMap(\.self)).sorted()
    }
}

/// The one file of ``WatchShared``. The watch app and its widgets are two processes, so every change reads the file, makes
/// its change and writes it back in one coordinated turn; and the file opens from the first unlock after the watch starts,
/// so a face can draw while it is locked.
nonisolated struct WatchSharedFile: Sendable {
    static let name = "WatchShared.json"
    /// No file this large is read (R2). A full one is a few tens of kilobytes.
    static let mostBytes = 1_048_576
    private static let log = Logger(subsystem: "MBO.Fernlet", category: "watch-shared")
    private let url: URL

    init(directory: URL) { url = directory.appendingPathComponent(Self.name) }

    /// What reading found.
    enum Found: Equatable {
        case state(WatchShared)
        /// It is there and cannot be opened yet: the watch was not unlocked since it started.
        case locked
    }

    /// What is shared now; empty when there is nothing, and nil when it cannot be opened yet.
    func read() -> WatchShared? {
        var found = Found.locked
        var failure: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &failure) { found = Self.open($0) }
        guard case .state(let shared) = found else { return nil }
        return shared
    }

    /// Makes one change in one turn with the other process. Returns what is shared then, or nil when the change was
    /// refused or the file could not be opened or written: nothing is changed then.
    func change(_ change: (inout WatchShared) -> Bool) -> WatchShared? {
        var result: WatchShared?
        var failure: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &failure) { place in
            guard case .state(let before) = Self.open(place) else { return }
            var next = before
            guard change(&next) else { return }
            if next == before || Self.write(next, to: place) { result = next }
        }
        if failure != nil { Self.log.error("the watch's shared file was not reached") }
        return result
    }

    /// Counts a tap on + (1) or − (-1) on the day of `now`. False when it changed nothing, or could not be kept.
    func tap(_ change: Int, at now: Date) -> Bool {
        self.change { $0.add(WatchWaterTap(change, at: now)) } != nil
    }

    /// Deletes the file. Whether nothing is left.
    func clear() -> Bool {
        var cleared = false
        var failure: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &failure) { place in
            do {
                try FileManager.default.removeItem(at: place)
                cleared = true
            } catch CocoaError.fileNoSuchFile {
                cleared = true
            } catch {
                Self.log.error("the watch's shared file was not deleted")
            }
        }
        return cleared && failure == nil
    }

    /// A file that opens and makes no sense starts again; one that cannot be opened is left as it is.
    private static func open(_ url: URL) -> Found {
        guard FileManager.default.fileExists(atPath: url.path) else { return .state(WatchShared()) }
        guard let data = try? Data(contentsOf: url) else { return .locked }
        guard data.count <= mostBytes, let shared = try? JSONDecoder().decode(WatchShared.self, from: data) else {
            log.error("the watch's shared file made no sense")
            return .state(WatchShared())
        }
        return .state(shared)
    }

    private static func write(_ shared: WatchShared, to url: URL) -> Bool {
        do {
            let data = try JSONEncoder().encode(shared)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            WatchBackup.leaveOut(url)
            return true
        } catch {
            log.error("the watch's shared file was not written")
            return false
        }
    }
}

/// Keeps the watch's own files out of its device backup: the run line, the map piece and what the faces show belong to
/// the moment, and the privacy policy says map history is never backed up. `AppGroupRunStateStore` does the same itself.
nonisolated enum WatchBackup {
    private static let log = Logger(subsystem: "MBO.Fernlet", category: "watch-files")

    /// Marks the file at `url`. Called after each write, because an atomic write makes a new file. A failure is logged;
    /// the file itself is saved.
    static func leaveOut(_ url: URL) {
        var file = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try file.setResourceValues(values)
        } catch {
            log.error("a watch file was not left out of backups")
        }
    }
}
