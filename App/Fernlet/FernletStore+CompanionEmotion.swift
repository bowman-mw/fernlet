import Foundation
import FernletDomainModel
import FernletFoundation
import FernletScoring
// `DerivedSignalRecord` (the mood trend) and `ReceivedHeartRecord` (the heart ledger's rows, FernletSocial's
// since ProximityKit plan step A0.5.10): the app target builds with member-import visibility, so their
// members need their modules named here.
import LocalPersistence
import FernletSocial

/// The companion's emotion, assembled from what the store already holds (owner decision
/// 2026-09-24).
///
/// The store supplies the inputs it owns — today's band, the latest journal tag, the mood trend, the
/// last meal, the water, and the person's cue and bedtime settings. The three app-only signals are
/// the Home companion's to add: the body-signal reading comes from the scene's `StressService`, the
/// pet from Home's own tap, and a friend's heart from the heart ledger. The widget path never reads
/// any of the three — ``widgetEmotionTimeline(defaults:)`` builds from the store-owned inputs alone,
/// so the background refresh touches neither the ledger (a FernletSocial sidecar) nor HealthKit.
/// Nothing here is stored: every value is read fresh and handed to the pure `CompanionEmotionEngine`.
extension FernletStore {

    /// When the gold hearts stop glowing: the latest expiry among the hearts given in person that are
    /// gold right now (12 hours after each arrived, at most two; `GoldHeartRules`), or nil when none
    /// is. The companion feels loved until then (World build: the "loved" window follows the gold
    /// hearts, so a dead-drop heart picked up later no longer starts it).
    ///
    /// The engine asks `now < until`. Hearts never feed `score`; the gold boost lives only in
    /// `liveCareScore` (`FernletStore+GoldHearts.swift`).
    var heartGlowUntil: Date? {
        let inPerson = heartLedger.receivedHearts.filter { $0.deliveredInPerson == true }.map(\.receivedAt)
        return GoldHeartRules.glowEnds(inPerson, at: Date())
    }

    /// Whether today is a gentle day for the companion — tagged hard or tired, or no entry yet and a
    /// mood trend that needs gentleness (`CompanionEmotionInputs.isGentleDay`). The Home companion's
    /// settled pose reads it, so a pet on a hard day soothes rather than cheers.
    var isGentleCompanionDay: Bool {
        CompanionEmotionInputs(state: companionState, latestJournalTag: todayJournals.last?.tag,
                               moodNeedsGentleness: moodNeedsGentleness).isGentleDay
    }

    /// Whether the derived mood trend currently reads "needs gentleness".
    var moodNeedsGentleness: Bool {
        derivedSignals.first { $0.signalName == "moodTrend" }?.value == "needs gentleness"
    }

    /// The engine inputs from the store's own state and the person's companion-feelings settings.
    /// The three app-only signals — the body signal, the pet and the heart — are left nil for the
    /// Home companion to add.
    ///
    /// The band here is the day's own, `companionState`, so these inputs never read the heart ledger; each
    /// caller swaps in the band it DRAWS (state map `companion-emotion#2`, owner's pick 2026-12-01): the Home
    /// companion in ``companionEmotion(at:bodySignal:playfulUntil:appetiteCuesEnabled:sleepWindow:)``, the
    /// widget through ``widgetEmotionTimeline(defaults:band:bandChanges:)``.
    ///
    /// - Parameters:
    ///   - appetiteCuesEnabled: The appetite and thirst cues switch.
    ///   - sleepWindow: The person's night.
    func companionEmotionInputs(appetiteCuesEnabled: Bool, sleepWindow: CompanionSleepWindow) -> CompanionEmotionInputs {
        CompanionEmotionInputs(
            state: companionState,
            latestJournalTag: todayJournals.last?.tag,
            moodNeedsGentleness: moodNeedsGentleness,
            lastMealAt: day.meals.map(\.loggedAt).max(),
            bottleCount: day.bottleCount,
            hydrationTarget: settings.hydrationTarget,
            appetiteCuesEnabled: appetiteCuesEnabled,
            sleepWindow: sleepWindow
        )
    }

    /// The same inputs, with the companion-feelings settings read from `defaults`.
    ///
    /// - Parameter defaults: Where the settings live; injectable for tests.
    func companionEmotionInputs(defaults: UserDefaults = .standard) -> CompanionEmotionInputs {
        companionEmotionInputs(
            appetiteCuesEnabled: CompanionEmotionPreferences.appetiteCuesEnabled(in: defaults),
            sleepWindow: CompanionEmotionPreferences.sleepWindow(in: defaults)
        )
    }

    /// The Home companion's emotion at `now`, with the three app-only signals added (the heart is
    /// read from the ledger here, on the foreground path only), on the band that is drawn:
    /// ``liveCompanionState``, so a friend's gold heart lifting Tired to Okay lifts the feeling's band too
    /// and the companion never wears a feeling its drawn band cannot have (state map `companion-emotion#2`).
    ///
    /// - Parameters:
    ///   - now: The instant to answer for.
    ///   - bodySignal: The opt-in body-signal reading, already gated on the setting; nil when off.
    ///   - playfulUntil: When the playful beat after the last pet ends; nil when there was no pet.
    ///   - appetiteCuesEnabled: The appetite and thirst cues switch, as Home read it.
    ///   - sleepWindow: The person's night, as Home read it.
    func companionEmotion(at now: Date, bodySignal: CompanionBodySignal?, playfulUntil: Date?,
                          appetiteCuesEnabled: Bool, sleepWindow: CompanionSleepWindow) -> CompanionEmotion? {
        var inputs = companionEmotionInputs(appetiteCuesEnabled: appetiteCuesEnabled, sleepWindow: sleepWindow)
        inputs.bodySignal = bodySignal
        inputs.playfulUntil = playfulUntil
        inputs.heartGlowUntil = heartGlowUntil
        inputs.state = liveCompanionState
        return CompanionEmotionEngine.emotion(for: inputs, at: now)
    }

    /// The widget's emotion timeline for the store's own day (`todayKey`), built from the store-owned
    /// inputs made WIDGET-SAFE, so the body-signal, petting and heart emotions can never reach the
    /// app-group file — and the background refresh that calls this reads no heart ledger.
    ///
    /// Anchored on `todayKey` rather than the wall clock: a process that has not rolled its day yet
    /// publishes a snapshot stamped with yesterday's key, and its timeline must describe that same
    /// yesterday — never lend yesterday's feelings to a moment on today's date.
    ///
    /// The snapshot builder hands in the band the widget DRAWS (``widgetBandsByGoldHearts(at:)``) and where it
    /// drops as each gold heart fades (``goldHeartBandChanges(at:)``), so the widget's feeling and its band
    /// word change together with the app closed (state map `companion-emotion#2`), while this function itself
    /// still reads nothing of the ledger.
    ///
    /// - Parameters:
    ///   - defaults: Where the companion-feelings settings live; injectable for tests.
    ///   - band: The band drawn at the day's start; nil keeps the day's own, `companionState`.
    ///   - bandChanges: Where the drawn band changes through the day; empty for none.
    /// - Returns: The moments, each carrying the frozen emotion token.
    func widgetEmotionTimeline(defaults: UserDefaults = .standard, band: CompanionState? = nil,
                               bandChanges: [CompanionBandChange] = []) -> [WidgetSnapshot.EmotionMoment] {
        guard let midnight = FernletDate.date(fromDayKey: todayKey) else { return [] }
        let midday = midnight.addingTimeInterval(12 * 60 * 60)
        var inputs = companionEmotionInputs(defaults: defaults).widgetSafe
        if let band { inputs.state = band }
        return CompanionEmotionEngine.timeline(for: inputs, dayContaining: midday, bandChanges: bandChanges).map {
            WidgetSnapshot.EmotionMoment(at: $0.at, emotionRaw: $0.emotion?.rawValue)
        }
    }
}
