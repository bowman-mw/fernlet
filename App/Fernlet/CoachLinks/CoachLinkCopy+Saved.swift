import FernletCoachLink
import FernletDomainModel
import Foundation

/// The words of the saved, kept and refused pages.
extension CoachLinkCopy {
    // MARK: Who it is from

    static func from(_ coach: String) -> String {
        String(localized: "coachLink.from", defaultValue: "From your coach, \(coach)",
               comment: "Who a saved plan or recipe is from. Argument: the coach's first name.")
    }

    static func notMadeForYou(_ coach: String) -> String {
        String(localized: "coachLink.fromNotForYou", defaultValue: "From your coach, \(coach), but not made for you",
               comment: "A plan or recipe from the person's own coach that was made for somebody else. Argument: the coach's first name.")
    }

    static var notFromYourCoach: String {
        String(localized: "coachLink.stranger.title", defaultValue: "Not from your coach",
               comment: "Title of the page for a plan or recipe nobody vouches for, and the line under one that was saved")
    }

    /// One line for `standing`, true whoever it is.
    static func source(_ standing: CoachLinkStanding) -> String {
        switch standing {
        case .yourCoach(let name), .cannotTellWhose(let name): from(name)
        case .someoneElse(let name): notMadeForYou(name)
        case .stranger: notFromYourCoach
        }
    }

    /// What the link calls its maker, in quotes and with what that is worth.
    static func claimedName(_ name: String?) -> String {
        guard let name, !name.isEmpty else {
            return String(localized: "coachLink.stranger.noName", defaultValue: "The link doesn’t say who made it.",
                          comment: "Under a plan or recipe from somebody unknown whose link gives no name")
        }
        return String(localized: "coachLink.stranger.name", defaultValue: "The link says “\(titled(name))”. Anyone can type a name.",
                      comment: "Under a plan or recipe from somebody unknown. Argument: the name the link gives, 'Coach Riley'.")
    }

    /// "Coach Sam", or the name alone when it starts with the title already.
    static func titled(_ name: String) -> String {
        let word = String(localized: "coachLink.coachWord", defaultValue: "Coach", comment: "The title in front of a coach's name")
        guard !name.lowercased().hasPrefix(word.lowercased() + " ") else { return name }
        return String(localized: "coachLink.coachName", defaultValue: "Coach \(name)",
                      comment: "A coach's name with their title. Argument: the name.")
    }

    // MARK: Saved

    static func note(coach: String?) -> String {
        guard let coach else { return String(localized: "Note") }
        return String(localized: "coachLink.saved.note", defaultValue: "\(coach)’s note",
                      comment: "Heading over what the coach wrote about the plan. Argument: the coach's first name.")
    }

    static func videos(_ count: Int, coach: String) -> String {
        String(localized: "coachLink.saved.videos", defaultValue: "\(coach) has \(count) new videos for this. They come over next time you meet.",
               comment: "On a saved plan. Arguments: the coach's first name, then how many videos. Needs a plural variation.")
    }

    /// What was chosen on one day: "Cable pull-through, not Romanian deadlift", or "No bench press. Your swim
    /// stays too."
    static func chosen(_ choices: [CoachLinkChoice], coach: String?) -> String {
        let clauses = choices.map { clause($0.kind, coach: coach) }
        if choices.count == 1, case .usedBackup = choices[0].kind { return clauses[0] }
        return clauses.map { $0 + "." }.joined(separator: " ")
    }

    /// An exercise's name in the reader's language, as the rest of the page writes it.
    private static func shown(_ exercise: String) -> String { ExerciseHowToCatalog.displayName(for: exercise) }

    private static func clause(_ kind: CoachLinkChoice.Kind, coach: String?) -> String {
        switch kind {
        case .usedBackup(let backup, let main):
            String(localized: "coachLink.chose.backup", defaultValue: "\(shown(backup)), not \(shown(main))",
                   comment: "What the person chose: the backup exercise, then the one it replaced. No full stop.")
        case .leftOut(let name):
            String(localized: "coachLink.chose.leftOut", defaultValue: "No \(shown(name))",
                   comment: "What the person chose: this exercise was left out. No full stop.")
        case .kept(let name):
            String(localized: "coachLink.chose.kept", defaultValue: "\(shown(name)) stays",
                   comment: "What the person chose: this exercise was kept although Fernlet asked about it. No full stop.")
        case .swapped(let workouts): swapped(names(workouts), coach: coach)
        case .keptBoth(let workouts): keptBoth(workouts)
        case .keptMine:
            String(localized: "coachLink.chose.mine", defaultValue: "You kept yours",
                   comment: "What the person chose between two versions of a workout: their own. No full stop.")
        case .usedTheirs: usedTheirs(coach: coach)
        }
    }

    private static func swapped(_ names: String, coach: String?) -> String {
        guard let coach else {
            return String(localized: "coachLink.chose.swappedNew", defaultValue: "The new one, not your \(names)",
                          comment: "What the person chose: the plan's workout took the place of theirs. Argument: their workout's name. No full stop.")
        }
        return String(localized: "coachLink.chose.swapped", defaultValue: "\(coach)’s, not your \(names)",
                      comment: "What the person chose: the coach's workout took the place of theirs. Arguments: the coach's first name, then their workout's name. No full stop.")
    }

    private static func keptBoth(_ workouts: [PlannedWorkout]) -> String {
        guard workouts.count > 1 else {
            return String(localized: "coachLink.chose.both", defaultValue: "Your \(names(workouts)) stays too",
                          comment: "What the person chose: their own workout stays beside the plan's. Argument: its name. No full stop.")
        }
        return String(localized: "coachLink.chose.bothMany", defaultValue: "Your \(names(workouts)) stay too",
                      comment: "What the person chose: their own workouts stay beside the plan's. Argument: two or more names, 'Swim and Yoga'. No full stop.")
    }

    private static func usedTheirs(coach: String?) -> String {
        guard let coach else {
            return String(localized: "coachLink.chose.new", defaultValue: "You took the new one",
                          comment: "What the person chose between two versions of a workout: the plan's. No full stop.")
        }
        return String(localized: "coachLink.chose.theirs", defaultValue: "You took \(coach)’s",
                      comment: "What the person chose between two versions of a workout: the coach's. Argument: the coach's first name. No full stop.")
    }

    private static func names(_ workouts: [PlannedWorkout]) -> String {
        workouts.map(\.displayedName).formatted(.list(type: .and))
    }

    // MARK: Already here, or switched off

    static func alreadySaved(_ receipt: CoachLinkReceipt) -> String {
        let day = day(receipt.savedAt)
        switch receipt.kind {
        case .plan:
            return String(localized: "coachLink.again.plan", defaultValue: "You saved this plan on \(day). Tapping the link again changed nothing.",
                          comment: "A coach's link that was opened before. Argument: a day such as 'Fri 11 Dec'.")
        case .recipe:
            return String(localized: "coachLink.again.recipe", defaultValue: "You saved this recipe on \(day). Tapping the link again changed nothing.",
                          comment: "A coach's link that was opened before. Argument: a day such as 'Fri 11 Dec'.")
        }
    }

    /// A coach's name inside a sentence, or words for one who has none.
    static func called(_ name: String) -> String {
        name.isEmpty ? String(localized: "coachLink.thisCoach", defaultValue: "this coach",
                              comment: "Stands in for a coach's name inside a sentence when there is none: 'Plans from this coach are off'")
            : name
    }

    static func offTitle(_ name: String) -> String {
        String(localized: "coachLink.receiveOff.title", defaultValue: "Plans from \(called(name)) are off",
               comment: "Title of the page for a link from a coach whose links the person switched off. Argument: the coach's first name.")
    }

    static func offSentence(_ name: String) -> String {
        String(localized: "coachLink.receiveOff.sentence",
               defaultValue: "You switched off “Receive plans and recipes” for \(called(name)). Nothing was opened or saved.",
               comment: "A link from a coach whose links are off. Argument: the coach's first name. The quoted words are the switch's name.")
    }

    static func offNote(_ name: String) -> String {
        String(localized: "coachLink.receiveOff.note",
               defaultValue: "The switch is on \(called(name))’s page, in Settings under Your coach. If you turn it on now, the link still works.",
               comment: "Where the switch for a coach's links is. Argument: the coach's first name.")
    }

    // MARK: What didn't happen

    static var nothingChanged: String {
        String(localized: "coachLink.off.sentence", defaultValue: "Nothing was saved or changed.", comment: "Under 'Fernlet can’t open this link'")
    }

    static var savingFailed: String {
        String(localized: "coachLink.notSaved.sentence", defaultValue: "Something went wrong with saving on this iPhone. Nothing was changed.",
               comment: "Fernlet could not read or write its own files on the phone while it opened a coach's link")
    }

    static var notWritten: String {
        String(localized: "coachLink.problem.notSaved", defaultValue: "Fernlet couldn’t save this. Nothing was changed, so you can try again.",
               comment: "A coach's plan was not saved, or could not be put aside: the phone could not be written to")
    }

    // MARK: Waiting, and the switch

    static var needsDecision: String {
        String(localized: "coachLink.decide.title", defaultValue: "Needs your decision", comment: "Title of the page with the questions about a coach's plan")
    }

    static func waiting(_ coach: String) -> String {
        guard !coach.isEmpty else {
            return String(localized: "coachLink.waiting.titleNoName", defaultValue: "A plan is waiting",
                          comment: "The Move page's card for a coach's plan the person put aside, when it gives no name")
        }
        return String(localized: "coachLink.waiting.title", defaultValue: "A plan from \(coach) is waiting",
                      comment: "The Move page's card for a coach's plan the person put aside. Argument: the coach's first name.")
    }

    static func waitingDetail(_ title: String) -> String {
        String(localized: "coachLink.waiting.detail", defaultValue: "\(title). It isn’t saved yet.",
               comment: "Under the Move page's card for a plan that waits. Argument: the plan's name.")
    }

    static func receiveDetail(_ coach: String) -> String {
        String(localized: "coachLink.receive.detail", defaultValue: "From \(coach), in person or as a link",
               comment: "Under the switch 'Receive plans and recipes'. Argument: the coach's first name.")
    }

    // MARK: A recipe

    static func servings(_ payload: SharedRecipePayload) -> String {
        let servings = String(localized: "\(payload.servings) servings",
                              comment: "How many servings a saved recipe makes, under its name when it is offered as an ingredient of another recipe")
        guard let calories = calories(payload) else { return servings }
        return String(localized: "coachLink.recipe.size", defaultValue: "\(servings), \(calories) cal a serving",
                      comment: "Under a recipe's name. Arguments: a count such as '4 servings', then the calories in each.")
    }

    /// The calories of one serving; nil when the recipe gives no nutrition.
    static func calories(_ payload: SharedRecipePayload) -> Int? {
        let items = payload.ingredients
        let whole = PreciseMacros(
            protein: items.reduce(0) { $0 + Double($1.protein) }, carbs: items.reduce(0) { $0 + Double($1.carbs) },
            fat: items.reduce(0) { $0 + Double($1.fat) }, alcohol: items.reduce(0) { $0 + Double($1.alcohol ?? 0) },
            fiber: items.reduce(0) { $0 + Double($1.fiber ?? 0) })
        let each = whole.calories / Double(max(payload.servings, 1))
        return each >= 1 && each < 100_000 ? Int(each.rounded()) : nil
    }

    /// "1 cup": the amount as the recipe page writes it.
    static func amount(_ ingredient: SharedRecipeIngredient) -> String {
        "\(RecipeQuantityDisplay.display(ingredient.quantity)) \(RecipePortionWords.shown(ingredient.unit, count: ingredient.quantity))"
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: Refusals

    static func tooOld() -> String {
        String(localized: "coachLink.expired.sentence",
               defaultValue: "A link works for \(days(CoachLinkLimits.daysBeforeExpiry)). Nothing was saved or changed.",
               comment: "A coach's link that is too old to open. Argument: a count such as '90 days'.")
    }
}
