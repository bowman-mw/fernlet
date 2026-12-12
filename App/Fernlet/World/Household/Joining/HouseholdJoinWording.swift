// HouseholdJoinWording.swift
// Fernlet
//
// The joining screens' sentences that depend on who is there, apart from the views so they can be tested:
// which names a button or a title carries, where "you" stands in a picture's list, and which approved sentence
// an ask uses for one person or several.

import FernletSocial
import Foundation

/// The joining screens' sentences that depend on who is there.
nonisolated enum HouseholdJoinWording {
    /// "Ask Rae and Sam", or the dimmed "Ask" while nobody is ticked.
    static func askButton(_ names: [String]) -> LocalizedStringResource {
        guard !names.isEmpty else { return HouseholdJoinCopy.askNobody }
        return HouseholdJoinCopy.ask(HouseholdJoinCopy.names(names))
    }

    /// The others with you among them, as a picture draws them: you in the middle ("Rae, you and Sam"), never
    /// first unless you are alone.
    static func withYou<Element>(_ others: [Element], you: Element) -> [Element] {
        guard !others.isEmpty else { return [you] }
        var all = others
        all.insert(you, at: max(1, others.count / 2))
        return all
    }

    /// `text` with its first letter in upper case ("You and Mike"), for a list that starts with "you".
    static func capitalizedFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).localizedUppercase + text.dropFirst()
    }

    /// "Rae, you and Sam in front of the house": the people asked, you among them.
    static func inFrontLabel(others: [String]) -> String {
        let names = withYou(others, you: HouseholdJoinCopy.plain(HouseholdJoinCopy.you))
        return HouseholdJoinCopy.plain(HouseholdJoinCopy.inFrontOfTheHouse(capitalizedFirst(HouseholdJoinCopy.names(names))))
    }

    /// "Mike in the house": the people who live there, as the ask shows them.
    static func insideLabel(residents: [String]) -> String {
        HouseholdJoinCopy.plain(HouseholdJoinCopy.inTheHouse(HouseholdJoinCopy.names(residents)))
    }

    /// "You and Mike in the house": you, then the people who lived there, once you are in.
    static func insideLabel(youAnd residents: [String]) -> String {
        let names = [HouseholdJoinCopy.plain(HouseholdJoinCopy.you)] + residents
        return HouseholdJoinCopy.plain(HouseholdJoinCopy.inTheHouse(capitalizedFirst(HouseholdJoinCopy.names(names))))
    }

    /// The ask's two sentences, as one line: "Mike asked you and Sam, here in person. So far, Mike lives there."
    static func askLine(_ card: HouseholdAskCard) -> String {
        let asked = card.alsoAsked.isEmpty
            ? HouseholdJoinCopy.askedYou(card.host.name)
            : HouseholdJoinCopy.askedYouAnd(card.host.name, others: HouseholdJoinCopy.names(card.alsoAsked))
        let names = card.residents.map(\.name)
        let living = names.count > 1
            ? HouseholdJoinCopy.soFarLive(HouseholdJoinCopy.names(names))
            : HouseholdJoinCopy.soFarLives(names.first ?? card.host.name)
        return HouseholdJoinCopy.plain(asked) + " " + HouseholdJoinCopy.plain(living)
    }

    /// The ask's line for how the household shares food.
    static func sharingLine(_ sharing: HouseholdSharing) -> LocalizedStringResource {
        switch sharing {
        case .mostMeals: HouseholdJoinCopy.theyShareMostMeals
        case .basics: HouseholdJoinCopy.theyShareTheBasics
        }
    }

    /// The title of How does … share food?: the household's name, or "How you share food" before it has one.
    static func shareTitle(_ household: String) -> LocalizedStringResource {
        let name = household.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return HouseholdJoinCopy.howYouShareFood }
        return HouseholdJoinCopy.shareTitle(name)
    }

    /// The label over Who is …?: "Who is Mia?" for a friend, "Who is this?" for someone new to this device.
    static func whoIs(_ candidate: HouseholdJoinCandidate) -> LocalizedStringResource {
        guard candidate.relation != .newToThisDevice else { return HouseholdJoinCopy.whoIsThis }
        return HouseholdJoinCopy.whoIs(candidate.face.name)
    }

    /// The line under Someone new here: "Mia gets a place in the household", or "They get …" for someone new to
    /// this device.
    static func getsAPlace(_ candidate: HouseholdJoinCandidate) -> LocalizedStringResource {
        guard candidate.relation != .newToThisDevice else { return HouseholdJoinCopy.theyGetAPlace }
        return HouseholdJoinCopy.getsAPlace(candidate.face.name)
    }

    /// The add sheet's note: "Mia is asked first, and sees who lives here." (or the plural); `nil` for nobody.
    static func askedFirst(_ names: [String]) -> LocalizedStringResource? {
        guard let first = names.first else { return nil }
        guard names.count > 1 else { return HouseholdJoinCopy.askedFirst(first) }
        return HouseholdJoinCopy.askedFirstPlural(HouseholdJoinCopy.names(names))
    }

    /// The name the share sheet and the ask carry: trimmed, at most an ask's 60 characters.
    static func householdName(_ typed: String) -> String {
        String(typed.trimmingCharacters(in: .whitespacesAndNewlines).prefix(HouseholdJoinAsk.maxNameLength))
    }
}
