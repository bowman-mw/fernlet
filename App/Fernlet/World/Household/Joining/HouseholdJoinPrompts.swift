// HouseholdJoinPrompts.swift
// Fernlet
//
// When joining isn't possible (`e_in`, `e_full`, `e_acct`, `e_has`, `f_many`, `ipadadd`): household spec section
// 15, approved 2026-12-03. Each is a serious framed prompt (`fernletPrompt(.serious)`: plain, buttons stacked,
// closed only by a button), said only to the person it concerns: "You're in Cedar House" only to the person asked
// (the one asking sees Not yet), the others only to the person asking.

import FernletSocial
import FernletUI
import SwiftUI

/// Why joining or adding can't go on, as a prompt says it.
nonisolated enum HouseholdJoinProblem: Equatable, Sendable {
    /// `e_in`: the person asked is in another household. Their own household, who asked, and the one asked to.
    case inAnotherHousehold(own: String, asker: String, asked: String)
    /// `e_full`: eight people are in.
    case full(household: String)
    /// `e_acct`: the person's iCloud account is one somebody here already uses.
    case sameAccount
    /// `e_has`: this iCloud may already hold a household (another device's, or one left in the last 30 days).
    case mayAlreadyBeInOne
    /// `f_many`: this device has signed as many changes to who lives here as one device may.
    case cannotAddMore
    /// `ipadadd`: an iPad can't meet people.
    case iPadCannotMeet

    /// The prompt for a refusal the joining exchange reported on the asking device, or `nil` for one no prompt
    /// is drawn for (the person asked sees the ask end, and the asker's row stays Not yet).
    static func asker(_ refusal: HouseholdJoinRefusal, household: String) -> HouseholdJoinProblem? {
        switch refusal {
        case .householdFull: .full(household: household)
        case .sameAccount: .sameAccount
        case .rosterFull: .cannotAddMore
        case .tooManyDevices, .alreadyIn, .notIn, .tooLarge, .unavailable: nil
        }
    }

    /// The title.
    var title: LocalizedStringResource {
        switch self {
        case .inAnotherHousehold(let own, _, _): HouseholdJoinCopy.youreIn(own)
        case .full(let household): HouseholdJoinCopy.isFull(household)
        case .sameAccount: HouseholdJoinCopy.sameAccountTitle
        case .mayAlreadyBeInOne: HouseholdJoinCopy.mayAlreadyBeInOneTitle
        case .cannotAddMore: HouseholdJoinCopy.cannotAddMoreTitle
        case .iPadCannotMeet: HouseholdJoinCopy.iPadCannotMeetTitle
        }
    }

    /// The line under the title.
    var message: LocalizedStringResource {
        switch self {
        case .inAnotherHousehold(let own, let asker, let asked): HouseholdJoinCopy.inAnotherMessage(own: own, asker: asker, asked: asked)
        case .full: HouseholdJoinCopy.fullMessage
        case .sameAccount: HouseholdJoinCopy.sameAccountMessage
        case .mayAlreadyBeInOne: HouseholdJoinCopy.mayAlreadyBeInOneMessage
        case .cannotAddMore: HouseholdJoinCopy.cannotAddMoreMessage
        case .iPadCannotMeet: HouseholdJoinCopy.iPadCannotMeetMessage
        }
    }

    /// The answers, in the drawing's order (the main answer first, the way out last).
    var answers: [HouseholdJoinAnswer] {
        switch self {
        case .sameAccount: [.addMyOwnDevice, .ok]
        case .mayAlreadyBeInOne: [.addThisDeviceToIt, .goOnAnyway, .cancel]
        case .inAnotherHousehold, .full, .cannotAddMore, .iPadCannotMeet: [.ok]
        }
    }
}

/// One answer on a joining prompt.
nonisolated enum HouseholdJoinAnswer: Equatable, Sendable {
    /// "OK": closes the prompt.
    case ok
    /// "Add my own device" (`e_acct`): the person's own device goes in with the codes instead.
    case addMyOwnDevice
    /// "Add this device to it" (`e_has`): this device joins the household its iCloud holds, with the codes.
    case addThisDeviceToIt
    /// "Go on anyway" (`e_has`): start a new household all the same.
    case goOnAnyway
    /// "Cancel" (`e_has`): nothing starts.
    case cancel

    /// The button's words.
    var title: LocalizedStringResource {
        switch self {
        case .ok: HouseholdJoinCopy.ok
        case .addMyOwnDevice: HouseholdJoinCopy.addMyOwnDevice
        case .addThisDeviceToIt: HouseholdJoinCopy.addThisDeviceToIt
        case .goOnAnyway: HouseholdJoinCopy.goOnAnyway
        case .cancel: HouseholdJoinCopy.cancel
        }
    }

    /// How the prompt draws it beside other answers: the main answer in the accent, the way out (OK, Cancel)
    /// last and plain. A prompt's only answer is its main one (``FernletPromptRole/plain``).
    var role: FernletPromptRole {
        switch self {
        case .ok: .cancel
        case .addMyOwnDevice, .addThisDeviceToIt: .main
        case .goOnAnyway: .plain
        case .cancel: .cancel
        }
    }

    /// The automation identifier.
    var identifier: String {
        switch self {
        case .ok: "household.prompt.ok"
        case .addMyOwnDevice: "household.prompt.addMyOwnDevice"
        case .addThisDeviceToIt: "household.prompt.addThisDevice"
        case .goOnAnyway: "household.prompt.goOnAnyway"
        case .cancel: "household.prompt.cancel"
        }
    }
}

extension View {
    /// Raises the serious prompt for `problem` while it is set; any answer clears it, then `onAnswer` hears which.
    func householdJoinPrompt(_ problem: Binding<HouseholdJoinProblem?>,
                             onAnswer: @escaping (HouseholdJoinProblem, HouseholdJoinAnswer) -> Void = { _, _ in }) -> some View {
        modifier(HouseholdJoinPromptModifier(problem: problem, onAnswer: onAnswer))
    }
}

/// Implements ``SwiftUICore/View/householdJoinPrompt(_:onAnswer:)``.
struct HouseholdJoinPromptModifier: ViewModifier {
    @Binding var problem: HouseholdJoinProblem?
    let onAnswer: (HouseholdJoinProblem, HouseholdJoinAnswer) -> Void

    func body(content: Content) -> some View {
        let shown = problem
        content.fernletPrompt(Text(shown?.title ?? HouseholdJoinCopy.ok),
                              isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } }),
                              presenting: shown, tone: .serious) { asked in
            asked.answers.map { answer in
                FernletPromptButton(Text(answer.title), role: asked.answers.count == 1 ? .plain : answer.role,
                                    identifier: answer.identifier) {
                    onAnswer(asked, answer)
                }
            }
        } message: { asked in
            Text(asked.message)
        }
    }
}

// MARK: - The prompts' words

nonisolated extension HouseholdJoinCopy {
    /// "You're in Cedar House" (`e_in`).
    static func youreIn(_ own: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.inAnother.title", defaultValue: "You're in \(own)",
                                comment: "Prompt to the person asked who is in another household: its name")
    }

    /// "Mike asked you to join Maple Street. You can be in one household at a time, so leave Cedar House first."
    static func inAnotherMessage(own: String, asker: String, asked: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.join.inAnother.message",
            defaultValue: "\(asker) asked you to join \(asked). You can be in one household at a time, so leave \(own) first.",
            comment: "Prompt to the person asked who is in another household: who asked (first name), the household asked to, then their own household")
    }

    /// "Maple Street is full" (`e_full`).
    static func isFull(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.join.full.title", defaultValue: "\(household) is full",
                                comment: "Prompt when a household already has 8 people: its name")
    }

    static let fullMessage = LocalizedStringResource(
        "household.join.full.message",
        defaultValue: "A household holds 8 people. Someone has to leave before you can add another.",
        comment: "Prompt when a household already has 8 people (8 is the fixed limit)")
    static let sameAccountTitle = LocalizedStringResource(
        "household.join.sameAccount.title", defaultValue: "That's the same iCloud account",
        comment: "Prompt when the person asked uses an iCloud account somebody in the household already uses")
    static let sameAccountMessage = LocalizedStringResource(
        "household.join.sameAccount.message",
        defaultValue: "If it's your own device, add it from your other one. If it's someone else's, they need their own Apple Account.",
        comment: "Prompt: same iCloud account; 'Apple Account' is Apple's name for the account")
    static let addMyOwnDevice = LocalizedStringResource(
        "household.join.sameAccount.addMyOwnDevice", defaultValue: "Add my own device",
        comment: "Same iCloud account prompt: adds the person's own device with codes instead")
    static let mayAlreadyBeInOneTitle = LocalizedStringResource(
        "household.join.mayHave.title", defaultValue: "You may already be in a household",
        comment: "Prompt when starting a household while this iCloud may already hold one")
    static let mayAlreadyBeInOneMessage = LocalizedStringResource(
        "household.join.mayHave.message",
        defaultValue: "Your iCloud has one from another device, or from one you left in the last 30 days.",
        comment: "Prompt: this iCloud holds a household from another device, or one left in the last 30 days")
    static let addThisDeviceToIt = LocalizedStringResource(
        "household.join.mayHave.addThisDevice", defaultValue: "Add this device to it",
        comment: "You may already be in a household prompt: adds this device to that household with codes")
    static let goOnAnyway = LocalizedStringResource(
        "household.join.mayHave.goOnAnyway", defaultValue: "Go on anyway",
        comment: "You may already be in a household prompt: starts a new household all the same")
    static let cannotAddMoreTitle = LocalizedStringResource(
        "household.join.cannotAddMore.title", defaultValue: "This device can't add anyone else",
        comment: "Prompt when this device has signed as many changes to who lives in the household as it may")
    static let cannotAddMoreMessage = LocalizedStringResource(
        "household.join.cannotAddMore.message",
        defaultValue: "It has made as many changes to who lives here as it can. Anyone else here can do it.",
        comment: "Prompt: this device can't add anyone else; another person in the household can")
    static let iPadCannotMeetTitle = LocalizedStringResource(
        "household.join.iPad.title", defaultValue: "This iPad can't meet people",
        comment: "Prompt on an iPad when adding someone: an iPad can't meet someone new")
    static let iPadCannotMeetMessage = LocalizedStringResource(
        "household.join.iPad.message", defaultValue: "Use your iPhone to add someone. Anyone else here can add them too.",
        comment: "Prompt on an iPad: add people from the iPhone")
}
