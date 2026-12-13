import Foundation
import FernletDomainModel

/// The Journal day review's line: short plain sentences about what the day holds, e.g. "You felt good.
/// You logged 2 meals and did a workout. You slept well."
///
/// Written by this code, with no AI (owner's pick and wording, 2026-12-12: the model's summaries read
/// like poetry or invented details). Facts only: no advice, judgement or companion voice. Worked out
/// each time it is shown and never stored, so it cannot go stale, and a sleep or workout read from
/// Apple Health is not written anywhere by it.
///
/// Every sentence is one WHOLE phrase from the catalog, its counts plural-ruled there; the code only
/// puts a space between sentences. "Did a workout" rather than "logged": some come from Apple Health.
enum DayReviewLine {
    /// The line for `day`, in a fixed order: feeling, meals and workouts, sleep, water, care tasks.
    ///
    /// - Parameters:
    ///   - day: The day as the page shows it. In a duress decoy that is the decoy's own day, so the
    ///     line can say nothing the page does not.
    ///   - careTasksDone: How many tasks of the care checklist are done that day.
    ///   - address: How the person is addressed: two Spanish feelings agree with it.
    /// - Returns: The sentences, or the "Nothing logged yet" line for a day that has none of them.
    static func text(for day: FernletDay, careTasksDone: Int, addressing address: TermOfAddress) -> String {
        let sentences = [
            day.journals.last.map { feelingSentence($0.tag, addressing: address) },
            mealsAndWorkoutsSentence(meals: day.meals.count, workouts: day.workouts.count),
            day.sleep.map { sleepSentence($0.quality) },
            waterSentence(bottles: day.bottleCount),
            careSentence(tasks: careTasksDone),
        ].compactMap { $0 }
        guard !sentences.isEmpty else {
            return String(localized: "journal.day.blurb.empty",
                          defaultValue: "Nothing logged yet. Tap \"Edit day\" to add missed details.",
                          comment: "Day review line for a day with nothing logged. 'Edit day' is the button at the top right of the screen.")
        }
        return sentences.joined(separator: " ")
    }

    /// The day's feeling, from its last journal entry or check-in. Quiet and Tired describe the person
    /// (*Te sentiste cansada*), so those two agree with `address`.
    private static func feelingSentence(_ tag: FeelingTag, addressing address: TermOfAddress) -> String {
        switch tag {
        case .bright: String(localized: "journal.day.review.feeling.bright", defaultValue: "You felt bright.",
                             comment: "Day review sentence: the day's journal feeling was Bright")
        case .good: String(localized: "journal.day.review.feeling.good", defaultValue: "You felt good.",
                           comment: "Day review sentence: the day's journal feeling was Good")
        case .neutral: String(localized: "journal.day.review.feeling.neutral", defaultValue: "You felt neutral.",
                              comment: "Day review sentence: the day's journal feeling was Neutral")
        case .quiet: AddressedCopy.string(LocalizedStringResource("journal.day.review.feeling.quiet", defaultValue: "You felt quiet.",
                                                                  comment: "Day review sentence: the day's journal feeling was Quiet"),
                                          addressing: address)
        case .tired: AddressedCopy.string(LocalizedStringResource("journal.day.review.feeling.tired", defaultValue: "You felt tired.",
                                                                  comment: "Day review sentence: the day's journal feeling was Tired"),
                                          addressing: address)
        case .hard: String(localized: "journal.day.review.feeling.hard", defaultValue: "You marked the day as hard.",
                           comment: "Day review sentence: the day's journal feeling was Hard. It says what the person marked, not what the day was.")
        }
    }

    /// The meals and workouts in one sentence, or nil for a day with neither.
    private static func mealsAndWorkoutsSentence(meals: Int, workouts: Int) -> String? {
        if meals > 0, workouts > 0 {
            return String(localized: "journal.day.review.mealsAndWorkouts",
                          defaultValue: "You logged \(meals) meals and did \(workouts) workouts.",
                          comment: "Day review sentence: how many meals were logged and how many workouts were done, e.g. 'You logged 3 meals and did a workout.' 'Did', because a workout can come from Apple Health. Both counts are plural-ruled in the catalog.")
        }
        if meals > 0 {
            return String(localized: "journal.day.review.meals", defaultValue: "You logged \(meals) meals.",
                          comment: "Day review sentence: how many meals were logged that day. Plural-ruled in the catalog; the one-form reads 'You logged a meal.'")
        }
        guard workouts > 0 else { return nil }
        return String(localized: "journal.day.review.workouts", defaultValue: "You did \(workouts) workouts.",
                      comment: "Day review sentence: how many workouts were done that day. 'Did', because a workout can come from Apple Health. Plural-ruled in the catalog; the one-form reads 'You did a workout.'")
    }

    /// How the night was marked, one whole sentence per quality.
    private static func sleepSentence(_ quality: SleepQuality) -> String {
        switch quality {
        case .poor: String(localized: "journal.day.review.sleep.poor", defaultValue: "You slept poorly.",
                           comment: "Day review sentence: the night's sleep was Poor")
        case .ok: String(localized: "journal.day.review.sleep.ok", defaultValue: "You slept okay.",
                         comment: "Day review sentence: the night's sleep was Ok")
        case .good: String(localized: "journal.day.review.sleep.good", defaultValue: "You slept well.",
                           comment: "Day review sentence: the night's sleep was Good")
        case .great: String(localized: "journal.day.review.sleep.great", defaultValue: "You slept very well.",
                            comment: "Day review sentence: the night's sleep was Great")
        }
    }

    /// The water logged, or nil for none.
    private static func waterSentence(bottles: Int) -> String? {
        guard bottles > 0 else { return nil }
        return String(localized: "journal.day.review.water", defaultValue: "You drank \(bottles) bottles of water.",
                      comment: "Day review sentence: how many bottles of water were logged that day. Plural-ruled in the catalog; the one-form reads 'You drank a bottle of water.'")
    }

    /// The care tasks ticked, or nil for none. Without it a day that holds only care tasks would say
    /// nothing was logged.
    private static func careSentence(tasks: Int) -> String? {
        guard tasks > 0 else { return nil }
        return String(localized: "journal.day.review.careTasks", defaultValue: "You ticked off \(tasks) care tasks.",
                      comment: "Day review sentence: how many tasks of the care checklist were ticked that day. Plural-ruled in the catalog; the one-form reads 'You ticked off a care task.'")
    }
}
