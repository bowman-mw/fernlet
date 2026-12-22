import Foundation

/// The words of the pieces, cards and controls, each one approved on the step 11 page (picks B to F). Whole sentences for
/// VoiceOver too: it says what the piece shows and no more.
enum WatchPieceWords {
    /// The companion's name when it was given none. A name, the same in every language.
    static let sprout = "Sprout"

    /// "Sprout is doing okay": the line, and what VoiceOver says for the picture. Its name alone when there is no news.
    static func line(_ word: WatchSproutWord, name: String?) -> String {
        let name = name ?? sprout
        switch word {
        case .nameOnly: return name
        case .thriving: return String(localized: "\(name) is thriving", comment: "Watch face: how the companion is today, best of five. The variable is its name.")
        case .okay: return String(localized: "\(name) is doing okay", comment: "Watch face: how the companion is today, second of five. The variable is its name.")
        case .tired: return String(localized: "\(name) is tired", comment: "Watch face: how the companion is today, third of five. The variable is its name.")
        case .resting: return String(localized: "\(name) is resting", comment: "Watch face: how the companion is today, fourth of five. The variable is its name.")
        case .sick: return String(localized: "\(name) isn’t feeling well", comment: "Watch face: how the companion is today, last of five. The variable is its name.")
        case .asleep: return String(localized: "\(name) is asleep", comment: "Watch face: it is past bedtime. Says nothing about the day. The variable is the companion's name.")
        }
    }

    /// The one word that curves beside Sprout in a corner; nil when there is no news.
    static func corner(_ word: WatchSproutWord) -> String? {
        switch word {
        case .nameOnly: nil
        case .thriving: String(localized: "Thriving", comment: "Watch face, one word in a corner: how the companion is today, best of five.")
        case .okay: String(localized: "Okay", comment: "Watch face, one word in a corner: how the companion is today, second of five.")
        case .tired: String(localized: "Tired", comment: "Watch face, one word in a corner: how the companion is today, third of five.")
        case .resting: String(localized: "Resting", comment: "Watch face, one word in a corner: how the companion is today, fourth of five.")
        case .sick: String(localized: "Sick", comment: "Watch face, one word in a corner: how the companion is today, last of five.")
        case .asleep: String(localized: "Asleep", comment: "Watch face, one word in a corner: it is past bedtime.")
        }
    }

    static var water: String { String(localized: "Water", comment: "The water piece, card and control on Apple Watch.") }

    /// "2 of 4 bottles".
    static func bottles(_ count: Int, of target: Int) -> String {
        String(localized: "widget.water.progress", defaultValue: "\(count) of \(target) bottles",
               comment: "Today's water against the day's target, on Apple Watch. The noun follows the TARGET ('1 of 1 bottle', '2 of 4 bottles')")
    }

    /// "2 of 4", where the whole line does not fit.
    static func short(_ count: Int, of target: Int) -> String {
        String(localized: "\(count) of \(target)", comment: "Today's bottles of water against the day's target, on Apple Watch where there is little room.")
    }

    /// "9 / 12", beside one drop.
    static func fraction(_ count: Int, of target: Int) -> String {
        String(localized: "widget.water.fraction", defaultValue: "\(count) / \(target)",
               comment: "Today's bottles of water over the day's target, beside one water drop on Apple Watch. Example: '9 / 12'")
    }

    /// What VoiceOver says for +.
    static var addBottle: String { String(localized: "Add a bottle of water", comment: "Spoken by VoiceOver: the + on the water card on Apple Watch.") }

    static var nextWorkout: String { String(localized: "Next workout", comment: "The next-workout piece and card on Apple Watch.") }
    static var breathe: String { String(localized: "Breathe", comment: "Slow breathing: the piece, card and control on Apple Watch.") }
    static var windingDown: String { String(localized: "Winding down", comment: "Under 'Breathe' on Apple Watch, in the half hour before bedtime.") }
}

/// The next-workout piece's words: a small line, a large one and a small one, each only when there is something to say.
struct WatchWorkoutWords: Equatable {
    var top: String?
    var main: String
    var bottom: String?
    /// What a corner says instead where ``line`` is too long for its curve. Nil for a workout's or an exercise's own name.
    var brief: String?
    /// An exercise is under way.
    var isRunning = false

    init(_ workout: WatchNextWorkout?) {
        let next = WatchPieceWords.nextWorkout
        switch workout {
        case .ready(let title, let minutes):
            self.init(top: next, main: title, bottom: minutes.map {
                String(localized: "About \($0) min", comment: "Apple Watch: roughly how long the next workout takes, in minutes.")
            })
        case .running(let run):
            self.init(top: run.title, main: run.exercise, bottom: Self.set(run))
            isRunning = true
        case .done(let title):
            self.init(top: title, main: String(localized: "Done for today", comment: "Apple Watch, under a workout's name: it was finished today."))
        case .restDay:
            self.init(top: next, main: String(localized: "Rest day", comment: "Apple Watch, under 'Next workout': today is a rest day."))
        case .nothing:
            self.init(top: next, main: String(localized: "No workout ready", comment: "Apple Watch, under 'Next workout': there is no workout to start."))
            brief = Self.workout
        case nil:
            self.init(main: next)
            brief = Self.workout
        }
    }

    private init(top: String? = nil, main: String, bottom: String? = nil) {
        self.top = top
        self.main = main
        self.bottom = bottom
    }

    private static var workout: String { String(localized: "Workout", comment: "Apple Watch face, curved in a corner beside a dumbbell: where 'No workout ready' has no room.") }

    /// "Set 2 of 3"; nil for a step with one set.
    private static func set(_ run: WatchWorkoutNow.Running) -> String? {
        guard let set = run.set, let of = run.of else { return nil }
        return String(localized: "Set \(set) of \(of)", comment: "Apple Watch: which set of the exercise is next or under way.")
    }

    /// The one line a face's edge has room for: what the workout is, or that it is done.
    var line: String { main }

    /// Everything, for VoiceOver.
    var spoken: String { [top, main, bottom].compactMap(\.self).joined(separator: ", ") }
}
