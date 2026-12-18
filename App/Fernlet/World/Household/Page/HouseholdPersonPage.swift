// HouseholdPersonPage.swift
// Fernlet
//
// One person's page in the household (household spec section 15, `person`): their companion and name, when your
// device last met one of theirs (which says nothing about when they use Fernlet), Add their new device, Take them
// out (`takeout`, or `takeout2` in a home of two), and Report or Block with the household's words (`rp1`, `rp3`,
// `bl1`). Back reads Household.

import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

/// A prompt on one person's page.
nonisolated enum HouseholdPersonPrompt: Equatable {
    /// Take Sam out? (`takeout`, `takeout2`).
    case takeOut
    /// Block Sam? (`bl1`).
    case block
    /// Report Sam? (`rp1`); a reason chosen there shows Reported (`rp3`).
    case report
}

/// One person's page.
struct HouseholdPersonPage: View, Equatable {
    /// The household as the screens read it.
    let model: HouseholdScreenModel
    /// The person.
    let member: HouseholdMemberID
    /// What the buttons do.
    let handlers: HouseholdPageHandlers
    /// The person's Just you list as text, for the Leave sheet.
    var justYouList: String?
    /// Whether a dish of the person's own is on the table (step 3b), for the Leave sheet.
    var hasOwnDish = false
    /// The prompt a test scene opens with the page.
    var prompt: HouseholdPersonPrompt?
    /// The page came on screen, and went.
    let shown: () -> Void
    let hidden: () -> Void

    @State private var takingOut = false
    @State private var blocking: HouseholdBlockAsk<HouseholdMemberID>?
    @State private var reporting: PeerReportSubject?
    @State private var leaving = false
    @State private var promptApplied = false
    @Environment(\.dismiss) private var dismiss

    /// Equal on what it draws.
    static func == (lhs: HouseholdPersonPage, rhs: HouseholdPersonPage) -> Bool {
        lhs.model == rhs.model && lhs.member == rhs.member && lhs.justYouList == rhs.justYouList && lhs.hasOwnDish == rhs.hasOwnDish && lhs.prompt == rhs.prompt
    }

    var body: some View {
        Group {
            if let person = model.person(member) {
                page(person)
            } else {
                // Taken out, or left, while the page was open: back to the household.
                Color.clear.onAppear { dismiss() }
            }
        }
        .fernletPushedPage(verbatim: model.person(member).map(HouseholdPageFormat.name) ?? "")
        .onAppear {
            shown()
            applyPrompt()
        }
        .onDisappear(perform: hidden)
    }

    private func page(_ person: HouseholdPerson) -> some View {
        let name = HouseholdPageFormat.name(person)
        return HouseholdPageColumn {
            header(person, name: name)
            FernletFramedSection(header: Text(HouseholdPageCopy.ifSomethingChanges), footer: Text(HouseholdPageCopy.caughtUpNote(name))) {
                HouseholdButtonRow(label: HouseholdRowLabel(icon: .sprite(HouseholdPageSprites.phone),
                                                            title: Text(HouseholdPageCopy.addNewDevice(name)),
                                                            detail: Text(HouseholdPageCopy.addNewDeviceDetail))) {
                    handlers.addNewDevice(member)
                }
                HouseholdButtonRow(label: HouseholdRowLabel(title: Text(HouseholdPageCopy.takeOut(name)), destructive: true),
                                   opens: false) { takingOut = true }
                    .accessibilityIdentifier("household.person.takeOut")
            }
            safety(person, name: name)
        }
        .modifier(HouseholdTakeOutPrompt(isPresented: $takingOut, name: name, homeOfTwo: model.people.count == 2) {
            handlers.takeOut(member)
        })
        .householdBlockPrompt($blocking, block: handlers.block, blockAndLeave: handlers.blockAndLeave)
        .peerReportFlow($reporting, onReport: { _, reason in handlers.report(member, reason) },
                        onLeaveHousehold: { leaving = true })
        .sheet(isPresented: $leaving) { HouseholdLeaveSheet(model: model, leave: handlers.leave, justYouList: justYouList, hasOwnDish: hasOwnDish) }
    }

    /// The face, the name and when your device last met one of theirs.
    private func header(_ person: HouseholdPerson, name: String) -> some View {
        VStack(spacing: 8) {
            HouseholdFace(look: person.look, isMe: person.isMe, scale: 5)
                .accessibilityHidden(true)
            HouseholdHeading(text: Text(verbatim: name))
            if let caughtUp = HouseholdPageFormat.caughtUp(person.lastCaughtUp, now: Date()) {
                HouseholdNote(text: Text(caughtUp))
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Safety: Report, and Block while they are not blocked already.
    private func safety(_ person: HouseholdPerson, name: String) -> some View {
        FernletFramedSection(header: Text(HouseholdPageCopy.safety)) {
            HouseholdButtonRow(label: HouseholdRowLabel(title: Text(HouseholdPageCopy.report(name)), destructive: true),
                               opens: false) {
                reporting = .housemate(member, displayName: name, household: model.householdWord)
            }
            .accessibilityIdentifier("household.person.report")
            if !person.isBlocked {
                HouseholdButtonRow(label: HouseholdRowLabel(title: Text(HouseholdPageCopy.block(name)), destructive: true),
                                   opens: false) {
                    blocking = HouseholdBlockAsk(subject: member, name: name, household: model.householdWord)
                }
                .accessibilityIdentifier("household.person.block")
            }
        }
    }

    /// Opens what a test scene asks for, once.
    private func applyPrompt() {
        guard !promptApplied, let prompt, let person = model.person(member) else { return }
        promptApplied = true
        let name = HouseholdPageFormat.name(person)
        switch prompt {
        case .takeOut: takingOut = true
        case .block: blocking = HouseholdBlockAsk(subject: member, name: name, household: model.householdWord)
        case .report: reporting = .housemate(member, displayName: name, household: model.householdWord)
        }
    }
}

/// "Take Sam out?" (`takeout`), or in a home of two (`takeout2`): Take Sam out, Cancel.
struct HouseholdTakeOutPrompt: ViewModifier {
    @Binding var isPresented: Bool
    /// Their name.
    let name: String
    /// Whether only the two of you live here.
    let homeOfTwo: Bool
    /// Take them out.
    let takeOut: () -> Void

    func body(content: Content) -> some View {
        content.fernletPrompt(Text(HouseholdPageCopy.takeOutTitle(name)), isPresented: $isPresented, tone: .serious) {
            FernletPromptButton(Text(HouseholdPageCopy.takeOut(name)), role: .destructive, action: takeOut)
            FernletPromptButton("Cancel", role: .cancel) {}
        } message: {
            homeOfTwo
                ? HouseholdPromptText.paragraphs([HouseholdPageCopy.takeOutTwoLine(name), HouseholdPageCopy.takeOutTwoWarning(name)])
                : HouseholdPromptText.paragraphs([HouseholdPageCopy.takeOutLine(name), HouseholdPageCopy.takeOutTold(name)])
        }
    }
}
