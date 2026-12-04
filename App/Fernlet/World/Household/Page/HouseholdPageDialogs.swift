// HouseholdPageDialogs.swift
// Fernlet
//
// The dialogs the household page raises by itself, from where this device stands (household spec section 15):
// taken out (`o_out`, never by whom), left on another device (`o_left`), this device removed elsewhere (`o_dev`),
// the keys missing after Fernlet was put back (`o_keys`), this person's things gone from iCloud (`gone`), and
// nobody else's things found once a day has passed (`every`). Each shows once a standing, until answered.

import FernletUI
import SwiftUI

/// A dialog the household page raises by itself.
nonisolated enum HouseholdStandingDialog: Equatable {
    /// This device is out (`o_out`, `o_left`, `o_dev`).
    case out(HouseholdEnding)
    /// This device needs the household's keys (`o_keys`).
    case keys
    /// This person's things are gone from iCloud (`gone`).
    case gone
    /// iCloud shows none of the others, and a day has passed (`every`).
    case nobody

    /// The dialog `standing` asks for, if any. Leaving or removing this device here says nothing.
    init?(_ standing: HouseholdStanding) {
        switch standing {
        case .out(.takenOut), .out(.leftOnAnotherDevice), .out(.removedElsewhere):
            guard case .out(let ending) = standing else { return nil }
            self = .out(ending)
        case .ownThingsGone: self = .gone
        case .nobodyFound(askingToLeave: true): self = .nobody
        default: return nil
        }
    }
}

/// How a dialog was answered: the host's closure ran, or Leave opens the Leave sheet.
nonisolated enum HouseholdDialogAnswer: Equatable {
    /// Answered; nothing more on the page.
    case done
    /// Leave: the page opens the Leave sheet.
    case leave
}

/// Raises the standing's dialog (``HouseholdStandingDialog``) as a serious prompt.
struct HouseholdStandingDialogs: ViewModifier {
    let model: HouseholdScreenModel
    let dialog: HouseholdStandingDialog?
    let handlers: HouseholdPageHandlers
    let answer: (HouseholdDialogAnswer) -> Void

    func body(content: Content) -> some View {
        // Every button answers (a serious prompt closes only by a button), so the flag follows the standing alone:
        // a second dialog due behind the first (the keys, after things gone) rises once the first has gone.
        content.fernletPrompt(title, isPresented: Binding(get: { dialog != nil }, set: { _ in }), tone: .serious) {
            buttons
        } message: {
            message
        }
    }

    // MARK: - Words

    private var title: Text {
        switch dialog {
        case .out(.leftOnAnotherDevice): Text(HouseholdPageCopy.leftElsewhereTitle(model.householdWord, other: model.otherWord))
        case .out(.removedElsewhere): Text(HouseholdPageCopy.removedTitle(model.householdWord, other: model.otherWord))
        case .out: Text(HouseholdPageCopy.takenOutTitle(model.householdWord))
        case .keys: Text(HouseholdPageCopy.needsKeysTitle)
        case .gone: Text(HouseholdPageCopy.goneTitle)
        case .nobody, nil: Text(HouseholdPageCopy.nobodyTitle)
        }
    }

    private var message: Text? {
        switch dialog {
        case .out(.leftOnAnotherDevice): Text(HouseholdPageCopy.leftElsewhereLine)
        case .out(.removedElsewhere): Text(HouseholdPageCopy.removedLine(model.thisWord))
        case .out: Text(HouseholdPageCopy.takenOutLine)
        case .keys: Text(HouseholdPageCopy.needsKeysLine(model.householdWord))
        case .gone: HouseholdPromptText.paragraphs([HouseholdPageCopy.goneLine(model.thisWord), HouseholdPageCopy.goneNote])
        case .nobody: HouseholdPromptText.paragraphs([HouseholdPageCopy.nobodyLine(model.thisWord), HouseholdPageCopy.looksTomorrow])
        case nil: nil
        }
    }

    // MARK: - Buttons

    @FernletPromptButtons
    private var buttons: [FernletPromptButton] {
        switch dialog {
        case .out:
            FernletPromptButton("OK", role: .main) { run(handlers.acknowledgeOut) }
        case .keys:
            FernletPromptButton(Text(HouseholdPageCopy.scanTheCode), role: .main) { run(handlers.scanCode) }
            FernletPromptButton(Text(HouseholdPageCopy.leaveNamed(model.householdWord))) { answer(.leave) }
            FernletPromptButton("Not now", role: .cancel) { answer(.done) }
        case .gone:
            FernletPromptButton(Text(HouseholdPageCopy.shareAgain), role: .main) { run(handlers.shareAgain) }
            FernletPromptButton(Text(HouseholdPageCopy.leaveHousehold), role: .destructive) { answer(.leave) }
        case .nobody:
            FernletPromptButton(Text(HouseholdPageCopy.keepWaiting), role: .main) { run(handlers.keepWaiting) }
            FernletPromptButton(Text(HouseholdPageCopy.leaveHousehold), role: .destructive) { answer(.leave) }
            FernletPromptButton(Text(HouseholdPageCopy.carryOnAlone)) { run(handlers.carryOnAlone) }
        case nil:
            FernletPromptButton("OK", role: .cancel) { answer(.done) }
        }
    }

    /// Runs the host's answer, then marks the dialog answered.
    private func run(_ action: () -> Void) {
        action()
        answer(.done)
    }
}
