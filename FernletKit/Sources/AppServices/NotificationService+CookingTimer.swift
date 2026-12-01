import Foundation
import os
import UserNotifications
import FernletDomainModel

// MARK: - Cooking step timer cue (in-session, background only)

/// The cooking twin of the guided workout's rest-end cue (state-map `cooking-run#2`, owner pick
/// 2026-12-01): a step timer running out while the phone is locked, or Fernlet is in the background,
/// used to be silent — the in-app expiry signal is a view `Task` that cannot run while suspended, and
/// the Live Activity only shows 0:00. One local notification is kept pending for the running timer's
/// end. Its words name no recipe and no step, like the workout cue names no exercise: "Timer's up".
extension NotificationService {
    /// The notifications log (subsystem `com.fernlet`, category `notifications`) for this file.
    private static let cookingCueLogger = Logger(subsystem: "com.fernlet", category: "notifications")

    /// The fixed request identifier of the cooking timer cue. One identifier, so a restarted or new
    /// step timer REPLACES the pending cue rather than stacking beside it. FROZEN: a renamed id would
    /// orphan a cue the previous build left pending.
    public static let cookingTimerCueID = "fernlet.cookingTimer.ended"

    /// Whether a notification identifier is the cooking timer cue — the delegate's match for "show it
    /// only when the cooking screen, which signals the timer itself, is not on screen".
    public static func isCookingTimerCue(_ identifier: String) -> Bool {
        identifier == cookingTimerCueID
    }

    /// Replaces the pending AND delivered cooking timer cue with one for `fireAt`, or removes it when
    /// `fireAt` is nil or already past.
    ///
    /// In-session only, never a nudge: the app files it only while a cook's step timer runs and
    /// replaces it on every change of the run, so it goes the moment the step moves, the timer is
    /// reset, or the cook ends. It **never prompts** for permission (a no-op unless notifications are
    /// already allowed), and it stays at the default `.active` interruption level, as the workout cue
    /// does (`replaceWorkoutCues(_:soundFileName:addressing:now:)`).
    ///
    /// - Parameters:
    ///   - fireAt: When the step timer ends, or nil to remove the cue.
    ///   - soundFileName: The bundled sound (the quiet chime, or the silent file that still lets the
    ///     system's notification haptic fire), or nil for a silent banner.
    ///   - address: The user's term of address; the body says "when you're ready", which Spanish
    ///     agrees (*lista*).
    ///   - now: The clock, injectable for tests.
    public static func replaceCookingTimerCue(
        endingAt fireAt: Date?, soundFileName: String?, addressing address: TermOfAddress, now: Date = Date()
    ) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [cookingTimerCueID])
        center.removeDeliveredNotifications(withIdentifiers: [cookingTimerCueID])
        guard let fireAt, fireAt > now, await isAuthorized() else { return }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fireAt.timeIntervalSince(now)), repeats: false)
        let request = UNNotificationRequest(
            identifier: cookingTimerCueID,
            content: cookingTimerCueContent(soundFileName: soundFileName, addressing: address),
            trigger: trigger)
        do {
            try await center.add(request)
        } catch {
            // Recovery: none needed — the cue is a convenience for a phone put down on the counter; the
            // Live Activity still counts down and the cooking screen still signals in front.
            cookingCueLogger.notice("notifications.cookingTimerCue.addFailed (best-effort; the Live Activity still counts down): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The content of the cooking timer cue: "Timer's up" and an invitation to move on, never a recipe
    /// or step, and the bundled sound, if any.
    static func cookingTimerCueContent(
        soundFileName: String?, addressing address: TermOfAddress
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "notification.cookingTimer.ended.title",
                               defaultValue: "Timer's up", bundle: .module,
                               comment: "Title of the notification delivered when a cooking step's timer reaches zero while Fernlet is in the background or the phone is locked. Names no recipe.")
        content.body = AddressedCopy.string(
            LocalizedStringResource("notification.cookingTimer.ended.body",
                                    defaultValue: "Your cooking timer is done. Tap Next when you're ready.", bundle: .module,
                                    comment: "Body of the cooking timer notification. Calm, never a hurry: nothing moves on until the person taps Next."),
            addressing: address)
        content.sound = soundFileName.map { UNNotificationSound(named: UNNotificationSoundName(rawValue: $0)) }
        content.interruptionLevel = .active
        content.threadIdentifier = cookingTimerCueID
        return content
    }
}
