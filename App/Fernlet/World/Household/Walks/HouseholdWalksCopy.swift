// HouseholdWalksCopy.swift
// Fernlet
//
// The words of walks together (household step 4c), from the drawings (`s4c.js`, `words_4c.txt`): the blue button's card, the walk
// bar and Move. Names are first names as the household or the hangout shows them; lists are the person's language's own list.

import Foundation

/// The words of walks together.
nonisolated enum HouseholdWalksCopy {
    /// "Let people join": the card's switch.
    static let letPeopleJoin = LocalizedStringResource(
        "household.walks.letPeopleJoin", defaultValue: "Let people join",
        comment: "The question as a walk starts, and the blue button's card on a walk: a switch; on, people in the household and friends in the hangout close by may join this walk (Spanish: Dejar que se unan)")

    /// "Maple Street, and friends in your hangout": who can join, under the switch.
    static func reach(household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.walks.reach", defaultValue: "\(household), and friends in your hangout",
                                comment: "Under 'Let people join': who can join the walk; the household's name, e.g. 'Maple Street, and friends in your hangout'")
    }

    /// The switch's line when catching up in person is off on this device: only the hangout can see the walk.
    static func reachHangoutOnly(household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.walks.reach.hangoutOnly",
                                defaultValue: "Friends in your hangout. Catch up in person is off, so \(household) can't see it.",
                                comment: "Under 'Let people join', when Catch up in person is off on this iPhone; the household's name")
    }

    /// "Join Mike's walk"
    static func join(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.walks.join", defaultValue: "Join \(name)'s walk",
                                comment: "The blue button's card: joins the walk of the person named, by starting one's own walk with them")
    }

    /// "Close by now": under a walk to join, just started or opened to others on the way.
    static let closeBy = LocalizedStringResource(
        "household.walks.closeBy", defaultValue: "Close by now",
        comment: "The blue button's card: under 'Join Mike's walk'; the person named is close by and lets people join their walk")

    /// "Let people close by join your walk": under "Friends nearby" while on one's own walk.
    static let openWalk = LocalizedStringResource(
        "household.walks.open.detail", defaultValue: "Let people close by join your walk",
        comment: "The blue button's card while on one's own walk, under 'Friends nearby': from then on friends in the hangout and the household close by may join it")

    /// "Mike is on a walk", "Mike and Sam are walking": the card's heading over walks to join. `locale` is how the names
    /// are listed: three are "Mike, Sam, and Rae" in American English and "Mike, Sam and Rae" in Canadian or British.
    static func heading(_ names: [String], locale: Locale = .current) -> String {
        guard names.count > 1 else {
            let name = names.first ?? ""
            return String(localized: "household.walks.isOnAWalk", defaultValue: "\(name) is on a walk",
                          comment: "The blue button's card heading: one person close by is on a walk this person may join")
        }
        let list = names.formatted(.list(type: .and).locale(locale))
        return String(localized: "household.walks.areWalking", defaultValue: "\(list) are walking",
                      comment: "The blue button's card heading: two or more people close by are walking; their names as a list, e.g. 'Mike and Sam are walking'")
    }

    /// "Walk with Mike": on one's own walk, adds Mike to it.
    static func walkWith(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.walks.walkWith", defaultValue: "Walk with \(name)",
                                comment: "The blue button's card while on one's own walk: adds the person named to it; nothing restarts")
    }

    /// "Yours keeps going. Mike is added to it."
    static func keepsGoing(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.walks.keepsGoing", defaultValue: "Yours keeps going. \(name) is added to it.",
                                comment: "The blue button's card while on one's own walk, under 'Walk with Mike'")
    }

    /// "Mike's walk isn't close by anymore": the walk to join went.
    static func notCloseBy(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.walks.notCloseBy", defaultValue: "\(name)'s walk isn't close by anymore",
                                comment: "The blue button's card: the walk the person tapped, or was looking at, is no longer offered")
    }

    /// "You can start your own."
    static let startYourOwn = LocalizedStringResource(
        "household.walks.startYourOwn", defaultValue: "You can start your own.",
        comment: "The blue button's card, under 'Mike's walk isn't close by anymore'")

    /// "Rae came too!": on the walker's bar for 30 seconds, and said once by VoiceOver.
    static func cameToo(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.walks.cameToo", defaultValue: "\(name) came too!",
                                comment: "The walk bar: the person named joined this walk (Spanish: ¡Rae también ha venido!)")
    }

    /// "With Rae", "With Rae and Sam": the walk bar and Move.
    static func with(_ names: [String]) -> LocalizedStringResource {
        let list = names.formatted(.list(type: .and))
        return LocalizedStringResource("household.walks.with", defaultValue: "With \(list)",
                                       comment: "The walk bar and Move: the people who walked together with this person; their names as a list")
    }

    /// "Ending yours doesn't end Mike's.": on the bar of a walk that joined Mike's.
    static func endingYours(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("household.walks.endingYours", defaultValue: "Ending yours doesn't end \(name)'s.",
                                comment: "The walk bar of someone who joined Mike's walk: each phone has its own walk")
    }
}
