import Foundation
import os
import UserNotifications
import FernletDomainModel

/// Thin wrapper around `UNUserNotificationCenter` for the optional gentle daily check-in reminder.
/// Local notifications only — no remote push — and entirely opt-in.
///
/// A stateless, caseless namespace of async statics covering the app's entire notification surface:
/// authorization (`requestAuthorization()` / `isAuthorized()`), the repeating daily check-in
/// (`scheduleDailyCheckIn(hour:minute:)` / `cancelDailyCheckIn()` / `scheduledDailyCheckIn()`),
/// the best-effort mesh session-message ping (`postSessionMessage(from:)`), and the guided workout's
/// in-session rest-end and hold-end cues for a phone in the background (`replaceWorkoutCues(_:soundFileName:addressing:now:)`).
/// Callers are the app's onboarding permissions screen, `SettingsSheet`, `FernletNotificationDelegate`
/// (which matches ``dailyCheckInID`` to deep-link a tapped check-in, and ``isWorkoutCue(_:)`` to keep a
/// cue quiet while the app is open), the mesh chat surface in `DisposableCameraView`, and the guided
/// runner's `GuidedRunCueDirector`.
///
/// Key invariant: the pending `UNNotificationRequest`s under ``dailyCheckInID`` (one per weekday) ARE the persisted
/// check-in preference — there is deliberately no shadow flag anywhere else, so Settings always
/// reads the schedule back from the notification center. `postSessionMessage(from:)` never prompts
/// for permission and re-sanitizes the sender name defensively before it enters notification
/// content. Everything is fire-and-forget from the caller's point of view, but no failure is
/// silent: every scheduling/authorization error is named in the unified log (subsystem
/// `com.fernlet`, category `notifications`) with the reason it is survivable.
public enum NotificationService {
    /// Public so the app's notification delegate can recognize a tapped daily check-in and
    /// deep-link it (via the pending-open flag consumed by `ContentView`).
    public static let dailyCheckInID = "fernlet.dailyCheckIn"

    /// The check-in is filed as seven weekly requests, one per weekday, so its words change from day to
    /// day (a single repeating request can only ever say one thing). Sunday is 1, as `Calendar` counts.
    public static func dailyCheckInID(weekday: Int) -> String { "\(dailyCheckInID).\(weekday)" }

    /// Every identifier a check-in is pending under: today's seven, and the single one older builds filed.
    static var allDailyCheckInIDs: [String] { [dailyCheckInID] + (1...7).map { dailyCheckInID(weekday: $0) } }

    /// Whether a notification identifier is a daily check-in, from this build or an older one.
    public static func isDailyCheckIn(_ identifier: String) -> Bool {
        identifier == dailyCheckInID || identifier.hasPrefix(dailyCheckInID + ".")
    }

    /// This module's unified-log sink. `AppServices` deliberately declares no `FernletFoundation`
    /// edge (see `Package.swift`), so `os.Logger` — not `FernletAuditLog` — is the audit surface here.
    private static let logger = Logger(subsystem: "com.fernlet", category: "notifications")

    /// Requests local-notification authorization. Returns whether it was granted.
    ///
    /// R7: not `@discardableResult` — the `Bool` IS the grant/deny signal, and every caller
    /// (onboarding, Settings) already branches on it.
    public static func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            // Recovery: report "not granted". The user can still enable notifications in Settings,
            // and every caller treats false as "leave the feature off".
            logger.error("notifications.requestAuthorization.failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Whether notifications are currently authorized (authorized / provisional / ephemeral).
    public static func isAuthorized() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        default: return false
        }
    }

    /// Schedules a single repeating, gentle daily check-in at the given local time.
    ///
    /// R5: `hour`/`minute` are validated at entry — out-of-range components build a trigger that
    /// never fires while the pending request (which IS the persisted preference) still reads as
    /// scheduled. An invalid time leaves any existing schedule untouched.
    /// R7: the `add` error is caught and named; callers re-read ``scheduledDailyCheckIn()`` to show
    /// the truth rather than assuming the write landed.
    public static func scheduleDailyCheckIn(hour: Int = 19, minute: Int = 0) async {
        guard (0..<24).contains(hour), (0..<60).contains(minute) else {
            logger.error("notifications.dailyCheckIn.invalidTime: hour=\(hour, privacy: .public) minute=\(minute, privacy: .public)")
            return
        }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: allDailyCheckInIDs)

        // One weekly request per weekday, each with its own words: same time every day, a different line.
        for weekday in 1...7 {
            var components = DateComponents()
            components.weekday = weekday
            components.hour = hour
            components.minute = minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            let request = UNNotificationRequest(identifier: dailyCheckInID(weekday: weekday),
                                                content: dailyCheckInContent(variant: weekday - 1), trigger: trigger)
            do {
                try await center.add(request)
            } catch {
                // Recovery: a missing weekday shows up as a quiet day; if every add fails nothing is pending,
                // `scheduledDailyCheckIn()` reports nil and the Settings toggle reads back off.
                logger.error("notifications.dailyCheckIn.scheduleFailed: weekday=\(weekday, privacy: .public) \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// One planned check-in: the day and time it arrives, and what it says. The app picks the words from what
    /// has been logged (`DailyCheckInPlanner`), since a local notification's text is fixed when it is filed.
    public struct DailyCheckInNote: Equatable, Sendable {
        /// The `yyyy-MM-dd` day it is for; part of its request identifier.
        public let dayKey: String
        /// Year, month, day, hour and minute it arrives.
        public let fireDate: DateComponents
        public let title: String
        public let body: String

        public init(dayKey: String, fireDate: DateComponents, title: String, body: String) {
            self.dayKey = dayKey
            self.fireDate = fireDate
            self.title = title
            self.body = body
        }
    }

    /// The identifier of a planned check-in for one day.
    public static func dailyCheckInID(dayKey: String) -> String { "\(dailyCheckInID).day.\(dayKey)" }

    /// Replaces every pending check-in with `notes`: one quiet, one-off request per day. The app re-plans
    /// whenever it goes to the background, so the coming days' words follow what was logged most recently.
    /// An empty `notes` turns the check-in off.
    public static func scheduleDailyCheckIns(_ notes: [DailyCheckInNote]) async {
        let center = UNUserNotificationCenter.current()
        await removeAllDailyCheckIns()
        for note in notes {
            let content = UNMutableNotificationContent()
            content.title = note.title
            content.body = note.body
            content.sound = nil
            let trigger = UNCalendarNotificationTrigger(dateMatching: note.fireDate, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: dailyCheckInID(dayKey: note.dayKey),
                                                           content: content, trigger: trigger))
            } catch {
                logger.error("notifications.dailyCheckIn.planFailed: day=\(note.dayKey, privacy: .public) \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Removes every pending check-in, whichever way it was filed (one repeating request, the weekday set,
    /// or planned days).
    static func removeAllDailyCheckIns() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter(isDailyCheckIn)
        center.removePendingNotificationRequests(withIdentifiers: Array(Set(pending + allDailyCheckInIDs)))
    }

    /// How many different check-in messages there are: one for each day of the week.
    public static let dailyCheckInVariantCount = 7

    /// What the daily check-in says, and how it arrives: a quiet banner.
    ///
    /// **No sound** (owner's decision 6, 2026-10-20, "Sounds good"): it is the one recurring thing
    /// Fernlet sends outside a session, so it arrives as a banner on the Lock Screen and in
    /// Notification Center and never rings. `sound` stays nil; `FernletNotificationDelegate` drops the
    /// sound in the foreground too, and ``silenceDailyCheckInIfNeeded()`` re-files a check-in an older
    /// build scheduled with the default sound.
    ///
    /// - Parameter variant: Which of the ``dailyCheckInVariantCount`` messages (wrapped into range); 0 is the
    ///   original line.
    public static func dailyCheckInContent(variant: Int = 0) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        // T2-19: the daily check-in is delivered to Announce Notifications and to a Braille
        // display as well as to the Lock Screen, and it is the one sentence of Fernlet many users
        // hear each day. `bundle: .module` because this is an SPM module — without it the lookup
        // goes to Bundle.main, misses this module's catalog, and speaks English forever.
        let words = dailyCheckInWords(variant: ((variant % dailyCheckInVariantCount) + dailyCheckInVariantCount) % dailyCheckInVariantCount)
        content.title = words.title
        content.body = words.body
        content.sound = nil
        return content
    }

    /// The check-in's title and body for one variant. Every line is an invitation that holds however the
    /// day went: never a streak, a count of missed days, or a nag.
    private static func dailyCheckInWords(variant: Int) -> (title: String, body: String) {
        switch variant {
        case 1:
            return (String(localized: "notification.dailyCheckIn.title.2", defaultValue: "How's today feeling?", bundle: .module,
                           comment: "Title of the once-a-day reminder notification (one of seven, a different one each weekday). An invitation, never a streak warning or a nag."),
                    String(localized: "notification.dailyCheckIn.body.2",
                           defaultValue: "A word, a meal, a glass of water — whatever you log is enough.", bundle: .module,
                           comment: "Body of the once-a-day reminder notification (one of seven). Unconditional: anything counts."))
        case 2:
            return (String(localized: "notification.dailyCheckIn.title.3", defaultValue: "Your companion's waving", bundle: .module,
                           comment: "Title of the once-a-day reminder notification (one of seven): the person's pixel companion says hello. Never guilt."),
                    String(localized: "notification.dailyCheckIn.body.3",
                           defaultValue: "Come say hello when you have a minute. No catching up needed.", bundle: .module,
                           comment: "Body of the once-a-day reminder notification (one of seven). Explicitly no catching up on missed days."))
        case 3:
            return (String(localized: "notification.dailyCheckIn.title.4", defaultValue: "A small pause", bundle: .module,
                           comment: "Title of the once-a-day reminder notification (one of seven). Calm, an invitation."),
                    String(localized: "notification.dailyCheckIn.body.4",
                           defaultValue: "Take a breath. If you'd like, jot down one thing from today.", bundle: .module,
                           comment: "Body of the once-a-day reminder notification (one of seven). Optional, never an instruction."))
        case 4:
            return (String(localized: "notification.dailyCheckIn.title.5", defaultValue: "Still here for you", bundle: .module,
                           comment: "Title of the once-a-day reminder notification (one of seven). Warm, never a nag."),
                    String(localized: "notification.dailyCheckIn.body.5",
                           defaultValue: "Busy day or quiet one, a tiny check-in is plenty.", bundle: .module,
                           comment: "Body of the once-a-day reminder notification (one of seven). Unconditional."))
        case 5:
            return (String(localized: "notification.dailyCheckIn.title.6", defaultValue: "Room for a note?", bundle: .module,
                           comment: "Title of the once-a-day reminder notification (one of seven). A gentle question."),
                    String(localized: "notification.dailyCheckIn.body.6",
                           defaultValue: "One line about today is a lovely thing to look back on.", bundle: .module,
                           comment: "Body of the once-a-day reminder notification (one of seven). Warm, no pressure."))
        case 6:
            return (String(localized: "notification.dailyCheckIn.title.7", defaultValue: "Little things count", bundle: .module,
                           comment: "Title of the once-a-day reminder notification (one of seven). Encouraging, never a streak."),
                    String(localized: "notification.dailyCheckIn.body.7",
                           defaultValue: "Water, rest, a kind moment — any of them is worth a tap.", bundle: .module,
                           comment: "Body of the once-a-day reminder notification (one of seven). Anything counts."))
        default:
            return (String(localized: "notification.dailyCheckIn.title",
                           defaultValue: "A gentle check-in", bundle: .module,
                           comment: "Title of the once-a-day reminder notification. An invitation, never a streak warning or a nag."),
                    String(localized: "notification.dailyCheckIn.body",
                           defaultValue: "However today went, a small note of care still counts.",
                           bundle: .module,
                           comment: "Body of the once-a-day reminder notification. Must stay unconditional — care counts regardless of how the day went."))
        }
    }

    /// Re-files a check-in an older build left pending, at the same time: one scheduled before decision 6
    /// that still rings, or the single repeating request every build before the weekday messages filed (so
    /// an existing check-in starts varying its words without the person touching Settings).
    ///
    /// Called once per launch. A check-in that is already quiet and weekly, or none at all, is left exactly
    /// as it is — this never schedules a check-in nobody asked for.
    public static func silenceDailyCheckInIfNeeded() async {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        guard let request = requests.first(where: { isDailyCheckIn($0.identifier) }),
              request.content.sound != nil || request.identifier == dailyCheckInID,
              let trigger = request.trigger as? UNCalendarNotificationTrigger,
              let hour = trigger.dateComponents.hour,
              let minute = trigger.dateComponents.minute else { return }
        logger.notice("notifications.dailyCheckIn.silenced: re-filed without sound")
        await scheduleDailyCheckIn(hour: hour, minute: minute)
    }

    /// Cancels the daily check-in reminder. Public so the Settings toggle can turn it off
    /// (previously internal with zero callers — onboarding could only ever turn it on).
    public static func cancelDailyCheckIn() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: allDailyCheckInIDs)
        Task { await removeAllDailyCheckIns() }  // the planned days, whose identifiers carry their dates
    }

    /// Identifier for the best-effort "new session message" local notification (TF b19 item 6).
    /// A single fixed id so successive messages COALESCE into one pending notification rather than
    /// stacking — the badge/haptic is the reliable in-app signal; this only fires the rare times a
    /// message lands while the app is backgrounded mid-session (the mesh radio usually suspends in
    /// the background — MultipeerConnectivity did, the QUIC radio does — so this is genuinely
    /// best-effort).
    public static let sessionMessageID = "fernlet.sessionMessage"

    /// Best-effort local notification that a session message arrived while the app was NOT active
    /// (TF b19 item 6). No-op unless notifications are already authorized (never prompts here — the
    /// permission flow lives in onboarding/Settings). The `senderName` is defensively re-sanitized
    /// (control/zero-width/bidi scalars out, length-capped) before it enters notification content,
    /// even though the caller already hands over a sanitized transcript name.
    public static func postSessionMessage(from senderName: String) async {
        guard await isAuthorized() else { return }
        var name = ItemNameModeration.sanitizedName(senderName)
        if name.isEmpty {
            name = String(localized: "notification.sessionMessage.unknownSender",
                          defaultValue: "a friend", bundle: .module,
                          comment: "Stands in for a session peer whose name sanitized away to nothing. Reads inside the sentence 'New message from …', so it is lower-case.")
        }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "notification.sessionMessage.title",
                               defaultValue: "New message from \(name)", bundle: .module,
                               comment: "Title of the notification for a mesh session message that arrived while the app was backgrounded. The argument is the sender's sanitized display name.")
        content.body = String(localized: "notification.sessionMessage.body",
                              defaultValue: "Open Fernlet to reply — hangout messages disappear when the hangout ends.",
                              bundle: .module,
                              comment: "Body of the session-message notification. The disappearance is the important half: session chat is not stored anywhere after the session.")
        content.sound = .default
        // nil trigger → deliver as soon as possible; the fixed id coalesces rapid arrivals.
        let request = UNNotificationRequest(identifier: sessionMessageID, content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            // Recovery: none needed — the in-app badge/haptic is the reliable signal for a session
            // message; this ping only covers the rare backgrounded arrival. Logged so a SYSTEMATIC
            // failure (a malformed request) is still visible.
            logger.notice("notifications.sessionMessage.postFailed (best-effort; in-app badge is the reliable signal): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The currently scheduled daily check-in time, or `nil` when none is pending. The pending
    /// notification request IS the persistence for this preference (it survives relaunches), so
    /// Settings reads the truth from here instead of keeping a shadow flag that could drift —
    /// this also stays consistent with the check-in that onboarding may have scheduled.
    public static func scheduledDailyCheckIn() async -> (hour: Int, minute: Int)? {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        guard let request = requests.first(where: { isDailyCheckIn($0.identifier) }),
              let trigger = request.trigger as? UNCalendarNotificationTrigger else { return nil }
        return (trigger.dateComponents.hour ?? 19, trigger.dateComponents.minute ?? 0)
    }
}

// MARK: - Guided workout cues (in-session, background only)

extension NotificationService {
    /// What a background workout cue says has ended. The raw value is FROZEN — it is the tail of the
    /// pending request's identifier, so a renamed case would orphan a cue scheduled by the previous build.
    public enum WorkoutCueKind: String, CaseIterable, Sendable {
        /// A rest's countdown reached zero.
        case restEnded
        /// A timed hold ran out.
        case holdEnded
        /// A timed cardio segment ran out (an interval's hard or easy part, a steady stretch of cardio).
        case segmentEnded
    }

    /// One in-session cue for a phone in the background: what ends, and when.
    ///
    /// Built by the app from the live guided run; carries no exercise name or other content, so the
    /// notification says only that a timer ran out.
    public struct WorkoutCue: Equatable, Sendable {
        /// What ends.
        public let kind: WorkoutCueKind
        /// When it ends.
        public let fireAt: Date

        /// Creates a cue.
        public init(kind: WorkoutCueKind, fireAt: Date) {
            self.kind = kind
            self.fireAt = fireAt
        }
    }

    /// The identifier prefix every workout cue request shares — the delegate's match for "keep this
    /// quiet while the app is open, the in-app cue already played".
    public static let workoutCueIDPrefix = "fernlet.workoutCue."

    /// The fixed request identifier for one kind of cue. One per kind, so a new rest's cue REPLACES the
    /// previous one rather than stacking beside it.
    public static func workoutCueID(for kind: WorkoutCueKind) -> String {
        workoutCueIDPrefix + kind.rawValue
    }

    /// Whether a notification identifier is one of the guided workout's cues.
    public static func isWorkoutCue(_ identifier: String) -> Bool {
        identifier.hasPrefix(workoutCueIDPrefix)
    }

    /// Replaces every pending AND delivered workout cue with `cues`, so the Lock Screen only ever
    /// holds the cue for the rest or hold that is running now.
    ///
    /// An in-session cue, never a nudge: it is scheduled only while a guided run is live, for the
    /// moment its current timer ends, and the app replaces it on every move of the run (an empty
    /// `cues` cancels everything when the run ends). It **never prompts** for permission — like
    /// ``postSessionMessage(from:)`` it is a no-op unless notifications are already allowed — and it
    /// stays at the default `.active` interruption level: breaking through a Focus as Time Sensitive
    /// would need the Time Sensitive Notifications entitlement, an owner decision not taken.
    ///
    /// - Parameters:
    ///   - cues: The cues to schedule; any whose time has passed is skipped.
    ///   - soundFileName: The bundled sound the cue plays (a quiet chime, or a silent file that still
    ///     lets the system's notification haptic fire), or nil for a silent banner.
    ///   - address: The user's term of address (the effective profile's `BiologicalSex.termOfAddress`),
    ///     which the rest-ended and segment-ended bodies agree with: "when you're ready" is gendered
    ///     in Spanish (*lista*). The body is fixed when the cue is scheduled.
    ///   - now: The clock, injectable for tests.
    public static func replaceWorkoutCues(
        _ cues: [WorkoutCue], soundFileName: String?, addressing address: TermOfAddress, now: Date = Date()
    ) async {
        let center = UNUserNotificationCenter.current()
        let identifiers = WorkoutCueKind.allCases.map { workoutCueID(for: $0) }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
        // Bounded: at most one cue per kind is ever live (a run is resting OR holding).
        let upcoming = Array(cues.filter { $0.fireAt > now }.prefix(WorkoutCueKind.allCases.count))
        guard !upcoming.isEmpty, await isAuthorized() else { return }
        for cue in upcoming {
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, cue.fireAt.timeIntervalSince(now)), repeats: false)
            let request = UNNotificationRequest(
                identifier: workoutCueID(for: cue.kind),
                content: workoutCueContent(for: cue.kind, soundFileName: soundFileName, addressing: address),
                trigger: trigger)
            do {
                try await center.add(request)
            } catch {
                // Recovery: none needed — the cue is a convenience for a phone in a pocket; the Live
                // Activity's countdown still shows the time. Logged so a systematic failure is visible.
                logger.notice("notifications.workoutCue.addFailed (best-effort; the Live Activity still counts down): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// The rest-ended cue's title and body, resolved for `address` — the same two lines the notification
    /// carries, for the workout card's own alert at a rest's end (roadmap N118), so the banner and the
    /// card never say different things.
    public static func restEndedWords(addressing address: TermOfAddress) -> (title: String, body: String) {
        let content = workoutCueContent(for: .restEnded, soundFileName: nil, addressing: address)
        return (content.title, content.body)
    }

    /// The content of one workout cue: a short title and body naming the timer that ended — never an
    /// exercise, a weight or anything else from the person's log — and the bundled sound, if any.
    ///
    /// The rest-ended and segment-ended bodies describe the user ("when you're ready"), so they
    /// resolve through `AddressedCopy` for `address`; the titles and the hold-ended body do not.
    static func workoutCueContent(
        for kind: WorkoutCueKind, soundFileName: String?, addressing address: TermOfAddress
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        switch kind {
        case .restEnded:
            content.title = String(localized: "notification.workoutCue.restEnded.title",
                                   defaultValue: "Rest's over", bundle: .module,
                                   comment: "Title of the in-session cue delivered when a guided workout's rest timer reaches zero while Fernlet is in the background. Gentle: the rest waits for the person; this only says the timer ran out.")
            content.body = AddressedCopy.string(
                LocalizedStringResource("notification.workoutCue.restEnded.body",
                                        defaultValue: "Start your next set when you're ready.", bundle: .module,
                                        comment: "Body of the rest-ended workout cue. An invitation, never a command or a hurry."),
                addressing: address)
        case .holdEnded:
            content.title = String(localized: "notification.workoutCue.holdEnded.title",
                                   defaultValue: "Hold's done", bundle: .module,
                                   comment: "Title of the in-session cue delivered when a timed hold (a stretch, a plank, a carry) runs out while Fernlet is in the background.")
            content.body = String(localized: "notification.workoutCue.holdEnded.body",
                                  defaultValue: "Ease out of it. The next step is ready when you are.", bundle: .module,
                                  comment: "Body of the hold-ended workout cue. Calm wording; the run moves on when the person opens Fernlet.")
        case .segmentEnded:
            content.title = String(localized: "notification.workoutCue.segmentEnded.title",
                                   defaultValue: "Time's up on this part", bundle: .module,
                                   comment: "Title of the in-session cue delivered when one timed part of a guided cardio session (an interval's hard or easy part, or a steady stretch of cardio) runs out while Fernlet is in the background.")
            content.body = AddressedCopy.string(
                LocalizedStringResource("notification.workoutCue.segmentEnded.body",
                                        defaultValue: "Change your pace when you're ready. The next part starts when you open Fernlet.", bundle: .module,
                                        comment: "Body of the cardio segment-ended workout cue. Calm, never a hurry; the guided run waits on that part until the person opens Fernlet."),
                addressing: address)
        }
        content.sound = soundFileName.map { UNNotificationSound(named: UNNotificationSoundName(rawValue: $0)) }
        content.interruptionLevel = .active
        content.threadIdentifier = workoutCueIDPrefix + "thread"
        return content
    }
}
