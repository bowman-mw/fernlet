import Foundation
import FernletDomainModel
import SwiftUI

/// The workout's words on the watch. The iPhone's own lines keep the iPhone's Spanish; the others were approved on
/// 2026-12-20.
enum WatchWords {
    /// "Done" as a state, not the button: Spanish has a word for each.
    static var finished: Text {
        Text(LocalizedStringResource("watch.finished", defaultValue: "Done", comment: "Apple Watch: the title over a finished workout, and VoiceOver's word for a finished exercise. A state, not a button. Masculine singular."))
    }

    typealias Run = GuidedWorkoutRunState

    /// "Set 2 of 3 · 10 reps", or a warm-up set's place, or an interval's round.
    static func place(of run: Run) -> Text? {
        guard let exercise = run.currentExercise else { return nil }
        if run.isOnDrop { return drop(exercise.dropSet) }
        if let warmUp = run.warmUpPosition { return Text("Warm-up set \(warmUp.index) of \(warmUp.count)") }
        if let segment = exercise.segment {
            guard let round = segment.round, let rounds = segment.rounds else { return nil }
            return Text("Round \(round) of \(rounds)")
        }
        switch exercise.sideRaw {
        case "left": return Text("Left side")
        case "right": return Text("Right side")
        default: break
        }
        guard exercise.sets >= 1, !run.isOneHold else { return nil }
        if let next = run.switchesTo ?? run.switchesToAfterNext {
            return Text("Set \(run.currentSet) of \(run.totalSetsForCurrent), then \(next.displayedName)",
                        comment: "Apple Watch workout, inside a superset: the set, then the exercise that follows it with no rest, e.g. 'Set 1 of 3, then Leg curl'.")
        }
        let set = Text("Set \(run.currentSet) of \(run.totalSetsForCurrent)")
        guard let reps = reps(of: exercise) else { return set }
        return Text("\(set) · \(reps)", comment: "Apple Watch workout: the set, then its reps, e.g. 'Set 2 of 3 · 10 reps'.")
    }

    /// "Drop set, to failure", or its reps.
    private static func drop(_ planned: Run.DropSet?) -> Text {
        guard let reps = planned?.reps else {
            return Text("Drop set, to failure", comment: "Guided workout: the step straight after a set, at a lighter weight, done until no more reps go up.")
        }
        return Text("Drop set, \(reps) reps", comment: "Guided workout: the step straight after a set, at a lighter weight, for this many reps, e.g. 'Drop set, 8 reps'.")
    }

    /// "Switch 0:08": the time left to get to a superset's next lift.
    static func switching(_ seconds: Int) -> Text {
        Text("Switch \(GuidedPausedTime.clock(seconds))", comment: "Apple Watch workout, inside a superset: the time left to get to this exercise, counting down, e.g. 'Switch 0:08'.")
    }

    /// "Round 3 of 8 · 2.4 km" outdoors, or the distance alone with no round (watch plan step 10, pick C).
    static func besideRound(_ place: Text?, _ distance: String) -> Text {
        guard let place else { return Text(verbatim: distance) }
        return Text("\(place) · \(distance)", comment: "Apple Watch, guided cardio outdoors: the round, then the distance so far, e.g. 'Round 3 of 8 · 2.4 km'. Both arrive translated.")
    }

    /// The round line as VoiceOver reads it outdoors: "Round 3 of 8 · 2.4 km so far", or "Finding where you are…" before
    /// the first good reading, in the iPhone's words.
    static func spokenDistance(_ place: Text?, _ distance: String?) -> Text {
        let soFar = Text(LocalizedStringResource("guidedOutdoor.progress.soFar", defaultValue: "so far",
                                                 comment: "Guided workout outdoors: under the distance covered, as in '1.1 mi so far'"))
        let finding = Text(LocalizedStringResource("guidedOutdoor.progress.finding", defaultValue: "Finding where you are…",
                                                   comment: "Guided workout outdoors, before the first good location reading"))
        let said = distance.map { Text("\($0) \(soFar)", comment: "Apple Watch, VoiceOver, guided cardio outdoors: the distance, then 'so far', e.g. '2.4 km so far'. Both arrive translated.") } ?? finding
        guard let place else { return said }
        return Text("\(place) · \(said)", comment: "Apple Watch, guided cardio outdoors: the round, then the distance so far, e.g. 'Round 3 of 8 · 2.4 km'. Both arrive translated.")
    }

    // MARK: Back to start (step 10b, pick G)

    /// The button's name for VoiceOver, and the row in Map options.
    static var backToStart: LocalizedStringResource {
        LocalizedStringResource("Back to start", comment: "Apple Watch map, during a workout outdoors: the button that leads the person back along their own line to where they began. VoiceOver's name for it, and a row in Map options.")
    }

    /// The lit button's name while going back, and the row.
    static var stopGoingBack: LocalizedStringResource {
        LocalizedStringResource("Stop going back", comment: "Apple Watch map: the lit Back to start button, which stops leading the person back. VoiceOver's name for it, and a row in Map options.")
    }

    /// The top plate while going back: "1.8 km back", "Off your line" or "Back at the start".
    static func wayBack(_ plate: WatchWayBackPlate, imperial: Bool, locale: Locale) -> LocalizedStringResource {
        switch plate {
        case .left(let metres):
            let distance = OutdoorDistance.text(metres: metres, imperial: imperial, locale: locale)
            return LocalizedStringResource("\(distance) back", comment: "Apple Watch map, going back to the start: the distance left along the person's own line, e.g. '1.8 km back' or '1.1 mi back'. The distance arrives formatted.")
        case .offLine:
            return LocalizedStringResource("Off your line", comment: "Apple Watch map, going back to the start: the person is more than 40 m from the line they recorded.")
        case .arrived:
            return LocalizedStringResource("Back at the start", comment: "Apple Watch map: the person came back to where their workout outdoors began. Shown for 10 seconds.")
        }
    }

    // MARK: The map (step 10b)

    static var map: LocalizedStringResource {
        LocalizedStringResource("Map", comment: "Apple Watch: VoiceOver's name for the map page.")
    }
    static var zoomIn: LocalizedStringResource {
        LocalizedStringResource("Zoom in", comment: "Apple Watch map: VoiceOver's name for the + button.")
    }
    static var zoomOut: LocalizedStringResource {
        LocalizedStringResource("Zoom out", comment: "Apple Watch map: VoiceOver's name for the − button.")
    }
    static var mapOptions: LocalizedStringResource {
        LocalizedStringResource("Map options", comment: "Apple Watch map, during a workout: VoiceOver's name for the ≡ button, which opens Pause, Back to start and End workout.")
    }

    static var topoMap: LocalizedStringResource {
        LocalizedStringResource("Topographic map", comment: "Apple Watch map, during a workout outdoors: VoiceOver's name for the mountain button, a switch that shows the offline topographic map (contour lines, trails) or the forest map. VoiceOver says on or off after it.")
    }

    /// With no connection, in place of the scale bar for four seconds.
    static var noStreets: LocalizedStringResource {
        LocalizedStringResource("No street map here. Your line still works.", comment: "Apple Watch map, during a workout outdoors with no connection: Apple's streets can't load. 'Your line' is the way the person has come, drawn on the map; 'Back to start' follows it.")
    }

    /// Before the first good reading, in the iPhone's words.
    static var finding: LocalizedStringResource {
        LocalizedStringResource("guidedOutdoor.progress.finding", defaultValue: "Finding where you are…",
                                comment: "Guided workout outdoors, before the first good location reading")
    }

    /// The map as VoiceOver reads it: "You are here, facing north-east. 2.4 km so far.", without what isn't known.
    static func youAreHere(facing: WatchCompassPoint?, distance: String?) -> LocalizedStringResource {
        switch (facing.map { direction($0) }, distance) {
        case (let facing?, let distance?):
            LocalizedStringResource("You are here, facing \(facing). \(distance) so far.", comment: "Apple Watch map, VoiceOver: where the person is on the map, the way they face, and the distance of the workout. The first is a direction such as 'north-east', the second arrives formatted, e.g. '2.4 km'.")
        case (let facing?, nil):
            LocalizedStringResource("You are here, facing \(facing).", comment: "Apple Watch map, VoiceOver: where the person is on the map and the way they face, a direction such as 'north-east'.")
        case (nil, let distance?):
            LocalizedStringResource("You are here. \(distance) so far.", comment: "Apple Watch map, VoiceOver: where the person is on the map, and the distance of the workout, e.g. '2.4 km'. It arrives formatted.")
        case (nil, nil):
            LocalizedStringResource("You are here.", comment: "Apple Watch map, VoiceOver: Sprout in the middle of the map is the person.")
        }
    }

    private static func direction(_ point: WatchCompassPoint) -> LocalizedStringResource {
        switch point {
        case .north: LocalizedStringResource("north", comment: "Apple Watch map, VoiceOver: a direction, put into 'You are here, facing %@.'")
        case .northEast: LocalizedStringResource("north-east", comment: "Apple Watch map, VoiceOver: a direction, put into 'You are here, facing %@.'")
        case .east: LocalizedStringResource("east", comment: "Apple Watch map, VoiceOver: a direction, put into 'You are here, facing %@.'")
        case .southEast: LocalizedStringResource("south-east", comment: "Apple Watch map, VoiceOver: a direction, put into 'You are here, facing %@.'")
        case .south: LocalizedStringResource("south", comment: "Apple Watch map, VoiceOver: a direction, put into 'You are here, facing %@.'")
        case .southWest: LocalizedStringResource("south-west", comment: "Apple Watch map, VoiceOver: a direction, put into 'You are here, facing %@.'")
        case .west: LocalizedStringResource("west", comment: "Apple Watch map, VoiceOver: a direction, put into 'You are here, facing %@.'")
        case .northWest: LocalizedStringResource("north-west", comment: "Apple Watch map, VoiceOver: a direction, put into 'You are here, facing %@.'")
        }
    }

    /// "10 reps", or a range or a hold as the plan wrote it.
    private static func reps(of exercise: Run.Exercise) -> Text? {
        guard !exercise.reps.isEmpty else { return nil }
        guard exercise.holdSeconds == nil, let count = Int(exercise.reps) else { return Text(verbatim: exercise.reps) }
        return Text("\(count) reps")
    }

    /// Where the heart rate sits against the part's aim, in a calm word. The Lock Screen's words; in Spanish "un poco
    /// alta / baja" (owner, 2026-12-20).
    static func band(_ band: WorkoutRunZone.Band) -> Text {
        switch band {
        case .inRange:
            Text("in range", comment: "Guided cardio: the live heart rate is inside the target range. Calm, lower case, said beside the reading.")
        case .high:
            Text("a little high", comment: "Guided cardio: the live heart rate is above the target range. Gentle — never a warning; the person may ease off if they like.")
        case .low:
            Text("a little low", comment: "Guided cardio: the live heart rate is below the target range. Gentle — never a push.")
        }
    }

    /// What a safety or check step needs the person to know. The iPhone's own lines.
    static func cue(_ raw: String?) -> Text? {
        switch raw {
        case Run.CalibrationToken.test:
            Text("Test set: as many good reps as you can, stopping with 1–2 left. Edit the reps when you're done.")
        case Run.CalibrationToken.attempt:
            Text("Max attempt — use a spotter or safety arms, and stop if your form breaks. Missed it? Set the reps to 0 and the rest are skipped.")
        default: nil
        }
    }

    /// The set's button: the iPhone's words for the same moment.
    static func doneSet(_ run: Run) -> LocalizedStringKey {
        guard let exercise = run.currentExercise else { return "Done" }
        if run.isOnLastSet { return "Finish workout" }
        if run.isOnDrop { return "Done drop" }
        if run.isOneHold { return "Next" }
        return exercise.sets < 1 ? "Done" : "Done set"
    }

    static func skip(_ skip: WatchRunSkip) -> LocalizedStringKey {
        switch skip {
        case .warmUp: "Skip warm-up"
        case .cardio: "Skip cardio"
        case .finishEarly: "Finish early"
        case .coolDown: "Skip cool-down"
        case .warmUpSets: "Skip warm-up sets"
        case .drop: "Skip drop"
        case .lastLift: "Skip and finish"
        case .exercise: "Skip exercise"
        }
    }

    /// A cardio part's name: "Hard", "Easy" or "Steady".
    static func pace(_ raw: String) -> Text {
        switch raw {
        case Run.PaceToken.hard: Text(LocalizedStringResource("workout.pace.hard", defaultValue: "Hard", comment: "Guided cardio: the pace of an interval's work part, shown over its countdown."))
        case Run.PaceToken.easy: Text(LocalizedStringResource("workout.pace.easy", defaultValue: "Easy", comment: "Guided cardio: the pace of an interval's recovery part, shown over its countdown."))
        default: Text(LocalizedStringResource("workout.pace.steady", defaultValue: "Steady", comment: "Guided cardio: the pace of a steady session, shown over its countdown."))
        }
    }

    /// What comes after the current step: "Easy pace · 1 min", or the next exercise's name.
    static func next(after run: Run) -> Text? {
        let place = run.exerciseIndex + 1
        guard run.exercises.indices.contains(place) else { return nil }
        let exercise = run.exercises[place]
        guard let segment = exercise.segment, let seconds = exercise.holdSeconds else { return Text(verbatim: exercise.displayedName) }
        let length = Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))
        let pace = switch segment.paceRaw {
        case Run.PaceToken.hard: Text("Hard pace")
        case Run.PaceToken.easy: Text("Easy pace")
        default: Text("Steady pace")
        }
        return Text("\(pace) · \(length)", comment: "Apple Watch workout: the next cardio part and its length, e.g. 'Easy pace · 1 min'.")
    }

    static func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }

    /// A weight with its unit, as the easing offer names it: "15 lb".
    static func weight(_ value: Double, _ tracking: Run.Tracking) -> String {
        "\(number(value)) \(tracking.unitRaw ?? LoadUnit.lb.rawValue)"
    }

    /// "lb", or "lb each" for a dumbbell in each hand.
    static func unit(_ tracking: Run.Tracking, perHand: Bool) -> Text {
        let unit = tracking.unitRaw ?? LoadUnit.lb.rawValue
        return perHand ? Text("\(unit) each") : Text(verbatim: unit)
    }
}
