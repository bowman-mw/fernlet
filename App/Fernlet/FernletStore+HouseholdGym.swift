// FernletStore+HouseholdGym.swift
// Fernlet
//
// The home gym on this device (household step 3d): which place uses the household's list, what training reads of it, and what
// happens to today's plan when the list changes.
//
// FOUR RULES.
//   - A place's own equipment in `settings` is never changed by the household. One exception: a place without a list of its own
//     gets a copy when it stops using the household's (``keepHouseholdGymAsOwn(_:)``, the only writer).
//   - What is READ for training is ``trainingSettings``; what is WRITTEN is `settings`. Nothing may write the first into the second
//     (`HouseholdGymWallTests`).
//   - The mark is in ``HouseholdGymRecord``, a file on this device (`HouseholdGymFiles.swift`).
//   - The record's list changes in one function for what somebody else did (``takeHouseholdGym(_:)``) and one for what the person did
//     here (``changeHouseholdGym(_:)``): their own change is followed by today's plan as a change of their equipment always was,
//     and somebody else's is not. Where that took something the plan uses, the person is asked.
//
// With no household, with the part switched off here, in a decoy and while everything is deleted, `trainingSettings` is `settings`.

import DiaryStore
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import Foundation

extension FernletStore {
    // MARK: - What training reads

    /// The settings with the household's home gym on the place that uses it here: what every screen, plan and export that says what
    /// a place has reads. It is never saved, and nothing of it may be written into ``settings``.
    var trainingSettings: FernletSettings {
        var settings = settings
        guard let record = householdGymInUse, let index = settings.workoutLocations.firstIndex(where: { $0.id == record.place }) else { return settings }
        settings.workoutLocations[index] = record.list.applied(to: settings.workoutLocations[index], unit: householdGymUnit)
        return settings
    }

    /// Whether the place trained at now uses the household's list: kept with today's plan (``GuidedPlanBasis/usesHouseholdGym``).
    var trainsInHouseholdGym: Bool { householdGymInUse.map { $0.place == settings.activeWorkoutLocation.id } ?? false }

    /// The record while a place here uses the household's list; `nil` while that place isn't among the saved ones.
    private var householdGymInUse: HouseholdGymRecord? {
        guard !duressSessionActive, !deleteAllInProgress, let record = household.gymKeeping.record, !record.isSuspended,
              let place = record.place, settings.workoutLocations.contains(where: { $0.id == place }) else { return nil }
        return record
    }

    private var householdGymUnit: LoadUnit { WorkoutLoadContextBuilder.defaultUnit(for: .current) }

    /// The household's home gym at work here; `nil` with none open, in a decoy, and while everything is deleted.
    private var householdGym: HouseholdGymDesk? { duressSessionActive || deleteAllInProgress ? nil : householdRuntime?.gym }

    // MARK: - The file

    /// Says where the file is, and reads it. At launch before today's plan is, and when a household opens.
    func openHouseholdGym(at place: HouseholdPlace?) {
        guard household.gymKeeping.location?.folder != place?.folder else {
            // A household that gave way to this one took its folder along, with the note about it.
            if let place, household.gymKeeping.record != nil, !FileManager.default.fileExists(atPath: place.gymFile.path) { saveHouseholdGym() }
            return
        }
        household.gymKeeping.location = place
        household.gymKeeping.isRead = place == nil
        // What was noted about a household that went from here goes into this one's folder.
        if household.gymKeeping.record != nil {
            household.gymKeeping.isRead = true
            saveHouseholdGym()
        }
        readHouseholdGym()
    }

    /// Reads the file where that was not possible yet. Returns whether it is known what it says: while it isn't, today's plan is
    /// left as it is. In a decoy nothing is read, and the plan is kept by ``GuidedPlanBasis/usesHouseholdGym``.
    @discardableResult
    func readHouseholdGym() -> Bool {
        guard !household.gymKeeping.isRead, let place = household.gymKeeping.location, !duressSessionActive, !deleteAllInProgress else { return true }
        switch place.readGym() {
        case .unreadable: return false
        case .missing: break
        case .undecodable: if !place.removeGym() { FernletAuditLog.log("household.gym.fileNotRemoved") }
        case .record(let record): household.gymKeeping.record = record
        }
        household.gymKeeping.isRead = true
        return true
    }

    /// Writes the record down. One that could not be written is written again the next time Fernlet is in front.
    private func saveHouseholdGym() {
        guard household.gymKeeping.isRead, let place = household.gymKeeping.location else { return }
        household.gymKeeping.needsWrite = !place.saveGym(household.gymKeeping.record)
    }

    /// Fernlet came to the front: what the locked phone refused is tried again, and a mark whose household is gone here goes.
    func householdGymCameToFront() {
        guard readHouseholdGym(), !duressSessionActive, !deleteAllInProgress else { return }
        if household.gymKeeping.needsWrite { saveHouseholdGym() }
        if householdRuntime == nil, household.model.standing != .needsKeys, household.gymKeeping.record?.place != nil,
           household.gymKeeping.location?.storeExists == false {
            endHouseholdGym(leftByChoice: false)
        }
        // What came while the file could not be read, or in a decoy, is taken in now.
        householdGymWasRead()
    }

    // MARK: - What the person does

    /// What the home gym's screens can do.
    func makeHouseholdGymActions() -> HouseholdGymActions {
        HouseholdGymActions(
            turnOn: { [weak self] place, hasOwnList, start in self?.turnOnHouseholdGym(at: place, hasOwnList: hasOwnList, start: start) },
            turnOff: { [weak self] in self?.turnOffHouseholdGym() },
            save: { [weak self] from, to in self?.saveHouseholdGymList(from: from, to: to) },
            closeNews: { [weak self] in self?.changeHouseholdGym(followsPlan: false) { $0.seen = $0.list } },
            updatePlan: { [weak self] in self?.updatePlanForHouseholdGym() },
            keepPlan: { [weak self] in self?.changeHouseholdGym(followsPlan: false) { $0.asked = nil } },
            closeLeft: { [weak self] in self?.changeHouseholdGym(followsPlan: false) { $0.left = nil } })
    }

    /// `place` uses the household's list here from now on. Its own list is not touched. Refused while another place does, and for
    /// one that isn't saved.
    func turnOnHouseholdGym(at place: UUID, hasOwnList: Bool, start: HouseholdGymStart) {
        refreshHouseholdGymBoard()
        let board = household.gym
        guard board.isOn, board.place == nil, board.hold == nil || !board.list.isEmpty, let runtime = householdRuntime, readHouseholdGym(),
              settings.workoutLocations.contains(where: { $0.id == place }) else { return }
        var list = board.list
        if case .adding(let own) = start, board.hold == nil {
            list = list.adding(own).bounded()
            runtime.gym?.add(own)
        }
        var record = household.gymKeeping.record ?? HouseholdGymRecord(household: runtime.household.hex)
        record.household = runtime.household.hex
        record.place = place
        record.hasOwnList = hasOwnList
        record.list = list
        record.seen = list
        record.asked = nil
        record.left = nil
        household.gymKeeping.record = record
        changeHouseholdGym { _ in }
    }

    /// The place uses its own list again. One without gets a copy of the household's first.
    func turnOffHouseholdGym() {
        changeHouseholdGym { record in
            keepHouseholdGymAsOwn(&record)
            record.forgetPlace()
        }
    }

    /// Writes what the person changed on the household's list, and nothing else of it.
    func saveHouseholdGymList(from: HouseholdGymList, to: HouseholdGymList) {
        guard let desk = householdGym, householdGymInUse != nil, householdGymHold == nil, from != to else { return }
        desk.apply(from: from, to: to)
        changeHouseholdGym { record in
            record.list = HouseholdGymList.merged(to, from: from, onto: record.list).bounded()
            record.seen = HouseholdGymList.merged(to, from: from, onto: record.seen).keeping(record.list)
        }
    }

    /// "Update today's plan": what hasn't been started is built again on the list as it is now.
    func updatePlanForHouseholdGym() {
        guard householdGymInUse != nil, readHouseholdGym() else { return }
        changeHouseholdGym(followsPlan: false) { $0.asked = nil }
        rebuildTodaysGuidedPlan(for: .space)
        refreshHouseholdGymBoard()
    }

    /// Changes the record by the person's own doing: written down, followed by today's plan unless the change can't matter to it,
    /// and shown.
    private func changeHouseholdGym(followsPlan: Bool = true, _ change: (inout HouseholdGymRecord) -> Void) {
        guard !duressSessionActive, !deleteAllInProgress, readHouseholdGym(), var record = household.gymKeeping.record else { return }
        change(&record)
        household.gymKeeping.record = record.isEmpty ? nil : record
        saveHouseholdGym()
        if followsPlan { refreshTodaysGuidedPlanForChanges() }
        refreshHouseholdGymBoard()
    }

    /// Gives a place without a list of its own a copy of the household's, yours to change. The one time the household writes into
    /// a place's equipment. One that was given a list meanwhile, on another device, keeps that.
    @discardableResult
    private func keepHouseholdGymAsOwn(_ record: inout HouseholdGymRecord) -> Bool {
        guard !record.hasOwnList, !record.isSuspended, let place = settings.workoutLocations.first(where: { $0.id == record.place }) else { return false }
        record.hasOwnList = true
        guard HouseholdGymList(place).isEmpty, place.unknownEquipmentTokens.isEmpty, place.unreadableWeights == nil else { return false }
        diary.upsertWorkoutLocation(record.list.applied(to: place, unit: householdGymUnit))
        // Saved now, not in a second: the record, which has the only other copy, is written without the place right after this.
        if !flushPendingSnapshotSave() { FernletAuditLog.log("household.gym.copyNotSavedYet") }
        return true
    }

    // MARK: - What happens by itself

    /// The desk read the rows again, after an act here, a refresh or a switch.
    func householdGymWasRead() {
        guard let desk = householdGym, desk.shelf.isRead, !desk.hasActsWaiting, readHouseholdGym() else {
            refreshHouseholdGymBoard()
            return
        }
        let shelf = desk.shelf
        if let ending = shelf.ending {
            endHouseholdGym(leftByChoice: ending == .left)
        } else if let record = household.gymKeeping.record, record.place != nil || record.isSuspended, let runtime = householdRuntime,
                  record.household != runtime.household.hex {
            endHouseholdGym(leftByChoice: false)
        } else {
            followHouseholdGymSwitch(shelf)
            if shelf.isOn, shelf.isReady, household.gymKeeping.record?.waitsForReading != true { takeHouseholdGym(shelf.list) }
        }
        refreshHouseholdGymBoard()
    }

    /// The home gym was switched off or on again on this device (Settings of the household). Off: the place's own list goes on, a
    /// copy where it has none. On: the list as it was last used, until it has been read again.
    private func followHouseholdGymSwitch(_ shelf: HouseholdGymShelf) {
        let wasOff = household.gymKeeping.record?.isSuspended ?? false
        if !shelf.isOn, !wasOff, let runtime = householdRuntime {
            if household.gymKeeping.record == nil { household.gymKeeping.record = HouseholdGymRecord(household: runtime.household.hex) }
            changeHouseholdGym { record in
                keepHouseholdGymAsOwn(&record)
                record.household = runtime.household.hex
                record.isSuspended = true
                record.asked = nil
            }
        } else if shelf.isOn, wasOff {
            changeHouseholdGym { record in
                record.isSuspended = false
                record.waitsForReading = !shelf.isWhole
            }
        } else if shelf.isOn, shelf.isWhole, household.gymKeeping.record?.waitsForReading == true {
            changeHouseholdGym(followsPlan: false) { $0.waitsForReading = false }
        }
    }

    /// The household's list as it is now, changed by somebody else (what the person does here is in the record already). Today's
    /// plan stays; where it uses something that went, the person is asked.
    private func takeHouseholdGym(_ list: HouseholdGymList) {
        guard var record = household.gymKeeping.record, record.place != nil, record.list != list else { return }
        let before = record.asked?.dayKey == todayKey ? record.asked?.list : nil
        record.asked = HouseholdGymAsked(dayKey: todayKey, list: before ?? record.list)
        record.seen = record.seen.keeping(list)
        record.list = list
        household.gymKeeping.record = record
        moveGuidedPlanBasisToHouseholdGym()
        dropAnsweredHouseholdGymQuestion()
        saveHouseholdGym()
    }

    /// This device is out of the household, or the household is gone here. The place gets its own list back, a copy where it never
    /// had one, and that is noted. Needs nothing from iCloud.
    func endHouseholdGym(leftByChoice: Bool) {
        guard !duressSessionActive, !deleteAllInProgress, readHouseholdGym(), let record = household.gymKeeping.record,
              record.place != nil || record.isSuspended || record.waitsForReading else { return }
        changeHouseholdGym { record in
            let wasInUse = !record.isSuspended, isCopy = keepHouseholdGymAsOwn(&record)
            if wasInUse, let place = settings.workoutLocations.first(where: { $0.id == record.place }) {
                record.left = HouseholdGymLeftNote(household: record.name, place: place.id, things: place.ownedEquipment.count, isCopy: isCopy,
                                                   leftByChoice: leftByChoice)
            }
            record.forgetPlace()
            record.isSuspended = false
            record.waitsForReading = false
        }
    }

    /// The person took places off their list on this device: a mark on one of them goes with it. A place that is only missing after
    /// a sync keeps its mark, which then does nothing.
    func householdGymPlacesWereRemoved(_ places: Set<UUID>) {
        guard let place = household.gymKeeping.record?.place, places.contains(place) else {
            refreshHouseholdGymBoard()
            return
        }
        changeHouseholdGym(followsPlan: false) { $0.forgetPlace() }
    }

    /// Everything goes: the record leaves memory here, and its file with the household's folder.
    func forgetHouseholdGymForWipe() {
        household.gymKeeping = HouseholdGymKeeping()
    }

    // MARK: - Today's plan

    /// What today's plan uses that went, after somebody else's change; empty with nothing asked.
    private func householdGymIsGoneFromPlan() -> [HouseholdGymThing] {
        guard let record = householdGymInUse, let asked = record.asked, asked.dayKey == todayKey, let plan = currentGuidedWorkoutPlan,
              guidedPlanMemo.basis?.spaceID == record.place, let place = settings.workoutLocations.first(where: { $0.id == record.place }) else { return [] }
        return HouseholdGymPlanUse(before: asked.list, now: record.list, at: place, unit: householdGymUnit)
            .gone(from: plan.sessions.filter { !isGuidedSessionPinned($0) })
    }

    /// Forgets the question once nothing is left to ask: the thing is back, the plan is another, or what used it was started. Not
    /// before today's plan was read back at launch.
    private func dropAnsweredHouseholdGymQuestion() {
        guard household.gymKeeping.record?.asked != nil, guidedPlanFile == nil || guidedPlanDisk.loaded,
              householdGymIsGoneFromPlan().isEmpty else { return }
        household.gymKeeping.record?.asked = nil
        saveHouseholdGym()
    }

    /// Today's plan changed, or a session of it was started or finished: what is asked about it is looked at again.
    func guidedPlanChangedForHouseholdGym() {
        guard household.gymKeeping.record?.asked != nil else { return }
        refreshHouseholdGymBoard()
    }

    // MARK: - The board

    /// Why the list can't be changed here now.
    private var householdGymHold: HouseholdGymHold? {
        guard let shelf = householdGym?.shelf, shelf.isRead else { return .gettingReady }
        if !shelf.mayWrite { return .paused }
        return shelf.isReady && household.gymKeeping.record?.waitsForReading != true ? nil : .gettingReady
    }

    /// Puts the home gym as it stands now on the screens.
    func refreshHouseholdGymBoard() {
        guard !household.isStaged else { return }
        guard !duressSessionActive, !deleteAllInProgress else {
            household.showGym(HouseholdGymBoard())
            return
        }
        dropAnsweredHouseholdGymQuestion()
        let inUse = householdGymInUse, shelf = householdGym?.shelf
        var board = HouseholdGymBoard()
        board.left = household.gymKeeping.record?.left.flatMap { note in settings.workoutLocations.contains { $0.id == note.place } ? note : nil }
        // Before the household is open here, and without its keys, the place goes on with the list it had.
        board.isOn = shelf.flatMap { $0.isRead ? $0.isOn : nil } ?? (inUse != nil)
        if board.isOn {
            noteHouseholdNameForGym()
            board.household = household.model.standing.isIn ? household.model.householdWord : inUse?.name ?? household.model.householdWord
            board.hold = householdGymHold
            board.list = inUse?.list ?? shelf?.list ?? HouseholdGymList()
            board.notice = householdGymNotice(shelf)
        }
        if board.isOn, let inUse, let place = settings.workoutLocations.first(where: { $0.id == inUse.place }) {
            board.place = place.id
            board.placeHasOwnList = inUse.hasOwnList || !HouseholdGymList(place).isEmpty
            board.news = inUse.list.putIn(since: inUse.seen)
            let gone = householdGymIsGoneFromPlan()
            board.question = gone.isEmpty ? nil : HouseholdGymPlanQuestion(dayKey: todayKey, gone: gone, isStillThere: Set(gone).isSubset(of: inUse.list.things))
        }
        household.showGym(board)
    }

    /// Remembers what the household is called, for the note after leaving: by then nothing here may say it any more.
    private func noteHouseholdNameForGym() {
        guard household.gymKeeping.record?.place != nil, household.model.standing.isIn, household.model.standing != .needsKeys else { return }
        var name: String?
        if case .named(let title) = household.model.title { name = title }
        guard household.gymKeeping.record?.name != name else { return }
        household.gymKeeping.record?.name = name
        saveHouseholdGym()
    }

    /// The household's most pressing notice that is about the home gym too; what waits is counted among its own rows.
    private func householdGymNotice(_ shelf: HouseholdGymShelf?) -> HouseholdNotice? {
        // R2: bounded by the kinds of notices.
        for notice in household.model.notices {
            switch notice {
            case .noICloud, .iCloudFull, .noRoomToShare: return notice
            case .changesWaiting: if let shelf, shelf.waiting > 0 { return .changesWaiting(shelf.waiting) }
            case .updateFernlet: if shelf?.hasNewerRows == true { return notice }
            case .gettingReady, .syncOff: continue
            }
        }
        return nil
    }
}
