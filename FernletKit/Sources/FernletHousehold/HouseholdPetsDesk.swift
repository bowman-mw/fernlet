// HouseholdPetsDesk.swift
// FernletHousehold
//
// One device's plants and pets at work (household step 4b), shaped as the house's desk: it reads the rows into ``shelf`` and
// writes what a person did, one act after another, straight into the replica. After each reading it writes the walk lines' cover
// rows of the day (see `HouseholdPetsRows.swift`). Whether this device may say a pet had a walk (its switch, iCloud) is the app's
// to decide: here a walk needs only the house on and the pet there.

import FernletFoundation
import Foundation

/// The household's plants and pets at work on one device.
@MainActor
public final class HouseholdPetsDesk {
    /// The plants and pets as last read.
    public private(set) var shelf = HouseholdPetsShelf()
    /// Called when the rows were read again and something of them changed, and after every act, whatever came of it.
    public var onChanged: (@MainActor () -> Void)?
    /// Called after rows were written, cover rows too: the refresher sends them with the person's other edits.
    public var onCarriedOut: (@MainActor () -> Void)?

    private let session: HouseholdSession
    private let now: @MainActor () -> Date
    private let calendar: Calendar
    private var acts: [@Sendable (inout HouseholdReplica, Date) throws -> Int] = []
    private var actsUnderWay = 0
    private var workTask: Task<Void, Never>?
    private var workIsWanted = false
    private var isStopped = false

    /// Makes a desk over an open household, and reads it. `calendar` is the device's: it says what today is.
    public init(session: HouseholdSession, now: @escaping @MainActor () -> Date, calendar: Calendar) {
        self.session = session
        self.now = now
        self.calendar = calendar
        work()
    }

    isolated deinit {
        workTask?.cancel()
    }

    // MARK: - What a person does

    /// Whether something the person did is not in ``shelf`` yet.
    public var hasActsWaiting: Bool { !acts.isEmpty || actsUnderWay > 0 }

    /// Gives a plant today's drink: nothing where it had one today, from anybody.
    public func water(_ plant: HouseholdItemID) {
        let calendar = calendar
        act { try $0.water(plant, day: HouseholdDay.number(of: $1, calendar: calendar), now: $1) }
    }

    /// Adds a pet, and returns its item at once; `nil` where nothing would be added: a look with no name, a household with as
    /// many pets as it may have, the house off on this device, or nothing to be written now.
    public func addPet(_ look: HouseholdPetLook) -> HouseholdItemID? {
        guard !isStopped, look.isNamed, shelf.isOn, shelf.mayWrite, !shelf.isFull else { return nil }
        let item = HouseholdItemID.random(), look = look.normalized
        act { try $0.addPet(look, item: item, now: $1) }
        return item
    }

    /// Changes a pet's look or name: the newest change wins.
    public func change(_ pet: HouseholdItemID, to look: HouseholdPetLook) {
        act { try $0.changePet(pet, to: look, now: $1) }
    }

    /// Removes a pet, for everyone.
    public func removePet(_ pet: HouseholdItemID) {
        act { try $0.removePet(pet, now: $1) }
    }

    /// Says the pets had a walk today. The app calls it only where this device may say so.
    public func walked(_ pets: [HouseholdItemID]) {
        let calendar = calendar
        act { try $0.walked(pets, day: HouseholdDay.number(of: $1, calendar: calendar)) }
    }

    // MARK: - When

    /// The household changed on this device, a refresh brought something, or the day turned: the rows are read again.
    public func householdChanged() { work() }

    /// Waits until nothing is under way.
    public func settled() async {
        // R2: bounded; each turn ends one run of the work.
        for _ in 0 ..< 64 {
            guard let workTask else { return }
            await workTask.value
        }
    }

    /// Stops what is under way for good: the household closes here.
    public func stop() {
        isStopped = true
        workTask?.cancel()
        workTask = nil
        acts = []
        onChanged = nil
        onCarriedOut = nil
    }

    // MARK: - At work

    private func act(_ act: @escaping @Sendable (inout HouseholdReplica, Date) throws -> Int) {
        guard !isStopped else { return }
        acts.append(act)
        work()
    }

    /// One run of the work at a time; what is asked for during it is answered by one more.
    private func work() {
        workIsWanted = true
        guard workTask == nil, !isStopped else { return }
        workTask = Task { [weak self] in
            // R2: bounded: each turn needs a new request, and a run that brings more than this many is resumed below.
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
        let before = shelf, waiting = acts
        acts = []
        actsUnderWay = waiting.count
        var written = 0
        // R2: bounded by what the person did since the last turn.
        for act in waiting {
            guard !Task.isCancelled else { return }
            written += await carryOut(act)
        }
        let today = HouseholdDay.number(of: now(), calendar: calendar)
        let replica = await session.replica, mayEdit = await session.mayEditNow
        var read = await Task.detached(priority: .userInitiated) { HouseholdPetsShelf(replica, mayEdit: mayEdit, today: today) }.value
        guard !Task.isCancelled else { return }
        if read.isOn, read.mayWrite, read.needsCover {
            // The cover rows hold nothing the shelf shows: it stays as read.
            written += await carryOut { replica, _ in try replica.coverWalkLines(day: today) }
            read.needsCover = false
        }
        actsUnderWay = 0
        shelf = read
        if written > 0 { onCarriedOut?() }
        if before != read || !waiting.isEmpty { onChanged?() }
    }

    private func carryOut(_ act: @escaping @Sendable (inout HouseholdReplica, Date) throws -> Int) async -> Int {
        let now = now()
        do {
            return try await session.edit { try act(&$0, now) }
        } catch {
            // Only what went wrong: never what was changed.
            FernletAuditLog.log("household.pets.refused", context: ["error": "\(error)"])
            return 0
        }
    }
}
