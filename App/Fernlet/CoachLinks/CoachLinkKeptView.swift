import FernletLook
import FernletUI
import SwiftUI

/// "You already have this": the same link, tapped again.
struct CoachLinkAgainView: View {
    let receipt: CoachLinkReceipt
    /// The coach, once pairing can vouch for one. A receipt keeps only the name the link gave, so without
    /// this the page names nobody.
    let coachName: String?
    /// The plan's workouts still on the calendar.
    let days: [CoachLinkSavedPlan.Day]
    /// Whether what was saved is still here to open.
    let canOpen: Bool
    let onOpen: () -> Void
    let onClose: () -> Void

    var body: some View {
        CoachLinkSheetPage(title: String(localized: "coachLink.again.title", defaultValue: "You already have this",
                                         comment: "Title of the page for a coach's link that was opened before")) {
            CoachLinkLead(text: CoachLinkCopy.alreadySaved(receipt)) {
                WorldSpriteView(sprite: WorldSprites.check, scale: 4, tint: CoachLinkPalette.icon)
            }
            if receipt.kind == .plan, let start = receipt.startDayKey {
                CoachLinkPlanCard(title: receipt.title, detail: detail(start), days: CoachLinkTrail.days(of: days, startingOn: start))
            } else {
                CoachLinkCard { Text(verbatim: receipt.title).font(FernletFramedFont.cardTitle).foregroundStyle(WorldPalette.bark).fernletWrappingText() }
            }
        } footer: {
            if canOpen {
                CoachLinkButton(title: receipt.kind == .plan ? Self.openPlan : Self.openRecipe, identifier: "coachLink.open", action: onOpen)
            }
            CoachLinkButton(title: String(localized: "Done"), kind: canOpen ? .secondary : .primary,
                            identifier: "coachLink.close", action: onClose)
        }
        .accessibilityIdentifier("coachLink.again")
    }

    /// "Open the plan", here and on the Move page's card once nothing is left to choose.
    static var openPlan: String {
        String(localized: "coachLink.again.openPlan", defaultValue: "Open the plan", comment: "Button: opens a coach's plan")
    }

    private static var openRecipe: String {
        String(localized: "coachLink.again.openRecipe", defaultValue: "Open the recipe", comment: "Button: opens a recipe that was saved before")
    }

    private func detail(_ start: String) -> String {
        coachName.map { CoachLinkCopy.fromCoachStarts($0, start) } ?? CoachLinkCopy.starts(start)
    }
}

/// "Plans from Sam are off": a link from a coach whose links the person switched off.
struct CoachLinkReceivingOffView: View {
    let coachName: String
    let onTurnOn: () -> Void
    let onClose: () -> Void

    var body: some View {
        CoachLinkSheetPage(title: CoachLinkCopy.offTitle(coachName)) {
            CoachLinkLead(text: CoachLinkCopy.offSentence(coachName)) {
                WorldSpriteView(sprite: WorldSprites.flag, scale: 4)
            }
            CoachLinkNote(CoachLinkCopy.offNote(coachName))
        } footer: {
            CoachLinkButton(title: String(localized: "coachLink.receiveOff.turnOn", defaultValue: "Turn on and open it",
                                          comment: "Button: switches a coach's links on again and opens this one"),
                            identifier: "coachLink.turnOn", action: onTurnOn)
            CoachLinkButton(title: String(localized: "coachLink.receiveOff.keepOff", defaultValue: "Keep it off",
                                          comment: "Button: leaves a coach's links switched off"),
                            kind: .secondary, identifier: "coachLink.close", action: onClose)
        }
        .accessibilityIdentifier("coachLink.receiveOff")
    }
}
