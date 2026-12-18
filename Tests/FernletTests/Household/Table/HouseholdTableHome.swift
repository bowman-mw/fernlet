// HouseholdTableHome.swift
// Maple Street with Fernlet itself on each device (household step 3b): a real store, household, drawer, board and table on every one,
// in memory, and no radio. "rae/pad" is a further device of Rae's, over the same iCloud. A catch-up is played by handing the desks'
// messages to each other, and the stand-in radio then says what the real one would.

import CloudKitSync
import DiaryStore
import FernletDomainModel
import Foundation
import SwiftUI
import Synchronization
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// A radio that says who is near because the test says so.
@MainActor
final class TableRadio: HouseholdCatchUpRadioing {
    private(set) var isListening = false
    var onCaughtUp: ((HouseholdMemberID, Data) -> Void)?
    var onLearned: (() -> Void)?
    var onTroubleChanged: (() -> Void)?
    var iPhonesHere: Set<Data> = []
    var failedTalks: [Data: Int] = [:] { didSet { onTroubleChanged?() } }
    private(set) var changes = 0

    func start() { isListening = true }
    func stop() { isListening = false }
    func refresh() {}
    func changedHere() { changes += 1 }
    func wipeIdentityForDeleteAll() throws {}
}

@MainActor
final class HouseholdTableHome {
    let house = SimHouse()
    private(set) var apps: [String: FernletStore] = [:]
    private(set) var radios: [String: TableRadio] = [:]
    private(set) var folders: [String: URL] = [:]
    private var stores: [String: HouseholdLocalStore] = [:]
    private var clouds: [String: HouseholdDrawerFakeCloud] = [:]
    private var phones: [String: SimPhone] = [:]
    /// Whether a minute on All done is over, for whoever waits for one.
    var aMinutePassed = false
    /// Whether iCloud says that another Apple Account is signed in, on every device.
    let account = AccountBox()
    private var line = 0

    final class AccountBox: Sendable {
        private let held = Mutex(false)
        var isAnother: Bool {
            get { held.withLock { $0 } }
            set { held.withLock { $0 = newValue } }
        }
    }

    static let me = "mike"

    /// A household of these people's devices, sharing as said, each with Fernlet in front.
    static func make(_ labels: [String] = ["mike", "rae"], sharing: HouseholdSharing = .mostMeals, isOn: Bool = true,
                     names: [String: String] = [:]) async throws -> HouseholdTableHome {
        let home = HouseholdTableHome()
        await home.house.advance(Date().timeIntervalSince(await home.house.now) - 3_600)
        for label in labels { await home.house.setKind(label, label.hasSuffix("/pad") ? .iPad : .iPhone) }
        let people = labels.filter { !$0.contains("/") }
        try await home.house.foundHousehold(people)
        let body = HouseholdRowReading.body(for: sharing)
        let at = await home.house.now
        try await home.house.phone(people[0]).session.edit { try $0.putJoint(.sharingSetting, item: HouseholdRowReading.sharingItem, body: body, now: at) }
        for label in people {
            let phone = await home.house.phone(label), name = try #require(HouseholdRowReading.body(name: names[label] ?? label.capitalized))
            try await phone.session.put(.member, item: HouseholdRowReading.memberItem(phone.member), body: name, now: at)
        }
        for label in labels where label.contains("/") {
            let person = home.person(label)
            try await home.house.join(label, host: person, as: await home.house.phone(person).member)
        }
        await home.house.refreshAll(rounds: 3)
        for label in labels { try await home.open(label, isOn: isOn) }
        return home
    }

    private func person(_ label: String) -> String { String(label.prefix { $0 != "/" }) }

    /// Opens Fernlet on a device: the first time, or again from what it left behind (its household's store and the files in the app group).
    func open(_ label: String, isOn: Bool = true, recipes: [RecipeDefinition] = []) async throws {
        let phone = await house.phone(label), folder = folders[label] ?? uniqueAppGroupDirectory()
        let app = makeTestStore(appGroupDirectory: folder), radio = TableRadio()
        let local = try stores[label] ?? HouseholdLocalStore(inMemory: true), replica = await apps[label]?.householdRuntime?.session.replica
        (folders[label], stores[label], phones[label]) = (folder, local, phone)
        app.householdAccountSwitch = HouseholdCloudSwitch()
        app.householdIdentityFactory = { phone.identity }
        app.householdCatchUpForTesting = isOn
        app.householdCatchUpRadioMaker = { _, _ in radio }
        app.householdRuntimeMaker = HouseholdRuntimeMaker(carrier: { nil }, store: { local }, place: { nil }, account: { nil },
                                                          accountRecord: { "_test-account" }, wipePlaces: { true })
        app.householdTableKeeping.wait = { [weak self] seconds in
            // R2: bounded by the test's own end, which cancels the wait.
            while seconds >= HouseholdTableKeeping.minute, self?.aMinutePassed == false { try await Task.sleep(for: .milliseconds(5)) }
        }
        for recipe in recipes { app.diary.insertRecipe(recipe) }
        let cloud = clouds[person(label)] ?? HouseholdDrawerFakeCloud()
        clouds[person(label)] = cloud
        (apps[label], radios[label]) = (app, radio)
        let carrier = HouseholdAppRig.carrier(cloud: house.cloud, member: phone.member, client: "\(label)-app-\(UUID().uuidString)", drawers: cloud)
        var handle = carrier.handle
        handle.health = { [account] in
            var health = HouseholdCloudHealth()
            if account.isAnother { health.waiting = .anotherAccount }
            return health
        }
        var held: HouseholdReplica
        if let replica { held = replica } else { held = await phone.replica }
        try local.apply(held.drainChanges())
        let runtime = HouseholdRuntime(replica: held, identity: phone.identity, transport: carrier.transport, carrier: handle, store: local,
                                       place: nil, account: nil, gate: carrier.gate, deviceKind: label.hasSuffix("/pad") ? .iPad : .iPhone)
        app.installHouseholdRuntime(runtime)
        runtime.refresher.cameToFront()
        runtime.setSync(isOn: true)
        toFront(label)
        await settle(label)
        guard isOn else { return }
        #expect(await HouseholdAppRig.wait { app.household.table.isOn && !app.household.model.people.isEmpty }, "precondition: \(label) has a table")
    }

    /// The process ends: nothing that was only in memory is left. What is cooked is in the book again at the next opening.
    func kill(_ label: String) async {
        app(label).householdRuntime?.refresher.stop(.wipe)
        app(label).householdRuntime?.closeTable()
        await app(label).householdCatchUp?.close()
    }

    func app(_ label: String) -> FernletStore {
        guard let app = apps[label] else { preconditionFailure("no device \(label)") }
        return app
    }

    func desk(_ label: String) throws -> HouseholdTableDesk { try #require(app(label).householdTable) }
    func board(_ label: String) -> HouseholdTableBoard { app(label).household.table }
    func actions(_ label: String) -> HouseholdTableActions { app(label).household.tableActions }
    func key(_ label: String) -> Data { phones[label]?.identity.keys.signing ?? Data() }
    func member(_ label: String) -> HouseholdMemberID { phones[label]?.member ?? DishFixtures.cook }
    func runFile(_ label: String) -> CookingRunState? { CookingRunStateStore(directory: folders[label]).read() }
    func fileBytes(_ label: String) -> Data? { folders[label].flatMap { try? Data(contentsOf: $0.appendingPathComponent("CookingRunState.json")) } }

    /// Fernlet comes to the front on a device, as the app's scene says it does.
    func toFront(_ label: String) {
        app(label).applyProximityRunPolicy(scenePhase: .active, protectedDataAvailable: true, duressSessionActive: app(label).duressSessionActive)
        app(label).reconcileCookingRunFromAppGroup()
        app(label).householdCameToFront()
        // The tests' own sync switch may be off; these people sync.
        app(label).householdRuntime?.setSync(isOn: true)
    }

    /// Waits until nothing is under way on a device: first what a catch-up brought and the cooks that were answered, which give the
    /// desks their work, and then the desks. A slow machine only makes it longer.
    func settle(_ label: String) async {
        for _ in 0 ..< 4 {
            await app(label).householdCatchUp?.settled()
            await app(label).householdTableKeeping.settled()
            await app(label).householdRuntime?.desksSettled()
            try? await Task.sleep(for: .milliseconds(15))
        }
    }

    func settleAll() async { for label in apps.keys.sorted() { await settle(label) } }

    /// Two devices catch up in person. They stay near each other unless told otherwise.
    func meet(_ one: String, _ other: String, staysNear: Bool = true) async throws {
        let labels = [one, other]
        var queues: [[Data]] = [[], []], learned = [false, false], isOver = [false, false], metAnIPhone = [false, false]
        line += 1
        func take(_ reply: HouseholdTodayReply, _ index: Int) {
            queues[1 - index] += reply.messages
            learned[index] = learned[index] || reply.learnedSomething
            isOver[index] = isOver[index] || reply.ending != nil
            metAnIPhone[index] = metAnIPhone[index] || reply.partnerIsPhone
        }
        for index in 0 ... 1 {
            let desk = try #require(app(labels[index]).householdCatchUp).desk
            take(await desk.begin(with: key(labels[1 - index]), line: line, now: Date()), index)
        }
        for _ in 0 ..< 200 {
            guard let to = [0, 1].first(where: { !queues[$0].isEmpty }) else { break }
            let message = queues[to].removeFirst()
            guard !isOver[to] else { continue }
            take(try #require(await app(labels[to]).householdCatchUp?.desk.receive(message, from: key(labels[1 - to]), line: line, now: Date())), to)
        }
        for index in 0 ... 1 {
            let radio = try #require(radios[labels[index]]), theirs = key(labels[1 - index])
            if staysNear, metAnIPhone[index] { radio.iPhonesHere.insert(theirs) }
            if learned[index] { radio.onLearned?() }
            if member(one) != member(other) { radio.onCaughtUp?(member(labels[1 - index]), theirs) }
        }
        await settleAll()
    }

    /// This person's devices hear of each other through their iCloud.
    func sync(_ labels: String...) async {
        for label in labels {
            await app(label).householdPulledDown()
            await settle(label)
        }
    }

    // MARK: - Cooking

    /// A recipe in a device's book, one step long, with one food.
    @discardableResult
    func recipe(_ label: String, _ name: String = "Turkey chili", steps: Int = 1) -> RecipeDefinition {
        app(label).addRecipe(name: name, servings: 4, notes: "Too salty for mum",
                             ingredients: [ManualRecipeIngredientInput(name: "Turkey", quantity: 4, unit: "each", protein: 10, carbs: 2, fat: 3)],
                             steps: (0 ..< steps).map { RecipeStep(text: "Step \($0 + 1)") })
    }

    /// Cooks it through in cooking mode, up to All done.
    func cook(_ label: String, _ recipe: RecipeDefinition, servings: Int? = 4) {
        app(label).startCookingRun(recipe, cookedServings: servings)
        app(label).cookingAdvanceStep()
    }

    /// Log this meal on All done, as cooking mode does it.
    @discardableResult
    func log(_ label: String, _ recipe: RecipeDefinition, as type: MealType = .dinner, servings: Double = 1) async -> Meal? {
        let app = app(label), day = app.cookingRunState?.startedDayKey ?? app.todayKey
        var meal: Meal?
        app.loggingHouseholdCook(of: recipe.id, on: day) {
            meal = app.logRecipe(recipe, mealType: type, date: day, amount: LoggedAmount(ChosenAmount(quantity: servings, unit: .servings), of: app.amountSubject(of: recipe, cookedServings: nil)))
        }
        app.endCookingRun(ifFor: recipe.id)
        await settle(label)
        return meal
    }

    /// Not now on All done, with the screen gone after it.
    func notNow(_ label: String, _ recipe: RecipeDefinition) async {
        app(label).householdCookNotLogged(of: recipe.id, showsStrip: true)
        app(label).endCookingRun(ifFor: recipe.id)
        await settle(label)
    }

    /// Cooks and logs something, and it is on the table.
    @discardableResult
    func cooked(_ label: String, _ name: String = "Turkey chili") async -> Meal? {
        let recipe = recipe(label, name)
        cook(label, recipe)
        return await log(label, recipe)
    }

    func onTable(_ label: String) -> [String] { board(label).table.dishes.map(\.name) }
    func line(_ label: String, _ meal: Meal?) -> HouseholdTableLine? { meal.flatMap { actions(label).line($0.id, $0.mealType) } }
    func helping(_ dish: HouseholdTableDish, servings: Double = 1, time: Date? = nil) -> HouseholdTableHelping {
        HouseholdTableHelping(key: dish.key, amount: LoggedAmount(ChosenAmount(quantity: servings, unit: .servings), of: dish.amountSubject),
                              meal: HouseholdTableDraft.meal(at: time ?? dish.cookedAt), time: time ?? dish.cookedAt)
    }
}
