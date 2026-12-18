// HouseholdState.swift
// Fernlet
//
// The household as the screens read it (household step 2c): one `HouseholdScreenModel`, rebuilt after every
// refresh and every edit, and the device-only line marks behind it. Memory only, like the road trip's
// `RoadTripMeshState`: the store holds it (`FernletStore.household`), its own rules decide when it is
// rebuilt (`FernletStore+Household.swift`), and a decoy and every wipe drop it (``forget()``).
//
// No view ever waits on the household's session: a rebuild reads the session and the carrier in a task of
// its own and swaps the finished model in at once.
//
// The hangout's moments live here too: the ask this phone was sent, the round it sent and who joined, the
// host's refusal prompt and "You're in Maple Street". So do the screens' actions (``actions``, made by the
// store) and the flows in progress (``flows``).

import CloudKitSync
import FernletHousehold
import FernletSocial
import Foundation
import Observation

/// What the household screens show, and the marks behind their lines.
@MainActor
@Observable
final class HouseholdState {
    /// The model the screens draw.
    private(set) var model = HouseholdScreenModel.notInOne(device: .unknown, canMeetPeople: true)
    /// What the recipe screens read (step 2d).
    private(set) var recipes = HouseholdRecipeBoard()
    /// What the products and foods screens read (step 2e).
    private(set) var foods = HouseholdFoodBoard()
    /// What the groceries screens read (step 3c).
    private(set) var groceries = HouseholdGroceryBoard()
    /// What the table's screens read (step 3b).
    private(set) var table = HouseholdTableBoard()
    /// Whether VoiceOver was told that somebody is here, or what is on the table, since the card came up: once, on whichever
    /// page it shows first.
    @ObservationIgnored var tableAskWasSaid = false
    /// Not now, or Close, was tapped on All done, and the dish has a line to show: the app's root raises its strip and sets this
    /// back. Set it once the cooking screen has gone.
    var tableNotNow: HouseholdTableNotNow?
    /// What the fridge's screens read (step 4d). It is there exactly where the table is.
    private(set) var fridge = HouseholdFridgeBoard()
    /// The home gym, for the places, the equipment page and today's plan.
    private(set) var gym = HouseholdGymBoard()
    /// What this device remembers of the home gym, and its file (`FernletStore+HouseholdGym.swift`). A decoy leaves it alone and
    /// reads none of it; a wipe drops it.
    var gymKeeping = HouseholdGymKeeping()
    /// The household's house (step 4a); `nil` where there is none here: no household, the part off, a decoy, the age pause, the gate
    /// shut. Then the map's house is today's and nothing opens it.
    private(set) var house: HouseholdHouseBoard?
    /// Which home is the household's on this device, and its file (`FernletStore+HouseholdHouse.swift`). A decoy reads none of it; a
    /// wipe drops it.
    var houseKeeping = HouseholdHouseKeeping()
    /// The house's plants (step 4b); `nil` exactly where ``house`` is.
    private(set) var plants: HouseholdPlantsBoard?
    /// The household's pets (step 4b); `nil` exactly where ``house`` is. The walk's chips and "With …" read it too.
    private(set) var pets: HouseholdPetsBoard?
    /// This device's switch for the walk line and the pets reported here, and its file (`FernletStore+HouseholdPets.swift`). A
    /// decoy reads none of it; a wipe drops it.
    var petsKeeping = HouseholdPetsKeeping()
    /// Walks together (step 4c): the switch, the walks close by to join and who walks with the person now. Empty where there is no
    /// switch (no household with somebody else and no hangout, a decoy, the age pause, the gate shut).
    private(set) var walks = HouseholdWalksBoard()
    /// This device's switch "Let people join", and its file (`FernletStore+HouseholdWalks.swift`). A decoy reads none of it; a wipe
    /// drops it.
    @ObservationIgnored var walksKeeping = HouseholdWalksKeeping()
    /// This phone's own walk and what the radio offered, memory only (`FernletStore+HouseholdWalkOffers.swift`).
    @ObservationIgnored var walksLive = HouseholdWalksLive()
    /// The reading of the radio's walks under way (its handle is kept: a decoy or a wipe cancels it), and whether another was asked
    /// for meanwhile.
    @ObservationIgnored var walksReading: Task<Void, Never>?
    @ObservationIgnored var walksReadingOwed = false
    /// What walks together writes and sends, one after the other (its handle is kept, for tests to wait on).
    @ObservationIgnored var walksWork: Task<Void, Never>?
    /// This phone's walks still open on the household's radio that walks together forgot (a decoy or the gate shut mid-walk, a walk
    /// logged from where it was saved): written over as over once the household runs again. Not forgotten by a decoy; a wipe empties it.
    @ObservationIgnored var walksToClose: [HouseholdItemID] = []
    /// How many such walks are kept at most.
    static let maxWalksToClose = 8
    #if DEBUG
    /// Test hook: households are switched off in this build, as a release build's `HouseholdBuild.isPaused` says. Read only
    /// inside `#if DEBUG` (`householdGateInputs`).
    @ObservationIgnored var isPausedForTesting = false
    /// Test hook: turns walks together on for a unit test or a scene. Read only inside `#if DEBUG` (`householdWalksAreOn`).
    @ObservationIgnored var walksForTesting = false
    /// Test hook: the hangout's walk exchange a unit test drives, in place of the mesh's. Read only inside `#if DEBUG`.
    @ObservationIgnored var walkHangoutForTesting: HouseholdWalkExchange?
    /// Test hook: whether a hangout is going, in place of the mesh's word. Read only inside `#if DEBUG`.
    @ObservationIgnored var walkHangoutIsGoingForTesting: Bool?
    #endif
    /// Whether ``model`` is a DEBUG test scene's fixture, which nothing real replaces.
    @ObservationIgnored private(set) var isStaged = false
    /// Whether the carrier last found another Apple Account signed in: the account's switch stays off then.
    @ObservationIgnored private(set) var carrierSaysAnotherAccount = false
    /// Whether a household is on this device that could not be opened: none may be started or joined over it.
    @ObservationIgnored var couldNotOpen = false
    /// The gate's inputs last applied (``FernletStore/applyHouseholdGate(force:)``), so an unchanged edge
    /// does nothing.
    @ObservationIgnored var appliedGate: HouseholdGateInputs?
    /// The line marks of the household open here, read once from its folder.
    @ObservationIgnored private(set) var marks = HouseholdLineMarks()
    /// Where the marks are written; `nil` while no household is open (a fixture's marks live in memory).
    @ObservationIgnored private var marksPlace: HouseholdPlace?
    /// Whether ``marks`` were read from ``marksPlace``.
    @ObservationIgnored private var marksAreRead = false
    /// Whether this device reported the household's name (`rp2`): it shows as "Household" here from now on.
    /// Read with the marks, from the household's folder.
    @ObservationIgnored private(set) var nameIsReported = false
    /// When this device last met each person in person ("Last caught up"). Read with the marks, from the
    /// household's folder.
    @ObservationIgnored private(set) var caughtUp = HouseholdCaughtUp()
    /// The rebuild under way (its handle is kept: a newer rebuild or a decoy cancels it).
    @ObservationIgnored private var buildTask: Task<Void, Never>?
    /// The writing of this person's look under way, and whether they changed it here since the household had it
    /// (`FernletStore+HouseholdLooks`).
    @ObservationIgnored var lookSharing: Task<Void, Never>?
    @ObservationIgnored var lookChangedHere = false
    /// Whether the keychain was asked, in this launch, if it holds the household's item with no store folder.
    @ObservationIgnored private var hasProbedKeychain = false
    /// Whose each device is, by signing key, every device that was ever in, as the last rebuild read the
    /// roster: who "Lives here" in the hangout's lists.
    @ObservationIgnored private(set) var deviceOwners: [Data: HouseholdMemberID] = [:]
    /// The names of everyone the rows name, those who left among them: the same rebuild's. For whose a dish is (step 3b).
    @ObservationIgnored private(set) var memberNames: [HouseholdMemberID: String] = [:]
    /// What the screens can do. The store sets it once (`FernletStore+HouseholdActions.swift`).
    @ObservationIgnored var actions = HouseholdActions.inert
    /// What the recipe screens can do with the household (step 2d). The store sets it once.
    @ObservationIgnored var recipeActions = HouseholdRecipeActions.inert
    /// What the products and foods screens can do with the household (step 2e). The store sets it once.
    @ObservationIgnored var foodActions = HouseholdFoodActions.inert
    /// What the groceries screens can do (step 3c). The store sets it once.
    @ObservationIgnored var groceryActions = HouseholdGroceryActions.inert
    /// What the table's screens can do (step 3b). The store sets it once.
    @ObservationIgnored var tableActions = HouseholdTableActions.inert
    /// What the fridge's screens can do (step 4d). The store sets it once.
    @ObservationIgnored var fridgeActions = HouseholdFridgeActions.inert
    /// What the home gym's screens can do; made once by the store.
    @ObservationIgnored var gymActions = HouseholdGymActions.inert
    /// What the house's screens can do (step 4a); made once by the store.
    @ObservationIgnored var houseActions = HouseholdHouseActions.inert
    /// What the plants' and pets' screens can do (step 4b); made once by the store.
    @ObservationIgnored var petsActions = HouseholdPetsActions.inert
    /// The flows in progress: founding, joining and the device codes.
    @ObservationIgnored let flows = HouseholdFlows()

    /// The ask this phone was sent and shows now (`ask`, `new3`; `e_in` when it is in another household).
    private(set) var incomingAsk: HouseholdJoinIncomingAsk?
    /// The round this phone asked and who joined (`asked`).
    private(set) var askRound: HouseholdAskRound?
    /// Why this phone could not add someone who said yes (`e_full`, `e_acct`, `f_many`), until read.
    private(set) var refusal: HouseholdJoinRefusal?
    /// The household this phone just joined, by name, for "You're in Maple Street" (`joined`), until read.
    private(set) var justJoined: String?

    /// Whether this device knows of a household the person is or was in, once it was looked up.
    @ObservationIgnored private var knowsOfOne: Bool?

    isolated deinit {
        buildTask?.cancel()
    }

    /// Whether this device knows of a household, as `look` says: asked once, until ``mayKnowOfAnother()``.
    func knowsOfOne(_ look: () -> Bool) -> Bool {
        if let knowsOfOne { return knowsOfOne }
        let found = look()
        knowsOfOne = found
        return found
    }

    /// A household opened, went or left copies here: it is looked up again.
    func mayKnowOfAnother() { knowsOfOne = nil }

    // MARK: - Building

    /// Rebuilds the model from `runtime` in a task of its own; a rebuild under way gives way to it. `local`
    /// is what this device knows, read when this is called. `onBuilt` hears the carrier's health once the new
    /// model is in.
    func rebuild(from runtime: HouseholdRuntime, local: HouseholdLocalFacts,
                 onBuilt: @escaping @MainActor (HouseholdCloudHealth) -> Void = { _ in }) {
        guard !isStaged else { return }
        readMarks(at: runtime.place)
        buildTask?.cancel()
        var local = local
        local.nameIsReported = local.nameIsReported || nameIsReported
        local.lastCaughtUp = local.lastCaughtUp.merging(caughtUp.byMember) { first, second in max(first, second) }
        let marks = marks
        let previousNames = shownNames
        buildTask = Task { [weak self] in
            let replica = await runtime.session.replica
            let owners = Self.owners(in: replica), names = HouseholdRowReading.memberNames(in: replica)
            local.looks.merge(HouseholdRowReading.memberLooks(in: replica).mapValues(\.look)) { _, shared in shared }
            local.looks[replica.me] = local.myLook ?? local.looks[replica.me]
            let health = await runtime.health()
            let inputs = HouseholdSnapshotInputs(replica: replica, health: health, local: local, marks: marks,
                                                 previousNames: previousNames, now: Date())
            let built = await HouseholdScreenModel.building(inputs)
            guard !Task.isCancelled, let self else { return }
            self.carrierSaysAnotherAccount = health.waiting == .anotherAccount
            self.deviceOwners = owners
            self.memberNames = names
            self.show(built, now: inputs.now)
            onBuilt(health)
        }
    }

    /// Whose each device is, by signing key, for every device the roster ever put in.
    nonisolated static func owners(in replica: HouseholdReplica) -> [Data: HouseholdMemberID] {
        Dictionary(replica.roster.view.memberships.map { ($0.keys.signing, $0.member) }, uniquingKeysWith: { first, _ in first })
    }

    /// Puts `built` on the screens and notes the lines seen for the first time.
    func show(_ built: HouseholdScreenModel, now: Date = Date()) {
        model = built
        if marks.noteShown(built.lines, now: now) { writeMarks() }
    }

    /// No household here: the "No household yet" page for this device.
    func showNone(device: HouseholdDeviceKind, canMeetPeople: Bool) {
        guard !isStaged else { return }
        buildTask?.cancel()
        model = .notInOne(device: device, canMeetPeople: canMeetPeople)
    }

    /// Still in, without keys this device can use (`o_keys`). Nothing real replaces it until a household
    /// opens here, or it is forgotten.
    func showNeedsKeys(device: HouseholdDeviceKind, canMeetPeople: Bool) {
        guard !isStaged else { return }
        buildTask?.cancel()
        var model = HouseholdScreenModel.notInOne(device: device, canMeetPeople: canMeetPeople)
        model.standing = .needsKeys
        self.model = model
    }

    /// Whether the keychain may hold the household's item where no store folder is: asked once a launch,
    /// and only when `probe` (households switched on). Fernlet deleted and put back keeps it.
    func keychainMayHoldKeys(probe: Bool) -> Bool {
        guard probe, !hasProbedKeychain else { return false }
        hasProbedKeychain = true
        return HouseholdKeptKeys.holdsAnItem()
    }

    /// The names the model shows now, for lines first seen in the next one.
    private var shownNames: [HouseholdMemberID: String] {
        Dictionary(model.people.compactMap { person in person.name.map { (person.member, $0) } },
                   uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Lines

    /// Closes a line (×), or the sync note (``HouseholdLineMarks/syncOffID``): it does not show again here.
    func closeLine(_ id: String) {
        marks.close([id], now: Date())
        writeMarks()
        model.lines.removeAll { $0.id == id }
        if id == HouseholdLineMarks.syncOffID { model.notices.removeAll { $0 == .syncOff } }
    }

    /// Marks lines seen before they ever show: those already in the hand-over when this device joins, and
    /// the "added a new device" line on the two devices that did the adding. `place` is where the household
    /// just opened here lives, when its marks have not been read yet.
    func markLinesSeen(_ ids: [String], at place: HouseholdPlace? = nil) {
        if let place { readMarks(at: place) }
        marks.close(ids, now: Date())
        writeMarks()
        model.lines.removeAll { ids.contains($0.id) }
    }

    /// Reads the marks of the household at `place` once, and whether its name was reported here.
    private func readMarks(at place: HouseholdPlace?) {
        guard !marksAreRead || marksPlace?.folder != place?.folder else { return }
        marksPlace = place
        marks = place?.loadMarks() ?? HouseholdLineMarks()
        nameIsReported = place?.nameIsReported ?? false
        caughtUp = place?.loadCaughtUp() ?? HouseholdCaughtUp()
        marksAreRead = true
    }

    /// This device met `member` in person at `date` (a verified link with one of their devices): written down where
    /// the household lives. Returns whether the date moved on.
    @discardableResult
    func noteCaughtUp(_ member: HouseholdMemberID, at date: Date) -> Bool {
        guard !isStaged, marksAreRead, caughtUp.note(member, at: date) else { return false }
        marksPlace?.saveCaughtUp(caughtUp)
        return true
    }

    /// This device reported the household's name: "Household" here from now on, written down where the
    /// household lives. Nothing is sent.
    func reportName() {
        nameIsReported = true
        marksPlace?.noteNameReported()
        model.title = .household
    }

    /// Writes the marks down where the household lives.
    private func writeMarks() {
        marksPlace?.saveMarks(marks)
    }

    // MARK: - The hangout

    /// An ask came (or, on a phone in another household, was answered by itself and is shown as `e_in`).
    func offer(_ ask: HouseholdJoinIncomingAsk) {
        incomingAsk = ask
    }

    /// The ask with `id` is gone here: answered, ended, withdrawn or run out.
    func endAsk(_ id: UUID) {
        if incomingAsk?.id == id { incomingAsk = nil }
    }

    /// This phone asked `people` in round `id`; everyone starts at Not yet.
    func startRound(_ id: UUID, people: [HouseholdAskedPerson]) {
        askRound = HouseholdAskRound(id: id, people: people)
    }

    /// The round ended here (stopped, or the hangout went).
    func endRound() {
        askRound = nil
    }

    /// Someone asked in round `id` joined.
    func noteJoined(_ fingerprint: String, in id: UUID) {
        guard askRound?.id == id, let index = askRound?.people.firstIndex(where: {
            $0.fingerprint.lowercased() == fingerprint.lowercased()
        }) else { return }
        askRound?.people[index].hasJoined = true
    }

    /// This phone could not add someone who said yes.
    func noteRefusal(_ refusal: HouseholdJoinRefusal?) {
        self.refusal = refusal
    }

    /// This phone is in the household named `name` (`joined`), or the dialog was read (`nil`).
    func noteJustJoined(_ name: String?) {
        justJoined = name
    }

    // MARK: - Test scenes and forgetting

    /// Shows a DEBUG test scene's fixture, which nothing real replaces until ``forget()``.
    func stage(_ fixture: HouseholdScreenModel, recipes: HouseholdRecipeBoard = HouseholdRecipeBoard(),
               foods: HouseholdFoodBoard = HouseholdFoodBoard(), groceries: HouseholdGroceryBoard = HouseholdGroceryBoard(),
               gym: HouseholdGymBoard = HouseholdGymBoard(), table: HouseholdTableBoard = HouseholdTableBoard(),
               fridge: HouseholdFridgeBoard = HouseholdFridgeBoard(),
               house: HouseholdHouseBoard? = nil, plants: HouseholdPlantsBoard? = nil, pets: HouseholdPetsBoard? = nil) {
        buildTask?.cancel()
        isStaged = true
        model = fixture
        self.recipes = recipes
        self.foods = foods
        self.groceries = groceries
        self.gym = gym
        self.house = house
        self.plants = plants
        self.pets = pets
        showTable(table)
        showFridge(fridge)
    }

    /// Puts the recipes' board on the screens; one like the last changes nothing.
    func showRecipes(_ board: HouseholdRecipeBoard) {
        if recipes != board { recipes = board }
    }

    /// Whether the household page offers Put in more: recipes or products are on here, each with its own list on that sheet.
    var offersPutInMore: Bool { recipes.isOn || foods.isOn }

    /// Whether someone who just joined is asked what to put in: they have a recipe, a product or a food made by hand that is
    /// just theirs (the owner's yes of 2026-12-13: products alone are asked about too).
    var hasSomethingToPutIn: Bool {
        !recipeActions.listing().putIn.isEmpty || (foods.isOn && foods.countsToPutIn.values.contains { $0 > 0 })
    }

    /// How many acts of the person's on their foods are under way, one inside another, and whether the board waits for the end
    /// of the outermost: one act is several saves, and each listing goes through every food (`FernletStore.asOneFoodAct(_:)`).
    @ObservationIgnored var foodActsUnderWay = 0
    @ObservationIgnored var foodBoardIsOwed = false

    /// Puts the products' and foods' board on the screens; one like the last changes nothing.
    func showFoods(_ board: HouseholdFoodBoard) {
        if foods != board { foods = board }
    }

    /// Puts the groceries' board on the screens; one like the last changes nothing.
    func showGroceries(_ board: HouseholdGroceryBoard) {
        if groceries != board { groceries = board }
    }

    /// Puts the table's board on the screens; one like the last changes nothing.
    func showTable(_ board: HouseholdTableBoard) {
        if !board.showsAsk { tableAskWasSaid = false }
        if table != board { table = board }
    }

    /// Puts the fridge's board on the screens; one like the last changes nothing.
    func showFridge(_ board: HouseholdFridgeBoard) {
        if fridge != board { fridge = board }
    }

    /// Shows the home gym as it stands now.
    func showGym(_ board: HouseholdGymBoard) {
        if gym != board { gym = board }
    }

    /// Shows the house as it stands now; `nil` for no house here.
    func showHouse(_ board: HouseholdHouseBoard?) {
        if house != board { house = board }
    }

    /// Shows the plants and the pets as they stand now; `nil` for none here (step 4b).
    func showPlantsAndPets(plants: HouseholdPlantsBoard?, pets: HouseholdPetsBoard?) {
        if self.plants != plants { self.plants = plants }
        if self.pets != pets { self.pets = pets }
    }

    /// Puts walks together as it stands now on the screens (step 4c); an unchanged board redraws nothing.
    func showWalks(_ walks: HouseholdWalksBoard) {
        if self.walks != walks { self.walks = walks }
    }

    /// Keeps `item` to be closed on the radio once the household runs again, the oldest going past ``maxWalksToClose``.
    func keepToClose(_ item: HouseholdItemID) {
        guard !walksToClose.contains(item) else { return }
        walksToClose = Array((walksToClose + [item]).suffix(Self.maxWalksToClose))
    }

    /// Walks together forgets everything it held in memory: the board, this phone's walk and what the radio offered (a decoy, a
    /// wipe, the gate shut). The file's record goes only with a wipe (``walksKeeping``). This phone's walk still open on the radio is
    /// kept to be closed (``walksToClose``): nothing is written now, the household being stopped.
    func forgetWalks() {
        if let own = walksLive.own, own.onRadio, !own.isClosed { keepToClose(own.item) }
        walksReading?.cancel()
        walksReading = nil
        walksReadingOwed = false
        walksLive = HouseholdWalksLive()
        showWalks(HouseholdWalksBoard())
    }

    /// Something opened over the page of the recipe `id` (the editor of a version, the cooking cover, a report): the page, and
    /// what it needs to finish, stay until ``letGoOfRecipe(_:)``, though the recipe may be taken out meanwhile. One at a time.
    func holdRecipe(_ id: UUID) {
        guard let recipe = recipes.shown[id], recipe.place == .household else { return }
        recipes.held = HouseholdHeldRecipe(id: id, recipe: recipe)
    }

    /// What was open over the page of `id` is closed.
    func letGoOfRecipe(_ id: UUID) {
        if recipes.held?.id == id { recipes.held = nil }
    }

    /// Forgets everything: a decoy opened, or the household was wiped. The model goes back to no household,
    /// the marks are dropped from memory (the file stays with the household), and a rebuild under way stops.
    func forget() {
        buildTask?.cancel()
        buildTask = nil
        isStaged = false
        carrierSaysAnotherAccount = false
        appliedGate = nil
        marks = HouseholdLineMarks()
        marksPlace = nil
        marksAreRead = false
        nameIsReported = false
        lookChangedHere = false
        caughtUp = HouseholdCaughtUp()
        deviceOwners = [:]
        memberNames = [:]
        incomingAsk = nil
        askRound = nil
        refusal = nil
        justJoined = nil
        flows.forget()
        recipes = HouseholdRecipeBoard()
        foods = HouseholdFoodBoard()
        groceries = HouseholdGroceryBoard()
        gym = HouseholdGymBoard()
        house = nil
        plants = nil
        pets = nil
        forgetWalks()
        showTable(HouseholdTableBoard())
        tableNotNow = nil
        showFridge(HouseholdFridgeBoard())
        model = .notInOne(device: model.thisDevice, canMeetPeople: model.canMeetPeople)
    }
}
