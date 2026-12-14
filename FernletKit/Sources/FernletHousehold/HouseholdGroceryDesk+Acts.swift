// HouseholdGroceryDesk+Acts.swift
// FernletHousehold
//
// What a person does to the grocery lists (household step 3c). Each returns at once and is done in its turn; a line is handed
// over as the screen showed it, and an act on it is on the rows behind it. A tick is written over what a row says by then, so
// that somebody's new amount stays; a change to a line somebody had open is weighed first (``change(_:to:)``).
//
// NEVER LOST IN BETWEEN. The two arrows write the line on the list it goes to first and take it off the other after that, under
// the same item. Stopped halfway, it is on both. And what Just you can't take is ``HouseholdGroceryChange/refused`` before
// anything is written: what was typed stays with the person, and a dinner of which a part can't be kept goes on neither list.

import Foundation

extension HouseholdGroceryDesk {
    // MARK: - Adding

    /// Puts what these dinners need on the lists, each an adding of its own, also the same one a second time. With `usesBasics`
    /// (the household shares the basics) its basics go on Everyone's and the rest on Just you; without, everything goes on
    /// Everyone's. All of the dinners, or none: `.refused` where nothing may be written, or where Just you can't take their part.
    @discardableResult
    public func add(dinners: [[HouseholdGroceryNew]], usesBasics: Bool) -> HouseholdGroceryChange {
        let dinners = dinners.map { Array($0.prefix(Self.maxAdded)) }.filter { !$0.isEmpty }
        let mine = dinners.map { things in usesBasics ? things.count(where: { !matchesBasic($0.matchNames) }) : 0 }
        guard shelf.mayWrite, hasRoom(for: mine.reduce(0, +)) else { return .refused }
        // R2: bounded by the cards of one sheet.
        for (things, rows) in zip(dinners, mine) {
            act(adding: rows) { desk in
                guard desk.shelf.mayWrite else { return }
                let split = things.map { (thing: $0, isForAll: !usesBasics || desk.matchesBasic($0.matchNames)) }
                await desk.write(everyones: split.filter { $0.isForAll }.map { $0.thing }, mine: split.filter { !$0.isForAll }.map { $0.thing })
            }
        }
        return .done
    }

    /// Puts the things of ONE adding on the lists: one dinner, or things without one.
    @discardableResult
    public func add(_ things: [HouseholdGroceryNew], usesBasics: Bool) -> HouseholdGroceryChange { add(dinners: [things], usesBasics: usesBasics) }

    /// Puts one typed thing on a list. `.refused` where that list can't take it: keep what was typed.
    @discardableResult
    public func addTyped(_ name: String, amount: HouseholdGroceryAmount = .none, to list: HouseholdGroceryList) -> HouseholdGroceryChange {
        let thing = [HouseholdGroceryNew(name: name, amount: amount)], rows = list == .mine ? 1 : 0
        guard shelf.mayWrite, hasRoom(for: rows) else { return .refused }
        act(adding: rows) { desk in
            guard desk.shelf.mayWrite else { return }
            await desk.write(everyones: list == .everyones ? thing : [], mine: list == .mine ? thing : [])
        }
        return .done
    }

    /// The most things one adding brings: the lines one recipe is read with.
    static let maxAdded = 200

    /// Writes the things of one adding, each on its list. Just you first, whole: it is the one that can be full, and without it
    /// nothing goes on Everyone's. When that one can't be written, Just you's part is taken off again.
    private func write(everyones: [HouseholdGroceryNew], mine: [HouseholdGroceryNew]) async {
        let things = everyones + mine, minute = Int64(max(0, now().timeIntervalSince1970) / 60)
        let batch = things.contains { $0.dinner != nil } ? HouseholdItemID.random() : nil
        let unshared = Set(things.compactMap(\.dinner).filter { !$0.isShared }.map(\.recipeItem))
        let own = rows(of: mine, on: .mine, minute: minute, batch: batch)
        let there = await putMine(own)
        guard own.isEmpty || !there.isEmpty else { return }
        let joint = rows(of: everyones, on: .everyones, minute: minute, batch: batch)
        if !joint.isEmpty, await putEveryones(joint, unshared: unshared).isEmpty { await takeOff(there, list: .mine) }
    }

    /// New rows for `things`, after what is on `list` already. One without a name has none.
    private func rows(of things: [HouseholdGroceryNew], on list: HouseholdGroceryList, minute: Int64, batch: HouseholdItemID?)
        -> [(HouseholdItemID, HouseholdGroceryBody)] {
        things.compactMap { thing in
            let dinner = thing.dinner.map { HouseholdGroceryFor(recipe: $0.recipeItem, name: $0.name, cookFor: $0.cookFor) }
            func body(at position: Int) -> HouseholdGroceryBody {
                HouseholdGroceryBody(name: thing.name, amount: thing.amount, minute: minute, position: position, batch: thing.dinner == nil ? nil : batch, dinner: dinner)
            }
            return body(at: 0).name.isEmpty ? nil : (HouseholdItemID.random(), body(at: nextPosition(on: list, minute: minute)))
        }
    }

    /// The next place among what was added to `list` in `minute`, and gives it out. Counted on that list alone: the numbers of
    /// Everyone's rows never tell that anything went on Just you between them.
    private func nextPosition(on list: HouseholdGroceryList, minute: Int64) -> Int {
        let placed = (rows.live[list] ?? [:]).values.filter { $0.body.minute == minute }.map(\.body.position).max() ?? -1
        let given = lastPlace[list].flatMap { $0.minute == minute ? $0.position : nil } ?? -1
        let next = max(placed, given) + 1
        if minute >= lastPlace[list]?.minute ?? 0 { lastPlace[list] = (minute, next) }
        return next
    }

    // MARK: - The basket

    /// Ticks a line, or takes the tick off: every row behind it, as it is by then. One that is gone stays gone.
    public func setTicked(_ line: HouseholdGroceryLine, _ isTicked: Bool) {
        act { desk in
            guard desk.shelf.mayWrite else { return }
            await desk.rewrite(line) { _, body in body.isTicked = isTicked }
        }
    }

    /// Puts a line back on its list, without its tick: out of the basket, or out of what was carried in.
    public func putBack(_ line: HouseholdGroceryLine) {
        act { desk in
            guard desk.shelf.mayWrite else { return }
            await desk.rewrite(line, bringingBack: true) { _, body in body.isTicked = false }
        }
    }

    /// Carry it in now: takes these lines of a basket off the list, exactly as the screen showed them. What somebody ticked or
    /// changed since stays, and so does what is open.
    public func carryIn(_ list: HouseholdGroceryList, _ lines: [HouseholdGroceryLine]) {
        let seen = Self.seen(lines.filter { $0.list == list && $0.isTicked })
        act { desk in
            guard desk.shelf.mayWrite else { return }
            _ = await desk.clear(list, seen: seen)
        }
    }

    // MARK: - A line

    /// Takes a line off its list: off everyone's, for everyone.
    public func remove(_ line: HouseholdGroceryLine) {
        act { desk in
            // What another device sent while this waited its turn.
            await desk.read()
            guard desk.shelf.mayWrite else { return }
            await desk.takeOff(Array(desk.live(line).keys), list: line.list)
        }
    }

    /// Moves a line to the other list, as it is by then. What somebody ticked since it was shown open is got already and stays
    /// where it is. `.refused` where nothing may be written, or where Just you can't take it: it stays too.
    @discardableResult
    public func move(_ line: HouseholdGroceryLine) -> HouseholdGroceryChange {
        guard shelf.mayWrite, canTake(line, on: line.list.other) else { return .refused }
        act(adding: newRows(for: line, on: line.list.other)) { desk in
            await desk.read()
            guard desk.shelf.mayWrite else { return }
            await desk.transfer(desk.notTickedSince(line, desk.live(line)), from: line.list)
        }
        return .done
    }

    /// How many more rows `list` needs for a line: none on Everyone's, and none for what Just you has a row of already.
    private func newRows(for line: HouseholdGroceryLine, on list: HouseholdGroceryList) -> Int {
        list == .everyones ? 0 : line.parts.count(where: { !rows.justYouItems.contains($0.item) })
    }

    /// Whether `list` can take a line now.
    private func canTake(_ line: HouseholdGroceryLine, on list: HouseholdGroceryList) -> Bool {
        list == .everyones || (drawer != nil && hasRoom(for: newRows(for: line, on: list)))
    }

    /// Saves what the person made of a line they had open, over the line as it was when it opened: only what they changed is
    /// changed. Answers what somebody did to it meanwhile, as far as this device has heard; nothing is written then, and the
    /// person is asked. Nothing is written either when it is to go on a list that can't take it.
    public func change(_ line: HouseholdGroceryLine, to edit: HouseholdGroceryEdit) -> HouseholdGroceryChange {
        guard shelf.mayWrite else { return .refused }
        let held = live(line)
        guard !held.isEmpty else { return .goneMeanwhile }
        if !line.isTicked, held.values.contains(where: \.isTicked) { return .tickedMeanwhile }
        return save(line, edit, isPutBack: false)
    }

    /// Put it back with my change: the line is on its list again, without its tick, as the person's sheet says.
    public func putBack(_ line: HouseholdGroceryLine, with edit: HouseholdGroceryEdit) -> HouseholdGroceryChange {
        guard shelf.mayWrite else { return .refused }
        return save(line, edit, isPutBack: true)
    }

    private func save(_ line: HouseholdGroceryLine, _ edit: HouseholdGroceryEdit, isPutBack: Bool) -> HouseholdGroceryChange {
        let moves = edit.list != line.list
        guard !moves || canTake(line, on: edit.list) else { return .refused }
        act(adding: moves ? newRows(for: line, on: edit.list) : 0) { desk in
            guard desk.shelf.mayWrite else { return }
            let made: @MainActor (HouseholdItemID, inout HouseholdGroceryBody) -> Void = { item, body in
                Self.apply(edit, of: line, to: &body, item: item)
                if isPutBack { body.isTicked = false }
            }
            guard moves else { return await desk.rewrite(line, bringingBack: isPutBack, made) }
            // Written on the list it goes to and nowhere else: what it is called from now on may be for Just you.
            let bodies = await desk.changed(line, bringingBack: isPutBack, made)
            guard desk.shelf.mayWrite else { return }
            await desk.transfer(isPutBack ? bodies : desk.notTickedSince(line, bodies), from: line.list)
        }
        return .done
    }

    /// Writes into a row what the person changed. A line of typed things has one amount for all its rows.
    private static func apply(_ edit: HouseholdGroceryEdit, of line: HouseholdGroceryLine, to body: inout HouseholdGroceryBody, item: HouseholdItemID) {
        let name = HouseholdGroceryBody.line(edit.name, HouseholdGroceryBody.maxNameCharacters)
        if !name.isEmpty, name != line.name { body.name = name }
        let changed = line.parts.filter { part in edit.amounts[part.item].map { $0 != part.amount } ?? false }
        if let own = changed.first(where: { $0.item == item }) ?? (body.batch == nil ? changed.first : nil), let amount = edit.amounts[own.item] {
            body.amount = amount
        }
    }

    // MARK: - The basics

    /// Adds a basic, for everyone. One that is there already stays as it is.
    public func addBasic(_ name: String) {
        let name = HouseholdGroceryNames.cleaned(name)
        guard !HouseholdGroceryNames.folded(name).isEmpty else { return }
        act { desk in
            let id = HouseholdGroceryNames.basicID(name)
            guard desk.shelf.mayWrite, desk.shelf.basics.count < HouseholdGroceryNames.maxCompared, let body = HouseholdBasicBody(name: name).encoded else { return }
            let now = desk.now()
            await desk.editJoint("basic") { replica in
                guard !replica.visibleRows(of: .basic).contains(where: { $0.row.header.item == id }) else { return }
                try replica.putJoint(.basic, item: id, body: body, now: now)
            }
        }
    }

    /// Takes a basic off, for everyone. Nothing that is on a list moves.
    public func removeBasic(_ id: HouseholdItemID) {
        act { desk in
            guard desk.shelf.mayWrite, desk.shelf.basics.contains(where: { $0.id == id }) else { return }
            let now = desk.now()
            await desk.editJoint("basic") { try $0.removeJoint(.basic, item: id, now: now) }
        }
    }

    // MARK: - Text

    /// The lines of Just you that are still to get, for the copy a person takes along before they leave.
    public var justYouText: [HouseholdGroceryLine] { shelf.mine }

    // MARK: - Rows

    /// What the rows behind a line say now; those that are gone are not among them.
    private func live(_ line: HouseholdGroceryLine) -> [HouseholdItemID: HouseholdGroceryBody] {
        let held = rows.live[line.list] ?? [:]
        return Dictionary(line.parts.compactMap { part in held[part.item].map { (part.item, $0.body) } }, uniquingKeysWith: { first, _ in first })
    }

    /// Those of a line's rows that nobody ticked since the line was shown open.
    private func notTickedSince(_ line: HouseholdGroceryLine, _ bodies: [HouseholdItemID: HouseholdGroceryBody]) -> [HouseholdItemID: HouseholdGroceryBody] {
        bodies.filter { line.isTicked || !$0.value.isTicked }
    }

    /// The rows behind a line as they are by now, changed by `change`. `bringingBack` gives one that is gone too, as it was last
    /// seen here, or as the line showed it.
    private func changed(_ line: HouseholdGroceryLine, bringingBack: Bool, _ change: @MainActor (HouseholdItemID, inout HouseholdGroceryBody) -> Void)
        async -> [HouseholdItemID: HouseholdGroceryBody] {
        // What another device sent while this waited its turn.
        await read()
        var bodies = live(line)
        if bringingBack {
            for part in line.parts where bodies[part.item] == nil {
                bodies[part.item] = seen[line.list]?[part.item]?.body ?? Self.body(of: part, in: line)
            }
        }
        // R2: bounded by the rows of one line.
        for item in Array(bodies.keys) {
            if var body = bodies[item] {
                change(item, &body)
                bodies[item] = body
            }
        }
        return bodies
    }

    /// Writes the rows behind a line anew, those that say something else then (``changed(_:bringingBack:_:)``).
    private func rewrite(_ line: HouseholdGroceryLine, bringingBack: Bool = false, _ change: @MainActor (HouseholdItemID, inout HouseholdGroceryBody) -> Void) async {
        let bodies = await changed(line, bringingBack: bringingBack, change), held = live(line)
        guard shelf.mayWrite else { return }
        let new = bodies.filter { held[$0.key] != $0.value }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        switch line.list {
        case .everyones: _ = await putEveryones(new)
        case .mine: _ = await putMine(new)
        }
    }

    /// A row as a line showed it, for one this device holds in no other way.
    private static func body(of part: HouseholdGroceryPart, in line: HouseholdGroceryLine) -> HouseholdGroceryBody {
        let dinner = part.recipe.flatMap { recipe in part.dinnerName.map { HouseholdGroceryFor(recipe: recipe, name: $0, cookFor: part.cookFor) } }
        return HouseholdGroceryBody(name: line.name, amount: part.amount, minute: line.addedKey.minute, position: line.addedKey.position,
                                    batch: part.batch, dinner: dinner)
    }

    /// Writes rows on the other list, and takes those that are there then off this one.
    private func transfer(_ bodies: [HouseholdItemID: HouseholdGroceryBody], from list: HouseholdGroceryList) async {
        var moving: [(HouseholdItemID, HouseholdGroceryBody)] = []
        // R2: bounded by the rows of one line.
        for (item, body) in bodies.sorted(by: { ($0.value.minute, $0.value.position, $0.key) < ($1.value.minute, $1.value.position, $1.key) }) {
            // In its minute, after what is there: each list counts for itself.
            let position = rows.live[list.other]?[item]?.body.position ?? nextPosition(on: list.other, minute: body.minute)
            moving.append((item, list == .mine ? body.forEveryones(position: position) : forMine(body, item: item).placed(at: position)))
        }
        switch list {
        case .everyones:
            let was = (rows.live[list] ?? [:]).mapValues(\.digest)
            let there = await putMine(moving)
            // Changed since it was read: it stays there too, and nobody loses what they did.
            await takeOff(there, list: list, onlyIf: was)
        case .mine:
            await takeOff(await putEveryones(moving), list: list)
        }
    }

    /// A row of Everyone's as it goes on Just you, which keeps its dinner in full: this device may know one the others aren't
    /// told. One that may not be named here any more stays unnamed.
    private func forMine(_ body: HouseholdGroceryBody, item: HouseholdItemID) -> HouseholdGroceryBody {
        var body = body
        if let row = rows.live[.everyones]?[item] ?? seen[.everyones]?[item], row.dinner == nil { body.dinner = nil }
        if body.dinner == nil, let batch = body.batch { body.dinner = notes.dinner(of: batch) }
        return body
    }

    /// Writes rows of Everyone's. All of them or none. `unshared` are recipes the app says aren't in the household, beside those
    /// it is taking out (``stoppedRecipes``). Returns the rows that are written.
    private func putEveryones(_ bodies: [(HouseholdItemID, HouseholdGroceryBody)], unshared: Set<HouseholdItemID> = []) async -> [HouseholdItemID] {
        guard !bodies.isEmpty else { return [] }
        let now = now(), stopped = stoppedRecipes().union(unshared), wanted = Set(bodies.compactMap { $0.1.dinner?.recipe })
        do {
            let unsaid = try await session.edit { replica in
                let recipes = HouseholdGroceryRecipes(replica, wanted: wanted, stopped: stopped)
                var edited = replica, unsaid: [HouseholdItemID: HouseholdGroceryFor] = [:]
                // R2: bounded by what one adding or one line brings.
                for (item, body) in bodies {
                    let dinner = try edited.putGrocery(item, body: body, recipes: recipes, now: now)
                    if let dinner, let batch = body.batch { unsaid[batch] = dinner }
                }
                replica = edited
                return unsaid
            }
            // Which dinner it was is this device's to know.
            for (batch, dinner) in unsaid {
                notes.note(dinner, batch: batch, minute: bodies.first { $0.1.batch == batch }?.1.minute ?? 0)
            }
            onCarriedOut?()
            return bodies.map(\.0)
        } catch {
            refused("everyones", error)
            return []
        }
    }

    /// Writes rows of Just you. All of them or none, in one go. Returns those that are written.
    private func putMine(_ bodies: [(HouseholdItemID, HouseholdGroceryBody)]) async -> [HouseholdItemID] {
        guard let drawer, !bodies.isEmpty else { return [] }
        let all = bodies.compactMap { item, body in body.encoded().map { (item: item, body: $0) } }
        guard all.count == bodies.count else { return [] }
        do {
            try await drawer.put(.justYou, all: all, now: now())
            mineChanged()
            return all.map(\.item)
        } catch {
            refused("mine", error)
            return []
        }
    }

    /// Takes rows off a list. Of Everyone's only those that are still what `onlyIf` says, where it is given.
    private func takeOff(_ items: [HouseholdItemID], list: HouseholdGroceryList, onlyIf was: [HouseholdItemID: Data]? = nil) async {
        guard !items.isEmpty else { return }
        let now = now()
        switch list {
        case .everyones:
            await editJoint("remove") { replica in
                // R2: bounded by the rows of one line.
                for item in items where was == nil || (was?[item] != nil && replica.grocery(item)?.digest == was?[item]) {
                    try replica.removeJoint(.grocery, item: item, now: now)
                }
            }
        case .mine:
            guard let drawer else { return }
            do {
                try await drawer.remove(.justYou, all: items, now: now)
                mineChanged()
            } catch {
                refused("removeMine", error)
            }
        }
    }

    /// Runs an edit of joint rows, and has it sent.
    private func editJoint(_ what: String, _ edit: @Sendable (inout HouseholdReplica) throws -> Void) async {
        do {
            try await session.edit(edit)
            onCarriedOut?()
        } catch {
            refused(what, error)
        }
    }
}
