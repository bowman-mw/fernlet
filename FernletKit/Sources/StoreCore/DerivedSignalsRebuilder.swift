import FernletDomainModel
import LocalPersistence
/// Stateless recompute of the derived-signal set from the trailing window of raw day history.
///
/// A pure, nonisolated struct and the sole caller of `DerivedSignalFactory.makeSignals`: it orders
/// the day map by key (day keys are zero-padded `yyyy-MM-dd`, so lexicographic order is
/// chronological), trims to the trailing `FernletLimits.signalWindowDays` window, and hands the
/// slice to the factory. Derived signals are Tier-2 data — always reproducible from raw days with
/// no AI involvement — so this type persists nothing: ``DerivedSignalsService`` decides when a
/// rebuild runs, and `LocalFernletDatabase` owns where the records land.
public struct DerivedSignalsRebuilder {
    /// Recomputes the full signal set from the trailing window of `allDays`.
    ///
    /// - Parameters:
    ///   - allDays: The complete day history, keyed by `yyyy-MM-dd` day key.
    ///   - todayKey: The day key the factory treats as "today" for its recency math.
    ///   - windowDays: How many trailing days feed the factory.
    ///   - isSickToday: Whether today is marked unwell — forwarded to the factory, where it forces
    ///     readiness to `"needs rest"` (spec §6a). Defaults to `false`; ``DerivedSignalsService``,
    ///     the production caller, always passes it.
    /// - Returns: The factory's freshly built `DerivedSignalRecord` set.
    public static func rebuild(
        allDays: [String: FernletDay],
        todayKey: String,
        windowDays: Int = FernletLimits.signalWindowDays,
        isSickToday: Bool = false
    ) -> [DerivedSignalRecord] {
        DerivedSignalFactory.makeSignals(
            from: trailingWindow(of: allDays, windowDays: windowDays), todayKey: todayKey, isSickToday: isSickToday
        )
    }

    /// Recomputes the signal set and each signal's day progress from ONE trim of `allDays`, so
    /// Trends' gathering card counts exactly the days the signals read.
    ///
    /// - Parameters: As ``rebuild(allDays:todayKey:windowDays:isSickToday:)``.
    /// - Returns: The factory's signal records (empty for an empty history) and the seven
    ///   ``SignalDayProgress`` rows (``DerivedSignalFactory/dayProgress(from:)``, all at 0 for an
    ///   empty history).
    public static func rebuildWithDayProgress(
        allDays: [String: FernletDay],
        todayKey: String,
        windowDays: Int = FernletLimits.signalWindowDays,
        isSickToday: Bool = false
    ) -> (signals: [DerivedSignalRecord], dayProgress: [SignalDayProgress]) {
        let recent = trailingWindow(of: allDays, windowDays: windowDays)
        let signals = DerivedSignalFactory.makeSignals(from: recent, todayKey: todayKey, isSickToday: isSickToday)
        return (signals, DerivedSignalFactory.dayProgress(from: recent))
    }

    /// The trailing `windowDays` days of `allDays`, oldest first (day keys are zero-padded
    /// `yyyy-MM-dd`, so key order is date order).
    private static func trailingWindow(of allDays: [String: FernletDay], windowDays: Int) -> [(String, FernletDay)] {
        let orderedDays = allDays.sorted { first, second in first.key < second.key }
        return orderedDays.suffix(max(windowDays, 0)).map { ($0.key, $0.value) }
    }
}
