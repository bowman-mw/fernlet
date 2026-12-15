// HouseholdPetLookPage.swift
// Fernlet
//
// A pet's look (step 4b; the drawings' `q3`, `q4`, `q5`, `q6`): the pet big at the top, the tabs Kind, Coat, Ears, Eyes, Collar and
// Size, the tab's choices, the Name field (none for a pet whose name was reported here), then Undo and Done. A bird has no Ears tab. For a pet already in the house, Size (the
// last tab) ends with the red "Remove Biscuit" and "Report this name". Remove asks first (`q6`): the pet leaves the house for
// everyone. Report this name is today's report prompt; it hides the name on this device only.
//
// Anyone can change a pet's look, like furniture. Each choice is one VoiceOver stop with selected or not; the colours are read by
// name. Undo goes back one change of this visit. Done writes: a new pet is added only with a name; a pet's change is written on
// Done, or on leaving any other way, as Decorate does.

import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

/// The tabs of a look.
nonisolated enum HouseholdPetLookTab: CaseIterable, Sendable {
    case kind, coat, ears, eyes, collar, size

    /// The tab's word.
    var words: LocalizedStringResource {
        switch self {
        case .kind: HouseholdPetLookCopy.kind
        case .coat: HouseholdPetLookCopy.coat
        case .ears: HouseholdPetLookCopy.ears
        case .eyes: HouseholdPetLookCopy.eyes
        case .collar: HouseholdPetLookCopy.collar
        case .size: HouseholdPetLookCopy.size
        }
    }

    /// The tabs `kind` has: a bird has no ears to pick.
    static func tabs(for kind: HouseholdPetKind) -> [HouseholdPetLookTab] {
        kind == .bird ? allCases.filter { $0 != .ears } : allCases
    }
}

/// One visit to a look: the look as it is, the steps back, and the tab open.
nonisolated struct HouseholdPetLookEditing: Equatable, Sendable {
    /// How many changes Undo can go back.
    static let maxUndo = 64

    /// The look as it opened.
    let opened: HouseholdPetLook
    /// The look as it is now.
    private(set) var look: HouseholdPetLook
    /// The looks before each change, the last the newest.
    private(set) var history: [HouseholdPetLook] = []
    /// The tab open.
    var tab: HouseholdPetLookTab

    /// A visit starting at `look`, on `tab` (Coat, as drawn).
    init(look: HouseholdPetLook, tab: HouseholdPetLookTab = .coat) {
        opened = look
        self.look = look
        self.tab = tab
    }

    /// Whether Undo can go back.
    var canUndo: Bool { !history.isEmpty }
    /// Whether the look is not as it opened.
    var hasChanges: Bool { look.normalized != opened.normalized }

    /// Changes the look; a change that changes nothing is not a step.
    mutating func change(_ body: (inout HouseholdPetLook) -> Void) {
        var next = look
        body(&next)
        next = next.normalizedKeepingName
        guard next != look else { return }
        history.append(look)
        if history.count > Self.maxUndo { history.removeFirst() }
        look = next
        if !HouseholdPetLookTab.tabs(for: look.kind).contains(tab) { tab = .kind }
    }

    /// Goes back one change.
    mutating func undo() {
        guard let last = history.popLast() else { return }
        look = last
    }
}

extension HouseholdPetLook {
    /// The look normalized but for its name, which keeps what is being typed (spaces at its ends too) up to its length.
    nonisolated var normalizedKeepingName: HouseholdPetLook {
        var look = normalized
        look.name = String(name.prefix(HouseholdBounds.maxPetNameCharacters))
        return look
    }
}

/// A pet's look.
///
/// **Equatable, and whoever pushes it applies `.equatable()`:** its closures are the Pets page's and do not count.
struct HouseholdPetLookPage: View, Equatable {
    /// The household's name, for the remove prompt.
    let household: String
    /// The pet, or nil for a new one.
    let pet: HouseholdPetEntry?
    /// The look it opens with: the pet's, or a new pet's.
    let start: HouseholdPetLook
    /// The tab it opens on.
    var tab = HouseholdPetLookTab.coat
    /// Whether the look may be written here.
    let mayWrite: Bool
    /// Opens the remove prompt with the page, in a DEBUG test scene.
    var asksToRemove = false
    /// Writes the look: adds a new pet, or changes this one.
    let write: (HouseholdPetLook) -> Void
    /// Removes the pet, for everyone.
    let remove: () -> Void
    /// Reports the pet's name on this device.
    let report: (ReportReason) -> Void

    /// Equal on what it draws.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.household == rhs.household && lhs.pet == rhs.pet && lhs.start == rhs.start && lhs.tab == rhs.tab && lhs.mayWrite == rhs.mayWrite
            && lhs.asksToRemove == rhs.asksToRemove
    }

    @State private var visit: HouseholdPetLookEditing?
    @State private var isFinished = false
    @State private var asksRemove = false
    @State private var asksReport = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let visit = current
        HouseholdPageColumn {
            HouseholdPetSpriteView(look: visit.look, scale: 5)
                .frame(maxWidth: .infinity, minHeight: 100)
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: title(visit.look)))
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("household.pets.look.picture")
            HouseholdPetLookTabs(kind: visit.look.kind, open: visit.tab) { tab in update { $0.tab = tab } }
            HouseholdPetLookChoices(editing: visit) { change in update { $0.change(change) } }
            if Self.showsName(of: pet) { nameField(visit) }
            EqualColumnsOrStackLayout(spacing: 10) {
                HouseholdPageButton(title: Text(HouseholdPetLookCopy.undo)) { update { $0.undo() } }
                    .disabled(!visit.canUndo)
                    .accessibilityIdentifier("household.pets.look.undo")
                HouseholdPageButton(title: Text(HouseholdPetLookCopy.done), kind: .primary, action: finish)
                    .disabled(!visit.look.isNamed || !mayWrite)
                    .accessibilityIdentifier("household.pets.look.done")
            }
            if let pet, visit.tab == .size, mayWrite { endLinks(pet) }
        }
        .fernletPushedPage(verbatim: title(visit.look))
        .modifier(HouseholdPetRemovePrompt(isPresented: $asksRemove, name: pet.map { HouseholdPetsCopy.shownName($0) } ?? "",
                                           household: household) { removeNow() })
        .modifier(HouseholdPetReportPrompt(isPresented: $asksReport, kind: start.kind) { reason in report(reason) })
        .onAppear {
            if self.visit == nil { self.visit = HouseholdPetLookEditing(look: start, tab: tab) }
            if asksToRemove { asksRemove = true }
        }
        .onDisappear(perform: writeOnLeaving)
        .accessibilityIdentifier("household.pets.look")
    }

    /// Whether the Name field shows: not for a pet whose name was reported here, which shows as its kind word on this device
    /// (the visit keeps its name as it is).
    static func showsName(of pet: HouseholdPetEntry?) -> Bool {
        pet?.isReported != true
    }

    private var current: HouseholdPetLookEditing { visit ?? HouseholdPetLookEditing(look: start, tab: tab) }

    /// The plate's title: the name, or the kind's word while it has none.
    private func title(_ look: HouseholdPetLook) -> String {
        if let pet, pet.isReported { return HouseholdPetsCopy.shownName(pet) }
        let name = look.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? AddressedCopy.plain(HouseholdPetsCopy.kind(look.kind)) : name
    }

    private func update(_ body: (inout HouseholdPetLookEditing) -> Void) {
        var next = current
        body(&next)
        visit = next
    }

    private func nameField(_ visit: HouseholdPetLookEditing) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HouseholdPetLookHeading(words: HouseholdPetLookCopy.name).accessibilityHidden(true)
            TextField(text: Binding(get: { visit.look.name }, set: { name in update { $0.change { $0.name = name } } }),
                      prompt: .fieldPrompt(verbatim: AddressedCopy.plain(HouseholdPetsCopy.kind(visit.look.kind)))) {
                Text(HouseholdPetLookCopy.name)
            }
            .sheetTextInput()
            .accessibilityIdentifier("household.pets.look.name")
        }
    }

    /// "Remove Biscuit" and "Report this name", red, at the end of the look (`q5`).
    private func endLinks(_ pet: HouseholdPetEntry) -> some View {
        VStack(spacing: 4) {
            Button { asksRemove = true } label: {
                Text(HouseholdPetLookCopy.remove(HouseholdPetsCopy.shownName(pet))).fernletWrappingText()
            }
            .accessibilityIdentifier("household.pets.look.remove")
            if !pet.isReported {
                Button { asksReport = true } label: { Text(HouseholdPetLookCopy.report).fernletWrappingText() }
                    .accessibilityIdentifier("household.pets.look.report")
            }
        }
        .buttonStyle(HouseholdPetRedLinkStyle())
        .frame(maxWidth: .infinity)
    }

    private func finish() {
        writeOnLeaving()
        dismiss()
    }

    /// Writes once: a new pet only with a name, a pet's change when there is one.
    private func writeOnLeaving() {
        guard !isFinished else { return }
        let visit = current
        guard mayWrite, visit.look.isNamed, pet == nil || visit.hasChanges else { return }
        isFinished = true
        write(visit.look.normalized)
    }

    private func removeNow() {
        isFinished = true
        remove()
        dismiss()
    }
}

/// A red link (`redl`): terracotta words, 44 points tall.
private struct HouseholdPetRedLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(FernletFramedFont.bodyBold)
            .foregroundStyle(Color.terracottaInk)
            .multilineTextAlignment(.center)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// "Remove Biscuit?" (`q6`): Remove, Cancel.
struct HouseholdPetRemovePrompt: ViewModifier {
    @Binding var isPresented: Bool
    /// The pet's name as shown.
    let name: String
    let household: String
    let remove: () -> Void

    func body(content: Content) -> some View {
        content.fernletPrompt(Text(HouseholdPetLookCopy.removeTitle(name)), isPresented: $isPresented, tone: .serious) {
            FernletPromptButton(Text(HouseholdPetLookCopy.removeButton), role: .destructive, identifier: "household.pets.remove.go") { remove() }
            FernletPromptButton("Cancel", role: .cancel) {}
        } message: {
            Text(HouseholdPetLookCopy.removeLine(name, household: household))
        }
    }
}

/// "Report this name?": one button per reason, then Cancel, as for the household's name.
struct HouseholdPetReportPrompt: ViewModifier {
    @Binding var isPresented: Bool
    /// The pet's kind: the word its name shows as afterwards.
    let kind: HouseholdPetKind
    let report: (ReportReason) -> Void

    func body(content: Content) -> some View {
        content.fernletPrompt(Text(HouseholdPetLookCopy.reportTitle), isPresented: $isPresented, tone: .serious) {
            for reason in ReportReason.allCases {
                FernletPromptButton(Text(verbatim: reason.label), role: .destructive) { report(reason) }
            }
            FernletPromptButton("Cancel", role: .cancel) {}
        } message: {
            Text(HouseholdPetLookCopy.reportLine(kind))
        }
    }
}
