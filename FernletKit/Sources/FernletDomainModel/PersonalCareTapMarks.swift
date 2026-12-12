// PersonalCareTapMarks.swift
// FernletDomainModel
//
// A care counter's taps ("meditate 5×") ride the day's completed-care set as marks, one per tap:
// `"<task id>#<token>"`. The token is one of a kind (2026-12-11, owner pick B), so a tap on the phone and
// a tap on the iPad are two marks and the day merge, which keeps every distinct member, adds them up.
// Marks written before then are numbered (`#1`, `#2`, …) and still count: every reader, older builds
// included, counts the marks that start with `"<task id>#"`. The plain task id joins the set once the
// counter reaches its target, so every reader of "done" still works.

import Foundation

extension FernletDay {
    /// The prefix every tap mark of `task` starts with: `"<task id>#"`. FROZEN: older builds count by it.
    public static func careTapPrefix(_ task: PersonalCareTask) -> String { task.id + "#" }

    /// A new one-of-a-kind tap token: twelve characters of a fresh UUID.
    public static func newCareTapToken() -> String { String(UUID().uuidString.prefix(12)) }

    /// The tap marks of `task` in this day, sorted so the same day always gives the same order.
    public func careTapMarks(of task: PersonalCareTask) -> [String] {
        let prefix = Self.careTapPrefix(task)
        return completedPersonalCareTaskIDs.filter { $0.hasPrefix(prefix) }.sorted()
    }

    /// How many times counter `task` was done this day, up to its target: its taps, or the target when its
    /// plain id says it is done. Two devices' taps can add up past the target; they read as the target.
    public func careTapCount(of task: PersonalCareTask) -> Int {
        let taps = careTapMarks(of: task).count
        let done = completedPersonalCareTaskIDs.contains(task.id)
        return min(done ? max(taps, task.targetCount) : taps, task.targetCount)
    }

    /// One more tap of counter `task`, under a mark no other tap has; reaching the target adds its plain id.
    public mutating func addCareTap(_ task: PersonalCareTask, token: String = FernletDay.newCareTapToken()) {
        guard !token.isEmpty else { return }
        completedPersonalCareTaskIDs.insert(Self.careTapPrefix(task) + token)
        if careTapCount(of: task) >= task.targetCount { completedPersonalCareTaskIDs.insert(task.id) }
    }

    /// Sets counter `task` to `count` taps (clamped to 0…its target): adds one-of-a-kind marks, or takes out
    /// the last marks in sorted order, keeping the rest as they are, so another device's taps of the same
    /// day are only taken out when the count has to go below them. Its plain id follows the target.
    public mutating func setCareTapCount(_ task: PersonalCareTask, to count: Int) {
        let clamped = min(max(count, 0), task.targetCount)
        let marks = careTapMarks(of: task)
        // R2: bounded by the target (≤ PersonalCareTask.maxDailyTarget) or the marks the day holds.
        for _ in marks.count..<max(marks.count, clamped) {
            completedPersonalCareTaskIDs.insert(Self.careTapPrefix(task) + Self.newCareTapToken())
        }
        for mark in marks.dropFirst(clamped) { completedPersonalCareTaskIDs.remove(mark) }
        if clamped >= task.targetCount {
            completedPersonalCareTaskIDs.insert(task.id)
        } else {
            completedPersonalCareTaskIDs.remove(task.id)
        }
    }
}
