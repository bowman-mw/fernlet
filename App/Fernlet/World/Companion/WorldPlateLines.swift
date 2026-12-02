import Foundation

/// Something that just happened on a screen, which Sprout on the plate may react to (Game feel item 1).
/// Screens never draw their own reaction: they post one of these (``WorldPlateMoments/post(_:)``).
nonisolated enum WorldPlateMoment: String, Equatable, Sendable, CaseIterable {
    /// A meal was logged, by any path.
    case mealLogged
    /// A recipe was saved to the recipe book.
    case recipeSaved
    /// Water was logged.
    case waterLogged
    /// A workout was saved.
    case workoutSaved
    /// A workout was suggested.
    case planSuggested
    /// Last night's sleep was saved.
    case sleepSaved
    /// A personal care task was ticked.
    case careTicked
    /// "How today felt" was picked.
    case moodPicked
    /// A photo was added to the Album.
    case photoAdded
    /// App colors or Appearance changed.
    case lookChanged

    /// How Sprout reacts, or nil when it only speaks: it eats a meal, sips water, hops for most saves, and
    /// stays still for a mood (one calm line whatever the mood), a suggestion and saved sleep.
    var reaction: WorldPlateReaction? {
        switch self {
        case .mealLogged: .eat
        case .waterLogged: .sip
        case .recipeSaved, .workoutSaved, .careTicked, .photoAdded, .lookChanged: .hop
        case .planSuggested, .sleepSaved, .moodPicked: nil
        }
    }
}

/// What a plate's opening line reads about the day. Nothing here reaches the line's words: a line never
/// holds a number, a count or anything from the person's logs.
nonisolated struct WorldPlateLineFacts: Equatable, Sendable {
    /// The day is marked unwell.
    var isUnwell = false
    /// A low day: Sprout is in its resting band.
    var isLow = false
    /// Nothing is logged today yet.
    var nothingLoggedToday = false
    /// The Album holds no photos yet.
    var albumIsEmpty = false
}

/// Sprout's lines on a panel's plate: the 48 lines the owner approved on 2026-12-02 (review page "Sprout on
/// Every Panel"), in the map's voice. None mentions calories, weight, a count, a streak or what someone should
/// do. The Private panel has none.
nonisolated enum WorldPlateLines {
    /// The line when `panel` opens, or nil where Sprout stays silent (Private). On a day marked unwell, or a low
    /// day, the gentle lines replace every panel's own; an empty Today and an empty Album have their own line.
    /// `turn` picks among a set's lines in order, so a tap brings the next one.
    static func opening(for panel: WorldPanel, facts: WorldPlateLineFacts, turn: Int) -> LocalizedStringResource? {
        guard panel != .personal else { return nil }
        if facts.isUnwell { return pick(unwell, turn) }
        if facts.isLow { return pick(low, turn) }
        switch panel {
        case .today: return facts.nothingLoggedToday ? todayEmpty : pick(today, turn)
        case .food: return pick(food, turn)
        case .move: return pick(move, turn)
        case .log: return pick(log, turn)
        case .friends: return facts.albumIsEmpty ? albumEmpty : pick(album, turn)
        case .settings: return pick(settings, turn)
        case .personal: return nil
        }
    }

    /// The line for a moment.
    static func line(for moment: WorldPlateMoment, turn: Int) -> LocalizedStringResource {
        switch moment {
        case .mealLogged: pick(meal, turn)
        case .recipeSaved: pick(recipe, turn)
        case .waterLogged: pick(water, turn)
        case .workoutSaved: pick(workout, turn)
        case .planSuggested: plan
        case .sleepSaved: pick(sleep, turn)
        case .careTicked: pick(care, turn)
        case .moodPicked: mood
        case .photoAdded: photo
        case .lookChanged: colors
        }
    }

    /// The line at `turn` of a set, wrapping round.
    private static func pick(_ lines: [LocalizedStringResource], _ turn: Int) -> LocalizedStringResource {
        lines[((turn % lines.count) + lines.count) % lines.count]
    }

    // MARK: When a panel opens

    static let today: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.today.1", defaultValue: "Here's today so far.",
                                comment: "World panels: the companion's short line in its speech bubble when the Today panel opens. Warm and plain; never about calories, weight or what someone should do."),
        LocalizedStringResource("plateLine.today.2", defaultValue: "Today, all in one place.",
                                comment: "World panels: the companion's short line when the Today panel opens."),
        LocalizedStringResource("plateLine.today.3", defaultValue: "One day at a time. This one's ours.",
                                comment: "World panels: the companion's short line when the Today panel opens."),
    ]
    static let todayEmpty = LocalizedStringResource(
        "plateLine.today.empty", defaultValue: "A fresh page. No rush.",
        comment: "World panels: the companion's short line when the Today panel opens and nothing is logged yet. An open door, never a to-do.")
    static let food: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.food.1", defaultValue: "Ooh, the kitchen.",
                                comment: "World panels: the companion's short line when the Food panel opens. Never about calories or what to eat."),
        LocalizedStringResource("plateLine.food.2", defaultValue: "What's cooking?",
                                comment: "World panels: the companion's short line when the Food panel opens."),
        LocalizedStringResource("plateLine.food.3", defaultValue: "It smells good in here.",
                                comment: "World panels: the companion's short line when the Food panel opens."),
        LocalizedStringResource("plateLine.food.4", defaultValue: "Snacks are food too. I checked.",
                                comment: "World panels: the companion's short, playful line when the Food panel opens."),
    ]
    static let move: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.move.1", defaultValue: "Stretch with me?",
                                comment: "World panels: the companion's short line when the Move panel opens, as it stretches. An invitation, never an instruction."),
        LocalizedStringResource("plateLine.move.2", defaultValue: "Any kind of moving is moving.",
                                comment: "World panels: the companion's short line when the Move panel opens."),
        LocalizedStringResource("plateLine.move.3", defaultValue: "Big stretch. Aah.",
                                comment: "World panels: the companion's short line when the Move panel opens, as it stretches."),
        LocalizedStringResource("plateLine.move.4", defaultValue: "A walk sounds nice.",
                                comment: "World panels: the companion's short line when the Move panel opens."),
    ]
    static let log: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.log.1", defaultValue: "What happened today?",
                                comment: "World panels: the companion's short line when the Log panel (quick log tiles) opens."),
        LocalizedStringResource("plateLine.log.2", defaultValue: "Small things go here.",
                                comment: "World panels: the companion's short line when the Log panel opens."),
        LocalizedStringResource("plateLine.log.3", defaultValue: "Tap a tile. I'll keep it.",
                                comment: "World panels: the companion's short line when the Log panel opens; the panel is a grid of tiles."),
        LocalizedStringResource("plateLine.log.4", defaultValue: "I'll hold on to it for you.",
                                comment: "World panels: the companion's short line when the Log panel opens."),
    ]
    static let album: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.album.1", defaultValue: "Look at us!",
                                comment: "World panels: the companion's short line when the Album (photos) opens."),
        LocalizedStringResource("plateLine.album.2", defaultValue: "Good days live here.",
                                comment: "World panels: the companion's short line when the Album opens."),
        LocalizedStringResource("plateLine.album.3", defaultValue: "I remember this one.",
                                comment: "World panels: the companion's short line when the Album opens."),
    ]
    static let albumEmpty = LocalizedStringResource(
        "plateLine.album.empty", defaultValue: "Our first photo goes here.",
        comment: "World panels: the companion's short line when the Album opens and holds no photos yet.")
    static let settings: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.settings.1", defaultValue: "Tinkering time.",
                                comment: "World panels: the companion's short line when Settings opens."),
        LocalizedStringResource("plateLine.settings.2", defaultValue: "Make it yours.",
                                comment: "World panels: the companion's short line when Settings opens."),
        LocalizedStringResource("plateLine.settings.3", defaultValue: "Knobs and switches. My favorite.",
                                comment: "World panels: the companion's short, playful line when Settings opens."),
        LocalizedStringResource("plateLine.settings.4", defaultValue: "Change anything. I don't mind.",
                                comment: "World panels: the companion's short line when Settings opens."),
    ]

    // MARK: Moments

    static let meal: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.meal.1", defaultValue: "Yum.",
                                comment: "World panels: the companion's short line after a meal is logged and it has eaten a bite. Never about calories or the food's worth."),
        LocalizedStringResource("plateLine.meal.2", defaultValue: "Mm. That's a good one.",
                                comment: "World panels: the companion's short line after a meal is logged."),
        LocalizedStringResource("plateLine.meal.3", defaultValue: "Chomp. Saved.",
                                comment: "World panels: the companion's short line after a meal is logged."),
        LocalizedStringResource("plateLine.meal.4", defaultValue: "Thanks for sharing.",
                                comment: "World panels: the companion's short line after a meal is logged."),
    ]
    static let recipe: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.recipe.1", defaultValue: "Ooh, keep that one.",
                                comment: "World panels: the companion's short line after a recipe is saved to the recipe book."),
        LocalizedStringResource("plateLine.recipe.2", defaultValue: "Into the book it goes.",
                                comment: "World panels: the companion's short line after a recipe is saved to the recipe book."),
    ]
    static let water: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.water.1", defaultValue: "Glug glug.",
                                comment: "World panels: the companion's short line after water is logged and it has taken a sip."),
        LocalizedStringResource("plateLine.water.2", defaultValue: "Ahh. Refreshing.",
                                comment: "World panels: the companion's short line after water is logged."),
    ]
    static let workout: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.workout.1", defaultValue: "Woo! That's in.",
                                comment: "World panels: the companion's short line after a workout is saved."),
        LocalizedStringResource("plateLine.workout.2", defaultValue: "Phew. Good one.",
                                comment: "World panels: the companion's short line after a workout is saved."),
        LocalizedStringResource("plateLine.workout.3", defaultValue: "We moved today!",
                                comment: "World panels: the companion's short line after a workout is saved."),
    ]
    static let plan = LocalizedStringResource(
        "plateLine.plan.1", defaultValue: "That looks fun.",
        comment: "World panels: the companion's short line after a workout is suggested.")
    static let sleep: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.sleep.1", defaultValue: "Mm. Sleep's in.",
                                comment: "World panels: the companion's short line after last night's sleep is saved."),
        LocalizedStringResource("plateLine.sleep.2", defaultValue: "Yawn. Got it.",
                                comment: "World panels: the companion's short line after last night's sleep is saved."),
    ]
    static let care: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.care.1", defaultValue: "Fresh!",
                                comment: "World panels: the companion's short line after a personal care task (teeth, shower) is ticked."),
        LocalizedStringResource("plateLine.care.2", defaultValue: "Nice and tidy.",
                                comment: "World panels: the companion's short line after a personal care task is ticked."),
        LocalizedStringResource("plateLine.care.3", defaultValue: "Sparkly.",
                                comment: "World panels: the companion's short line after a personal care task is ticked."),
    ]
    static let mood = LocalizedStringResource(
        "plateLine.mood.1", defaultValue: "Got it. Thanks for telling me.",
        comment: "World panels: the companion's one calm line after 'How today felt' is picked. The same for every mood, bright or hard; never cheerful, never a judgement.")
    static let photo = LocalizedStringResource(
        "plateLine.photo.1", defaultValue: "That's a keeper.",
        comment: "World panels: the companion's short line after a photo is added to the Album.")
    static let colors = LocalizedStringResource(
        "plateLine.colors.1", defaultValue: "Ooh. New look.",
        comment: "World panels: the companion's short line after App colors or Appearance changes.")

    // MARK: Sprout's own day

    static let unwell: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.unwell.1", defaultValue: "Easy does it today.",
                                comment: "World panels: the companion's gentle line on a day marked unwell, on every panel. Asks nothing of the person."),
        LocalizedStringResource("plateLine.unwell.2", defaultValue: "Resting with you.",
                                comment: "World panels: the companion's gentle line on a day marked unwell, on every panel."),
    ]
    static let low: [LocalizedStringResource] = [
        LocalizedStringResource("plateLine.low.1", defaultValue: "Slow is fine today.",
                                comment: "World panels: the companion's gentle line on a low-energy day, on every panel. Asks nothing of the person."),
        LocalizedStringResource("plateLine.low.2", defaultValue: "Here with you.",
                                comment: "World panels: the companion's gentle line on a low-energy day, on every panel."),
    ]

    /// Every line, for the tests that hold the list to its rules.
    static var all: [LocalizedStringResource] {
        today + [todayEmpty] + food + move + log + album + [albumEmpty] + settings + meal + recipe + water + workout
            + [plan] + sleep + care + [mood, photo, colors] + unwell + low
    }
}
