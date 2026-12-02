import Foundation

/// When Sprout speaks on a panel's plate (Game feel item 1; the owner's picks F2 and W1, 2026-12-02): the
/// first time each panel opens each day, then with a small chance on a later open ("a small chance (15-25%) of
/// sprout saying something after the first time"), and never while the person has turned its lines off.
///
/// Two plain `UserDefaults` values, cleared by Delete everything (see `Docs/PrivacyWipeCoverage.md`): the
/// switch, and today's date with the panels already spoken on. Neither holds anything about what was logged.
/// A decoy session keeps nothing, so its record lives in memory (``WorldPlateMoments``).
///
/// The keys are FROZEN persisted tokens: never rename or localize them.
enum WorldPlateVoice {
    /// `Bool`, default `true`: whether Sprout says its lines in panels ("Sprout talks in panels").
    static let enabledKey = "fernlet.worldPlate.linesEnabled"
    /// `String`: the day's key, a bar, then the panels Sprout has opened with a line that day ("2026-12-02|food,move").
    static let spokenKey = "fernlet.worldPlate.spokenToday"
    /// The chance of a line when a panel opens again the same day.
    static let laterChance = 0.2

    /// Whether Sprout says its lines; on until the person turns it off.
    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        guard let stored = defaults.object(forKey: enabledKey) as? Bool else { return true }
        return stored
    }

    /// Whether Sprout speaks as a panel opens: always the first time that day, else when `roll` (0 up to 1)
    /// falls under ``laterChance``.
    static func speaksOnOpen(alreadySpoken: Bool, roll: Double) -> Bool {
        !alreadySpoken || roll < laterChance
    }

    /// The panels (by raw value) Sprout has opened with a line on `dayKey`; none when the record is another day's.
    static func spokenPanels(on dayKey: String, in defaults: UserDefaults = .standard) -> Set<String> {
        guard let stored = defaults.object(forKey: spokenKey) as? String else { return [] }
        let parts = stored.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0] == dayKey else { return [] }
        return Set(parts[1].split(separator: ",").map(String.init))
    }

    /// Records that Sprout opened `panel` with a line on `dayKey`, dropping any earlier day's record.
    static func recordSpoken(_ panel: WorldPanel, on dayKey: String, in defaults: UserDefaults = .standard) {
        let panels = spokenPanels(on: dayKey, in: defaults).union([panel.rawValue])
        defaults.set(dayKey + "|" + panels.sorted().joined(separator: ","), forKey: spokenKey)
    }

    /// Delete everything: the switch goes back on and the day's record goes.
    static func clearAll(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: enabledKey)
        defaults.removeObject(forKey: spokenKey)
    }
}
