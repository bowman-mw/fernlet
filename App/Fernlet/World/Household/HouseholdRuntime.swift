// HouseholdRuntime.swift
// Fernlet
//
// One device's household at work, as 2b's hand-over says to make it ("For 2c"): one `HouseholdRunGate`, the
// session over the household's own local store asking that gate whether it may run and why not (so a person
// may still leave while paused), the CloudKit carrier asked the same gate before every request, and
// `HouseholdRefresher(session:gate:account:)` with the process's one account keeper. It exists only while a
// household store is open on this device (`FernletStore+Household.swift` opens it).
//
// Opening finds one of three things: the replica the store holds; no replica but the household's secrets in
// the keychain (Fernlet deleted and put back), from which the device begins again from its person's shelf
// (`HouseholdReplica(beginningAgainFrom:)`); or neither while the keychain still holds an item it cannot use,
// which is the standing "This device needs the household's keys" (`o_keys`).
//
// The gate starts closed. The store opens it (`refresher.resume()`) once nothing stops the household, and
// closes it first, before anything is cancelled, whenever something does (`refresher.stop(_:)`).

import CloudKitSync
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import Foundation

/// What the screens, joining and Delete Everything need of the carrier, without naming CloudKit: its health,
/// forgetting what it remembers on this device, the shelf a newcomer makes, whether the account holds one
/// already, and the carrier of the person's own private zones (who they blocked).
nonisolated struct HouseholdCarrierHandle: Sendable {
    /// How the carrier is doing now.
    var health: @Sendable () async -> HouseholdCloudHealth
    /// Forgets what the carrier remembers on this device. Returns whether it is gone.
    var wipe: @Sendable () async -> Bool
    /// Makes this person's empty shelf and returns its way in (joining); `nil` with no iCloud or network.
    var prepareShelf: @Sendable (HouseholdOwnZoneNames) async -> Data? = { _ in nil }
    /// Whether the account holds a household's shelf already (plan 18, U1 and U3); `nil` when not known.
    var accountHoldsAShelf: @Sendable () async -> Bool? = { nil }
    /// The carrier of the person's own private zones, or `nil` (tests): the blocks live in one.
    var drawer: (any HouseholdDrawerCarrying)?

    /// A carrier with nothing to say and nothing to forget (tests).
    static let quiet = HouseholdCarrierHandle(health: { HouseholdCloudHealth() }, wipe: { true })

    /// The CloudKit carrier.
    static func cloud(_ transport: HouseholdCloudTransport) -> HouseholdCarrierHandle {
        HouseholdCarrierHandle(health: { await transport.health }, wipe: { await transport.wipe() },
                               prepareShelf: { await transport.prepareShelf($0) },
                               accountHoldsAShelf: { await transport.accountHoldsAShelf() }, drawer: transport)
    }
}

/// A carrier for a household that is not open here yet (founding, joining, adding one's own device), with the
/// gate it asks. The gate is opened only while it is used before the household opens; the runtime made over
/// it opens it for good (`refresher.resume()`).
struct HouseholdFreshCarrier {
    /// The gate the carrier asks before every request.
    let gate: HouseholdRunGate
    /// The carrier, for the session.
    let transport: any HouseholdTransporting
    /// The same carrier's other doors.
    let handle: HouseholdCarrierHandle

    /// The CloudKit carrier over a new gate, or `nil` when the phone has no place for its files.
    static func cloud() -> HouseholdFreshCarrier? {
        let gate = HouseholdRunGate()
        guard let transport = HouseholdCloud.transport(mayContinue: { gate.mayRun }) else { return nil }
        return HouseholdFreshCarrier(gate: gate, transport: transport, handle: .cloud(transport))
    }

    /// Runs `work` with the gate open, and shuts it again.
    func whileOpen<T>(_ work: () async -> T) async -> T {
        gate.open()
        let result = await work()
        gate.close()
        return result
    }
}

/// How the store makes what a household that begins on this device needs: a carrier, a store and its place,
/// the account's keeper, and the record id of the account (for the device codes). The app's is ``cloud``; a
/// test hands its own in memory.
struct HouseholdRuntimeMaker {
    /// A carrier over a gate of its own.
    var carrier: () -> HouseholdFreshCarrier?
    /// The store a new household is written to, in its ordinary place.
    var store: () throws -> HouseholdLocalStore?
    /// Where that store's folder is, for the line marks.
    var place: () -> HouseholdPlace?
    /// The account's keeper, asked for only when a household begins (it is made on first use).
    var account: () -> (any HouseholdAccountKeeping)?
    /// The record id Apple made for the person in this app, as the codes compare accounts; `nil` with no
    /// iCloud.
    var accountRecord: @Sendable () async -> String?
    /// Removes what a household left in its ordinary places (the folder and the keychain item), with no store
    /// open: Forget here. Returns whether it is all gone.
    var wipePlaces: () -> Bool = { HouseholdLocalStore.wipeOrdinaryPlaces() }

    /// The app's: CloudKit, the ordinary place and the process's keeper.
    static var cloud: HouseholdRuntimeMaker {
        HouseholdRuntimeMaker(carrier: { HouseholdFreshCarrier.cloud() }, store: { try HouseholdLocalStore() },
                              place: { HouseholdPlace.standard }, account: { HouseholdCloud.accountKeeper },
                              accountRecord: {
                                  guard case .available(let name) = await HouseholdCloudKitDatabase().account() else { return nil }
                                  return name
                              })
    }
}

/// What opening the household's store on this device found.
enum HouseholdOpening {
    /// A household, at work.
    case opened(HouseholdRuntime)
    /// No household here.
    case nothing
    /// Still in, but the keys this device kept cannot be used (`o_keys`): another device of the person's
    /// shows the code, or someone who lives there is met.
    case needsKeys
}

/// Why an existing household store could not be opened here.
nonisolated enum HouseholdOpeningError: Error, Equatable, Sendable {
    /// The store holds a household for another identity than this device's.
    case anotherIdentity
    /// The carrier has no place for its files on this device.
    case noCarrier
}

/// One device's household at work: the gate, the session, the refresher and the store they write to.
@MainActor
final class HouseholdRuntime {
    /// The one gate: asked by the session and the carrier before every step.
    let gate: HouseholdRunGate
    /// The session over the replica.
    let session: HouseholdSession
    /// When the session refreshes and sends.
    let refresher: HouseholdRefresher
    /// Where the household lives on this device, for the line marks; `nil` for a store in memory.
    let place: HouseholdPlace?
    /// The open store, emptied by Delete Everything before the folder goes. What passes only in person is kept in it
    /// too (`HouseholdCatchUp`).
    let store: HouseholdLocalStore?
    /// Whose device this is, in which household (step 3a: what `HouseholdCatchUp` is made for).
    let seat: HouseholdSeat
    /// The carrier's health, wipe and joining doors.
    let carrier: HouseholdCarrierHandle
    /// What this device is.
    let deviceKind: HouseholdDeviceKind
    /// Sends what may still go when Fernlet leaves the front (a refresher wait: its handle is kept).
    private var leaveTask: Task<Void, Never>?
    /// Who this person blocked, kept by person in their own `hb-` zone (`HouseholdBlocks`); `nil` without a
    /// store or a carrier for it (tests).
    let blocks: HouseholdDrawerSession?
    /// This person's recipes and the household (step 2d): the acts waiting here, what is shown and what is asked.
    /// Set once the store is there to be read (``openRecipes(of:syncIsOn:)``).
    private(set) var recipes: HouseholdRecipeDesk?
    /// This person's products and foods and the household (step 2e), made beside ``recipes`` and stopped with them.
    private(set) var foods: HouseholdFoodDesk?
    /// The household's groceries and the person's Just you list (step 3c), made beside the others over the same drawer.
    private(set) var groceries: HouseholdGroceryDesk?
    /// The household's home gym (step 3d), made beside the others.
    private(set) var gym: HouseholdGymDesk?
    /// The household's house (step 4a), made beside the others.
    private(set) var house: HouseholdHouseDesk?
    /// The house's plants and the household's pets (step 4b), made beside the house.
    private(set) var pets: HouseholdPetsDesk?
    /// The household's shared table (step 3b), over the same drawer and over what passes only in person; `nil` without that.
    private(set) var table: HouseholdTableDesk?
    /// Which household this is.
    let household: HouseholdID
    /// The food desk's turn after a refresh, once the recipe desk has settled (its handle is kept: the end cancels it).
    private var foodTurn: Task<Void, Never>?
    /// Whether a refresh that reached this person's own shelf finished and the food desk has not heard of it yet.
    private var foodsOweAnOwnReading = false
    /// The view of the store's recipes and foods the desks read (they hold it weakly).
    private var recipeBook: HouseholdStoreBook?
    /// The person's own drawer, where what they answered about their recipes is kept for their other device; it
    /// follows their iCloud sync switch. `nil` without a store or a carrier for it (tests).
    private var drawer: HouseholdDrawerSession?
    /// The blocks zone's reading after a refresh (its handle is kept: the end of the household cancels it).
    private var blocksTask: Task<Void, Never>?
    /// Whether another reading of the blocks zone was asked for while one ran.
    private var blocksWanted = false
    /// Whether the blocks zone has been read to the end since the household opened here: the first time it is,
    /// one more refresh arranges the shelf's readers that waited for it (`HouseholdReadersHold`).
    private var blocksHaveBeenRead = false

    /// Puts the parts together. The gate stays closed until ``refresher`` is resumed.
    ///
    /// - Parameters:
    ///   - replica: The replica the store held.
    ///   - identity: This device's identity.
    ///   - transport: The carrier, asked `gate.mayRun` before every request.
    ///   - carrier: The same carrier's health and wipe.
    ///   - store: The open store, or `nil` for one in memory.
    ///   - place: Where the household's folder is, or `nil` for none.
    ///   - account: The account's keeper, or `nil` (tests).
    ///   - gate: The gate the carrier was made with.
    ///   - deviceKind: What this device says it is in its own row, from its hardware model.
    init(replica: HouseholdReplica, identity: any HouseholdDeviceIdentity, transport: any HouseholdTransporting,
         carrier: HouseholdCarrierHandle, store: HouseholdLocalStore?, place: HouseholdPlace?,
         account: (any HouseholdAccountKeeping)?, gate: HouseholdRunGate,
         deviceKind: HouseholdDeviceKind = .current) {
        self.gate = gate
        self.store = store
        seat = HouseholdSeat(replica)
        self.place = place
        self.carrier = carrier
        self.deviceKind = deviceKind
        // Readers wait for the blocks zone (`HouseholdReadersHold`), and a later way in is never announced on the
        // account of someone else who is in (review fix 7: every session the app makes compares accounts).
        let held = HouseholdReadersHold(transport)
        let session = HouseholdSession(replica: replica, identity: identity, transport: held, store: store,
                                       deviceKind: deviceKind.coreKind,
                                       accountsMatch: { HouseholdCloudWayIn.isSameAccount($0, $1) }, gate: gate)
        self.session = session
        refresher = HouseholdRefresher(session: session, gate: gate, account: account)
        blocks = HouseholdRuntime.zoneSession(.blocks, isOn: true, replica: replica, session: session, carrier: carrier,
                                              store: store, gate: gate)
        startingReplica = replica
        household = replica.household
        held.holdUntilRead(blocks)
    }

    /// The replica the household opened with, for the desk's first look: an act made at once is weighed against it.
    /// Let go of once the desk has it.
    private var startingReplica: HouseholdReplica?

    isolated deinit {
        leaveTask?.cancel()
        blocksTask?.cancel()
        foodTurn?.cancel()
        recipes?.stop()
        foods?.stop()
        groceries?.stop()
        gym?.stop()
        house?.stop()
        pets?.stop()
        table?.stop()
    }

    /// Puts this person's recipes (step 2d) and their products and foods (step 2e) to work with the household. `syncIsOn` is
    /// their iCloud sync switch, which the drawer follows. Carried-out acts go up as the person's edits.
    func openRecipes(of appStore: FernletStore, syncIsOn: Bool) {
        guard recipes == nil, let startingReplica else { return }
        self.startingReplica = nil
        let book = HouseholdStoreBook(appStore)
        recipeBook = book
        drawer = Self.zoneSession(.drawer, isOn: syncIsOn, replica: startingReplica, session: session, carrier: carrier,
                                  store: store, gate: gate)
        let filing: any HouseholdRecipeFiling = place.map { HouseholdRecipeFiles(place: $0) } ?? HouseholdRecipeMemoryFiling()
        let desk = HouseholdRecipeDesk(session: session, replica: startingReplica, book: book, filing: filing, drawer: drawer,
                                       startsShared: { HouseholdRowReading.sharing(in: $0)?.setting == .mostMeals })
        desk.hiddenName = AddressedCopy.plain(HouseholdRecipeCopy.hiddenName)
        desk.readNames = { HouseholdRowReading.memberNames(in: $0) }
        desk.readPage = { [weak appStore] content in appStore?.readingPageLines(of: content) ?? content }
        desk.onCarriedOut = { [weak self] in self?.refresher.didEdit() }
        recipes = desk
        openFoods(startingReplica, book: book)
        openGroceries(of: startingReplica.household)
        openGym()
        openHouse()
        openPets()
    }

    /// The home gym's desk. It knows no place of the person's.
    private func openGym() {
        let desk = HouseholdGymDesk(session: session)
        desk.onCarriedOut = { [weak self] in self?.refresher.didEdit() }
        gym = desk
    }

    /// The house's desk. It knows no home of the person's.
    private func openHouse() {
        let desk = HouseholdHouseDesk(session: session)
        desk.onCarriedOut = { [weak self] in self?.refresher.didEdit() }
        house = desk
    }

    /// What time it is for the plants' and pets' desk: now (a test moves it past midnight).
    var petsNow: @MainActor () -> Date = { Date() }

    /// The plants' and pets' desk, on this device's calendar as it changes (a new time zone too): a drink and a walk are of the
    /// day where the person is.
    private func openPets() {
        let desk = HouseholdPetsDesk(session: session, now: { [weak self] in self?.petsNow() ?? Date() },
                                     calendar: Calendar.autoupdatingCurrent)
        desk.onCarriedOut = { [weak self] in self?.refresher.didEdit() }
        pets = desk
    }

    /// The food desk, over the same book and the same drawer.
    private func openFoods(_ replica: HouseholdReplica, book: HouseholdStoreBook) {
        let filing: any HouseholdFoodFiling = place.map { HouseholdFoodFiles(place: $0) } ?? HouseholdFoodMemoryFiling()
        let desk = HouseholdFoodDesk(session: session, replica: replica, book: book, filing: filing, drawer: drawer)
        desk.hiddenName = AddressedCopy.plain(HouseholdRecipeCopy.hiddenName)
        desk.onCarriedOut = { [weak self] in self?.refresher.didEdit() }
        foods = desk
    }

    /// The grocery desk, over the same drawer.
    private func openGroceries(of household: HouseholdID) {
        let filing: any HouseholdGroceryFiling = place.map { HouseholdGroceryFiles(place: $0) } ?? HouseholdGroceryMemoryFiling()
        let desk = HouseholdGroceryDesk(session: session, household: household, filing: filing, drawer: drawer)
        desk.hiddenName = AddressedCopy.plain(HouseholdRecipeCopy.hiddenName)
        desk.stoppedRecipes = { [weak self] in self?.recipes?.stoppedItems ?? [] }
        desk.onCarriedOut = { [weak self] in self?.refresher.didEdit() }
        groceries = desk
    }

    /// The table's desk, which `make` puts over what passes only in person: this file knows nothing of that. Made once, for as
    /// long as that is open; `nil` where there is one already, or the person's drawer isn't open yet.
    func openTable(_ make: (HouseholdSession, HouseholdDrawerSession?) -> HouseholdTableDesk) -> HouseholdTableDesk? {
        guard table == nil, recipes != nil else { return nil }
        let desk = make(session, drawer)
        desk.hiddenName = AddressedCopy.plain(HouseholdRecipeCopy.hiddenName)
        table = desk
        return desk
    }

    /// What passes in person closes: the table with it, and first.
    func closeTable() {
        table?.stop()
        table = nil
    }

    /// Fernlet came to the front: neither desk puts anything up before a refresh of this opening.
    func desksCameToFront() {
        recipes?.cameToFront()
        foods?.cameToFront()
    }

    /// The household changed on this device: the desks read it again.
    func desksHouseholdChanged() {
        recipes?.householdChanged()
        foods?.householdChanged()
        groceries?.householdChanged()
        gym?.householdChanged()
        house?.householdChanged()
        pets?.householdChanged()
        table?.householdChanged()
    }

    /// After a refresh: the recipe desk works first, and the food desk once it has settled, since the answers of both lie in
    /// the one drawer that the recipe desk reads. Everyone's groceries are read at once: the refresh brought them, and the drawer
    /// may take seconds. `ownShelfWasRead` says whether acts may go up; a food desk whose turn gave
    /// way to a later refresh still hears of it.
    func desksRefreshed(ownShelfWasRead: Bool) {
        gym?.householdChanged()
        house?.householdChanged()
        pets?.householdChanged()
        guard let recipes else { return }
        if ownShelfWasRead { recipes.refreshFinished() } else { recipes.householdChanged() }
        groceries?.householdChanged()
        foodsOweAnOwnReading = foodsOweAnOwnReading || ownShelfWasRead
        foodTurn?.cancel()
        foodTurn = Task { [weak self] in
            await recipes.settled()
            guard !Task.isCancelled, let self, let foods = self.foods else { return }
            if self.foodsOweAnOwnReading { foods.refreshFinished() } else { foods.householdChanged() }
            self.foodsOweAnOwnReading = false
            // The recipe desk has read the drawer by now, Just you with it.
            self.groceries?.refreshFinished()
            self.table?.refreshFinished()
        }
    }

    /// Waits until no desk has anything under way, the food desk's turn after a refresh included.
    func desksSettled() async {
        await recipes?.settled()
        await foodTurn?.value
        await foods?.settled()
        await groceries?.settled()
        await gym?.settled()
        await house?.settled()
        await pets?.settled()
        await table?.settled()
    }

    /// Stops the desks for good.
    private func stopDesks() {
        foodTurn?.cancel()
        recipes?.stop()
        foods?.stop()
        groceries?.stop()
        gym?.stop()
        house?.stop()
        pets?.stop()
        closeTable()
        recipes = nil
        foods = nil
        groceries = nil
        gym = nil
        house = nil
        pets = nil
    }

    /// The person turned their iCloud sync on or off on this device: the drawer follows it.
    func setSync(isOn: Bool) {
        guard let drawer else { return }
        Task { await drawer.setOn(isOn) }
    }

    /// The session over one of this person's private zones, asked the same gate. The blocks zone is made again
    /// whenever it is gone while their shelf exists (a block belongs to the household); the drawer only when the
    /// person says so.
    private static func zoneSession(_ zone: HouseholdDrawerZone, isOn: Bool, replica: HouseholdReplica, session: HouseholdSession,
                                    carrier: HouseholdCarrierHandle, store: HouseholdLocalStore?,
                                    gate: HouseholdRunGate) -> HouseholdDrawerSession? {
        guard let drawerCarrier = carrier.drawer, let store else { return nil }
        let sealer = HouseholdDrawerSealer(namer: replica.namer, household: replica.household, member: replica.me, zone: zone)
        guard let drawer = try? HouseholdDrawer.stored(in: store, sealer: sealer, isOn: isOn) else { return nil }
        return HouseholdDrawerSession(drawer: drawer, carrier: drawerCarrier, store: store, parts: {
            let replica = await session.replica
            return HouseholdDrawerParts(ownZones: replica.ownZoneNames, ownAccess: replica.roster.view.access(for: replica.me),
                                        makesGoneZoneAgain: zone == .blocks && replica.shelves[replica.me] == .readable)
        }, mayRun: { gate.mayRun })
    }

    /// Reads and writes the blocks zone (after a household refresh), then hands `reconcile` whom it holds blocked and
    /// unblocked and whether it was read to the end. Asked while a reading is under way, one more follows it.
    func refreshBlocks(_ reconcile: @escaping @MainActor (HouseholdHeldBlocks, Bool) async -> Void) {
        guard let blocks else { return }
        guard blocksTask == nil else {
            blocksWanted = true
            return
        }
        blocksTask = Task { [weak self] in
            // R2: bounded at two readings: the one asked for, and one asked for while it ran.
            for _ in 0 ..< 2 {
                self?.blocksWanted = false
                let report = await blocks.refresh(now: Date())
                guard !Task.isCancelled else { return }
                if report.ran { await reconcile(await Self.held(in: blocks), report.hasRead) }
                if report.hasRead { self?.blocksWereRead() }
                guard self?.blocksWanted == true else { break }
            }
            self?.blocksTask = nil
        }
    }

    /// Whom the blocks zone, as held here, says this person blocked and unblocked: after another device of theirs handed
    /// over its blocks in person. Empty without a blocks zone.
    func heldBlocks() async -> HouseholdHeldBlocks {
        guard let blocks else { return HouseholdHeldBlocks() }
        return await Self.held(in: blocks)
    }

    private static func held(in blocks: HouseholdDrawerSession) async -> HouseholdHeldBlocks {
        HouseholdHeldBlocks(blocked: HouseholdBlocks.members(in: await blocks.visible(.block)),
                            unblocked: HouseholdBlocks.unblocked(in: await blocks.removed(.block)))
    }

    /// The blocks zone was read to the end: the first time, one refresh, so readers held for it are arranged now.
    private func blocksWereRead() {
        guard !blocksHaveBeenRead else { return }
        blocksHaveBeenRead = true
        refresher.screenOpened()
    }

    /// Writes down in the blocks zone that this person blocked `member`, or no longer does, and sends it.
    func keepBlock(_ member: HouseholdMemberID, isBlocked: Bool) async throws {
        guard let blocks else { return }
        let item = HouseholdBlocks.item(member)
        if isBlocked {
            try await blocks.put(.block, item: item, body: Data(), now: Date())
        } else {
            try await blocks.remove(.block, item: item, now: Date())
        }
        _ = await blocks.send(now: Date())
    }

    /// Opens the household store in its ordinary place, for this device's identity, with the CloudKit carrier
    /// and the account's keeper (see the head of this file for the three things it may find).
    ///
    /// - Throws: The store's own errors (locked, damaged), ``HouseholdOpeningError``, or the replica's
    ///   decoding error.
    static func opening(identity: any HouseholdDeviceIdentity, place: HouseholdPlace,
                        deviceKind: HouseholdDeviceKind = .current) throws -> HouseholdOpening {
        let store = try HouseholdLocalStore()
        guard let replica = try restoredReplica(from: store, identity: identity, now: Date()) else {
            return HouseholdKeptKeys.holdsAnItem() ? .needsKeys : .nothing
        }
        guard replica.device == identity.keys else { throw HouseholdOpeningError.anotherIdentity }
        let gate = HouseholdRunGate()
        guard let transport = HouseholdCloud.transport(mayContinue: { gate.mayRun }) else {
            throw HouseholdOpeningError.noCarrier
        }
        return .opened(HouseholdRuntime(replica: replica, identity: identity, transport: transport,
                                        carrier: .cloud(transport), store: store, place: place,
                                        account: HouseholdCloud.accountKeeper, gate: gate, deviceKind: deviceKind))
    }

    /// A household that begins on this device (founded here, joined in person, or handed over by code): its
    /// replica is written to a new store at once, and the parts are put together over `carrier`.
    static func starting(_ replica: HouseholdReplica, identity: any HouseholdDeviceIdentity,
                         carrier: HouseholdFreshCarrier, maker: HouseholdRuntimeMaker) throws -> HouseholdRuntime {
        var replica = replica
        let store = try maker.store()
        try store?.apply(replica.drainChanges())
        return HouseholdRuntime(replica: replica, identity: identity, transport: carrier.transport,
                                carrier: carrier.handle, store: store, place: maker.place(), account: maker.account(),
                                gate: carrier.gate)
    }

    /// The replica `store` holds, or, with none, the one begun again from the secrets the keychain kept
    /// (written to `store` at once); `nil` when there is neither.
    static func restoredReplica(from store: HouseholdLocalStore, identity: any HouseholdDeviceIdentity,
                                now: Date) throws -> HouseholdReplica? {
        if let state = try store.load() { return try HouseholdReplica(restoring: state) }
        guard let kept = try store.keptSecrets() else { return nil }
        var replica = try HouseholdReplica(beginningAgainFrom: kept, device: identity.keys, now: now)
        try store.apply(replica.drainChanges())
        FernletAuditLog.log("household.open.beganAgain")
        return replica
    }

    /// How the carrier is doing.
    func health() async -> HouseholdCloudHealth {
        await carrier.health()
    }

    /// Fernlet left the front: the edits that may still go are sent, then everything stops.
    func leftFront() {
        leaveTask?.cancel()
        leaveTask = Task { [refresher] in await refresher.leftFront() }
    }

    /// Delete Everything's first household step, before `HouseholdWipe.run`: the refresher stops for good (the
    /// gate closes first, then every task is cancelled), the account's switch goes off, and the open store,
    /// the carrier's memory, the line marks, the name's report and the caught-up dates are emptied, so nothing of
    /// this household can write behind the wipe. Returns whether all of it is gone.
    func stopForWipe(accountSwitch: HouseholdCloudSwitch) async -> Bool {
        leaveTask?.cancel()
        stopDesks()
        refresher.stop(.wipe)
        accountSwitch.set(false)
        var storeIsEmpty = true
        do {
            try store?.wipe()
        } catch {
            storeIsEmpty = false
        }
        let carrierForgot = await carrier.wipe()
        blocksTask?.cancel()
        let marksGone = (place?.removeMarks() ?? true) && (place?.removeNameReport() ?? true)
            && (place?.removeCaughtUp() ?? true) && (place?.removeRecipeActs() ?? true)
            && (place?.removeFoodActs() ?? true) && (place?.removeGroceryNotes() ?? true) && (place?.removeGym() ?? true)
            && (place?.removeHouse() ?? true) && (place?.removePets() ?? true) && (place?.removeWalks() ?? true)
        return storeIsEmpty && carrierForgot && marksGone
    }
}
