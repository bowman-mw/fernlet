import FernletDomainModel
import Foundation
import Observation

/// Counts a lift's tempo during a set (roadmap N15, the owner's picks of 2026-12-22): it follows the run, says where the
/// count stands, and asks for each tap on the wrist by the ``LiftTempoClock``.
///
/// The count says where a rep at this tempo would be. It never touches the run: what is logged stays the reps the person
/// set. In memory alone, so a set taken up again after a relaunch begins with its first rep.
///
/// Compiled into the iPhone app too, whose tests run it with a time of their own.
@Observable
final class WatchTempoCounter {
    /// The set being counted.
    struct Place: Hashable {
        let step: UUID
        let set: Int
    }

    /// The count under way.
    struct Count: Hashable {
        let place: Place
        let tempo: LiftTempo
        let style: LiftTempoStyle
        /// The same count with another number of reps goes on where it is.
        fileprivate(set) var clock: LiftTempoClock
        let startedAt: Date

        /// The whole seconds since it began. A hair early counts as on time.
        func second(at date: Date) -> Int { max(0, Int((date.timeIntervalSince(startedAt) + 0.05).rounded(.down))) }

        func moment(at date: Date) -> LiftTempoClock.Moment { clock.moment(at: second(at: date)) }
    }

    /// The count to show, or nil when there is none.
    private(set) var count: Count?
    @ObservationIgnored var onTap: ((LiftTempoClock.Tap) -> Void)?
    /// The rep a pause interrupted, and its set.
    @ObservationIgnored private var interrupted: (place: Place, rep: Int)?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let wait: (Date) async throws -> Void
    @ObservationIgnored private var tapping: Task<Void, Never>?
    /// The longest a set is counted, in seconds. A set left open for an hour was forgotten.
    static let longest = 3_600
    /// A tap this late says nothing about the rep, so it is left out.
    private static let latest = 0.4

    init(now: @escaping () -> Date = { Date() },
         wait: @escaping (Date) async throws -> Void = { try await Task.sleep(for: .seconds(max(0, $0.timeIntervalSinceNow))) }) {
        self.now = now
        self.wait = wait
    }

    /// The taps end with the counter (the memory wall's ML1).
    isolated deinit { tapping?.cancel() }

    /// Has the count follow `run`: it begins with each set of a lift with a tempo, stops with the set, and after a pause
    /// takes the same rep up again. `isOn` is the person's "Stop tempo" and "Use tempo".
    func follow(_ run: GuidedWorkoutRunState?, isOn: Bool) {
        // A drop is done to failure, at the person's own pace.
        guard isOn, let run, run.isWorking, !run.isDone, run.drop == nil, let exercise = run.currentExercise,
              let (tempo, style) = exercise.countedTempo else { return stop(forgetting: true) }
        let place = Place(step: exercise.id, set: run.currentSet)
        guard !run.isPaused else {
            if let count, count.place == place { interrupted = (place, count.clock.rep(at: count.second(at: now()))) }
            return stop(forgetting: interrupted?.place != place)
        }
        let reps = run.repsOfCurrentSet ?? Int(exercise.reps)
        if let count, count.place == place {
            guard count.clock.plannedReps != reps else { return }
            self.count?.clock = LiftTempoClock(tempo: tempo, style: style, plannedReps: reps, firstRep: count.clock.firstRep)
            return
        }
        let first = interrupted?.place == place ? interrupted?.rep ?? 1 : 1
        begin(Count(place: place, tempo: tempo, style: style,
                    clock: LiftTempoClock(tempo: tempo, style: style, plannedReps: reps, firstRep: first),
                    // Inside a superset, once the switch to this lift is over.
                    startedAt: run.switchEnd(at: now()) ?? now()))
    }

    /// Begins the set's count again, with its five seconds: the person needed longer.
    func restart() {
        guard let count else { return }
        let clock = LiftTempoClock(tempo: count.tempo, style: count.style, plannedReps: count.clock.plannedReps)
        begin(Count(place: count.place, tempo: count.tempo, style: count.style, clock: clock, startedAt: now()))
    }

    private func stop(forgetting: Bool) {
        if forgetting { interrupted = nil }
        tapping?.cancel()
        tapping = nil
        if count != nil { count = nil }
    }

    private func begin(_ next: Count) {
        interrupted = nil
        tapping?.cancel()
        count = next
        tapping = Task { [weak self, wait] in
            for second in 0..<Self.longest {
                let due = next.startedAt.addingTimeInterval(Double(second))
                do { try await wait(due) } catch { return }
                guard !Task.isCancelled, self?.tap(second, due: due, of: next) == true else { return }
            }
            self?.stop(forgetting: true)
        }
    }

    /// Gives the tap of `second`, if the count begun as `begun` is still the one under way. False once it is not.
    private func tap(_ second: Int, due: Date, of begun: Count) -> Bool {
        guard let count, count.place == begun.place, count.startedAt == begun.startedAt else { return false }
        if now().timeIntervalSince(due) <= Self.latest, let tap = count.clock.tap(at: second) { onTap?(tap) }
        return true
    }
}

extension GuidedWorkoutRunState.Exercise {
    /// The tempo the watch counts on this step: a lift's own warm-up and working sets, never a strength check, a max
    /// attempt, a hold or a cardio part.
    var countedTempo: (tempo: LiftTempo, style: LiftTempoStyle)? {
        guard holdSeconds == nil, segment == nil, sets >= 1,
              tracking?.calibrationRaw == nil || isRampSet,
              let tempo, let read = LiftTempo(text: tempo.text) else { return nil }
        return (read, tempo.style)
    }
}

extension GuidedWorkoutRunState.Tempo {
    /// The tempo as a run carries it.
    init(_ tempo: LiftTempo, style: LiftTempoStyle) {
        self.init(text: tempo.text, startRaw: style.start.rawValue, wordsRaw: style.words.rawValue)
    }

    /// How the lift goes; a token a newer build wrote reads as an unknown lift's.
    var style: LiftTempoStyle {
        LiftTempoStyle(start: LiftTempoStyle.Start(rawValue: startRaw) ?? LiftTempoStyle.unknown.start,
                       words: LiftTempoStyle.Words(rawValue: wordsRaw) ?? LiftTempoStyle.unknown.words)
    }
}
