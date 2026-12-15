// HouseholdHouseDecorating.swift
// Fernlet
//
// What one visit to Decorate does with the room (step 4a), as plain values: the room as it opened, the room now, what is picked,
// the chip, and Undo's changes. The page draws it and hands its taps here; the store gets only the difference, on Done or on leaving.
// Undo goes back one change of this visit, at most ``HouseholdHouseDecorating/undoDepth`` of them.

import FernletHousehold
import Foundation

/// What is picked in Decorate.
nonisolated enum HouseholdHousePick: Equatable, Sendable {
    /// A thing from the list, to put in at the spot tapped next.
    case new(HouseholdHouseThing)
    /// A thing in the room, to move to the spot tapped next or take out.
    case piece(HouseholdItemID)
}

/// Which way a VoiceOver action moves a thing.
nonisolated enum HouseholdHouseStep: CaseIterable, Sendable {
    case left, right, back, front
}

/// One visit to Decorate.
nonisolated struct HouseholdHouseDecorating: Equatable, Sendable {
    /// How many changes Undo can go back.
    static let undoDepth = 48

    /// The room as Decorate opened.
    let opened: HouseholdHouseRoom
    /// The room now.
    private(set) var room: HouseholdHouseRoom
    /// What is picked.
    private(set) var picked: HouseholdHousePick?
    /// The thing last put in or moved: the dashed outline stays on it until something else is picked.
    private(set) var outlined: HouseholdItemID?
    /// The chip; `nil` is All.
    var chip: HouseholdHouseCategory?
    /// The rooms before each change, the latest last.
    private var history: [HouseholdHouseRoom] = []

    /// A visit to `room`.
    init(room: HouseholdHouseRoom) {
        opened = room
        self.room = room
    }

    /// Whether Undo has something to undo.
    var canUndo: Bool { !history.isEmpty }

    /// Whether anything differs from the room as it opened.
    var hasChanges: Bool { room != opened }

    /// The things the list shows under the chip.
    var listed: [HouseholdHouseThing] {
        HouseholdHouseSprites.listOrder.filter { chip == nil || $0.category == chip }
    }

    /// The thing that is picked, from the list or in the room.
    var pickedThing: HouseholdHouseThing? {
        switch picked {
        case .new(let thing): thing
        case .piece(let id): room.piece(id)?.thing
        case nil: nil
        }
    }

    /// The thing in the room that is picked.
    var pickedPiece: HouseholdHousePiece? {
        guard case .piece(let id) = picked else { return nil }
        return room.piece(id)
    }

    /// The spots the picked thing could go to now, while something is picked.
    var freeSpots: [HouseholdHouseSpot] {
        guard let thing = pickedThing else { return [] }
        return HouseholdHouseSpot.all.filter { room.isFree($0, for: thing) }
    }

    /// A thing in the list was tapped: picked, or unpicked when it was. Nothing is picked from the list when the room is full.
    mutating func tapList(_ thing: HouseholdHouseThing) {
        if picked == .new(thing) {
            picked = nil
        } else if !room.isFull {
            picked = .new(thing)
            outlined = nil
        }
    }

    /// A thing in the room was tapped: picked, or unpicked when it was.
    mutating func tapPiece(_ id: HouseholdItemID) {
        picked = picked == .piece(id) ? nil : .piece(id)
        outlined = nil
    }

    /// A spot was tapped: the picked thing goes there when it can. Returns whether the room changed. `id` names a new thing.
    @discardableResult
    mutating func tapSpot(_ spot: HouseholdHouseSpot, newID: () -> HouseholdItemID) -> Bool {
        switch picked {
        case .new(let thing):
            let id = newID()
            guard let next = room.adding(thing, at: spot, id: id) else { return false }
            change(to: next, outlining: id)
            return true
        case .piece(let id):
            guard let next = room.moving(id, to: spot) else { return false }
            change(to: next, outlining: id)
            return true
        case nil:
            return false
        }
    }

    /// "Take it out" on the picked thing in the room.
    mutating func takeOut() {
        guard case .piece(let id) = picked else { return }
        change(to: room.removing(id), outlining: nil)
    }

    /// "Take it out" on a thing in the room, by VoiceOver.
    mutating func takeOut(_ id: HouseholdItemID) {
        guard room.piece(id) != nil else { return }
        change(to: room.removing(id), outlining: nil)
    }

    /// Moves a thing to the nearest free spot that takes it the given way, by VoiceOver. Returns whether it moved.
    @discardableResult
    mutating func move(_ id: HouseholdItemID, _ step: HouseholdHouseStep) -> Bool {
        guard let piece = room.piece(id), let spot = Self.nextFree(from: piece.spot, step, for: piece.thing, in: room),
              let next = room.moving(id, to: spot) else { return false }
        change(to: next, outlining: id)
        return true
    }

    /// The spots a thing could step to from where it stands, for its VoiceOver actions.
    func steps(for piece: HouseholdHousePiece) -> [HouseholdHouseStep] {
        HouseholdHouseStep.allCases.filter { Self.nextFree(from: piece.spot, $0, for: piece.thing, in: room) != nil }
    }

    /// Back one change of this visit.
    mutating func undo() {
        guard let last = history.popLast() else { return }
        room = last
        picked = nil
        outlined = nil
    }

    private mutating func change(to next: HouseholdHouseRoom, outlining id: HouseholdItemID?) {
        history.append(room)
        if history.count > Self.undoDepth { history.removeFirst(history.count - Self.undoDepth) }
        room = next
        picked = nil
        outlined = id
    }

    /// The first free spot that takes `thing` from `spot` the way `step` goes, along its row or its column.
    static func nextFree(from spot: HouseholdHouseSpot, _ step: HouseholdHouseStep, for thing: HouseholdHouseThing,
                         in room: HouseholdHouseRoom) -> HouseholdHouseSpot? {
        let (dc, dr): (Int, Int) = switch step {
        case .left: (-1, 0)
        case .right: (1, 0)
        case .back: (0, -1)
        case .front: (0, 1)
        }
        var col = spot.col + dc, row = spot.row + dr
        // R2: bounded by the grid's longest line, eight spots.
        for _ in 0 ..< HouseholdHouseSpot.columns {
            guard let next = HouseholdHouseSpot(col: col, row: row), next.takes(thing) else { return nil }
            if room.isFree(next, for: thing) { return next }
            col += dc
            row += dr
        }
        return nil
    }
}
