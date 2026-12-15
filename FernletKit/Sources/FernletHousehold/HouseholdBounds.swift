// HouseholdBounds.swift
// FernletHousehold
//
// Every cap the household core holds itself to, in one place (Power of 10, rule 3: growth fed by
// input has a named maximum). The numbers are the plan's (the household plan of 2026-12-03,
// section 2, "Bounds"), plus the caps the core needs to stay bounded on any input.

import Foundation

/// The household core's named limits.
///
/// A phone that meets more than a limit allows keeps what it already holds and refuses the rest; it
/// never traps. Two things make room for what counts: a full roster drops statements that do not
/// count, and a full key ring drops the oldest key that seals nothing on any shelf.
public nonisolated enum HouseholdBounds {
    /// People in one household.
    public static let maxMembers = 8
    /// Phones one person may have in a household.
    public static let maxDevicesPerMember = 3
    /// Rows one shelf may hold.
    public static let maxRowsPerShelf = 5_000
    /// Rows one phone may hold, over every shelf.
    public static let maxRowsPerPhone = 40_000
    /// The largest body of any row, in bytes (a recipe with the foods it uses).
    public static let maxBodyBytes = 64 * 1024
    /// The largest photo, in bytes, before sealing.
    public static let maxPhotoBytes = 200 * 1024
    /// The largest sealed payload a record may carry.
    public static let maxPayloadBytes = 256 * 1024
    /// The smallest sealed payload: every payload is one of 1, 2, 4 … 256 KB.
    public static let minPayloadBytes = 1024
    /// Roster statements one household may ever hold.
    public static let maxRosterStatements = 512
    /// Statements one `left` or `takenOut` may name as still honoured.
    public static let maxHonoredStatements = 128
    /// Keys one ring may hold.
    public static let maxKeys = 256
    /// The longest kind token, in bytes.
    public static let maxKindBytes = 40
    /// How many of a moved shelf's latest names a carrier is told (a device that was shut through
    /// more goings than that finds the shelf again by reading on).
    public static let maxMovedShelves = 32
    /// The longest access token a roster statement may carry, in bytes.
    public static let maxAccessBytes = 1024
    /// Rows handed over in person that wait for their time to come (stamped more than a day ahead).
    public static let maxHeldRows = 512
    /// Sealed records waiting for a key this phone does not hold yet.
    public static let maxUnopenedRecords = 2_048
    /// How far ahead of this phone's clock a stamp may be and still be applied.
    public static let stampHoldSeconds: TimeInterval = 24 * 60 * 60
    /// How old a removed or cleared joint row must be before it may be dropped.
    public static let removalKeepSeconds: TimeInterval = 60 * 24 * 60 * 60
    /// How long a row may be on no shelf before any phone holding it keeps it.
    public static let orphanKeepSeconds: TimeInterval = 14 * 24 * 60 * 60
    /// One day: how long every other shelf must stay gone before a phone asks its person; how long
    /// someone who has gone may still read; how long a phone that was taken out goes on reading.
    public static let allGoneSeconds: TimeInterval = 24 * 60 * 60
    /// How long a leaver's own shelf stays before their phone deletes it.
    public static let leaverShelfSeconds: TimeInterval = 30 * 24 * 60 * 60
    /// Things standing in the household's house at once (step 4a): a 25th is not put in.
    public static let maxHouseThings = HouseholdHouseRoom.maxPieces
    /// House rows read, the oldest first: what is past them is kept and not drawn.
    public static let maxHouseRowsRead = 200
    /// Live pets in the household (step 4b): a 7th is not added.
    public static let maxPets = 6
    /// Pet rows read, by item: what is past them is kept and not shown.
    public static let maxPetRowsRead = 64
    /// The longest pet name, in characters, once trimmed.
    public static let maxPetNameCharacters = 30
    /// Plant drink rows read, by item: what is past them is kept and not counted.
    public static let maxPlantDrinksRead = 1_000
    /// The days of drinks that make a plant full grown (about two weeks): after them a plant keeps one late row, not one a day.
    public static let plantGrownDrinks = 14
}
