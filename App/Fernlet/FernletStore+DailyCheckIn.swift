import AppServices
import FernletDomainModel
import FernletFoundation
import Foundation
import UserNotifications

/// The store's half of the daily check-in: reading what has been logged and filing the coming days' messages
/// (``DailyCheckInPlanner``). The pending notifications stay the one record that the check-in is on and at
/// what time (`NotificationService.scheduledDailyCheckIn()`).
extension FernletStore {

    /// Files the check-in at `hour`:`minute` for the next ``DailyCheckInPlanner/windowDays`` days, each day's
    /// words picked from what has been logged and kept from repeating within two weeks, then the weekday
    /// messages up to ``DailyCheckInPlanner/totalDays``.
    ///
    /// A decoy session reads no logs: its check-ins get the general lines only.
    func planDailyCheckIns(hour: Int, minute: Int, now: Date = Date()) async {
        let calendar = Calendar.current
        guard (0..<24).contains(hour), (0..<60).contains(minute),
              let todayFire = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) else { return }
        // Today's check-in is still to come only when its time hasn't passed.
        let firstOffset = todayFire > now ? 0 : 1
        let fireDates = (0..<DailyCheckInPlanner.windowDays).compactMap {
            calendar.date(byAdding: .day, value: firstOffset + $0, to: todayFire)
        }
        let dayKeys = fireDates.map(FernletDate.dayKey(for:))
        let currentTodayKey = FernletDate.dayKey(for: now)

        let signals = duressSessionActive ? DailyCheckInSignals() : dailyCheckInSignals(now: now)
        var futureConditions = signals.conditions
        futureConditions.remove(.loggedToday)
        let history = DailyCheckInPlanner.loadHistory()
        let picks = DailyCheckInPlanner.plan(
            dayKeys: dayKeys,
            conditions: { $0 == currentTodayKey ? signals.conditions : futureConditions },
            history: history,
            lines: DailyCheckInCatalog.lines
        )
        DailyCheckInPlanner.saveHistory(picks, todayKey: currentTodayKey, previous: history)

        var notes = zip(picks, fireDates).map { pick, date in
            NotificationService.DailyCheckInNote(
                dayKey: pick.dayKey,
                fireDate: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date),
                title: pick.line.title,
                body: pick.line.body
            )
        }
        // After the planned days, the weekday messages: nothing new has been logged to choose from, so each
        // weekday keeps its own line. They stay out of the repeat history; the next re-plan replaces them.
        for offset in DailyCheckInPlanner.windowDays..<DailyCheckInPlanner.totalDays {
            guard let date = calendar.date(byAdding: .day, value: firstOffset + offset, to: todayFire) else { continue }
            let words = NotificationService.dailyCheckInContent(variant: calendar.component(.weekday, from: date) - 1)
            notes.append(NotificationService.DailyCheckInNote(
                dayKey: FernletDate.dayKey(for: date),
                fireDate: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date),
                title: words.title,
                body: words.body
            ))
        }
        await NotificationService.scheduleDailyCheckIns(notes)
    }

    /// Re-plans the check-in at its current time when it is on; does nothing when it is off. Called when
    /// Fernlet goes to the background (so the coming days follow today's logs) and on launch (so a check-in
    /// an older build filed as one repeating request starts varying).
    func replanDailyCheckInsIfOn() async {
        guard !duressSessionActive,
              let time = await NotificationService.scheduledDailyCheckIn() else { return }
        await planDailyCheckIns(hour: time.hour, minute: time.minute)
    }

    /// Today's day and the seven before it, read for the check-in.
    func dailyCheckInSignals(now: Date) -> DailyCheckInSignals {
        let calendar = Calendar.current
        let previous = (1...7).compactMap { back -> FernletDay? in
            guard let date = calendar.date(byAdding: .day, value: -back, to: now) else { return nil }
            return loadDay(for: FernletDate.dayKey(for: date))
        }
        return DailyCheckInSignals.read(today: day, previous: previous, hydrationTarget: settings.hydrationTarget)
    }
}
