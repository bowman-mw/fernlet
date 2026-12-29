import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// The areas to work around and the person's own note, picked one by one.
struct CoachCheckInInjuryPage: View {
    @Bindable var making: CoachCheckInMaking
    let coach: String

    var body: some View {
        CoachCheckInFrame {
            CoachLinkText(CoachCheckInCopy.pickSome(coach))
            if let areas = making.facts?.areas, !areas.isEmpty {
                FernletFramedSection(header: Text(verbatim: CoachCheckInCopy.areas)) { ForEach(areas, id: \.area) { row($0) } }
            }
            if let note = making.facts?.injuryNote {
                FernletFramedSection(header: Text(verbatim: CoachCheckInCopy.ownNote)) {
                    row(isOn: making.choices.picksInjuryNote, identifier: "coachCheckIn.pick.note") { making.choices.picksInjuryNote.toggle() } words: {
                        CoachLinkText(note)
                        detail(CoachCheckInCopy.allOrNone)
                    }
                }
            }
            CoachMeetFoot(text: CoachCheckInCopy.notToldAbout(coach))
        } footer: {
            CoachLinkButton(title: CoachCheckInCopy.donePicking(making.choices.pickedCount), identifier: "coachCheckIn.injuries.done") { making.path = [] }
        }
        .fernletPushedPage(verbatim: CoachCheckInCopy.injuryNotes)
        .accessibilityIdentifier("coachCheckIn.injuryPage")
    }

    private func row(_ one: CoachCheckInFacts.Area) -> some View {
        row(isOn: making.choices.pickedAreas.contains(one.area), identifier: "coachCheckIn.pick.\(one.area.rawValue)") {
            making.choices.pickedAreas.formSymmetricDifference([one.area])
        } words: {
            Text(verbatim: one.area.displayName).font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
            detail(CoachCheckInCopy.severity(isSevere: one.severity == .severe))
        }
    }

    private func detail(_ text: String) -> some View {
        Text(verbatim: text).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
    }

    private func row(isOn: Bool, identifier: String, toggle: @escaping () -> Void, @ViewBuilder words: () -> some View) -> some View {
        Button(action: toggle) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) { words() }.frame(maxWidth: .infinity, alignment: .leading)
                CoachCheckInTick(isOn: isOn)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(identifier)
    }
}
