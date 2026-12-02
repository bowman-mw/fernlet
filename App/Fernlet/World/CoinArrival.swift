import SwiftUI
import FernletUI

/// The coin count last shown on this phone, so coins that came in quietly are counted in the next time
/// the count is seen (game feel item 10, the owner's pick Q5 A, 2026-12-02).
///
/// Coins arrive in the background (one for an active day, and for milestones), and nothing shows them
/// arriving. Where the count shows (the friend shop, Customize, Sprout's page), it counts up once from
/// the number last shown, with two quick ticks and, with Game sounds on, two coins. No "+3" and no
/// words: just the number moving.
///
/// **Device-local `UserDefaults`, never synced.** A trace of use, not a preference, so "Delete
/// everything" clears it (``clearAll(in:)``, `Docs/PrivacyWipeCoverage.md`); the next count shown is
/// then simply recorded. Never written in a duress session: the caller passes `countsUp: false` there.
nonisolated enum CoinArrivalMemory {
    /// The `UserDefaults` key: the coin count last shown. FROZEN.
    static let storageKey = "fernlet.coins.lastShown"

    /// How long the old number shows before it counts up, so the eye has landed on it.
    static let beat: Duration = .milliseconds(350)

    /// Records `balance` as the count last shown and returns where to count up from: the count last
    /// shown when the balance has risen since, or nil (a first count, an unchanged one, or coins spent).
    static func record(_ balance: Int, in defaults: UserDefaults = .standard) -> Int? {
        let lastShown = defaults.object(forKey: storageKey) as? Int
        defaults.set(balance, forKey: storageKey)
        return countUpStart(balance: balance, lastShown: lastShown)
    }

    /// Where a count of `balance` counts up from, given the count `lastShown` (nil when never shown).
    static func countUpStart(balance: Int, lastShown: Int?) -> Int? {
        guard let lastShown, lastShown >= 0, balance > lastShown else { return nil }
        return lastShown
    }

    /// "Delete everything": forgets the count last shown.
    static func clearAll(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: storageKey)
    }
}

/// A coin count that counts up, once, from the count last shown (``CoinArrivalMemory``): the number
/// inside the coin pills. The caller styles it like any `Text` and keeps its own accessibility label,
/// which always reads the real balance.
struct CoinCount: View {
    /// The balance now.
    let balance: Int
    /// Whether this count may count up and remember what it showed: false in a duress session, so the
    /// decoy's numbers never reach the memory.
    let countsUp: Bool
    /// The number shown while it waits to count up; nil shows ``balance``.
    @State private var shown: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let value = shown ?? balance
        Text(value, format: .number)
            .contentTransition(.numericText(value: Double(value)))
            .task(id: balance) { await arrive() }
    }

    /// Records the balance and, when it rose since it was last shown, shows the old number for a beat,
    /// then counts up with the coins' cue.
    private func arrive() async {
        guard countsUp, let from = CoinArrivalMemory.record(balance) else {
            shown = nil
            return
        }
        shown = from
        do {
            try await Task.sleep(for: CoinArrivalMemory.beat)
        } catch {
            shown = nil
            return
        }
        FernletFeedback.system.play(.coinsArrived)
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.5)) { shown = nil }
    }
}
