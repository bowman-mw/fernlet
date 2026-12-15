// FernletStore+HouseholdPets.swift
// Fernlet
//
// The house's plants and the household's pets on this device (household step 4b): whether there are any here, what their screens
// read, and what the person does with them.
//
// THEY LIVE INSIDE THE HOUSE: there are plants and pets here exactly where there is a house (``householdHouse``): a household open,
// its part `.house` on here, not in a decoy, not while everything is deleted, not while paused by age or another Apple Account is
// signed in. Everywhere else the boards are `nil`, and the walk's chips, "With Biscuit" and Move's chips with them.
//
// THIS DEVICE ONLY (`HouseholdPetsFiles.swift`): the switch "Show when they've had a walk" (off at first) and the pets whose names
// were reported here, shown as their kind word from then on. Nothing of either is sent.

import FernletDomainModel
import FernletFoundation
import FernletHousehold
import Foundation

extension FernletStore {
    // MARK: - Whether there are plants and pets

    /// The plants' and pets' desk where there is a house here; `nil` everywhere ``householdHouse`` is.
    var householdPets: HouseholdPetsDesk? {
        guard householdHouse != nil, let desk = householdRuntime?.pets, desk.shelf.isRead, desk.shelf.isIn,
              desk.shelf.isOn else { return nil }
        return desk
    }

    // MARK: - The file

    /// Says where the file is, and reads it. When a household opens here.
    func openHouseholdPets(at place: HouseholdPlace?) {
        guard household.petsKeeping.location?.folder != place?.folder else { return }
        household.petsKeeping = HouseholdPetsKeeping(location: place, record: nil, isRead: place == nil)
        readHouseholdPets()
    }

    /// Reads the file where that was not possible yet (the phone was locked). In a decoy nothing is read.
    func readHouseholdPets() {
        guard !household.petsKeeping.isRead, let place = household.petsKeeping.location, !duressSessionActive,
              !deleteAllInProgress else { return }
        switch place.readPets() {
        case .unreadable: return
        case .missing: break
        case .undecodable: if !place.removePets() { FernletAuditLog.log("household.pets.fileNotRemoved") }
        case .record(let record): household.petsKeeping.record = record
        }
        household.petsKeeping.isRead = true
    }

    /// This device's record for the household open here; `nil` with none, in a decoy, or before the file was read.
    var householdPetsRecord: HouseholdPetsRecord? {
        guard !duressSessionActive, household.petsKeeping.isRead, let hex = householdRuntime?.household.hex else { return nil }
        return household.petsKeeping.record(of: hex)
    }

    /// Keeps `change` of this device's record, in memory and in its file. Only where there are pets here; never in a decoy.
    private func keepHouseholdPets(_ change: (inout HouseholdPetsRecord) -> Void) {
        readHouseholdPets()
        guard householdPets != nil, !deleteAllInProgress, var record = householdPetsRecord else { return }
        change(&record)
        household.petsKeeping.record = record
        if let place = household.petsKeeping.location, !place.savePets(record) {
            // Kept in memory for now; the next change writes it again.
            FernletAuditLog.log("household.pets.fileNotWritten")
        }
    }

    /// Everything goes: the switch and the reports leave memory here, and their file with the household's folder.
    func forgetHouseholdPetsForWipe() {
        household.petsKeeping = HouseholdPetsKeeping()
        household.showPlantsAndPets(plants: nil, pets: nil)
    }

    // MARK: - What the person does

    /// What the plants' and pets' screens can do. Decorate is the host's (`HouseholdHouseHost`), which sets its own.
    func makeHouseholdPetsActions() -> HouseholdPetsActions {
        var actions = HouseholdPetsActions.inert
        actions.water = { [weak self] plant in self?.waterHouseholdPlant(plant) }
        actions.add = { [weak self] look in self?.addHouseholdPet(look) }
        actions.change = { [weak self] pet, look in self?.changeHouseholdPet(pet, to: look) }
        actions.remove = { [weak self] pet in self?.removeHouseholdPet(pet) }
        actions.report = { [weak self] pet, reason in self?.reportHouseholdPetName(pet, reason: reason) }
        actions.setWalkLine = { [weak self] isOn in self?.setHouseholdWalkLine(isOn) }
        return actions
    }

    /// The desk where it may be written to now; `nil` otherwise.
    var writablePets: HouseholdPetsDesk? {
        guard let desk = householdPets, desk.shelf.mayWrite, desk.shelf.isReady, household.model.recipeWait != .paused else {
            return nil
        }
        return desk
    }

    /// Water: a drink for the plant today, from anyone. A drink for a plant is not a drink in the person's day.
    func waterHouseholdPlant(_ plant: HouseholdItemID) {
        guard let desk = writablePets else { return }
        desk.water(plant)
        householdPetsDidEdit()
    }

    /// Add a pet; refused with six already.
    func addHouseholdPet(_ look: HouseholdPetLook) {
        guard let desk = writablePets, !desk.shelf.isFull, look.isNamed else { return }
        _ = desk.addPet(look)
        householdPetsDidEdit()
    }

    /// A pet's new look or name.
    func changeHouseholdPet(_ pet: HouseholdItemID, to look: HouseholdPetLook) {
        guard let desk = writablePets, look.isNamed else { return }
        desk.change(pet, to: look)
        householdPetsDidEdit()
    }

    /// Remove: the pet goes for everyone (the page asked first).
    func removeHouseholdPet(_ pet: HouseholdItemID) {
        guard let desk = writablePets else { return }
        desk.removePet(pet)
        householdPetsDidEdit()
    }

    /// Report this name: on this device the pet shows as its kind word from now on. Nothing is sent.
    func reportHouseholdPetName(_ pet: HouseholdItemID, reason: ReportReason) {
        keepHouseholdPets { $0.report(pet.hex) }
        FernletAuditLog.log("household.pets.nameReported", context: ["reason": reason.rawValue])
        refreshHouseholdHouseBoard()
    }

    /// "Show when they've had a walk" on this device. Only where the switch shows: somebody else lives there, and iCloud is here.
    func setHouseholdWalkLine(_ isOn: Bool) {
        let model = household.model
        guard Self.walkSwitch(people: model.people.count, notices: model.notices, isOn: false) == .off else { return }
        keepHouseholdPets { $0.walkLine = isOn }
        refreshHouseholdHouseBoard()
    }

    /// Something was written: it goes up as the person's edit, and the screens read the desk again.
    private func householdPetsDidEdit() {
        householdDidEdit()
        refreshHouseholdHouseBoard()
    }

    // MARK: - The boards

    /// Puts the plants and pets as they stand now on the screens (with the house's board, `board`): `nil` where there are none here.
    func refreshHouseholdPlantsAndPets(house board: HouseholdHouseBoard?) {
        guard let board, let desk = householdPets else {
            household.showPlantsAndPets(plants: nil, pets: nil)
            return
        }
        let shelf = desk.shelf, model = household.model
        let mayWrite = board.mayWrite && shelf.mayWrite && shelf.isReady
        var plants = HouseholdPlantsBoard()
        plants.household = board.household
        plants.device = board.device
        plants.plants = shelf.plants.map { HouseholdPlantEntry($0) }
        plants.people = board.people
        plants.mayWrite = mayWrite
        plants.notice = Self.petsNotice(model.notices, shelf: shelf)
        var pets = HouseholdPetsBoard()
        pets.household = board.household
        pets.device = board.device
        let reported = Set(householdPetsRecord?.reported ?? [])
        pets.pets = shelf.pets.map { HouseholdPetEntry($0, isReported: reported.contains($0.id.hex)) }
        pets.walkSwitch = Self.walkSwitch(people: model.people.count, notices: model.notices, isOn: householdPetsRecord?.walkLine ?? false)
        pets.isFull = shelf.isFull
        pets.mayWrite = mayWrite
        pets.notice = plants.notice
        pets.room = board.room
        pets.people = board.people
        pets.isEvening = board.isEvening
        household.showPlantsAndPets(plants: plants, pets: pets)
    }

    /// The switch "Show when they've had a walk": not there for somebody alone (nobody to tell), off and waiting without iCloud,
    /// else as this device keeps it.
    nonisolated static func walkSwitch(people: Int, notices: [HouseholdNotice], isOn: Bool) -> HouseholdPetsWalkSwitch {
        guard people > 1 else { return .hidden }
        guard !notices.contains(.noICloud) else { return .needsICloud }
        return isOn ? .on : .off
    }

    /// The household's most pressing notice that is about the plants and pets too; what waits is counted among their own rows.
    nonisolated static func petsNotice(_ notices: [HouseholdNotice], shelf: HouseholdPetsShelf) -> HouseholdNotice? {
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

    /// The house's tiles of the plants and the pets: "4 plants", and the first pet that had a walk today, else the pets' names as a
    /// list. `nil` where there are no plants and pets here.
    func householdPetsTiles() -> (plants: HouseholdHouseTileEntry, pets: HouseholdHouseTileEntry)? {
        guard let desk = householdPets else { return nil }
        let shelf = desk.shelf
        let reported = Set(householdPetsRecord?.reported ?? [])
        let shown = shelf.pets.map { (name: Self.shownName($0.look, isReported: reported.contains($0.id.hex)), walked: $0.walkedToday) }
        let plants = AddressedCopy.plain(HouseholdPlantsCopy.count(shelf.plants.count))
        let pets: String
        if let walked = shown.first(where: \.walked) {
            pets = AddressedCopy.plain(HouseholdPetsCopy.hadAWalkToday(walked.name))
        } else if shown.isEmpty {
            pets = AddressedCopy.plain(HouseholdPetsCopy.add)
        } else {
            pets = shown.map(\.name).formatted(.list(type: .and))
        }
        return (HouseholdHouseTileEntry(detail: plants), HouseholdHouseTileEntry(detail: pets))
    }

    /// A pet's name as this device shows it: its kind word ("Dog") once its name was reported here.
    nonisolated static func shownName(_ look: HouseholdPetLook, isReported: Bool) -> String {
        isReported ? AddressedCopy.plain(HouseholdPetsCopy.kind(look.kind)) : look.name
    }
}
