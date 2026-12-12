// HouseholdSafetyPrompts.swift
// Fernlet
//
// Blocking someone you live with (household spec section 15, `bl1`): today's Block prompt with the household's
// words and one more button, Block, and leave Maple Street (the owner's pick: one prompt). Friends & Blocks,
// the hangout's info and a person's household page all raise it when the person lives with you; whether they do
// is the host's to say, through ``HouseholdSafetyContext`` in the environment (nobody, until the 2c session
// connects it). Reporting takes the household's words in `PeerReportFlow.swift`.

import FernletDomainModel
import FernletUI
import SwiftUI

/// Whether a person met through Friends & Blocks or a hangout lives with you, and how to leave the household
/// from their Block and Report prompts. The host sets it once; without it nobody lives with you.
struct HouseholdSafetyContext {
    /// The household's name as this device shows it, when the person with this fingerprint lives with you.
    var householdName: (String) -> String?
    /// Leaves the household (Block, and leave; Leave Maple Street after a report).
    var leave: () -> Void
}

extension EnvironmentValues {
    /// Who lives with the person holding this device, for the Block and Report prompts (household step 2c);
    /// nil, the default, says nobody does.
    @Entry var householdSafety: HouseholdSafetyContext? = nil
}

extension Optional where Wrapped == HouseholdSafetyContext {
    /// The household's name, when the person with `fingerprint` lives with you.
    func householdName(_ fingerprint: String) -> String? {
        self?.householdName(fingerprint)
    }

    /// Leaves the household, when there is one to leave.
    func leave() {
        self?.leave()
    }
}

/// One person a household Block prompt asks about: their name, the household's, and what the host blocks.
struct HouseholdBlockAsk<Subject> {
    /// What the host's Block acts on (a trust record, a hangout member, a household member).
    let subject: Subject
    /// Their name as the asking screen shows it.
    let name: String
    /// The household's name as this device shows it.
    let household: String
}

extension View {
    /// Raises "Block Sam?" with the household's words while `ask` is set (`bl1`): Block, Block and leave the
    /// household, Cancel. Every button clears `ask`.
    func householdBlockPrompt<Subject>(_ ask: Binding<HouseholdBlockAsk<Subject>?>, block: @escaping (Subject) -> Void,
                                       blockAndLeave: @escaping (Subject) -> Void) -> some View {
        fernletPrompt(ask.wrappedValue.map { Text(HouseholdPageCopy.blockTitle($0.name)) } ?? Text("Block"),
                      isPresented: ask.isPresent(), presenting: ask.wrappedValue, tone: .serious) { shown in
            FernletPromptButton("Block", role: .destructive) {
                ask.wrappedValue = nil
                block(shown.subject)
            }
            FernletPromptButton(Text(HouseholdPageCopy.blockAndLeave(shown.household)), role: .destructive) {
                ask.wrappedValue = nil
                blockAndLeave(shown.subject)
            }
            FernletPromptButton("Cancel", role: .cancel) { ask.wrappedValue = nil }
        } message: { shown in
            HouseholdPromptText.paragraphs([HouseholdPageCopy.blockLine(shown.name),
                                            HouseholdPageCopy.blockHousehold(shown.name, household: shown.household),
                                            HouseholdPageCopy.blockNotTold(shown.name)])
        }
    }
}

/// A prompt's message of several approved paragraphs, as the drawings set them: one `Text`, a blank line between.
nonisolated enum HouseholdPromptText {
    /// `lines`, each in the reader's language, a blank line apart.
    static func paragraphs(_ lines: [LocalizedStringResource]) -> Text {
        Text(verbatim: lines.map { AddressedCopy.plain($0) }.joined(separator: "\n\n"))
    }
}
