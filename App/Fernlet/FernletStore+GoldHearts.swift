import Foundation
import FernletDomainModel
import FernletScoring
import FernletSocial

/// Gold hearts and the live care score (World build, branch `world-ui`; World app plan step 2a).
///
/// A heart a friend gives in person shows as a gold heart for 12 hours, at most two at a time, and
/// each lifts the care score by one half heart while it lasts (`GoldHeartRules`). That boost lives
/// ONLY here, in ``liveCareScore`` and ``liveCompanionState``:
/// - `score` and `companionState` are unchanged, so everything that reads them (the nearby-friend
///   broadcast, exports, the trainer summary, scoring tests) never sees a boost;
/// - the saved day score is computed on its own path (`DiaryStore.storeDaySummary`, past days only)
///   and never reads either, so a friend's visit can't rewrite anyone's history.
///
/// The live pair feeds what shows the companion on this phone: the World Home, the widget snapshot
/// and the launch screen.
extension FernletStore {

    /// How many gold hearts are showing at `date`, 0...2. None in a decoy, which shows nothing real: the
    /// ledger is the real one, so every reader of the count (the live band and score, the Today card, the
    /// World status) goes through this gate.
    func goldHeartCount(at date: Date = Date()) -> Int {
        guard !duressSessionActive else { return 0 }
        return heartLedger.goldHeartArrivals(at: date).count
    }

    /// When the last gold heart showing at `date` fades, or nil when none is (always nil in a decoy).
    func goldHeartsEnd(at date: Date = Date()) -> Date? {
        guard !duressSessionActive else { return nil }
        return GoldHeartRules.glowEnds(heartLedger.goldHeartArrivals(at: date), at: date)
    }

    /// Today's care score with the gold-heart boost, 0...1. Display only; never saved.
    var liveCareScore: Double {
        liveCareScore(goldHearts: goldHeartCount())
    }

    /// The companion's state from ``liveCareScore``: two gold hearts can lift it a state. A sick day
    /// still reads as sick.
    var liveCompanionState: CompanionState {
        liveCompanionState(goldHearts: goldHeartCount())
    }

    /// Today's care score with `goldHearts` gold hearts showing, 0...1 — what the score drops back to as
    /// each heart fades. Display only; never saved.
    ///
    /// - Parameter goldHearts: How many gold hearts are showing, clamped to 0...2 by `GoldHeartRules`.
    func liveCareScore(goldHearts: Int) -> Double {
        GoldHeartRules.boosted(score: score, goldHearts: goldHearts)
    }

    /// The companion's state with `goldHearts` gold hearts showing (a sick day still reads as sick).
    ///
    /// - Parameter goldHearts: How many gold hearts are showing.
    func liveCompanionState(goldHearts: Int) -> CompanionState {
        FernletScoring.state(for: liveCareScore(goldHearts: goldHearts), isSick: isSick(on: todayKey))
    }

    /// Where the drawn band changes as the gold hearts showing at `date` fade (state map
    /// `companion-emotion#2`, owner's pick 2026-12-01: the feeling reads the band that is drawn): at each
    /// heart's end, the band with one heart fewer. Only the ends that change the band are kept. The same
    /// ends the widget gets (``widgetGoldHeartEnds(at:)``), so none in a decoy.
    ///
    /// - Parameter date: The moment the hearts are counted at.
    /// - Returns: The changes, earliest first.
    func goldHeartBandChanges(at date: Date = Date()) -> [CompanionBandChange] {
        Self.bandChanges(ends: widgetGoldHeartEnds(at: date)) { liveCompanionState(goldHearts: $0) }
    }

    /// Where the band changes as hearts ending at `ends` (earliest first) fade: at each end, the band with
    /// one heart fewer, kept only when it differs from the band before it. Pure, for the tests.
    ///
    /// - Parameters:
    ///   - ends: When each gold heart showing now fades, earliest first.
    ///   - band: The band with a given number of gold hearts showing.
    /// - Returns: The changes, earliest first.
    static func bandChanges(ends: [Date], band: (Int) -> CompanionState) -> [CompanionBandChange] {
        let shown = Array(ends.prefix(GoldHeartRules.maxActive))
        var changes: [CompanionBandChange] = []
        var drawn = band(shown.count)
        for (index, end) in shown.enumerated() {
            let after = band(shown.count - index - 1)
            if after != drawn { changes.append(CompanionBandChange(at: end, state: after)) }
            drawn = after
        }
        return changes
    }
}
