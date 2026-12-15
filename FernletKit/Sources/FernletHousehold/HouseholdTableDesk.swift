// HouseholdTableDesk.swift
// FernletHousehold
//
// The table and the fridge on one device (household steps 3b and 4d), over the desk of what passes only in person, the household's session and the
// person's own drawer. Screens read ``table``; what a person does comes in through `HouseholdTableDesk+Acts.swift`.
//
// TWO KINDS OF THINGS, TWO PLACES. A dish and what became of it go on the board, and from there to every phone nearby. What this
// person said about a dish goes into their own drawer, and from there to their other device. Nothing goes from one to the other:
// an answer never calls ``onWrote``.
//
// It reads when told to and by one timer of its own, for the next dish or tub that leaves. It never asks iCloud anything by itself but
// in ``readAnswersAgain(upTo:)``, which is for the moment before a person is asked.

import FernletFoundation
import Foundation

/// The shared table and the fridge at work on one device (the fridge's acts are in `HouseholdTableDesk+Fridge.swift`).
@MainActor
public final class HouseholdTableDesk {
    /// The table as last read.
    public var table: HouseholdTable { reading.table }
    /// Called after the table was read again and something of it changed: draw again.
    public var onChanged: (@MainActor () -> Void)?
    /// Called after something was written that passes from device to device: the radio tells those nearby.
    public var onWrote: (@MainActor () -> Void)?
    /// What stands in for a name somebody else wrote that holds a word Fernlet doesn't show. Set before the first reading.
    public var hiddenName = "" { didSet { if oldValue != hiddenName { forgetWhatWasRead() } } }

    let today: HouseholdTodayDesk
    let drawer: HouseholdDrawerSession?
    private let session: HouseholdSession
    let now: @MainActor () -> Date
    let calendar: @MainActor () -> Calendar
    /// The last reading, and which dishes it read.
    private(set) var reading = HouseholdTableReading()
    private var known: [Data: HouseholdDishReading?] = [:]
    /// Answers the drawer would not take, by their rows: nobody is asked again for that while Fernlet runs.
    var unwritten: [HouseholdItemID: Data] = [:]
    /// Which reading began last, and which is the one shown: one that began earlier never takes the place of a later one.
    private var lastBegun = 0, shown = 0
    private var words: [HouseholdDishWord] = []
    private var workTask: Task<Void, Never>?
    private var workIsWanted = false
    private var sendTask: Task<Void, Never>?
    private var sendIsWanted = false
    private var answersTask: Task<Void, Never>?
    private var leavingTask: Task<Void, Never>?
    private(set) var isStopped = false
    /// What Undo of Leftovers puts back, by dish, while Fernlet runs.
    var fridgeUndo: [HouseholdDishKey: HouseholdFridgeUndo] = [:]
    /// The bodies of Mine tubs that went, for Undo of Gone, while Fernlet runs.
    var goneMine: [HouseholdDishKey: Data] = [:]

    /// Makes a desk over an open household. `drawer` is the person's own, the same one the other desks use: without it nobody is
    /// asked whether they had some, since no answer could be kept.
    public init(today: HouseholdTodayDesk, session: HouseholdSession, drawer: HouseholdDrawerSession?,
                now: @escaping @MainActor () -> Date = { Date() }, calendar: @escaping @MainActor () -> Calendar = { .current }) {
        self.today = today
        self.session = session
        self.drawer = drawer
        self.now = now
        self.calendar = calendar
        work()
    }

    isolated deinit {
        workTask?.cancel()
        sendTask?.cancel()
        answersTask?.cancel()
        leavingTask?.cancel()
    }

    // MARK: - When

    /// The household changed on this device (somebody in or out, a block, a switch), a catch-up brought something, Fernlet came
    /// to the front, or a day began: the table is read again.
    public func householdChanged() { work() }

    /// A refresh finished, the drawer's reading with it: this person may have answered on their other device.
    public func refreshFinished() { work() }

    /// Waits until nothing is under way but a reading of iCloud. For whoever goes on only after what was said is written
    /// (leaving), and tests.
    public func settled() async {
        // R2: bounded; each turn ends one run of the work or of the sending.
        for _ in 0 ..< 64 {
            guard let task = workTask ?? sendTask else { return }
            await task.value
        }
    }

    /// Stops what is under way for good: the household closes here.
    public func stop() {
        isStopped = true
        for task in [workTask, sendTask, answersTask, leavingTask] { task?.cancel() }
        (workTask, sendTask, answersTask, leavingTask) = (nil, nil, nil, nil)
        words = []
        (fridgeUndo, goneMine) = ([:], [:])
        onChanged = nil
        onWrote = nil
    }

    /// Reads again what this person said on their other devices, just before they are asked, so that nobody is asked twice. It
    /// waits for their iCloud no longer than `seconds`; what comes after that is taken in all the same. With their iCloud sync
    /// off there is nothing to wait for.
    public func readAnswersAgain(upTo seconds: TimeInterval = 3) async {
        guard let drawer, !isStopped, await drawer.drawer.isActive, !isStopped else { return }
        let (ended, end) = AsyncStream<Void>.makeStream()
        let wait = Task {
            defer { end.finish() }
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
        }
        answersTask?.cancel()
        answersTask = Task { [weak self] in
            await Self.refresh(drawer, now: self?.now() ?? Date())
            if !Task.isCancelled { await self?.read() }
            end.finish()
        }
        for await _ in ended {}
        wait.cancel()
    }

    /// Reads the drawer, after another reading of it that is under way: what that one brings is what is waited for.
    private static func refresh(_ drawer: HouseholdDrawerSession, now: Date) async {
        // R2: bounded: 100 looks, a tenth of a second apart, are longer than anybody waits for this.
        for _ in 0 ..< 100 {
            guard !Task.isCancelled, await drawer.refresh(now: now).wasBusy else { return }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
    }

    // MARK: - At work

    /// Notes something this person said of dishes, when its turn comes: one thing after another, in the order they did them.
    func say(_ word: HouseholdDishWord) {
        guard !isStopped, drawer != nil else { return }
        words.append(word)
        work()
    }

    /// One run of the work at a time; what is asked for during it is answered by one more.
    private func work() {
        workIsWanted = true
        guard workTask == nil, !isStopped else { return }
        workTask = Task { [weak self] in
            // R2: bounded: each turn needs a new request, and what a longer run brings is resumed by the next one.
            for _ in 0 ..< 64 {
                guard let self, self.workIsWanted, !Task.isCancelled else { break }
                self.workIsWanted = false
                await self.workOnce()
            }
            guard let self, !Task.isCancelled else { return }
            self.workTask = nil
            if self.workIsWanted { self.work() }
        }
    }

    private func workOnce() async {
        let waiting = words
        words = []
        // R2: bounded by what the person did since the last turn.
        for word in waiting {
            guard !Task.isCancelled else { return }
            await write(word)
        }
        if waiting.isEmpty, !unwritten.isEmpty { await write(nil) }
        await read()
        guard !Task.isCancelled else { return }
        if await removeWhatIsOver() { sendIsWanted = true }
        if sendIsWanted { send() }
    }

    /// Reads the table again.
    func read() async {
        lastBegun += 1
        let number = lastBegun
        let board = await today.board, replica = await session.replica, drawer = await drawer?.drawer
        let atHand = HouseholdTableAtHand(hiddenName: hiddenName, unwritten: unwritten, calendar: calendar(), now: now(), known: known)
        let read = await Task.detached(priority: .userInitiated) {
            HouseholdTableReading(board: board, replica: replica, drawer: drawer, atHand: atHand)
        }.value
        guard !isStopped, number > shown else { return }
        shown = number
        let before = table, fridgeBefore = reading.fridge
        reading = read
        if atHand.hiddenName == hiddenName { known = read.known }
        waitForTheNextToLeave()
        // The fridge alone may change: a catch-up, a Mine tub from another device, a Gone, the start of day 5.
        if before != table || fridgeBefore != reading.fridge { onChanged?() }
    }

    /// Something was written into the drawer by the fridge: it goes up, and everything is read again.
    func drawerWritten() {
        sendIsWanted = true
        work()
    }

    private func forgetWhatWasRead() {
        known = [:]
        work()
    }

    /// One timer, for the next dish or tub that leaves: whoever is looking sees it go.
    private func waitForTheNextToLeave() {
        leavingTask?.cancel()
        leavingTask = nil
        let dishes = (table.dishes + table.cleared + table.toAsk).map(\.leavesAt)
        guard let next = (dishes + reading.fridge.tubs.map(\.leavesAt)).min() else { return }
        let seconds = max(next.timeIntervalSince(now()), 0.1)
        leavingTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.work()
        }
    }

    // MARK: - The drawer

    /// Writes one word down, or only what could not be written before. What the drawer won't take (it is full) is held here.
    private func write(_ word: HouseholdDishWord?) async {
        guard let drawer else { return }
        let at = now(), before = unwritten
        do {
            if let word {
                guard try await drawer.say(word, on: today.device, unwritten: before, now: at) else { return }
            } else {
                try await drawer.put(.dishAnswer, all: before.map { (item: $0.key, body: $0.value) }.sorted { $0.item < $1.item }, now: at)
            }
            unwritten = [:]
            sendIsWanted = true
        } catch {
            FernletAuditLog.log("household.table.answerNotWritten", context: ["error": "\(error)"])
            guard let word else { return }
            let answers = HouseholdDishAnswers(await drawer.drawer, unwritten: before, now: at)
            for (item, body) in answers.rows(saying: word, on: today.device) { unwritten[item] = body }
        }
    }

    /// Takes the answers out whose 7 days are up, and the Mine tubs past their last day. Returns whether any went.
    private func removeWhatIsOver() async -> Bool {
        guard let drawer, !reading.over.isEmpty || !reading.overTubs.isEmpty else { return false }
        do {
            if !reading.over.isEmpty { try await drawer.remove(.dishAnswer, all: reading.over, now: now()) }
            if !reading.overTubs.isEmpty { try await drawer.remove(.mineTub, all: reading.overTubs, now: now()) }
            return true
        } catch {
            FernletAuditLog.log("household.table.oldAnswersNotRemoved", context: ["error": "\(error)"])
            return false
        }
    }

    /// Sends the drawer, beside the work: the card has to go at once, whatever iCloud does.
    private func send() {
        guard let drawer, sendTask == nil, !isStopped else { return }
        sendIsWanted = false
        sendTask = Task { [weak self] in
            // What another call is sending now goes with it, or after the next refresh.
            _ = await drawer.send(now: self?.now() ?? Date())
            guard let self, !Task.isCancelled else { return }
            self.sendTask = nil
            if self.sendIsWanted { self.send() }
        }
    }
}
