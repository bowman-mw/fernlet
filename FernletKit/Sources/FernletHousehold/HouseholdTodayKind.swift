// HouseholdTodayKind.swift
// FernletHousehold
//
// What a today row is (household step 3a). The tokens are frozen here, before any body is: a build that
// knows no dishes must still know how long to keep one, which of two is newer and to whom it may go.
//
// TOKENS NEVER LOCALIZE AND NEVER CHANGE, and none is ever also a lasting kind's. A build that meets a
// token it does not know keeps the row, passes it on as the row itself allows, and shows nothing.

import Foundation

/// The kinds of today row this build knows. The raw values are the wire tokens.
public nonisolated enum HouseholdTodayKind: String, CaseIterable, Sendable {
    /// Something somebody cooked: the dish and, later, its tub. Only the cook's own devices write it.
    case dish
    /// What became of a dish: on the table, off it, in the fridge, gone. Anybody who is in writes it.
    case dishState = "dish-state"
    /// A walk somebody is on. Only the walker's own device writes it and hands it out, and never to another device of the
    /// walker's own (household step 4c): value 1 while others may join, 2 once it is over.
    case walk
    /// That somebody joined a walk (household step 4c). The joiner writes it, of the walker's walk: owner the walker, author the
    /// joiner, never the same person. Only the joiner's device hands it out, and only to a device of the walker's.
    case walkJoin = "walk-join"

    /// Whether only the owner's devices may write rows of this kind.
    var isOwnersAlone: Bool {
        switch self {
        case .dish, .walk: return true
        case .dishState, .walkJoin: return false
        }
    }
}

extension HouseholdRowKind {
    /// The kind of a known today row.
    public init(_ today: HouseholdTodayKind) {
        token = today.rawValue
    }

    /// The today kind this token names, or `nil` for one a later build added.
    public var today: HouseholdTodayKind? { HouseholdTodayKind(rawValue: token) }
}

/// What became of a dish: a `dish-state` row's one value.
public nonisolated enum HouseholdTodayDishState: UInt8, CaseIterable, Sendable {
    /// On the table.
    case table = 1
    /// Off the table.
    case off = 2
    /// Left over, in the fridge.
    case fridge = 3
    /// Gone.
    case gone = 4
}

/// Who may hand a today row to whom. Sender and receiver both ask it.
public nonisolated enum HouseholdTodayPassing: UInt8, Sendable {
    /// Anyone who is in may pass it on.
    case anyone = 0
    /// Only to or from the owner's own devices.
    case ownersDevices = 1
    /// Only by the device that wrote it.
    case writerOnly = 2

    /// What a byte from the wire means. Any value this build does not know is the strictest one.
    init(byte: UInt8) {
        self = HouseholdTodayPassing(rawValue: byte) ?? .writerOnly
    }
}

/// How much a dish's body counts against another body of the same dish: the row's `rank` byte.
public nonisolated enum HouseholdTodayRank {
    /// Anything that has no better.
    public static let plain: UInt8 = 0
    /// A body made from a meal the cook logged.
    public static let loggedMeal: UInt8 = 1
    /// A body made when the cook tapped All done.
    public static let allDone: UInt8 = 2
}

/// The today row formats this build writes and reads.
public nonisolated enum HouseholdTodayFormat {
    /// The row's byte layout. Frozen.
    static let layout: UInt8 = 1
    /// The class byte of a today row. A lasting row's decoder refuses it, and `HouseholdRowClass` has no
    /// case for it: that a today row can never be read as one is what keeps it off every shelf.
    static let classByte: UInt8 = 3
    /// The newest reader version this build is. A row whose `minReader` is above it is kept and passed on,
    /// and its body is not shown.
    public static let reader: UInt16 = 1
    /// The body format this build writes.
    public static let body: UInt16 = 1
}
