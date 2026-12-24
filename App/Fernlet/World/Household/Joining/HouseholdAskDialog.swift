// HouseholdAskDialog.swift
// Fernlet
//
// The ask on the asked person's device (`ask`), the same on a person's new device (`new3`), and the dialog after
// the yes (`joined`): household spec section 15, approved 2026-12-03. Each is the road trip's framed dialog over
// the dimmed map (``RoadTripDialogFrame``'s look, in ``HouseholdJoinDialogFrame``, which scrolls at the largest
// sizes), raised only while the map is in front, as ``RoadTripJoinDialog`` is (the hangout's button decides when). The
// joined dialog's main button is Choose what to put in (step 2d); with no recipe to put in it reads Open Maple Street.

import FernletLook
import FernletUI
import SwiftUI

/// The ask, as the person asked sees it: `ask` for someone new, `new3` when it names who this device joins as.
/// Present it full screen with a clear background, as ``RoadTripJoinDialog`` is.
struct HouseholdAskDialog: View {
    /// The ask.
    let card: HouseholdAskCard
    /// This person's own companion.
    let you: HouseholdJoinFace
    /// Join (true) or Not now (false). VoiceOver's escape is Not now.
    let onAnswer: (Bool) -> Void

    var body: some View {
        HouseholdJoinDialogFrame(onCancel: { onAnswer(false) }) {
            if let person = card.joinsAs {
                HouseholdJoinRejoinContent(card: card, person: person, you: you, onAnswer: onAnswer)
            } else {
                HouseholdJoinAskContent(card: card, you: you, onAnswer: onAnswer)
            }
        }
        .accessibilityIdentifier(card.joinsAs == nil ? "household.ask" : "household.rejoin")
    }
}

/// The ask for someone new (`ask`): Mike in the house, "Join Maple Street?", who asked and who lives there, the
/// five lines, then Not now and Join.
struct HouseholdJoinAskContent: View {
    /// The ask.
    let card: HouseholdAskCard
    /// This person's own companion, beside "Everyone there sees your name and companion."
    let you: HouseholdJoinFace
    /// Join (true) or Not now (false).
    let onAnswer: (Bool) -> Void

    var body: some View {
        HouseholdJoinInsideScene(faces: card.residents,
                             label: Text(verbatim: HouseholdJoinWording.insideLabel(residents: card.residents.map(\.name))))
        HouseholdJoinSheetTitle(text: Text(HouseholdJoinCopy.askTitle(card.householdName)))
        HouseholdJoinBodyText(text: Text(verbatim: HouseholdJoinWording.askLine(card)))
        VStack(alignment: .leading, spacing: 10) {
            HouseholdJoinLine(text: Text(HouseholdJoinWording.sharingLine(card.sharing)), icon: .sprite(HouseholdJoinSprites.pot))
            HouseholdJoinLine(text: Text(HouseholdJoinCopy.everyoneSeesYou), icon: .face(you))
            HouseholdJoinLine(text: Text(HouseholdJoinCopy.recipesStayYours), icon: .sprite(WorldSprites.diary))
            HouseholdJoinLine(text: Text(HouseholdJoinCopy.nobodySeesWhatYouEat), icon: .sprite(WorldSprites.lock))
            HouseholdJoinLine(text: Text(HouseholdJoinCopy.leaveAnyTime), icon: .sprite(HouseholdJoinSprites.door))
        }
        HouseholdJoinButtonPair(wayOut: Text(HouseholdJoinCopy.notNow), main: Text(HouseholdJoinCopy.join),
                            identifier: "household.ask", onWayOut: { onAnswer(false) }, onMain: { onAnswer(true) })
    }
}

/// The ask on a person's new device (`new3`): their companion, "Back to Maple Street?", who is adding it, the
/// three lines, then Not now and Join as Sam.
struct HouseholdJoinRejoinContent: View {
    /// The ask.
    let card: HouseholdAskCard
    /// Who this device joins as ("Sam").
    let person: String
    /// This person's own companion.
    let you: HouseholdJoinFace
    /// Join as Sam (true) or Not now (false).
    let onAnswer: (Bool) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HouseholdJoinCompanion(face: you, scale: dynamicTypeSize.isAccessibilitySize ? 4 : 5)
            .frame(maxWidth: .infinity)
        HouseholdJoinSheetTitle(text: Text(HouseholdJoinCopy.backTo(card.householdName)))
        HouseholdJoinBodyText(text: Text(HouseholdJoinCopy.addingAs(card.host.name, person: person)))
        VStack(alignment: .leading, spacing: 10) {
            HouseholdJoinLine(text: Text(HouseholdJoinCopy.yoursToChangeAgain), icon: .sprite(WorldSprites.diary))
            HouseholdJoinLine(text: Text(HouseholdJoinCopy.otherDeviceLeaves), icon: .sprite(HouseholdJoinSprites.phone))
            HouseholdJoinLine(text: Text(HouseholdJoinCopy.everyoneSeesThat(card.host.name)), icon: .sprite(FriendsSprites.people))
        }
        HouseholdJoinButtonPair(wayOut: Text(HouseholdJoinCopy.notNow), main: Text(HouseholdJoinCopy.joinAs(person)),
                            identifier: "household.rejoin", onWayOut: { onAnswer(false) }, onMain: { onAnswer(true) })
    }
}

/// After the yes (`joined`): you walk into the house to the ones who were there, "You're in Maple Street",
/// nothing of yours shared yet, then Open Maple Street and Later. The walk in comes with the sound and tap of
/// meeting someone in person (`FernletFeedbackEvent/friendHere`), once.
struct HouseholdJoinedDialog: View {
    /// The household's name.
    let householdName: String
    /// Who lived there before you.
    let residents: [HouseholdJoinFace]
    /// This person's own companion, the one that walks in.
    let you: HouseholdJoinFace
    /// Opens Put in your recipes?; nil when there is nothing to put in, and the button opens the household's page.
    var onChoose: (() -> Void)?
    /// Opens the household's page.
    let onOpen: () -> Void
    /// Closes the dialog.
    let onLater: () -> Void
    @State private var greeted = false

    var body: some View {
        HouseholdJoinDialogFrame(onCancel: onLater) {
            HouseholdJoinInsideScene(faces: residents + [you],
                                 label: Text(verbatim: HouseholdJoinWording.insideLabel(youAnd: residents.map(\.name))),
                                 walksIn: true)
            HouseholdJoinSheetTitle(text: Text(HouseholdJoinCopy.joinedTitle(householdName)), centred: true)
            Text(HouseholdJoinCopy.nothingSharedYet)
                .font(FernletFramedFont.body)
                .foregroundStyle(WorldPalette.bark)
                .multilineTextAlignment(.center)
                .fernletWrappingText()
                .frame(maxWidth: .infinity)
            VStack(spacing: 10) {
                if let onChoose {
                    HouseholdJoinWideButton(title: Text(HouseholdRecipeCopy.choosePutIn), identifier: "household.joined.choose",
                                            action: onChoose)
                } else {
                    HouseholdJoinWideButton(title: Text(HouseholdJoinCopy.open(householdName)), identifier: "household.joined.open",
                                            action: onOpen)
                }
                HouseholdJoinWideButton(title: Text(HouseholdJoinCopy.later), isMain: false, identifier: "household.joined.later",
                                    action: onLater)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .accessibilityIdentifier("household.joined")
        .onAppear {
            guard !greeted else { return }
            greeted = true
            FernletFeedback.system.play(.friendHere)
        }
    }
}
