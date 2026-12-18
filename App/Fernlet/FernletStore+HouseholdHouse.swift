// FernletStore+HouseholdHouse.swift
// Fernlet
//
// The household's house on this device (household step 4a): whether there is one here, what its screens read, and which of the
// person's homes on the map it stands at.
//
// THERE IS A HOUSE HERE only where a household is open, its part `.house` is on on this device, not in a decoy, not while everything
// is deleted, not while the household is paused by age or another Apple Account is signed in (``householdHouse``). Everywhere else
// the board is `nil`: the map draws today's house, which is not a button, and the household page has no row for it.
//
// WHICH HOME. A mark on this device only (`HouseholdHouseFiles.swift`): a home's id, never its point or label, in no row and no log.
// ``householdHouseHome`` says the rule's answer; ``pickHouseholdHome(_:)`` keeps the person's answer to "Which home is …?".

import FernletDomainModel
import FernletFoundation
import FernletHousehold
import Foundation
import WorldMapStore

extension FernletStore {
    // MARK: - Whether there is a house

    /// The house's desk where there is a house here; `nil` with no household, the part off here, in a decoy, while everything is
    /// deleted, while paused by age and while another Apple Account is signed in.
    var householdHouse: HouseholdHouseDesk? {
        guard !duressSessionActive, !deleteAllInProgress, householdGateInputs.mayRun, !household.carrierSaysAnotherAccount,
              let desk = householdRuntime?.house, desk.shelf.isRead, desk.shelf.isIn, desk.shelf.isOn else { return nil }
        return desk
    }

    /// Where the household's house stands among the person's homes: none without a house here, else the rule of
    /// ``HouseholdHouseHome``.
    var householdHouseHome: HouseholdHouseHome {
        guard household.house != nil, !duressSessionActive else { return .none }
        let hex = householdRuntime?.household.hex
        let picked = household.houseKeeping.record.flatMap { $0.household == hex ? $0.home : nil }
        return HouseholdHouseHome(homes: worldHomes.homes.map(\.id), picked: picked)
    }

    // MARK: - The file

    /// Says where the file is, and reads it. When a household opens here.
    func openHouseholdHouse(at place: HouseholdPlace?) {
        guard household.houseKeeping.location?.folder != place?.folder else { return }
        household.houseKeeping = HouseholdHouseKeeping(location: place, record: nil, isRead: place == nil)
        readHouseholdHouse()
    }

    /// Reads the file where that was not possible yet (the phone was locked). In a decoy nothing is read.
    func readHouseholdHouse() {
        guard !household.houseKeeping.isRead, let place = household.houseKeeping.location, !duressSessionActive,
              !deleteAllInProgress else { return }
        switch place.readHouse() {
        case .unreadable: return
        case .missing: break
        case .undecodable: if !place.removeHouse() { FernletAuditLog.log("household.house.fileNotRemoved") }
        case .record(let record): household.houseKeeping.record = record
        }
        household.houseKeeping.isRead = true
    }

    /// The person's answer to "Which home is Maple Street?": `home` is the household's on this device from now on. Only one of the
    /// homes saved now, only where there is a house; never in a decoy.
    func pickHouseholdHome(_ home: UUID) {
        readHouseholdHouse()
        guard household.house != nil, !duressSessionActive, !deleteAllInProgress, household.houseKeeping.isRead,
              let runtime = householdRuntime, worldHomes.homes.contains(where: { $0.id == home }) else { return }
        let record = HouseholdHouseRecord(household: runtime.household.hex, home: home)
        household.houseKeeping.record = record
        if let place = household.houseKeeping.location, !place.saveHouse(record) {
            // Kept in memory for now; the next pick writes it again.
            FernletAuditLog.log("household.house.fileNotWritten")
        }
    }

    /// Everything goes: the mark leaves memory here, and its file with the household's folder.
    func forgetHouseholdHouseForWipe() {
        household.houseKeeping = HouseholdHouseKeeping()
        household.showHouse(nil)
    }

    // MARK: - What the person does

    /// What the house's screens can do. The tiles' ways out are the host's (`HouseholdHouseHost`), which sets its own.
    func makeHouseholdHouseActions() -> HouseholdHouseActions {
        HouseholdHouseActions(apply: { [weak self] from, to in self?.applyHouseholdHouse(from: from, to: to) },
                              openGroceries: {}, openGym: {}, openPlants: {}, openPets: {})
    }

    /// Writes what Decorate changed, the difference only. Refused where there is no house or it may not be changed now.
    func applyHouseholdHouse(from: HouseholdHouseRoom, to: HouseholdHouseRoom) {
        guard from != to, let desk = householdHouse, desk.shelf.mayWrite else { return }
        desk.apply(from: from, to: to)
        householdDidEdit()
    }

    // MARK: - The board

    /// Puts the house as it stands now on the screens: `nil` where there is none here.
    func refreshHouseholdHouseBoard() {
        guard !household.isStaged else { return }
        guard let desk = householdHouse else {
            household.showHouse(nil)
            refreshHouseholdPlantsAndPets(house: nil)
            return
        }
        let model = household.model, shelf = desk.shelf
        var board = HouseholdHouseBoard()
        board.household = model.householdWord
        board.device = model.thisWord
        board.people = Self.housePeople(model)
        board.room = shelf.room
        board.groceriesToGet = household.groceries.isOn ? household.groceries.shelf.open(.everyones).count : nil
        board.gymThings = household.gym.isOn ? household.gym.list.thingCount : nil
        board.mayWrite = shelf.mayWrite && shelf.isReady && model.recipeWait != .paused
        board.notice = Self.houseNotice(model.notices, shelf: shelf)
        // Step 4b: the Plants and Pets tiles, and their own boards from the same reading.
        if let tiles = householdPetsTiles() {
            board.plants = tiles.plants
            board.pets = tiles.pets
        }
        board.petLooks = householdPets?.shelf.pets.map(\.look) ?? []
        household.showHouse(board)
        refreshHouseholdPlantsAndPets(house: board)
    }

    /// Everyone who lives here, in the order they joined, nobody who is blocked.
    nonisolated static func housePeople(_ model: HouseholdScreenModel) -> [HouseholdHousePerson] {
        let byMember = Dictionary(model.people.map { ($0.member, $0) }, uniquingKeysWith: { first, _ in first })
        return model.joinedOrder.compactMap { member in
            guard let person = byMember[member], !person.isBlocked else { return nil }
            return HouseholdHousePerson(member: member, look: person.look, isMe: person.isMe)
        }
    }

    /// The household's most pressing notice that is about the house too; what waits is counted among its own rows.
    nonisolated static func houseNotice(_ notices: [HouseholdNotice], shelf: HouseholdHouseShelf) -> HouseholdNotice? {
        // R2: bounded by the kinds of notices.
        for notice in notices {
            switch notice {
            case .noICloud, .iCloudFull, .noRoomToShare: return notice
            case .changesWaiting: if shelf.waiting > 0 { return .changesWaiting(shelf.waiting) }
            case .updateFernlet: if shelf.hasNewerRows { return notice }
            case .gettingReady, .syncOff: continue
            }
        }
        return nil
    }
}
