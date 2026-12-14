// HouseholdGroceryDesk.swift
// FernletHousehold
//
// One device's grocery lists at work (household step 3c), like the recipe and the food desk beside it. Screens read ``shelf``
// and ``carried``; what a person does comes in through `HouseholdGroceryDesk+Acts.swift`, one thing after another.
//
// NO LEDGER OF ACTS. Everyone's is joint rows and the last change to one wins whole, so an edit goes straight into the replica,
// offline too, and up with the person's other edits. Just you is the same in the person's own drawer.
//
// FINISHED. When something is ticked on a list and nothing on it is open, the device that sees it carries the basket in: it
// clears exactly the rows it saw. So it is after the last tick, after the last open line was taken off or moved, and after a
// refresh that brought either. Never while the list can't be changed here, never with a newer Fernlet's row on it, and never
// because time went by.

import FernletFoundation
import Foundation

/// The household's groceries at work on one device.
@MainActor
public final class HouseholdGroceryDesk {
    /// The lists as last read.
    public private(set) var shelf = HouseholdGroceryShelf()
    /// What was carried in from each list since the page was opened, here or on somebody else's device: for "Put something back".
    public private(set) var carried: [HouseholdGroceryList: HouseholdGroceryCarried] = [:]
    /// The list that was carried in last.
    public private(set) var lastCarried: HouseholdGroceryList?
    /// Called after the lists were read again and something of them changed: draw again.
    public var onChanged: (@MainActor () -> Void)?
    /// Called after joint rows were written: the refresher sends them with the person's other edits.
    public var onCarriedOut: (@MainActor () -> Void)?
    /// What else a basic is called here: one Fernlet suggested is kept by its English name, and known by this device's too.
    public var alsoCalled: @MainActor (HouseholdGroceryBasic) -> [String] = { _ in [] } { didSet { basicsRead = nil } }
    /// The recipes of this person that an act made here takes out of the household, gone up or not. Their rows may still be live:
    /// nothing written from here names them.
    public var stoppedRecipes: @MainActor () -> Set<HouseholdItemID> = { [] }
    /// What stands in for a dinner's name somebody else wrote that holds a word Fernlet doesn't show, as the app says it. Set
    /// before the first reading.
    public var hiddenName = ""

    let session: HouseholdSession
    let drawer: HouseholdDrawerSession?
    let filing: any HouseholdGroceryFiling
    let now: @MainActor () -> Date
    /// What this device remembers.
    var notes: HouseholdGroceryNotes
    /// The rows behind ``shelf``.
    private(set) var rows = HouseholdGroceryRows()
    /// Every row seen since the page was opened, as it was last seen live: what "Put it back" writes again.
    private(set) var seen: [HouseholdGroceryList: [HouseholdItemID: HouseholdGroceryRow]] = [:]
    /// The last place given out here on each list, so that two dinners added in one minute stay apart.
    var lastPlace: [HouseholdGroceryList: (minute: Int64, position: Int)] = [:]
    /// The basics as names are compared with them, and the basics they were read from.
    private var basicsRead: (basics: [HouseholdGroceryBasic], read: HouseholdGroceryBasicsRead)?
    /// Rows of Just you that were promised to acts and are not in ``shelf`` yet, and how many of those acts were done.
    private var promised = 0, kept = 0
    private var carriedRows: [HouseholdGroceryList: [HouseholdItemID: HouseholdGroceryRow]] = [:]
    private var pageIsOpen = false
    private var acts: [@MainActor (HouseholdGroceryDesk) async -> Void] = []
    private var savedNotes: HouseholdGroceryNotes
    private var workTask: Task<Void, Never>?
    private var workIsWanted = false
    private var sendTask: Task<Void, Never>?
    private var sendIsWanted = false
    private var notesAreTidied = false
    private var isStopped = false

    /// Makes a desk over an open household. `drawer` is the person's own, the same one the other desks use: without it there is
    /// no Just you, and nothing can be put there.
    public init(session: HouseholdSession, household: HouseholdID, filing: any HouseholdGroceryFiling, drawer: HouseholdDrawerSession?,
                now: @escaping @MainActor () -> Date = { Date() }) {
        self.session = session
        self.filing = filing
        self.drawer = drawer
        self.now = now
        notes = .of(household, filing: filing)
        savedNotes = notes
        work()
    }

    isolated deinit {
        workTask?.cancel()
        sendTask?.cancel()
    }

    // MARK: - When

    /// The household changed on this device (an edit, a part switched, a leaving, a stop): the lists are read again.
    public func householdChanged() { work() }

    /// A refresh finished. Call it once the other desks have settled after the same one: the first of them reads the person's
    /// drawer.
    public func refreshFinished() {
        notesAreTidied = true
        sendIsWanted = true
        work()
    }

    /// The Groceries page opened: from now on what is carried in is remembered.
    public func pageOpened() {
        guard !pageIsOpen else { return }
        pageIsOpen = true
        forgetCarried()
        work()
    }

    /// The page was left: what was carried in can't be put back any more.
    public func leftPage() {
        pageIsOpen = false
        forgetCarried()
    }

    private func forgetCarried() {
        seen = rows.live
        carriedRows = [:]
        lastCarried = nil
        guard !carried.isEmpty else { return }
        carried = [:]
        onChanged?()
    }

    /// Waits until nothing is under way. For whoever has to go on only after the acts went (leaving), and tests.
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
        workTask?.cancel()
        sendTask?.cancel()
        workTask = nil
        sendTask = nil
        acts = []
        onChanged = nil
        onCarriedOut = nil
    }

    // MARK: - At work

    /// Does something to the lists when its turn comes: one thing at a time, in the order the person did them. `rows` is how many
    /// new ones it brings to Just you.
    func act(adding rows: Int = 0, _ act: @escaping @MainActor (HouseholdGroceryDesk) async -> Void) {
        guard !isStopped else { return }
        promised += rows
        acts.append { desk in
            await act(desk)
            desk.kept += rows
        }
        work()
    }

    /// Whether `rows` more fit on Just you, after what was promised to the acts before.
    func hasRoom(for rows: Int) -> Bool { rows == 0 || rows <= shelf.justYouRoom - promised }

    /// Whether something known by one of these names is one of the basics. They are read once, until they change.
    public func matchesBasic(_ names: [String]) -> Bool {
        if let basicsRead, basicsRead.basics == shelf.basics { return basicsRead.read.matches(names) }
        let read = HouseholdGroceryBasicsRead(shelf.basics.flatMap { [$0.name] + alsoCalled($0) })
        basicsRead = (shelf.basics, read)
        return read.matches(names)
    }

    /// One run of the work at a time; what is asked for during it is answered by one more.
    private func work() {
        workIsWanted = true
        guard workTask == nil, !isStopped else { return }
        workTask = Task { [weak self] in
            // R2: bounded: each turn needs a new request, and a run that brings more than this many is resumed by the next act or
            // refresh.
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
        let before = (shelf, carried, lastCarried)
        if !shelf.isRead { await read() }
        let waiting = acts
        acts = []
        // R2: bounded by what the person did since the last turn.
        for act in waiting {
            guard !Task.isCancelled else { return }
            await act(self)
        }
        await read()
        if await carryInWhatIsFinished() { await read() }
        guard !Task.isCancelled else { return }
        if notesAreTidied { tidyNotes() }
        saveNotes()
        if before != (shelf, carried, lastCarried) { onChanged?() }
        if sendIsWanted { send() }
    }

    /// Reads both lists again, and what went into the house since.
    func read() async {
        let done = kept
        let replica = await session.replica, mayEdit = await session.mayEditNow, drawer = await drawer?.drawer
        let reading = HouseholdGroceryAtHand(notes: notes, mayEdit: mayEdit, stopped: stoppedRecipes(), hiddenName: hiddenName, now: now())
        let read = await Task.detached(priority: .userInitiated) { HouseholdGroceryRows(replica, drawer: drawer, reading: reading) }.value
        guard !Task.isCancelled else { return }
        // What those acts wrote is in what was read.
        promised -= done
        kept -= done
        let before = rows
        rows = read
        shelf = read.shelf
        if pageIsOpen { noteCarried(since: before) } else { seen = read.live }
    }

    /// Rows that were there and are cleared now were carried in: here, or by somebody else.
    private func noteCarried(since before: HouseholdGroceryRows) {
        for list in HouseholdGroceryList.allCases {
            let live = rows.live[list] ?? [:], cleared = rows.cleared[list] ?? []
            seen[list, default: [:]].merge(live) { _, new in new }
            let went = (before.live[list] ?? [:]).filter { cleared.contains($0.key) }
            carriedRows[list] = (carriedRows[list] ?? [:]).merging(went) { _, new in new }.filter { live[$0.key] == nil }
            let wasEverything = went.isEmpty ? carried[list]?.wasEverything ?? false : shelf.open(list).isEmpty
            let lines = HouseholdGroceryRows.lines(carriedRows[list].map { Array($0.values) } ?? [])
            carried[list] = lines.isEmpty ? nil : HouseholdGroceryCarried(lines: lines, wasEverything: wasEverything)
            if !went.isEmpty { lastCarried = list }
        }
        if let last = lastCarried, carried[last] == nil { lastCarried = carried.keys.first }
    }

    /// Carries in each list on which everything is ticked (the head of this file). Returns whether anything went.
    private func carryInWhatIsFinished() async -> Bool {
        var went = false
        for list in HouseholdGroceryList.allCases {
            let basket = shelf.basket(list)
            guard shelf.mayWrite, shelf.newerRows[list] == 0, !basket.isEmpty, shelf.open(list).isEmpty, !Task.isCancelled else { continue }
            went = await clear(list, seen: Self.seen(basket)) || went
        }
        return went
    }

    /// The rows behind lines, as they were read.
    static func seen(_ lines: [HouseholdGroceryLine]) -> [HouseholdItemID: Data] {
        Dictionary(lines.flatMap(\.parts).map { ($0.item, $0.row) }, uniquingKeysWith: { first, _ in first })
    }

    /// Clears exactly these rows of a list. Returns whether any went.
    func clear(_ list: HouseholdGroceryList, seen: [HouseholdItemID: Data]) async -> Bool {
        do {
            switch list {
            case .everyones:
                guard try await session.edit({ try $0.clearGroceries(seen) }) > 0 else { return false }
                onCarriedOut?()
            case .mine:
                guard let drawer, try await drawer.clear(.justYou, seen: seen) > 0 else { return false }
                sendIsWanted = true
            }
            return true
        } catch {
            refused("clear", error)
            return false
        }
    }

    // MARK: - Writing down

    /// Notes that something could not be written. Only what went wrong: never a name.
    func refused(_ what: String, _ error: any Error) {
        FernletAuditLog.log("household.groceries.refused", context: ["act": what, "error": "\(error)"])
    }

    /// Something of Just you changed: it goes up with the person's iCloud sync.
    func mineChanged() { sendIsWanted = true }

    /// Sends the drawer, beside the work: a list has to answer in a shop with no signal.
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

    private func tidyNotes() {
        notesAreTidied = false
        guard shelf.isOn, !pageIsOpen, !shelf.hasNewerRows else { return }
        notes.keepOnly(Set(rows.live.values.flatMap { $0.values.compactMap(\.body.batch) }))
    }

    private func saveNotes() {
        guard notes != savedNotes else { return }
        guard filing.saveGroceryNotes(notes) else {
            FernletAuditLog.log("household.groceries.notesNotSaved")
            return
        }
        savedNotes = notes
    }
}
