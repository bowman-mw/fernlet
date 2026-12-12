// HouseholdCaughtUp.swift
// Fernlet
//
// "Last caught up today" (household spec section 15, `page`): when this device last met, in person, any device of
// each person who lives here. Only this device's own verified links count (today: a hangout's committed link with
// one of their devices); never a CloudKit date, a push, or anything another device says, so it tells nothing about
// when the person uses Fernlet. One date a person, kept on this device in the household's own folder beside the
// line marks, so it goes with the household (Delete Everything, Forget here, a new household).

import FernletHousehold
import Foundation

/// When this device last met each person in person.
nonisolated struct HouseholdCaughtUp: Codable, Equatable, Sendable {
    /// The most people kept; past it the longest unmet go. A household holds eight at a time.
    static let maxPeople = 64

    /// The dates, by the person's id as base64.
    private var dates: [String: Date] = [:]

    /// The dates, by person.
    var byMember: [HouseholdMemberID: Date] {
        Dictionary(dates.compactMap { key, date in
            Data(base64Encoded: key).flatMap { HouseholdMemberID($0) }.map { ($0, date) }
        }, uniquingKeysWith: { first, second in max(first, second) })
    }

    /// Notes that this device met `member` in person at `date`. Returns whether anything changed: a date earlier
    /// than the one kept changes nothing.
    mutating func note(_ member: HouseholdMemberID, at date: Date) -> Bool {
        let key = member.bytes.base64EncodedString()
        if let kept = dates[key], kept >= date { return false }
        dates[key] = date
        trim()
        return true
    }

    /// Drops the oldest dates past ``maxPeople``.
    private mutating func trim() {
        guard dates.count > Self.maxPeople else { return }
        let oldest = dates.sorted { $0.value < $1.value }.prefix(dates.count - Self.maxPeople)
        for (key, _) in oldest { dates[key] = nil }
    }
}

nonisolated extension HouseholdPlace {
    /// The file's name inside the household's folder.
    static let caughtUpFileName = "CaughtUp.json"

    /// The file.
    var caughtUpFile: URL { folder.appendingPathComponent(Self.caughtUpFileName) }

    /// The dates kept here; none when there is no file or it does not read.
    func loadCaughtUp() -> HouseholdCaughtUp {
        guard let data = try? Data(contentsOf: caughtUpFile),
              let kept = try? JSONDecoder().decode(HouseholdCaughtUp.self, from: data) else { return HouseholdCaughtUp() }
        return kept
    }

    /// Writes the dates down, only where the household's folder exists. Returns whether they are written.
    @discardableResult
    func saveCaughtUp(_ caughtUp: HouseholdCaughtUp) -> Bool {
        guard FileManager.default.fileExists(atPath: folder.path) else { return false }
        do {
            let data = try JSONEncoder().encode(caughtUp)
            try data.write(to: caughtUpFile, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }

    /// Removes the file. Returns whether it is gone.
    func removeCaughtUp() -> Bool {
        guard FileManager.default.fileExists(atPath: caughtUpFile.path) else { return true }
        do {
            try FileManager.default.removeItem(at: caughtUpFile)
            return true
        } catch {
            return false
        }
    }
}
