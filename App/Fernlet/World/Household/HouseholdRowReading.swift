// HouseholdRowReading.swift
// Fernlet
//
// Reads the household's own small rows for the screens: each person's name, the household's name and the
// sharing setting. THE BODY FORMATS ARE A STUB (`HouseholdCoreStubs.swift`): none is frozen yet, so a body is
// read as plain UTF-8 text, the sharing setting as the word `basics` or `most`. The step that first writes
// these rows freezes their format and replaces the three `…(from:)` readers here; nothing else changes.

import FernletHousehold
import Foundation

/// Reads names and the sharing setting out of a replica.
nonisolated enum HouseholdRowReading {
    /// The longest name shown, in characters; a longer one is cut there.
    static let maxNameCharacters = 40
    /// The sharing setting's two words (stub format).
    static let basicsWord = "basics", mostMealsWord = "most"

    /// The newest visible row of `kind`, by `author` when one is given.
    static func newest(_ kind: HouseholdKnownKind, in replica: HouseholdReplica,
                       by author: HouseholdMemberID? = nil) -> HouseholdVisibleRow? {
        replica.visibleRows(of: kind)
            .filter { author == nil || $0.row.author == author }
            .max { $0.row.header.stamp < $1.row.header.stamp }
    }

    /// Everyone's name as they last wrote it, for everyone who has ever been in.
    static func memberNames(in replica: HouseholdReplica) -> [HouseholdMemberID: String] {
        var newest: [HouseholdMemberID: HouseholdVisibleRow] = [:]
        // R2: bounded by the rows the replica holds (HouseholdBounds.maxRowsPerPhone).
        for visible in replica.visibleRows(of: .member) {
            guard let author = visible.row.author, visible.isReadable else { continue }
            if let held = newest[author], held.row.header.stamp >= visible.row.header.stamp { continue }
            newest[author] = visible
        }
        return newest.compactMapValues { name(from: $0.row.body) }
    }

    /// The household's name, if one has arrived.
    static func householdName(in replica: HouseholdReplica) -> String? {
        guard let row = newest(.householdName, in: replica), row.isReadable else { return nil }
        return name(from: row.row.body)
    }

    /// The sharing setting, if one has arrived, and the row that says it.
    static func sharing(in replica: HouseholdReplica) -> (setting: HouseholdSharing, row: HouseholdVisibleRow)? {
        guard let row = newest(.sharingSetting, in: replica), row.isReadable,
              let setting = sharing(from: row.row.body) else { return nil }
        return (setting, row)
    }

    /// STUB format: a name is its UTF-8 text, trimmed, cut at ``maxNameCharacters``; empty is none.
    static func name(from body: Data) -> String? {
        let text = String(decoding: body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return String(text.prefix(maxNameCharacters))
    }

    /// STUB format: the sharing setting is one of two words.
    static func sharing(from body: Data) -> HouseholdSharing? {
        switch String(decoding: body, as: UTF8.self) {
        case basicsWord: .basics
        case mostMealsWord: .mostMeals
        default: nil
        }
    }

    /// STUB format: the body a sharing setting is written with.
    static func body(for sharing: HouseholdSharing) -> Data {
        Data((sharing == .basics ? basicsWord : mostMealsWord).utf8)
    }

    // MARK: - Writing (household step 2c: the first step that writes these rows)

    /// The one item the household's name is written under: a joint row anyone may write, so everyone writes
    /// the same item and the newest stamp wins.
    static let householdNameItem = HouseholdItemID(unchecked: Data(count: 16))
    /// The one item the sharing setting is written under (another kind, so the same bytes do not clash).
    static let sharingItem = HouseholdItemID(unchecked: Data(count: 16))

    /// The item a person's own name row is written under: their member id.
    static func memberItem(_ member: HouseholdMemberID) -> HouseholdItemID {
        HouseholdItemID(unchecked: member.bytes)
    }

    /// STUB format: the body a name (a person's or the household's) is written with, as ``name(from:)``
    /// reads it back; `nil` for a name that is empty once trimmed.
    static func body(name: String) -> Data? {
        let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return Data(String(text.prefix(maxNameCharacters)).utf8)
    }
}
