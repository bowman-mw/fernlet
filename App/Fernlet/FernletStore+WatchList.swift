import FernletDomainModel
import FernletFoundation
import FernletScoring
import Foundation

/// The list for the watch's faces, cards and Today page (watch plan step 11, pick A), and what it is made of.
///
/// - **What it holds** is ``WatchList``'s fields and nothing else.
/// - **When it goes**: whenever the widgets' snapshot is published, the workout on offer changes, the watch comes near or a
///   decoy ends, and then only when it says something new. It travels beside the context, which goes again byte for byte, so
///   nothing else on the line changes with it (``WatchPhoneLink/sendList(_:)``).
/// - **In a decoy** it still goes (owner, 2026-12-21), read from the snapshot the Home Screen widgets draw from: the
///   companion's name, look and state and the water they show there. The two things no widget shows, the rest day and the
///   minutes of the next workout, stay as last said that day, so nothing on the wrist changes as a decoy opens. The bedtime
///   and the form of address are settings, the same on both sides.
extension FernletStore {
    /// Sends the watch the list as it is now, unless it has it. `snapshot` is the one the widgets were just given.
    func sendListToWatch(showing snapshot: WidgetSnapshot? = nil) {
        guard !deleteAllInProgress, !watchLink.holdsList, watchLink.isOn else { return }
        watchLink.sendList(listForWatch(showing: snapshot))
    }

    /// The list as it is now.
    func listForWatch(showing snapshot: WidgetSnapshot? = nil, defaults: UserDefaults = .standard) -> WatchList {
        let shown = snapshot ?? (duressSessionActive ? widgetSnapshotMirror?.currentSnapshot() : nil) ?? currentWidgetSnapshot()
        if !duressSessionActive { watchLink.restDay = .init(dayKey: todayKey, isRestDay: isRestingForWatch) }
        let night = CompanionEmotionPreferences.sleepWindow(in: defaults), rest = watchLink.restDay
        return WatchList(
            dayKey: shown.dateKey, name: shown.companionName, look: shown.companionLook.map(WatchSproutLook.init),
            state: shown.companionStateRaw, bottles: shown.bottleCount, target: shown.hydrationTarget,
            isRestDay: rest?.dayKey == shown.dateKey ? rest?.isRestDay : nil, nextMinutes: watchLink.nextMinutes,
            bedtimeMinute: night.bedtimeMinute, wakeMinute: night.wakeMinute,
            address: GuidedRunCuePlan.addressToken(for: effectiveUserProfile.sex.termOfAddress))
    }

    /// The decoy ended: the watch hears from this iPhone again, which is what makes it send the feelings and breathing
    /// sessions that waited there (``takeLoggedFromWatch(_:)``).
    func watchDecoyMayHaveEnded() {
        guard !duressSessionActive, watchLink.isOn else { return }
        offerTodaysPlanToWatch()
        watchLink.sendContext()
        sendListToWatch()
    }
}
