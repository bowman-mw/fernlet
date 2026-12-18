// HouseholdRowReading.swift
// Fernlet
//
// Reads the household's own small rows for the screens: each person's name, the household's name and the
// sharing setting. THE BODY FORMATS ARE A STUB (`HouseholdCoreStubs.swift`): none is frozen yet, so a body is
// read as plain UTF-8 text, the sharing setting as the word `basics` or `most`. A look (`member-look`) is JSON. The step that first writes
// these rows freezes their format and replaces the three `…(from:)` readers here; nothing else changes.

import FernletDomainModel
import FernletHousehold
import FernletSocial
import Foundation

/// A person's companion look as the household has it.
nonisolated struct HouseholdMemberLook: Equatable, Sendable {
    /// The look, safe to draw.
    let look: CompanionAppearance
    /// The signing key of the device that wrote it.
    let device: Data
}

/// Reads names, looks and the sharing setting out of a replica.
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

    /// Everyone's companion look as they last shared it (owner, 2026-12-17), safe to draw, and the device that wrote it.
    static func memberLooks(in replica: HouseholdReplica) -> [HouseholdMemberID: HouseholdMemberLook] {
        var newest: [HouseholdMemberID: HouseholdVisibleRow] = [:]
        // R2: bounded by the rows the replica holds (HouseholdBounds.maxRowsPerPhone).
        for visible in replica.visibleRows(of: .memberLook) {
            guard let author = visible.row.author, visible.isReadable else { continue }
            if let held = newest[author], held.row.header.stamp >= visible.row.header.stamp { continue }
            newest[author] = visible
        }
        return newest.compactMapValues { visible in
            guard case .authored(let row) = visible.row, let look = look(from: row.body) else { return nil }
            return HouseholdMemberLook(look: look, device: row.device)
        }
    }

    /// A look out of a row's body: JSON no longer than an ask may carry, with anything unsafe to draw clamped away.
    static func look(from body: Data) -> CompanionAppearance? {
        guard body.count <= HouseholdJoinPerson.maxLookBytes,
              let look = try? JSONDecoder().decode(CompanionAppearance.self, from: body) else { return nil }
        return FriendStatePayload.sanitized(look)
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

    /// The item a person's own name and look rows are written under (two kinds, so the bytes do not clash): their member id.
    static func memberItem(_ member: HouseholdMemberID) -> HouseholdItemID {
        HouseholdItemID(unchecked: member.bytes)
    }

    /// The body a person's look is written with, as ``look(from:)`` reads it back: what friends see of it; `nil` for one too long.
    static func body(look: CompanionAppearance) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let body = try? encoder.encode(look.forFriends), body.count <= HouseholdJoinPerson.maxLookBytes else { return nil }
        return body
    }

    /// STUB format: the body a name (a person's or the household's) is written with, as ``name(from:)``
    /// reads it back; `nil` for a name that is empty once trimmed.
    static func body(name: String) -> Data? {
        let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return Data(String(text.prefix(maxNameCharacters)).utf8)
    }
}
