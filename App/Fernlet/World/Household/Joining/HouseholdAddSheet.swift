// HouseholdAddSheet.swift
// Fernlet
//
// Adding one more (`add1`), a new device for someone who lives here (`new1`, `new2`): household spec section 15,
// approved 2026-12-03. One sheet from the hangout menu's Add to Maple Street: the people here with you now (those
// who live here already drawn, never ticked), and for one ticked person "Who is Mia?": someone new here, or a
// person who lives here on a new device. Someone new is asked at once (Ask Mia); a new device names which person
// it is ("Rae picks Sam from who lives here"), then says what that does (`new2`) before Sam is asked.

import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// Add to Maple Street (`add1`, `new1`), and on Next the new device's sheet (`new2`) in the same sheet.
struct HouseholdAddSheet: View {
    /// The household's name, as this device shows it.
    let householdName: String
    /// This person's first name ("Rae added a new device for Sam").
    let yourName: String
    /// Everyone in the hangout whose phone is linked to this one, those who live here among them.
    let candidates: [HouseholdJoinCandidate]
    /// The others who live here, for "A person who lives here, on a new device".
    let residents: [HouseholdJoinResident]
    /// Closes the sheet; nothing is asked.
    let onCancel: () -> Void
    /// Asks the ticked people to join as someone new: their fingerprints.
    let onAsk: (_ fingerprints: [String]) -> Void
    /// Asks one person's new device to join as the resident picked.
    let onAskAsNewDevice: (_ fingerprint: String, _ member: HouseholdMemberID) -> Void
    /// Whether the sheet opened for someone new, so it starts with the line about who can add (`add1`); a sheet
    /// opened for a new device starts at Here with you now (`new1`).
    private let opensForSomeoneNew: Bool
    @State private var ticked: Set<String>
    @State private var choice: HouseholdAddChoice
    @State private var confirming: HouseholdJoinResident?

    /// The sheet, with everyone who can be asked ticked and `choice` picked to begin with.
    init(householdName: String, yourName: String, candidates: [HouseholdJoinCandidate], residents: [HouseholdJoinResident],
         choice: HouseholdAddChoice = .someoneNew, onCancel: @escaping () -> Void,
         onAsk: @escaping (_ fingerprints: [String]) -> Void,
         onAskAsNewDevice: @escaping (_ fingerprint: String, _ member: HouseholdMemberID) -> Void) {
        self.householdName = householdName
        self.yourName = yourName
        self.candidates = candidates
        self.residents = residents
        self.onCancel = onCancel
        self.onAsk = onAsk
        self.onAskAsNewDevice = onAskAsNewDevice
        _ticked = State(initialValue: Set(candidates.filter(\.canBeAsked).map(\.id)))
        opensForSomeoneNew = choice == .someoneNew
        _choice = State(initialValue: choice)
    }

    var body: some View {
        Group {
            if let resident = confirming, let person = onlyTicked {
                HouseholdNewDeviceSheet(householdName: householdName, person: resident.face.name, adder: yourName,
                                        onCancel: onCancel) { onAskAsNewDevice(person.id, resident.member) }
            } else {
                choosing
            }
        }
        .fernletSheet()
    }

    /// The first step: who is here, and who they are.
    private var choosing: some View {
        HouseholdJoinSheetBody {
            HouseholdJoinAddChoosing(showsLine: opensForSomeoneNew, candidates: candidates, residents: residents,
                                 ticked: $ticked, choice: $choice)
        } footer: {
            if !isNewDevice, let note = HouseholdJoinWording.askedFirst(tickedNames) {
                HouseholdJoinNoteText(text: Text(note))
            }
            HouseholdJoinWideButton(title: buttonTitle, identifier: "household.add.go", action: go)
                .disabled(!canGo)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(HouseholdJoinCopy.addTo(householdName)), onCancel: onCancel)
        }
        .accessibilityIdentifier("household.add")
    }

    /// The ticked people who can be asked, in the rows' order.
    private var tickedPeople: [HouseholdJoinCandidate] {
        candidates.filter { $0.canBeAsked && ticked.contains($0.id) }
    }

    private var tickedNames: [String] { tickedPeople.map(\.face.name) }

    /// The one person ticked, when only one is: only then is "Who is …?" asked.
    private var onlyTicked: HouseholdJoinCandidate? {
        tickedPeople.count == 1 ? tickedPeople.first : nil
    }

    /// Whether the one person ticked is a new device of someone who lives here.
    private var isNewDevice: Bool {
        guard onlyTicked != nil, case .newDevice = choice else { return false }
        return true
    }

    /// "Ask Mia", or "Next" for a new device.
    private var buttonTitle: Text {
        isNewDevice ? Text(HouseholdJoinCopy.next) : Text(HouseholdJoinWording.askButton(tickedNames))
    }

    /// Whether the button does anything: someone is ticked, and a new device names who it is.
    private var canGo: Bool {
        guard !tickedPeople.isEmpty else { return false }
        guard isNewDevice else { return true }
        return pickedResident != nil
    }

    /// The resident picked for a new device.
    private var pickedResident: HouseholdJoinResident? {
        guard case .newDevice(let member?) = choice else { return nil }
        return residents.first { $0.member == member }
    }

    /// Ask the ticked people, or go on to what a new device does.
    private func go() {
        guard canGo else { return }
        if isNewDevice {
            confirming = pickedResident
        } else {
            onAsk(tickedPeople.map(\.id))
        }
    }
}

/// The add sheet's body: the line, Here with you now, and for one ticked person "Who is …?" with its two
/// choices and, for a new device, who lives here to pick from.
struct HouseholdJoinAddChoosing: View {
    /// Whether it starts with "Anyone who lives here can add someone, in person. Up to 8 people."
    let showsLine: Bool
    /// Everyone here with you now.
    let candidates: [HouseholdJoinCandidate]
    /// The others who live here.
    let residents: [HouseholdJoinResident]
    /// Who is ticked.
    @Binding var ticked: Set<String>
    /// Who the one ticked person is.
    @Binding var choice: HouseholdAddChoice

    var body: some View {
        if showsLine { HouseholdJoinBodyText(text: Text(HouseholdJoinCopy.addLine)) }
        FernletFramedSection(header: Text(HouseholdJoinCopy.hereWithYouNow)) {
            ForEach(candidates) { candidate in
                HouseholdJoinPersonRow(candidate: candidate, isTicked: ticked.contains(candidate.id)) { toggle(candidate) }
            }
        }
        if let person = onlyTicked {
            SectionLabel(Text(HouseholdJoinWording.whoIs(person))).padding(.horizontal, 4).padding(.bottom, -8)
            HouseholdJoinChoiceCard(title: Text(HouseholdJoinCopy.someoneNew), detail: Text(HouseholdJoinWording.getsAPlace(person)),
                                isOn: choice == .someoneNew) { pick(.someoneNew) }
                .accessibilityIdentifier("household.add.someoneNew")
            HouseholdJoinChoiceCard(title: Text(HouseholdJoinCopy.aNewDevice), detail: Text(HouseholdJoinCopy.keepsTheirName),
                                isOn: choice != .someoneNew) { pick(.newDevice(match(for: person))) }
                .accessibilityIdentifier("household.add.newDevice")
            if choice != .someoneNew, !residents.isEmpty { residentPicker }
        }
    }

    /// The one person ticked, when only one is.
    private var onlyTicked: HouseholdJoinCandidate? {
        let people = candidates.filter { $0.canBeAsked && ticked.contains($0.id) }
        return people.count == 1 ? people.first : nil
    }

    /// Who lives here, one to pick (`new1`: "Sam" ticked, "Mike" not).
    private var residentPicker: some View {
        FernletFramedSection(header: nil) {
            ForEach(residents) { resident in
                HouseholdJoinResidentRow(resident: resident, isPicked: choice == .newDevice(resident.member)) {
                    pick(.newDevice(resident.member))
                }
            }
        }
    }

    /// The resident whose name the ticked person's device gives, when exactly one has it; the person still picks.
    private func match(for person: HouseholdJoinCandidate) -> HouseholdMemberID? {
        let named = residents.filter { $0.face.name.localizedCaseInsensitiveCompare(person.face.name) == .orderedSame }
        return named.count == 1 ? named.first?.member : nil
    }

    /// Ticks or unticks one person; the choice goes back to someone new.
    private func toggle(_ candidate: HouseholdJoinCandidate) {
        guard candidate.canBeAsked else { return }
        if ticked.contains(candidate.id) { ticked.remove(candidate.id) } else { ticked.insert(candidate.id) }
        choice = .someoneNew
        FernletFeedback.system.play(.tick)
    }

    /// Picks who the one ticked person is.
    private func pick(_ next: HouseholdAddChoice) {
        guard next != choice else { return }
        choice = next
        FernletFeedback.system.play(.tick)
    }
}

/// One person who lives here, to pick for a new device: the dot, their companion and their name. "Sam,
/// selected" to VoiceOver.
struct HouseholdJoinResidentRow: View {
    /// The person.
    let resident: HouseholdJoinResident
    /// Whether they are the one picked.
    let isPicked: Bool
    /// Picks them.
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 12) {
                HouseholdJoinChoiceDot(isOn: isPicked)
                HouseholdJoinFaceTile(face: resident.face)
                HouseholdJoinRowWords(title: Text(verbatim: resident.face.name), bold: false)
            }
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityIdentifier("household.add.resident")
    }
}

/// A new device for Sam (`new2`): what it does in one action (the old devices out, the new one in), the way that
/// keeps both, then Cancel and Ask Sam.
struct HouseholdNewDeviceSheet: View {
    /// The household's name.
    let householdName: String
    /// Whose new device it is ("Sam").
    let person: String
    /// Who adds it, this person ("Rae").
    let adder: String
    /// Closes the sheet; nothing is asked.
    let onCancel: () -> Void
    /// Asks the new device.
    let onAsk: () -> Void

    var body: some View {
        HouseholdJoinSheetBody {
            VStack(alignment: .leading, spacing: 12) {
                HouseholdJoinLine(text: Text(HouseholdJoinCopy.keepsTheSame(person)), icon: .sprite(WorldSprites.diary))
                HouseholdJoinLine(text: Text(HouseholdJoinCopy.otherDevicesLeave(person, household: householdName)),
                                  icon: .sprite(HouseholdJoinSprites.phone))
                HouseholdJoinLine(text: Text(HouseholdJoinCopy.everyoneSeesAdded(adder, for: person)),
                                  icon: .sprite(FriendsSprites.people))
            }
            HouseholdJoinTipNotice(sprite: HouseholdJoinSprites.pad, title: Text(HouseholdJoinCopy.stillHasOne(person)),
                               detail: Text(HouseholdJoinCopy.addFromIt(person)))
        } footer: {
            HouseholdJoinNoteText(text: Text(HouseholdJoinCopy.onlyWithThemHere(person)))
            HouseholdJoinButtonPair(wayOut: Text(HouseholdJoinCopy.cancel), main: Text(HouseholdJoinWording.askButton([person])),
                                identifier: "household.newDevice", onWayOut: onCancel, onMain: onAsk)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(HouseholdJoinCopy.newDeviceTitle(person)), onCancel: onCancel)
        }
        .accessibilityIdentifier("household.newDevice")
    }
}

/// A notice with a bold question and its answer (`notice(ic, t, d)`), on sage in the ink frame: "Does Sam still
/// have one that's in?". One element to VoiceOver: the question, then the answer.
struct HouseholdJoinTipNotice: View {
    /// The icon.
    let sprite: WorldSprite
    /// The question.
    let title: Text
    /// The answer.
    let detail: Text

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        AdaptiveStack(spacing: 10, horizontalAlignment: .leading, verticalAlignment: .top) {
            WorldSpriteView(sprite: sprite, scale: 2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                title.font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                detail.font(FernletFramedFont.notice).foregroundStyle(WorldPalette.bark).fernletWrappingText()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(WorldPalette.sage, in: shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .accessibilityElement(children: .combine)
    }
}
