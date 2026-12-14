// HouseholdGymCopy+Notices.swift
// Fernlet
//
// What the home gym says by itself (step 3d): New here, This list just changed, what waits, what today's plan uses and is gone, and
// the note after leaving. Approved on 2026-12-13; a line marked NEW was not on the drawings.

import Foundation

nonisolated extension HouseholdGymCopy {
    // MARK: - On the list
    /// "Nothing here yet"
    static let emptyTitle = LocalizedStringResource(
        "household.gym.empty", defaultValue: "Nothing here yet", comment: "Equipment page: the household's list is empty")
    /// "Tick what's in the room. Until then, suggestions here use only your body weight."
    static let emptyLine = LocalizedStringResource(
        "household.gym.empty.line", defaultValue: "Tick what's in the room. Until then, suggestions here use only your body weight.",
        comment: "Equipment page, under 'Nothing here yet'")
    /// "Suggestions still use this list, but you can't change it."
    static let pausedLine = LocalizedStringResource(
        "household.gym.paused.line", defaultValue: "Suggestions still use this list, but you can't change it.",
        comment: "Equipment page, under 'Maple Street is paused'")
    /// "It goes when this iPhone is online."
    static func oneWaits(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.waiting.one", defaultValue: "It goes when this \(device) is online.",
            comment: "Equipment page, under '1 change is waiting'; the device's word, e.g. 'this iPhone'")
    }
    /// "Your changes to the home gym wait here until you sign in to iCloud in the Settings app."
    static let noICloudLine = LocalizedStringResource(
        "household.gym.noICloud.line", defaultValue: "Your changes to the home gym wait here until you sign in to iCloud in the Settings app.",
        comment: "Equipment page, under 'No iCloud on this iPhone'. 'the Settings app' is Apple's Settings app.")

    // MARK: - New here
    /// "New here: a 53 lb kettlebell"
    static func new(_ what: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.new", defaultValue: "New here: \(what)",
            comment: "Equipment page: what somebody in the household put on the list, e.g. 'Weight bench' or 'a 53 lb kettlebell'")
    }
    /// "Your next plan can use it.", in the number and gender of what is new.
    static func newLine(_ grammar: HouseholdGymGrammar) -> LocalizedStringResource {
        switch grammar {
        case .one:
            LocalizedStringResource("household.gym.new.line.it", defaultValue: "Your next plan can use it.",
                                    comment: "Under 'New here: …', one thing, masculine in Spanish (el banco). NEW in Spanish: the drawing has the feminine")
        case .oneFeminine:
            LocalizedStringResource("household.gym.new.line.it.feminine", defaultValue: "Your next plan can use it.",
                                    comment: "Under 'New here: …', one thing, feminine in Spanish (una kettlebell)")
        case .oneMat:
            LocalizedStringResource("household.gym.new.line.it.mat", defaultValue: "Your next plan can use it.",
                                    comment: "Under 'New here: Yoga mat': feminine in Spain (la esterilla), masculine in Mexico (el mat). NEW in Spanish")
        case .several:
            LocalizedStringResource("household.gym.new.line.them", defaultValue: "Your next plan can use them.",
                                    comment: "Under 'New here: …', several things, masculine in Spanish. NEW, not on the approved drawings")
        case .severalFeminine:
            LocalizedStringResource("household.gym.new.line.them.feminine", defaultValue: "Your next plan can use them.",
                                    comment: "Under 'New here: …', several things, feminine in Spanish (las mancuernas). NEW, not on the approved drawings")
        }
    }

    // MARK: - This list just changed
    /// "This list just changed"
    static let changedTitle = LocalizedStringResource(
        "household.gym.changed", defaultValue: "This list just changed",
        comment: "Equipment page: somebody else in the household changed the list while it is open here")
    /// "Weight bench was taken off."
    static func takenOff(_ what: String, _ grammar: HouseholdGymGrammar) -> LocalizedStringResource {
        grammar.isSeveral
            ? LocalizedStringResource("household.gym.changed.off.many", defaultValue: "\(what) were taken off.",
                                      comment: "Under 'This list just changed': one entry that is a plural, e.g. 'Dumbbells' or '15 lb dumbbells'. NEW, not on the approved drawings")
            : LocalizedStringResource("household.gym.changed.off.one", defaultValue: "\(what) was taken off.",
                                      comment: "Under 'This list just changed': one entry, e.g. 'Weight bench'")
    }
    /// "Weight bench was added."
    static func putOn(_ what: String, _ grammar: HouseholdGymGrammar) -> LocalizedStringResource {
        grammar.isSeveral
            ? LocalizedStringResource("household.gym.changed.on.many", defaultValue: "\(what) were added.",
                                      comment: "Under 'This list just changed': one entry that is a plural, e.g. 'Dumbbells'. NEW, not on the approved drawings")
            : LocalizedStringResource("household.gym.changed.on.one", defaultValue: "\(what) was added.",
                                      comment: "Under 'This list just changed': one entry, e.g. 'Weight bench'. NEW, not on the approved drawings")
    }
    /// "A few things are different now."
    static let changedSeveral = LocalizedStringResource(
        "household.gym.changed.several", defaultValue: "A few things are different now.",
        comment: "Under 'This list just changed': more than one entry, or another number of plates. NEW, not on the approved drawings")
    /// "What you've changed is still here."
    static let changedYoursStays = LocalizedStringResource(
        "household.gym.changed.yours", defaultValue: "What you've changed is still here.",
        comment: "Under 'This list just changed', last sentence, when the person has changes of their own that are not saved yet")

    // MARK: - Today's plan uses something that is gone
    /// "The home gym doesn't have a 53 lb kettlebell now"
    static func goneWeight(_ what: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.gone.weight", defaultValue: "The home gym doesn't have \(what) now",
            comment: "Over today's plan: a weight the plan uses was taken off the household's list, e.g. 'a 53 lb kettlebell'. NEW, not on the approved drawings")
    }
    /// "Some things aren't in the home gym now"
    static let goneSeveral = LocalizedStringResource(
        "household.gym.gone.several", defaultValue: "Some things aren't in the home gym now",
        comment: "Over today's plan: several things the plan uses were taken off the household's list. NEW, not on the approved drawings")
    /// "The weights in the home gym are different now"
    static let goneChanged = LocalizedStringResource(
        "household.gym.gone.changed", defaultValue: "The weights in the home gym are different now",
        comment: "Over today's plan: the bar has another weight, or there are fewer pairs of a plate, and the plan uses a weight that can't be made now. NEW, not on the approved drawings")
    /// "Today's plan uses it.", in the number and gender of what is gone.
    static func goneLine(_ grammar: HouseholdGymGrammar) -> LocalizedStringResource {
        switch grammar {
        case .one:
            LocalizedStringResource("household.gym.gone.line.it", defaultValue: "Today's plan uses it.",
                                    comment: "Under 'The weight bench isn't in the home gym now', one thing, masculine in Spanish")
        case .oneFeminine:
            LocalizedStringResource("household.gym.gone.line.it.feminine", defaultValue: "Today's plan uses it.",
                                    comment: "Under 'The exercise bike isn't in the home gym now', one thing, feminine in Spanish. NEW in Spanish")
        case .oneMat:
            LocalizedStringResource("household.gym.gone.line.it.mat", defaultValue: "Today's plan uses it.",
                                    comment: "Under 'The yoga mat isn't in the home gym now': feminine in Spain (la esterilla), masculine in Mexico (el mat). NEW in Spanish")
        case .several:
            LocalizedStringResource("household.gym.gone.line.them", defaultValue: "Today's plan uses them.",
                                    comment: "Under 'Some things aren't in the home gym now', several, masculine in Spanish. NEW, not on the approved drawings")
        case .severalFeminine:
            LocalizedStringResource("household.gym.gone.line.them.feminine", defaultValue: "Today's plan uses them.",
                                    comment: "Under 'The dumbbells aren't in the home gym now', several, feminine in Spanish. NEW, not on the approved drawings")
        }
    }
    /// "Update today's plan"
    static let updatePlan = LocalizedStringResource(
        "household.gym.gone.update", defaultValue: "Update today's plan",
        comment: "Button: rebuilds the workouts of today's plan that haven't started")
    /// "Leave it as it is"
    static let keepPlan = LocalizedStringResource(
        "household.gym.gone.keep", defaultValue: "Leave it as it is",
        comment: "Button: today's plan stays, though something it uses is gone")

    // MARK: - After leaving
    /// "Home setup uses your own list again"
    static func leftTitle(_ place: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.left", defaultValue: "\(place) uses your own list again",
            comment: "Your spaces, after leaving a household: the place that used the household's list")
    }
    /// "Home setup has a list of its own now"
    static func leftCopyTitle(_ place: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.left.copy", defaultValue: "\(place) has a list of its own now",
            comment: "Your spaces, after leaving a household: the place never had a list of its own. NEW, not on the approved drawings")
    }
    /// "You left Maple Street."
    static func youLeft(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.left.you", defaultValue: "You left \(household).",
            comment: "Under 'Home setup uses your own list again', first sentence; the household's name")
    }
    /// "You're not in Maple Street any more."
    static func youAreOut(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.left.out", defaultValue: "You're not in \(household) any more.",
            comment: "Under 'Home setup uses your own list again', first sentence, when the person didn't leave by themself. NEW, not on the approved drawings")
    }
    /// "It has the 5 things you had before."
    static func leftThings(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.left.things", defaultValue: "It has the \(count) things you had before.",
            comment: "Under 'Home setup uses your own list again', second sentence: how many pieces of equipment the place has. Needs plural forms.")
    }
    /// "It keeps a copy of the household's list, yours to change."
    static let leftCopyLine = LocalizedStringResource(
        "household.gym.left.copy.line", defaultValue: "It keeps a copy of the household's list, yours to change.",
        comment: "Under 'Home setup has a list of its own now', second sentence. NEW, not on the approved drawings")

    // MARK: - A weight by its name, inside a sentence
    /// "15 lb dumbbells"
    static func dumbbells(_ weight: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.thing.dumbbells", defaultValue: "\(weight) dumbbells",
            comment: "A pair of dumbbells by the weight of one, inside a sentence: 'New here: 15 lb dumbbells'. NEW, not on the approved drawings")
    }
    /// "a 53 lb kettlebell", "an 18 lb kettlebell"
    static func kettlebell(_ weight: String, an: Bool) -> LocalizedStringResource {
        an ? LocalizedStringResource("household.gym.thing.kettlebell.an", defaultValue: "an \(weight) kettlebell",
                                     comment: "A kettlebell inside a sentence, for a weight that starts with a vowel sound in English (8, 11, 18, 80 lb)")
            : LocalizedStringResource("household.gym.thing.kettlebell", defaultValue: "a \(weight) kettlebell",
                                      comment: "A kettlebell inside a sentence: 'New here: a 53 lb kettlebell'")
    }
    /// "a 45 lb bar"
    static func bar(_ weight: String, an: Bool) -> LocalizedStringResource {
        an ? LocalizedStringResource("household.gym.thing.bar.an", defaultValue: "an \(weight) bar",
                                     comment: "A barbell's bar inside a sentence, for a weight that starts with a vowel sound in English. NEW, not on the approved drawings")
            : LocalizedStringResource("household.gym.thing.bar", defaultValue: "a \(weight) bar",
                                      comment: "A barbell's bar inside a sentence: 'New here: a 45 lb bar'. NEW, not on the approved drawings")
    }
    /// "45 lb plates"
    static func plates(_ weight: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.gym.thing.plates", defaultValue: "\(weight) plates",
            comment: "Weight plates of one size, inside a sentence: 'New here: 45 lb plates'. NEW, not on the approved drawings")
    }
}
