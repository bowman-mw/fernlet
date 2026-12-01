// RecipePostBudget.swift
// Fernlet
//
// Instagram / TikTok post reading (owner pick `f6-privacy`, 2026-11-30): how often Fernlet may ask
// either site for a post. At most 40 posts a day per site, and after a refusal no request to that
// site for an hour. Good manners towards the sites, and it keeps a block unlikely; it is not a
// privacy measure and counts no people: the tally is this iPhone's own.

import Foundation
import AIProviders

/// One site's tally: the day it counts, the posts asked for on that day, and the rest after a refusal.
/// Pure.
nonisolated struct RecipePostBudget: Equatable, Sendable {
    /// The most posts asked of one site on one day.
    static let dailyCap = 40
    /// How long a site is left alone after it refuses a request, in seconds.
    static let restAfterRefusal: TimeInterval = 3_600

    /// Whether a post may be asked for now.
    enum Standing: Equatable, Sendable {
        /// A post may be asked for.
        case open
        /// The site refused a request less than ``restAfterRefusal`` ago.
        case resting
        /// Today's ``dailyCap`` is used up.
        case spent
    }

    /// The day the tally counts (`yyyy-MM-dd` in the phone's calendar).
    var day: String
    /// Posts asked for on ``day``.
    var used: Int
    /// No request before this moment (after a refusal); nil when not resting.
    var restUntil: Date?

    /// The day stamp for `date` in `calendar`.
    static func dayStamp(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The tally as it stands at `now`: a new day starts again from nothing. A rest carries over.
    func rolled(to now: Date, calendar: Calendar = .current) -> RecipePostBudget {
        let today = Self.dayStamp(now, calendar: calendar)
        guard today != day else { return self }
        return RecipePostBudget(day: today, used: 0, restUntil: restUntil)
    }

    /// Whether a post may be asked for at `now`. A rest is checked first: it outranks the cap.
    func standing(at now: Date, calendar: Calendar = .current) -> Standing {
        let current = rolled(to: now, calendar: calendar)
        if let restUntil = current.restUntil, now < restUntil { return .resting }
        return current.used < Self.dailyCap ? .open : .spent
    }

    /// The tally after a post is asked for at `now`.
    func spending(at now: Date, calendar: Calendar = .current) -> RecipePostBudget {
        var next = rolled(to: now, calendar: calendar)
        next.used = min(next.used, Self.dailyCap) + 1
        return next
    }

    /// The tally after the site refused a request at `now`: nothing more is asked for an hour.
    func refused(at now: Date, calendar: Calendar = .current) -> RecipePostBudget {
        var next = rolled(to: now, calendar: calendar)
        next.restUntil = now.addingTimeInterval(Self.restAfterRefusal)
        return next
    }
}

/// Where the two sites' tallies are kept: one small `UserDefaults` record on this iPhone, never synced.
///
/// It holds, per site, a day, a count and the end of a rest. Nothing about which posts were read.
/// "Delete everything" removes it (``clearAll(in:)``, in `resetAll`'s
/// `clearSettingsAndRunMarkersForWipe` leg; see `Docs/PrivacyWipeCoverage.md`).
///
/// The key and the field names are FROZEN persisted tokens: never rename or localize them.
nonisolated enum RecipePostTally {
    /// `[String: [String: Any]]`: per ``AIProviders/RecipePostSite`` raw value, `day` (String), `used`
    /// (Int) and `restUntil` (seconds since 1970, absent when not resting).
    static let tallyKey = "fernlet.recipePosts.tally"

    /// `site`'s tally as stored, rolled to `now`. A missing or unreadable record is an empty tally.
    static func budget(for site: RecipePostSite, in defaults: UserDefaults = .standard, now: Date = Date()) -> RecipePostBudget {
        let stored = (defaults.dictionary(forKey: tallyKey)?[site.rawValue] as? [String: Any]) ?? [:]
        // A rest never outlasts an hour from now, whatever was stored (a clock set forward and back).
        // The shortened rest is written back, so it ends an hour from when it was first seen.
        let storedRest = (stored["restUntil"] as? Double).map { Date(timeIntervalSince1970: $0) }
        let longest = now.addingTimeInterval(RecipePostBudget.restAfterRefusal)
        let budget = RecipePostBudget(
            day: (stored["day"] as? String) ?? "", used: max(0, (stored["used"] as? Int) ?? 0),
            restUntil: storedRest.map { min($0, longest) }
        ).rolled(to: now)
        if let storedRest, storedRest > longest { save(budget, for: site, in: defaults, now: now) }
        return budget
    }

    /// Stores `budget` as `site`'s tally. A rest that has passed is not written back.
    static func save(_ budget: RecipePostBudget, for site: RecipePostSite, in defaults: UserDefaults = .standard, now: Date = Date()) {
        var all = defaults.dictionary(forKey: tallyKey) ?? [:]
        var record: [String: Any] = ["day": budget.day, "used": budget.used]
        if let restUntil = budget.restUntil, restUntil > now { record["restUntil"] = restUntil.timeIntervalSince1970 }
        all[site.rawValue] = record
        defaults.set(all, forKey: tallyKey)
    }

    /// Whether a post may be asked of `site` at `now`.
    static func standing(for site: RecipePostSite, in defaults: UserDefaults = .standard, now: Date = Date()) -> RecipePostBudget.Standing {
        budget(for: site, in: defaults, now: now).standing(at: now)
    }

    /// Counts one post asked of `site` at `now`.
    static func recordPost(for site: RecipePostSite, in defaults: UserDefaults = .standard, now: Date = Date()) {
        save(budget(for: site, in: defaults, now: now).spending(at: now), for: site, in: defaults, now: now)
    }

    /// Records that `site` refused a request at `now`, starting its rest.
    static func recordRefusal(for site: RecipePostSite, in defaults: UserDefaults = .standard, now: Date = Date()) {
        save(budget(for: site, in: defaults, now: now).refused(at: now), for: site, in: defaults, now: now)
    }

    /// Forgets both tallies ("Delete everything").
    static func clearAll(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: tallyKey)
    }
}
