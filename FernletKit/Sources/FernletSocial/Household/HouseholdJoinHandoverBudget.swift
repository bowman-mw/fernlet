// HouseholdJoinHandoverBudget.swift
// FernletSocial/Household
//
// Household step 2c, part 2: what a hand-over carries, within what the link takes. A whole household is 61 MB at
// the core's bounds (the speed check of 2026-12-03), far past one sealed message, and the newcomer reads every
// shelf whole after joining anyway. So a hand-over carries what a newcomer cannot begin without, always, and the
// newest of the rest up to a budget:
//
//   always      the key ring, the name key, and every roster statement (who is in, and since when)
//   then        member, household-name and sharing-setting rows, newest first (who lives there, what it's called)
//   then        every other text row, newest first
//   up to       4 MB of text rows in all, and a body under the 6 MB decode bound
//   never       photos (the core hands over none; each comes from its shelf) and key wraps (each is sealed to a
//               device that is not the newcomer's, which reads them from the shelves)
//
// The roster is never cut: a part of it could show someone in who has gone. When the roster and keys alone would
// not fit (hundreds of statements at the core's cap), nothing is handed over and the join is refused.

import FernletHousehold
import Foundation

/// The bounded hand-over: which of a replica's rows go to a newcomer in person.
nonisolated enum HouseholdJoinHandoverBudget {
    /// The most text-row bytes a hand-over carries in all (roster statements are never cut and not counted here;
    /// the body's own bound holds them).
    static let rowBytes = 4 * 1_024 * 1_024
    /// Bytes kept back in the body for everything but the rows and the ring: the field names, the ids, the name
    /// key and the JSON around them.
    static let reserveBytes = 16 * 1_024

    /// What a hand-over carries, or nil when the roster and keys alone would not fit.
    nonisolated struct Selection: Equatable, Sendable {
        /// The rows, roster statements first, then the rest newest first.
        let rows: [Data]
        /// How many rows were left for the shelves.
        let leftOut: Int
    }

    /// The length of `byteCount` bytes as a JSON base64 string with its quotes and comma.
    static func encodedLength(_ byteCount: Int) -> Int {
        4 * ((byteCount + 2) / 3) + 3
    }

    /// The rows of `replica` a newcomer is handed, within the budget, or nil when its roster and ring alone pass it.
    ///
    /// - Parameters:
    ///   - replica: The host's replica.
    ///   - ring: The host's encoded key ring.
    static func select(from replica: HouseholdReplica, ring: Data) -> Selection? {
        var roster: [Data] = []
        var first: [HouseholdLastingRow] = []
        var rest: [HouseholdLastingRow] = []
        // R2: bounded by the rows one phone may hold (HouseholdBounds.maxRowsPerPhone).
        for row in replica.rows.values.prefix(HouseholdBounds.maxRowsPerPhone) {
            switch row.header.kind.known {
            case .roster?: roster.append(row.bytes)
            case .keyWrap?: continue
            case .member?, .householdName?, .sharingSetting?: first.append(row)
            default: rest.append(row)
            }
        }
        let limit = HouseholdJoinPayload.maxPlaintextBytes - reserveBytes
        // R2: bounded by the roster's rows, at most the rows one phone holds.
        var body = roster.reduce(encodedLength(ring.count)) { $0 + encodedLength($1.count) }
        guard body <= limit else { return nil }
        var raw = 0
        let candidates = newestFirst(first) + newestFirst(rest)
        var chosen = roster.sorted { $0.lexicographicallyPrecedes($1) }
        var taken = 0
        // R2: bounded by the candidates, at most the rows one phone holds.
        for row in candidates {
            let bytes = row.bytes
            guard raw + bytes.count <= rowBytes, body + encodedLength(bytes.count) <= limit else { break }
            raw += bytes.count
            body += encodedLength(bytes.count)
            chosen.append(bytes)
            taken += 1
        }
        return Selection(rows: chosen, leftOut: candidates.count - taken)
    }

    /// The roster statements `replica` holds, exactly as written, or nil when they would not fit one body.
    static func rosterRows(of replica: HouseholdReplica) -> [Data]? {
        let rows = replica.rows.values.prefix(HouseholdBounds.maxRowsPerPhone)
            .filter { $0.header.kind.known == .roster }.map(\.bytes)
        let body = rows.reduce(0) { $0 + encodedLength($1.count) }
        guard !rows.isEmpty, rows.count <= HouseholdJoinAdded.maxRows,
              body <= HouseholdJoinPayload.maxPlaintextBytes - reserveBytes else { return nil }
        return rows.sorted { $0.lexicographicallyPrecedes($1) }
    }

    /// `rows`, newest stamp first; equal stamps by their bytes, so the order never depends on a dictionary's.
    private static func newestFirst(_ rows: [HouseholdLastingRow]) -> [HouseholdLastingRow] {
        rows.sorted { lhs, rhs in
            lhs.header.stamp != rhs.header.stamp
                ? lhs.header.stamp > rhs.header.stamp
                : lhs.bytes.lexicographicallyPrecedes(rhs.bytes)
        }
    }
}
