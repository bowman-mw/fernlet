import SwiftUI
import FernletDomainModel
import FernletUI

/// The suggested pool swim as a card to read at the pool (owner's picks 2026-12-11): which pool it is
/// written for, its four lines — warm-up, drills, main set, cool-down — as swimmers read sets, the total
/// distance with an estimate of the time, one gentle line, and "Log this swim".
///
/// No runner and no timers: the phone stays in the bag. The swim itself is ``PoolSwimWorkout``, built
/// by ``PoolSwimPlanner`` from today's plan line; this view only draws it. Once the swim is logged the
/// button gives way to a plain "Logged" line, so it is never logged twice from here.
struct PoolSwimCard: View {
    /// The session's name, drawn as the card's title.
    let title: Text
    /// The swim to draw.
    let swim: PoolSwimWorkout
    /// Whether today's log already holds this swim.
    let isLogged: Bool
    /// Opens the activity log prefilled with this swim.
    let onLog: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            title
                .font(look == nil ? .fernlet(.headerMedium) : FernletFramedFont.cardTitle)
                .foregroundStyle(look?.text ?? Color.bark)
            Text(verbatim: PoolSwimCopy.poolLine(swim.poolLength))
                .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.body)
                .foregroundStyle(look?.dim ?? Color.slate)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(swim.sets.enumerated()), id: \.offset) { _, set in
                    setRow(set)
                }
            }
            Text(verbatim: PoolSwimCopy.total(swim))
                .font(look == nil ? .fernlet(.label) : MoveFont.rowTitle)
                .foregroundStyle(look?.text ?? Color.bark)
                .accessibilityIdentifier("workout.poolSwim.total")
            Text(verbatim: PoolSwimCopy.gentleLine)
                .font(.fernlet(.bubble))
                .foregroundStyle(look?.dim ?? Color.slate)
                .fernletWrappingText()
            logAction
        }
    }

    /// One line: the part's name over its set, read as one element ("Main set, 6 × 100 free, …").
    private func setRow(_ set: PoolSwimSet) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: PoolSwimCopy.partName(set.part))
                .font(look == nil ? .fernlet(.labelSmall) : MoveFont.rowDetail)
                .foregroundStyle(look?.dim ?? Color.slate)
            Text(verbatim: PoolSwimCopy.detail(set, intensity: swim.intensity))
                .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                .foregroundStyle(look?.text ?? Color.bark)
                .fernletWrappingText()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("workout.poolSwim.\(set.part.rawValue)")
    }

    /// "Log this swim" while it is still to log; "Logged" after.
    @ViewBuilder private var logAction: some View {
        if isLogged {
            Text("Logged", comment: "Pool swim card: shown in place of 'Log this swim' once the swim is in today's log")
                .font(.fernlet(.label))
                .foregroundStyle(look?.dim ?? Color.slate)
        } else {
            Button(action: onLog) {
                Text("Log this swim", comment: "Pool swim card: opens the activity log filled in with this swim's distance and time, to edit and save")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary))
            .accessibilityIdentifier("workout.poolSwim.log")
        }
    }
}

/// What "Log this swim" fills the activity log with: a Pool Swim of the swim's estimated minutes and
/// its whole distance, under the plan session's own name, so a logged pool day moves the rotation on
/// and a pool swim picked off the plan keeps it waiting (``Workout/offPlan``).
///
/// The Distance field shows the distance in the device's units (miles or kilometres, as the log always
/// has), and while that text is left as filled in, the row stores the exact distance — `distanceMiles`
/// converted from the pool's yards or metres — rather than the rounded text read back.
struct PoolSwimLogPrefill: Identifiable {
    /// The plan session this swim came from, marked done when the log is saved.
    let sessionID: UUID
    /// The row the log is shaped like: the session's own name, Pool Swim, and the off-plan mark.
    let template: Workout
    /// The estimated minutes, filled in as the duration.
    let minutes: Int
    /// The exact distance, in miles.
    let distanceMiles: Double
    /// The Distance field's text for ``distanceMiles`` in the device's units, two decimals at most.
    let distanceText: String

    var id: UUID { sessionID }

    /// The prefill for `swim`, from plan session `session`, logged at `intensity`.
    init(session: WorkoutProgram.SessionSuggestion, swim: PoolSwimWorkout, intensity: WorkoutIntensity) {
        sessionID = session.id
        template = session.workout(intensity: intensity, loggedFromGuidedSession: true)
        minutes = swim.estimatedMinutes
        distanceMiles = swim.distanceMiles
        distanceText = Self.entryText(miles: swim.distanceMiles, imperial: nil)
    }

    /// `miles` as the Distance field shows it: miles or kilometres for the device (or `imperial`),
    /// with at most two decimals, in the device's own number format.
    static func entryText(miles: Double, imperial: Bool?, locale: Locale = .current) -> String {
        let shown = (imperial ?? WorkoutMeasurementEntry.usesImperial) ? miles : miles * WorkoutMeasurementEntry.kilometersPerMile
        return shown.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(locale))
    }

    /// Whether a save is still this swim's: the activity is still Pool Swim and the sheet still holds
    /// this prefill (not one "Log it again" put in its place). Otherwise the save is an ordinary log.
    func applies(activityType: WorkoutActivityType?, prefilledFrom: Workout?) -> Bool {
        activityType == .swimmingPool && prefilledFrom == template
    }

    /// The saved row marked as this swim's: tagged as a plan session's log (so today's plan counts it
    /// done after a relaunch too), off the plan when the swim was, and holding the exact distance while
    /// the Distance field still reads `typedDistance` as filled in.
    func apply(to workout: inout Workout, typedDistance: String) {
        workout.loggedFromGuidedSession = true
        workout.offPlan = template.offPlan
        if typedDistance == distanceText { workout.distanceMiles = distanceMiles }
    }
}

extension FernletStore {
    /// The pool swim card for a planned session, or nil when it is not a pool swim: its minutes from
    /// the plan line, Workout setup's pool length, the plan's intensity and today's date.
    func poolSwim(for session: WorkoutProgram.SessionSuggestion) -> PoolSwimWorkout? {
        guard let minutes = PoolSwimPlanner.minutes(in: session) else { return nil }
        return PoolSwimPlanner.workout(minutes: minutes, poolLength: settings.workoutPoolLength,
                                       intensity: poolSwimIntensity, dayKey: todayKey)
    }

    /// The effort a pool swim card is built for and its log is filed at: today's plan's intensity, or
    /// steady without one. One source, so the card and the log agree.
    var poolSwimIntensity: WorkoutIntensity { committedGuidedIntensity ?? .moderate }

    /// Saves Workout setup's pool length (`FernletSettings.workoutPoolLength`). Writes only on a
    /// change; synced like the rest of the workout settings.
    func setWorkoutPoolLength(_ length: PoolLength) {
        guard settings.workoutPoolLength != length else { return }
        settings.workoutPoolLength = length
    }
}

/// Workout setup's "Pool length" — 25 yd, 25 m or 50 m — as a chip row like Session length, for the
/// pool swims Fernlet suggests. Shown to everyone, since anyone may pick a pool swim on the Suggest
/// sheet; a person who never swims can leave it on 25 yd.
struct PoolLengthField: View {
    @Binding var length: PoolLength

    var body: some View {
        SheetField("Pool length") {
            VStack(alignment: .leading, spacing: 8) {
                FlowLayout(spacing: 8) {
                    ForEach(PoolLength.allCases) { option in
                        Button(option.displayName) { FernletFeedback.system.select(option, in: &length) }
                            .buttonStyle(ChipButtonStyle(selected: length == option))
                            .accessibilityIdentifier("workout.setup.poolLength.\(option.rawValue)")
                    }
                }
                Text("The pool swims Fernlet suggests are written in this pool's lengths.",
                     comment: "Workout setup: what the pool length choice is for")
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.slate)
                    .fernletWrappingText()
            }
        }
    }
}
