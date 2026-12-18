// CoachPlanActivityWords.swift
// FernletDomainModel
//
// Which activity a plan's words mean ("Easy run", "Zone 2 bike", "Yoga flow"), and the minutes and
// distance written beside it. `CoachPlanActivities` uses both to bring cardio in as an activity.
//
// Everything matched here is FROZEN English (the localization wall): the prompt Fernlet copies is
// English, so the plan that answers it is too.

import Foundation

/// Reads an activity, a length and a distance out of a plan's own words. Pure and deterministic.
public nonisolated enum CoachPlanActivityWords {

    /// The activity an author named in a plan's `activity` field: one of Fernlet's tokens
    /// ("indoorCycling"), its English name ("Indoor Cycling"), or words that mean one ("spin class").
    public static func activity(named token: String) -> WorkoutActivityType? {
        let key = squashed(token)
        guard !key.isEmpty else { return nil }
        return WorkoutActivityType.allCases.first { squashed($0.rawValue) == key || squashed($0.defaultName) == key }
            ?? activity(in: token)
    }

    /// The activity `text` describes, or nil when it names none. Specific words win over general ones
    /// wherever they stand, so "Cardio: 30 min easy run" is Running.
    public static func activity(in text: String) -> WorkoutActivityType? {
        let line = spaced(text)
        guard line.count > 2 else { return nil }
        return phrases.first { entry in entry.words.contains { line.contains(" \($0) ") } }?.activity
    }

    /// Whether `text` only warms up or cools down.
    public static func isWarmUpOrCoolDown(_ text: String) -> Bool {
        text.firstMatch(of: /\b(?:warm|cool)(?:ing)?[\s\-]*(?:up|down)\b/.ignoresCase()) != nil
    }

    /// Whether the activity is only a general word for exercise, so a more exact one elsewhere is better.
    static func isGeneral(_ activity: WorkoutActivityType) -> Bool {
        switch activity {
        case .mixedCardio, .other, .hiit, .flexibility, .cooldown, .preparationAndRecovery: true
        default: false
        }
    }

    /// The session kind an activity is filed under.
    static func sessionKind(for activity: WorkoutActivityType) -> SessionKind {
        switch activity {
        case .yoga, .pilates, .barre, .taiChi, .mindAndBody, .flexibility, .cooldown, .preparationAndRecovery: .mobility
        default: activity.fernletCategory == .cardio ? .cardio : .sport
        }
    }

    /// The minutes `text` gives, only when it gives exactly one length and no repeats: "30 min easy" is
    /// 30 and "4 x 4 min" is nil, because a wrong total is worse than none. A range is its lower end.
    public static func minutes(in text: String) -> Int? {
        let found = text.matches(of: /(?:^|[^\d.:])(\d{1,3}(?:\.\d{1,2})?)(?:\s*(?:-|–|—|to)\s*\d{1,3})?[\s\-]*(hours|hour|hrs|hr|h|minutes|minute|mins|min)\b/.ignoresCase())
        guard found.count == 1, let match = found.first, !repeats(text), let value = Double(match.output.1) else { return nil }
        let minutes = match.output.2.lowercased().hasPrefix("h") ? value * 60 : value
        return bounded(minutes: Int(minutes.rounded()))
    }

    /// The miles `text` gives, under the same rule: exactly one distance, in miles or kilometres.
    public static func miles(in text: String) -> Double? {
        let found = text.matches(of: /(?:^|[^\d.])(\d{1,3}(?:\.\d{1,2})?)\s*-?\s*(miles|mile|mi|kilometers|kilometres|km|k)\b/.ignoresCase())
        guard found.count == 1, let match = found.first, !repeats(text), let value = Double(match.output.1) else { return nil }
        let miles = match.output.2.lowercased().hasPrefix("m") ? value : value * milesPerKilometer
        return bounded(miles: (miles * 100).rounded() / 100)
    }

    /// `minutes` when it is a length an activity can have (up to a day), else nil.
    public static func bounded(minutes: Int?) -> Int? {
        minutes.flatMap { (1...1_440).contains($0) ? $0 : nil }
    }

    /// `miles` when it is a distance an activity can have, else nil.
    public static func bounded(miles: Double?) -> Double? {
        miles.flatMap { $0 > 0 && $0 <= 500 ? $0 : nil }
    }

    /// `effort` on the 1 to 10 scale the plan sheet uses, else nil.
    public static func bounded(effort: Int?) -> Int? {
        effort.flatMap { (1...10).contains($0) ? $0 : nil }
    }

    private static let milesPerKilometer = 0.621371

    /// Whether the text prescribes rounds or intervals ("4 x 400 m", "6 rounds").
    private static func repeats(_ text: String) -> Bool {
        text.firstMatch(of: /\d\s*[x×]\s*\d|\b(?:rounds?|intervals?|repeats?|sets?)\b/.ignoresCase()) != nil
    }

    private static func squashed(_ text: String) -> String {
        text.lowercased().filter(\.isLetter)
    }

    /// `text` as lowercase words with one space around each.
    private static func spaced(_ text: String) -> String {
        " " + text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
    }

    /// What an activity is called in a plan.
    private struct Phrases: Sendable {
        let activity: WorkoutActivityType
        let words: [String]
        init(_ activity: WorkoutActivityType, _ words: [String]) {
            self.activity = activity
            self.words = words
        }
    }

    /// Checked in order: an exact activity before one its words also fit ("table tennis" before "tennis",
    /// "running intervals" before "intervals"), and general words last.
    private static let phrases: [Phrases] = [
        Phrases(.swimmingOpenWater, ["open water swim", "open water swimming", "open water"]),
        Phrases(.swimmingPool, ["swim", "swims", "swimming", "swim laps", "laps in the pool"]),
        Phrases(.indoorCycling, ["indoor cycling", "indoor cycle", "indoor bike", "stationary bike", "stationary cycling",
                                 "exercise bike", "recumbent bike", "upright bike", "assault bike", "air bike", "spin", "spin bike",
                                 "spin class", "spinning", "peloton"]),
        Phrases(.crossCountrySkiing, ["cross country ski", "cross country skiing", "nordic skiing", "ski erg"]),
        Phrases(.downhillSkiing, ["downhill skiing", "alpine skiing", "skiing", "ski"]),
        Phrases(.snowboarding, ["snowboarding", "snowboard"]),
        Phrases(.jumpRope, ["jump rope", "jumping rope", "skipping rope", "rope skipping"]),
        Phrases(.stairClimbing, ["stair climber", "stair climbing", "stairclimber", "stairmaster", "stair master", "stepmill",
                                 "stair machine"]),
        Phrases(.stairs, ["stairs", "flights of stairs", "stair run", "stair runs"]),
        Phrases(.elliptical, ["elliptical", "cross trainer"]),
        Phrases(.rowing, ["row erg", "rowing", "rower", "rowing machine", "erg", "easy row", "steady row"]),
        Phrases(.running, ["run", "runs", "running", "jog", "jogs", "jogging", "sprints", "treadmill run", "5k", "10k",
                           "half marathon", "marathon", "fartlek", "strides"]),
        Phrases(.hiking, ["hike", "hikes", "hiking", "ruck", "rucking"]),
        Phrases(.walking, ["walk", "walks", "walking", "treadmill walk", "incline treadmill"]),
        Phrases(.cycling, ["bike", "bikes", "biking", "cycling", "cycle", "bicycle", "bike ride", "ride"]),
        Phrases(.yoga, ["yoga", "vinyasa", "sun salutation", "sun salutations"]),
        Phrases(.pilates, ["pilates"]),
        Phrases(.barre, ["barre"]),
        Phrases(.taiChi, ["tai chi", "qigong"]),
        Phrases(.kickboxing, ["kickboxing", "cardio kickboxing"]),
        Phrases(.boxing, ["boxing", "shadowboxing", "shadow boxing", "heavy bag"]),
        Phrases(.martialArts, ["martial arts", "karate", "judo", "jiu jitsu", "bjj", "taekwondo", "muay thai", "mma"]),
        Phrases(.wrestling, ["wrestling"]),
        Phrases(.climbing, ["rock climbing", "bouldering", "indoor climbing", "wall climbing", "climbing"]),
        Phrases(.tableTennis, ["table tennis", "ping pong"]),
        Phrases(.tennis, ["tennis"]),
        Phrases(.pickleball, ["pickleball"]),
        Phrases(.basketball, ["basketball"]),
        Phrases(.americanFootball, ["american football", "flag football"]),
        Phrases(.soccer, ["soccer", "football"]),
        Phrases(.badminton, ["badminton"]),
        Phrases(.racquetball, ["racquetball"]),
        Phrases(.squash, ["squash"]),
        Phrases(.volleyball, ["volleyball"]),
        Phrases(.baseball, ["baseball"]),
        Phrases(.softball, ["softball"]),
        Phrases(.hockey, ["hockey"]),
        Phrases(.rugby, ["rugby"]),
        Phrases(.lacrosse, ["lacrosse"]),
        Phrases(.golf, ["golf"]),
        Phrases(.skating, ["skating", "rollerblading", "inline skating"]),
        Phrases(.surfing, ["surfing", "paddleboarding", "paddle boarding"]),
        Phrases(.socialDance, ["salsa", "swing dance", "ballroom", "social dance"]),
        Phrases(.dance, ["dance", "dancing", "zumba"]),
        Phrases(.mindAndBody, ["meditation", "breathwork", "breathing"]),
        Phrases(.hiit, ["hiit", "tabata", "interval training", "intervals", "metcon"]),
        Phrases(.crossTraining, ["crossfit", "cross training"]),
        Phrases(.flexibility, ["stretch", "stretches", "stretching", "flexibility", "mobility", "foam roll", "foam rolling"]),
        Phrases(.mixedCardio, ["cardio", "conditioning", "zone 1", "zone 2", "zone 3", "aerobic", "liss"]),
        Phrases(.preparationAndRecovery, ["active recovery"]),
    ]
}
