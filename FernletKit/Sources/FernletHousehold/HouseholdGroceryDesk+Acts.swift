// HouseholdGroceryDesk+Acts.swift
// FernletHousehold
//
// What a person does to the grocery lists (household step 3c). Each returns at once and is done in its turn; a line is handed
// over as the screen showed it, and an act on it is on the rows behind it. A tick is written over what a row says by then, so
// that somebody's new amount stays; a change to a line somebody had open is weighed first (``change(_:to:)``).
//
// NEVER LOST IN BETWEEN. The two arrows write the line on the list it goes to first and take it off the other after that, under
// the same item. Stopped halfway, it is on both.

import Foundation

extension HouseholdGroceryDesk {
    // MARK: - Adding

    /// Puts the things of ONE adding on the lists: one dinner, or things without one. Each dinner is an adding of its own, also
    /// the same one a second time. With `usesBasics` (the household shares the basics) its basics go on Everyone's and the rest
    /// on Just you; without, everything goes on Everyone's.
    public func add(_ things: [HouseholdGroceryNew], usesBasics: Bool) {
        let things = Array(things.prefix(Self.maxAdded))
        guard !things.isEmpty else { return }
        act { desk in
            guard desk.shelf.mayWrite else { return }
            await desk.write(desk.rows(of: things), where: { usesBasics && !desk.matchesBasic(things[$0].matchNames) ? .mine : .everyones })
        }
    }

    /// Puts one typed thing on a list.
    public func addTyped(_ name: String, amount: HouseholdGroceryAmount = .none, to list: HouseholdGroceryList) {
        act { desk in
            guard desk.shelf.mayWrite else { return }
            await desk.write(desk.rows(of: [HouseholdGroceryNew(name: name, amount: amount)]), where: { _ in list })
        }
    }

    /// The most things one adding brings: the lines one recipe is read with.
    static let maxAdded = 200

    /// New rows for `things`, after what is on the lists already. One without a name has none.
    private func rows(of things: [HouseholdGroceryNew]) -> [(index: Int, item: HouseholdItemID, body: HouseholdGroceryBody)] {
        let minute = Int64(max(0, now().timeIntervalSince1970) / 60), batch = things.contains { $0.dinner != nil } ? HouseholdItemID.random() : nil
        let placed = rows.live.values.flatMap(\.values).filter { $0.body.minute == minute }.map(\.body.position).max() ?? -1
        var position = max(placed, lastPlace.minute == minute ? lastPlace.position : -1)
        var out: [(index: Int, item: HouseholdItemID, body: HouseholdGroceryBody)] = []
        for (index, thing) in things.enumerated() {
            let dinner = thing.dinner.map { HouseholdGroceryFor(recipe: $0.recipeItem, name: $0.name, cookFor: $0.cookFor) }
            let body = HouseholdGroceryBody(name: thing.name, amount: thing.amount, minute: minute, position: position + 1,
                                            batch: thing.dinner == nil ? nil : batch, dinner: dinner)
            guard !body.name.isEmpty else { continue }
            position += 1
            out.append((index, HouseholdItemID.random(), body))
        }
        lastPlace = (minute, position)
        return out
    }

    /// Writes new rows, each on the list `list` says by its place among what was added. Just you first: it is the one that can
    /// be full.
    private func write(_ new: [(index: Int, item: HouseholdItemID, body: HouseholdGroceryBody)], where list: (Int) -> HouseholdGroceryList) async {
        let mine = new.filter { list($0.index) == .mine }, everyones = new.filter { list($0.index) == .everyones }
        _ = await putMine(mine.map { ($0.item, $0.body) })
        _ = await putEveryones(everyones.map { ($0.item, $0.body) }, isNew: true)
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
            guard desk.shelf.mayWrite else { return }
            await desk.takeOff(Array(desk.live(line).keys), list: line.list)
        }
    }

    /// Moves a line to the other list.
    public func move(_ line: HouseholdGroceryLine) {
        act { desk in
            guard desk.shelf.mayWrite else { return }
            await desk.transfer(desk.live(line), from: line.list)
        }
    }

    /// Saves what the person made of a line they had open, over the line as it was when it opened: only what they changed is
    /// changed. Answers what somebody did to it meanwhile, as far as this device has heard; nothing is written then, and the
    /// person is asked.
    public func change(_ line: HouseholdGroceryLine, to edit: HouseholdGroceryEdit) -> HouseholdGroceryChange {
        guard shelf.mayWrite else { return .refused }
        let held = live(line)
        guard !held.isEmpty else { return .goneMeanwhile }
        if !line.isTicked, held.values.contains(where: \.isTicked) { return .tickedMeanwhile }
        act { desk in
            guard desk.shelf.mayWrite else { return }
            await desk.save(line, edit, isPutBack: false)
        }
        return .done
    }

    /// Put it back with my change: the line is on its list again, without its tick, as the person's sheet says.
    public func putBack(_ line: HouseholdGroceryLine, with edit: HouseholdGroceryEdit) -> HouseholdGroceryChange {
        guard shelf.mayWrite else { return .refused }
        act { desk in
            guard desk.shelf.mayWrite else { return }
            await desk.save(line, edit, isPutBack: true)
        }
        return .done
    }

    private func save(_ line: HouseholdGroceryLine, _ edit: HouseholdGroceryEdit, isPutBack: Bool) async {
        await rewrite(line, bringingBack: isPutBack) { item, body in
            Self.apply(edit, of: line, to: &body, item: item)
            if isPutBack { body.isTicked = false }
        }
        guard edit.list != line.list else { return }
        await read()
        await transfer(live(line), from: line.list)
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

    /// Whether something known by one of these names is one of the basics.
    public func matchesBasic(_ names: [String]) -> Bool {
        HouseholdGroceryNames.matches(names, basics: shelf.basics.flatMap { [$0.name] + alsoCalled($0) })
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

    /// Writes the rows behind a line anew: as they are by then, changed by `change`. `bringingBack` writes one that is gone
    /// again, as it was last seen here, or as the line showed it.
    private func rewrite(_ line: HouseholdGroceryLine, bringingBack: Bool = false,
                         _ change: @escaping @MainActor (HouseholdItemID, inout HouseholdGroceryBody) -> Void) async {
        // What another device sent while this waited its turn.
        await read()
        guard shelf.mayWrite else { return }
        var bodies = live(line)
        if bringingBack {
            for part in line.parts where bodies[part.item] == nil {
                bodies[part.item] = seen[line.list]?[part.item]?.body ?? Self.body(of: part, in: line)
            }
        }
        let held = live(line)
        // R2: bounded by the rows of one line.
        for item in Array(bodies.keys) {
            if var body = bodies[item] {
                change(item, &body)
                bodies[item] = held[item] == body ? nil : body
            }
        }
        let changed = bodies.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        switch line.list {
        case .everyones: _ = await putEveryones(changed, isNew: false)
        case .mine: _ = await putMine(changed)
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
        let moving = bodies.sorted { $0.key < $1.key }
        let there: [HouseholdItemID]
        switch list {
        case .everyones:
            // Just you keeps its dinner in full: this device may know one the others aren't told.
            there = await putMine(moving.map { item, body in
                var body = body
                if body.dinner == nil, let batch = body.batch { body.dinner = notes.dinner(of: batch) }
                return (item, body)
            })
        case .mine: there = await putEveryones(moving.map { ($0.key, $0.value) }, isNew: true)
        }
        await takeOff(there, list: list)
    }

    /// Writes rows of Everyone's. All of them or none. Returns those that are written.
    private func putEveryones(_ bodies: [(HouseholdItemID, HouseholdGroceryBody)], isNew: Bool) async -> [HouseholdItemID] {
        guard !bodies.isEmpty else { return [] }
        let now = now()
        do {
            let unsaid = try await session.edit { replica in
                let recipes = HouseholdGroceryRecipes(replica)
                var edited = replica, unsaid: [HouseholdItemID: HouseholdGroceryFor] = [:]
                // R2: bounded by what one adding or one line brings.
                for (item, body) in bodies {
                    let dinner = try edited.putGrocery(item, body: body, isNew: isNew, recipes: recipes, now: now)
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

    /// Writes rows of Just you. Returns those that are written.
    private func putMine(_ bodies: [(HouseholdItemID, HouseholdGroceryBody)]) async -> [HouseholdItemID] {
        guard let drawer else { return [] }
        var written: [HouseholdItemID] = []
        // R2: bounded by what one adding or one line brings.
        for (item, body) in bodies {
            guard let bytes = body.encoded() else { continue }
            do {
                try await drawer.put(.justYou, item: item, body: bytes, now: now())
                written.append(item)
            } catch {
                refused("mine", error)
            }
        }
        if !written.isEmpty { mineChanged() }
        return written
    }

    /// Takes rows off a list.
    private func takeOff(_ items: [HouseholdItemID], list: HouseholdGroceryList) async {
        guard !items.isEmpty else { return }
        let now = now()
        switch list {
        case .everyones:
            await editJoint("remove") { replica in
                // R2: bounded by the rows of one line.
                for item in items { try replica.removeJoint(.grocery, item: item, now: now) }
            }
        case .mine:
            guard let drawer else { return }
            // R2: bounded by the rows of one line.
            for item in items {
                do { try await drawer.remove(.justYou, item: item, now: now) } catch { refused("removeMine", error) }
            }
            mineChanged()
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
