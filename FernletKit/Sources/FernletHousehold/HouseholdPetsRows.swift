// HouseholdPetsRows.swift
// FernletHousehold
//
// The pets' rows and the plants in a replica (household step 4b): reading them into one shelf, and writing a pet, its change, its
// removal and its walk line. The one place that writes pets and walk lines. Plants and pets live inside the house: with the
// house off on this device there are none, and nothing is written from here.
//
// THE WALK LINE: one `walk-line` day flag a pet, its item the pet's, its stamp (day, flag) and nothing finer. `true` is written
// only by `walked`; every device that reads the pets writes `(today, false)` for each pet whose line isn't of today yet (a cover
// row), so that a line of today is on every shelf and does not say whose device walked the pet. A cover row never goes over a
// row of today.

import Foundation

/// The household's plants and pets, as this device reads them. READ ONLY: whatever changes goes through `HouseholdPetsDesk`.
public nonisolated struct HouseholdPetsShelf: Equatable, Sendable {
    /// How this device stopped taking part.
    public enum Ending: Equatable, Sendable {
        /// The person left, here or on another device of theirs.
        case left
        /// This device was taken out, or the household is gone.
        case takenOut
    }

    /// Whether the rows were read: before that, nothing here says anything.
    public internal(set) var isRead = false
    /// Whether this device takes part in the household now.
    public internal(set) var isIn = false
    /// How it stopped, where it did.
    public internal(set) var ending: Ending?
    /// Whether the house is on for this device. Off: no plants and no pets, and nothing is written from here.
    public internal(set) var isOn = false
    /// Whether this device has read what the household holds (as the house's shelf).
    public internal(set) var isReady = false
    /// Whether nothing waits to be read from the start (as the house's shelf).
    public internal(set) var isWhole = false
    /// Whether anything may be written now.
    public internal(set) var mayWrite = false
    /// The local day number (``HouseholdDay``) it was read on: what "today" means in it.
    public internal(set) var today: UInt32 = 0
    /// The plants standing in the house, in the room's order.
    public internal(set) var plants: [HouseholdPlant] = []
    /// The pets, at most ``HouseholdBounds/maxPets``, in the order of their items.
    public internal(set) var pets: [HouseholdPet] = []
    /// Whether a newer Fernlet wrote a pet or a drink: kept, not shown here, and never written over.
    public internal(set) var hasNewerRows = false
    /// How many changes made on this device are not in iCloud yet: drinks, pets and walks (not cover rows).
    public internal(set) var waiting = 0
    /// Whether the household has as many pets as it may: no other is added.
    public internal(set) var isFull = false
    /// Whether a pet's walk line is not of today yet: the desk writes the cover rows.
    var needsCover = false

    /// Nothing read.
    public init() {}

    /// Reads the plants and pets out of `replica` on day `today`. What is in a joint row is anybody's choice: call it off the main actor.
    init(_ replica: HouseholdReplica, mayEdit: Bool, today: UInt32) {
        let house = HouseholdHouseShelf(replica, mayEdit: mayEdit)
        isRead = house.isRead
        isIn = house.isIn
        ending = house.ending.map { $0 == .left ? .left : .takenOut }
        isOn = house.isOn
        isReady = house.isReady
        isWhole = house.isWhole
        self.today = today
        guard isOn else { return }
        mayWrite = house.mayWrite
        let drinks = replica.plantDrinks(counting: &waiting, newer: &hasNewerRows)
        plants = house.room.pieces.filter(\.thing.isPlant).map { piece in
            let had = drinks[piece.id] ?? HouseholdPlantDrinks()
            return HouseholdPlant(id: piece.id, thing: piece.thing, drinks: had.count, hadDrinkToday: had.days.contains(today))
        }
        readPets(replica)
    }

    private mutating func readPets(_ replica: HouseholdReplica) {
        var live = 0
        // R2: bounded by maxPetRowsRead.
        for (row, reading) in replica.petsRead(counting: &waiting) {
            let item = row.header.item
            switch reading {
            case .pet(let look):
                if pets.count < HouseholdBounds.maxPets {
                    pets.append(HouseholdPet(id: item, look: look, walkedToday: replica.dayFlag(.walkLine, item: item, day: today)))
                }
            case .newer: hasNewerRows = true
            case .none: continue
            }
            live += 1
            if replica.mayCoverWalkLine(of: item, day: today) { needsCover = true }
        }
        isFull = live >= HouseholdBounds.maxPets
    }
}

extension HouseholdReplica {
    /// The live pet rows that are pets (this build's or a newer one's), ordered by item, the first ``HouseholdBounds/maxPetRowsRead``,
    /// with what each says. `waiting` grows by every pet row of this device's not in iCloud yet, and every walk it said.
    func petsRead(counting waiting: inout Int) -> [(row: HouseholdLastingRow, reading: HouseholdPetBody.Reading)] {
        let pet = HouseholdRowKind(.pet), walk = HouseholdRowKind(.walkLine)
        var live: [HouseholdLastingRow] = []
        // R2: bounded by the rows one phone holds.
        for (name, row) in rows where row.header.kind == pet || row.header.kind == walk {
            let isPet = row.header.kind == pet
            if pendingOwn.contains(name), isPet || row.header.stamp.counter == 1 { waiting += 1 }
            if isPet, row.header.state == .live { live.append(row) }
        }
        let read = live.sorted { $0.header.item < $1.header.item }.prefix(HouseholdBounds.maxPetRowsRead)
        return read.map { ($0, Self.petReading($0)) }.filter { $0.reading != .none }
    }

    /// What a live pet row says: a newer Fernlet's row whatever its body.
    static func petReading(_ row: HouseholdLastingRow) -> HouseholdPetBody.Reading {
        guard row.header.isReadable, !isFromANewerFernlet(row) else { return .newer }
        return HouseholdPetBody(decoding: row.body)?.reading ?? .none
    }

    /// Adds a pet under `item`: nothing where the household has ``HouseholdBounds/maxPets`` pets already (a newer Fernlet's
    /// counted), where the item is taken, for a look with no name, or with the house off on this device. Returns how many rows
    /// were written.
    mutating func addPet(_ look: HouseholdPetLook, item: HouseholdItemID, now: Date) throws(HouseholdEditError) -> Int {
        guard isOn(HouseholdRowKind(.pet)), look.isNamed, petRow(item)?.header.state != .live else { return 0 }
        var ignored = 0
        guard petsRead(counting: &ignored).count < HouseholdBounds.maxPets else { return 0 }
        guard let bytes = HouseholdPetBody(look).encoded() else { throw .tooLarge }
        try putJoint(.pet, item: item, body: bytes, now: now)
        return 1
    }

    /// Changes a pet's look: the keys this build doesn't know stay. Nothing where the row says it already, where it is a newer
    /// Fernlet's or no pet's, for a look with no name, or with the house off on this device. Returns how many rows were written.
    mutating func changePet(_ item: HouseholdItemID, to look: HouseholdPetLook, now: Date) throws(HouseholdEditError) -> Int {
        guard isOn(HouseholdRowKind(.pet)), look.isNamed, let row = petRow(item), row.header.state == .live,
              case .pet(let held) = Self.petReading(row), held != look.normalized,
              var body = HouseholdPetBody(decoding: row.body) else { return 0 }
        body.set(look)
        guard let bytes = body.encoded() else { throw .tooLarge }
        try putJoint(.pet, item: item, body: bytes, now: now)
        return 1
    }

    /// Removes a pet, for everyone, a newer Fernlet's too. Its walk line stays (a day flag has no removal). Returns how many rows
    /// were written.
    mutating func removePet(_ item: HouseholdItemID, now: Date) throws(HouseholdEditError) -> Int {
        guard isOn(HouseholdRowKind(.pet)), petRow(item)?.header.state == .live else { return 0 }
        try removeJoint(.pet, item: item, now: now)
        return 1
    }

    /// Says the pets had a walk on `day`: only live pets, and not where their line of the day says it already. Returns how many
    /// rows were written.
    mutating func walked(_ pets: [HouseholdItemID], day: UInt32) throws(HouseholdEditError) -> Int {
        guard isOn(HouseholdRowKind(.walkLine)) else { return 0 }
        var written = 0
        // R2: bounded by maxPetRowsRead.
        for item in Set(pets).sorted().prefix(HouseholdBounds.maxPetRowsRead) {
            guard let row = petRow(item), row.header.state == .live, Self.petReading(row) != .none,
                  walkLineStamp(of: item).map({ $0 < .dayFlag(day: day, flag: true) }) ?? true else { continue }
            try setDayFlag(.walkLine, item: item, day: day, flag: true)
            written += 1
        }
        return written
    }

    /// Writes `(day, false)` for every pet read whose line is not of `day` yet; never over a row of `day`. Returns how many rows
    /// were written.
    mutating func coverWalkLines(day: UInt32) throws(HouseholdEditError) -> Int {
        guard isOn(HouseholdRowKind(.walkLine)) else { return 0 }
        var ignored = 0, written = 0
        // R2: bounded by maxPetRowsRead.
        for (row, _) in petsRead(counting: &ignored) where mayCoverWalkLine(of: row.header.item, day: day) {
            try setDayFlag(.walkLine, item: row.header.item, day: day, flag: false)
            written += 1
        }
        return written
    }

    /// Whether a cover row of `day` would be newer than the pet's line held: its line is of an earlier day, or there is none.
    func mayCoverWalkLine(of item: HouseholdItemID, day: UInt32) -> Bool {
        walkLineStamp(of: item).map { $0 < .dayFlag(day: day, flag: false) } ?? true
    }

    private func walkLineStamp(of item: HouseholdItemID) -> HouseholdStamp? {
        rows[namer.name(kind: HouseholdRowKind(.walkLine), author: nil, item: item)]?.header.stamp
    }

    private func petRow(_ item: HouseholdItemID) -> HouseholdLastingRow? {
        rows[namer.name(kind: HouseholdRowKind(.pet), author: nil, item: item)]
    }
}
