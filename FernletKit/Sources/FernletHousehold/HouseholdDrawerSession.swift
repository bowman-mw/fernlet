// HouseholdDrawerSession.swift
// FernletHousehold
//
// One private zone of one person at work: a drawer, a carrier and somewhere to write it down. A refresh
// reads the zone, takes in what it finds and sends what is waiting. Nothing here runs by itself, and
// `mayRun` stops it cold (a decoy session, an age pause): it is asked before every call to the carrier
// and before every write to the store.

import FernletDomainModel
import Foundation

/// What a drawer needs to know of the household at the moment it is read or written.
public nonisolated struct HouseholdDrawerParts: Equatable, Sendable {
    /// The names of this person's own zones.
    public var ownZones: HouseholdOwnZoneNames
    /// How the roster says this person's shelf is reached, for the comparison of accounts.
    public var ownAccess: Data?
    /// `true` when a zone that is gone is made again without asking the person: who is blocked, while
    /// the shelf is still there. Never for the drawer.
    public var makesGoneZoneAgain: Bool

    /// Makes parts.
    public init(ownZones: HouseholdOwnZoneNames, ownAccess: Data? = nil, makesGoneZoneAgain: Bool = false) {
        self.ownZones = ownZones
        self.ownAccess = ownAccess
        self.makesGoneZoneAgain = makesGoneZoneAgain
    }
}

/// What one refresh or write of a drawer did.
public nonisolated struct HouseholdDrawerReport: Equatable, Sendable {
    /// `false` when the session was told not to run, the person's sync is off, the household has nothing
    /// to ask with, or another call was already at work.
    public var ran = false
    /// Whether another call was already at work.
    public var wasBusy = false
    /// Whether the zone answered to the end, or Apple said there is none.
    public var hasRead = false
    /// What the reading did, and the merging of copies a save met.
    public var reading = HouseholdDrawerReading()
    /// Records written to the zone.
    public var recordsSaved = 0
    /// Records taken out of it.
    public var recordsRemoved = 0
    /// Why the last save stopped early, if it did.
    public var saveFailure: HouseholdSaveFailure?
    /// Whether what this call brought about is written down on this device.
    public var isWrittenDown = false
}

/// One private zone of one person at work.
public actor HouseholdDrawerSession {
    /// The most times one call tries again after a save that brought nothing in or out: every record met another copy.
    private static let maxFruitlessSaves = 8
    /// The most times one call writes a batch: a full zone, and those tries.
    private static let maxSaveRounds = HouseholdDrawer.maxRows / HouseholdDrawer.batch + maxFruitlessSaves

    /// The drawer.
    public private(set) var drawer: HouseholdDrawer
    /// Whether the last refresh read the zone, or was told there is none. Nobody is added to a shelf's
    /// readers after a refresh that has not read who is blocked.
    public private(set) var hasRead = false
    private let carrier: any HouseholdDrawerCarrying
    private let store: any HouseholdDrawerStoring
    private let parts: @Sendable () async -> HouseholdDrawerParts?
    private let mayRun: @Sendable () -> Bool
    private var isBusy = false

    /// Makes a session. `parts` is asked at each refresh and write; `nil` (no household just now) stops it.
    public init(drawer: HouseholdDrawer, carrier: any HouseholdDrawerCarrying, store: any HouseholdDrawerStoring,
                parts: @escaping @Sendable () async -> HouseholdDrawerParts?,
                mayRun: @escaping @Sendable () -> Bool = { true }) {
        self.drawer = drawer
        self.carrier = carrier
        self.store = store
        self.parts = parts
        self.mayRun = mayRun
    }

    /// Whether a call to the carrier may be made now.
    private var mayCall: Bool { mayRun() && drawer.isActive && !Task.isCancelled }

    // MARK: - Reading and writing

    /// Reads the zone, takes in what it finds, and sends what is waiting. One call is at work at a time:
    /// a second one returns at once, and a reading that is under way is the one to wait for.
    public func refresh(now: Date) async -> HouseholdDrawerReport {
        var report = HouseholdDrawerReport()
        guard !isBusy else {
            report.wasBusy = true
            return report
        }
        hasRead = false
        guard mayCall else { return report }
        isBusy = true
        defer { isBusy = false }
        guard let asked = await parts(), mayCall else { return report }
        report.ran = true
        if asked.makesGoneZoneAgain { drawer.mayMakeAgain() }
        let wasHandedOver = await read(asked, now: now, report: &report)
        hasRead = report.hasRead
        // The carrier's reading position moves only once what it handed over is written down here, and
        // before anything else is asked of it.
        report.isWrittenDown = persist()
        if wasHandedOver, report.isWrittenDown, mayCall { await carrier.settleDrawer(drawer.zone) }
        // A zone that could not be reached is not written to either.
        if report.hasRead, await write(asked, now: now, report: &report) { report.isWrittenDown = persist() }
        return report
    }

    /// Sends what is waiting without reading first. It writes only what the last reading left it able to.
    public func send(now: Date) async -> HouseholdDrawerReport {
        var report = HouseholdDrawerReport()
        guard !isBusy else {
            report.wasBusy = true
            return report
        }
        guard mayCall else { return report }
        isBusy = true
        defer { isBusy = false }
        guard let asked = await parts(), mayCall else { return report }
        report.ran = true
        _ = await write(asked, now: now, report: &report)
        report.isWrittenDown = persist()
        return report
    }

    /// Reads the zone. Returns whether the carrier handed anything over that was taken in.
    private func read(_ asked: HouseholdDrawerParts, now: Date, report: inout HouseholdDrawerReport) async -> Bool {
        let plan = drawer.plan(ownZones: asked.ownZones, ownAccess: asked.ownAccess, now: now)
        let changes = await carrier.fetchDrawer(drawer.zone, plan: plan)
        // Told to stop, or switched off, while it read: what came is not taken in, and the carrier hands
        // it over again.
        guard mayRun(), drawer.isActive, changes.state != .unreachable else { return false }
        report.reading = drawer.ingest(changes, now: now)
        report.hasRead = report.reading.isAnswered
        return true
    }

    /// Sends batch after batch. Returns whether anything was asked of the carrier, so there is something
    /// to write down.
    private func write(_ asked: HouseholdDrawerParts, now: Date, report: inout HouseholdDrawerReport) async -> Bool {
        var hasAsked = false, fruitless = 0
        drawer.redateWhatIsAhead(now: now)
        // R2: bounded by maxSaveRounds.
        for _ in 0 ..< Self.maxSaveRounds {
            guard mayCall else { return hasAsked }
            let outbox = drawer.outbox(now: now)
            guard !outbox.isEmpty else { return hasAsked }
            let plan = drawer.plan(ownZones: asked.ownZones, ownAccess: asked.ownAccess, now: now)
            hasAsked = true
            let outcome = await carrier.saveDrawer(outbox.records, removing: outbox.removals, zone: drawer.zone, plan: plan)
            // It happened, whatever has been said since: only the memory of it is kept here.
            report.reading.add(drawer.apply(outcome, sent: outbox, now: now))
            report.recordsSaved += outcome.saved.count
            report.recordsRemoved += outcome.removedNames.count
            report.saveFailure = outcome.failure
            let moved = !outcome.saved.isEmpty || !outcome.conflicts.isEmpty || !outcome.removedNames.isEmpty
            if outcome.saved.isEmpty, outcome.removedNames.isEmpty { fruitless += 1 }
            guard outcome.failure == nil, moved, fruitless < Self.maxFruitlessSaves else { return hasAsked }
        }
        return hasAsked
    }

    // MARK: - Edits

    /// Puts something in, or writes it anew, and writes it down here. It goes up with the next write.
    public func put(_ kind: HouseholdKnownDrawerKind, item: HouseholdItemID, body: Data, now: Date) throws {
        guard mayRun() else { throw HouseholdDrawerError.notNow }
        try drawer.put(kind, item: item, body: body, now: now)
        persist()
    }

    /// Takes something out, and writes that down here.
    public func remove(_ kind: HouseholdKnownDrawerKind, item: HouseholdItemID, now: Date) throws {
        guard mayRun() else { throw HouseholdDrawerError.notNow }
        try drawer.remove(kind, item: item, now: now)
        persist()
    }

    /// Runs one more kind of edit (those of Just you), and writes it down here. What throws must have changed nothing.
    func edit<T: Sendable>(_ body: (inout HouseholdDrawer) throws(HouseholdDrawerError) -> T) throws -> T {
        guard mayRun() else { throw HouseholdDrawerError.notNow }
        let result = try body(&drawer)
        persist()
        return result
    }

    /// Says whether the person's own iCloud sync is on. A refresh under way stops at its next step.
    public func setOn(_ isOn: Bool) {
        drawer.isOn = isOn
    }

    /// The person turned their sync on here, or shared again: a zone that is gone may be made again.
    public func mayMakeAgain() throws {
        guard mayRun() else { throw HouseholdDrawerError.notNow }
        drawer.mayMakeAgain()
        persist()
    }

    /// The rows of one kind that are there.
    public func visible(_ kind: HouseholdKnownDrawerKind) -> [HouseholdDrawerRow] {
        drawer.visible(kind)
    }

    /// The rows of whom the person blocked and unblocked, for another device of theirs met in person.
    public func inPersonBlockRows(now: Date) -> [Data] {
        guard mayRun() else { return [] }
        return drawer.inPersonBlockRows(now: now)
    }

    /// Takes in what another device of the person's own handed over in person, and writes it down here. Returns whether
    /// any row was taken.
    public func takeInPerson(_ rows: [Data], now: Date) -> Bool {
        guard mayRun(), drawer.takeInPerson(rows, now: now) > 0 else { return false }
        persist()
        return true
    }

    /// The rows of one kind that say the thing was taken out: for a block, whom the person unblocked.
    public func removed(_ kind: HouseholdKnownDrawerKind) -> [HouseholdDrawerRow] {
        drawer.removed(kind)
    }

    /// Writes the drawer down. Returns whether it is written.
    @discardableResult
    private func persist() -> Bool {
        guard mayRun() else { return false }
        do {
            try store.saveDrawer(drawer.persisted, zone: drawer.zone)
            return true
        } catch {
            return false
        }
    }
}

extension HouseholdDrawerReading {
    /// Adds what a later reading of the same call did.
    mutating func add(_ other: HouseholdDrawerReading) {
        isAnswered = isAnswered || other.isAnswered
        rowsTaken += other.rowsTaken
        recordsRefused += other.recordsRefused
        rowsHeld += other.rowsHeld
        recordsFromNewer += other.recordsFromNewer
        rowsForgotten += other.rowsForgotten
    }
}
