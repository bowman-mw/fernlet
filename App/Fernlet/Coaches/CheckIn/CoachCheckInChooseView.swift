import FernletCoachPairing
import FernletLook
import FernletUI
import SwiftUI

/// What goes in: a switch for each part that Fernlet has something for, two boxes to type in, and a note.
struct CoachCheckInChoosePage: View {
    @Bindable var making: CoachCheckInMaking
    let coach: String

    var body: some View {
        CoachCheckInFrame {
            if let facts = making.facts { page(facts) } else { ProgressView().tint(WorldPalette.mossInk).frame(maxWidth: .infinity) }
        } footer: {
            CoachLinkButton(title: CoachCheckInCopy.lookItOver, identifier: "coachCheckIn.lookOver", action: making.lookOver)
                .disabled(!making.canLookOver)
        }
        .keyboardDoneToolbar()
        .accessibilityIdentifier("coachCheckIn.choose")
    }

    @ViewBuilder private func page(_ facts: CoachCheckInFacts) -> some View {
        CoachLinkText(CoachCheckInCopy.intro(facts))
        if [.workouts, .food, .sleep, .water].contains(where: { facts.has($0, making.choices) }) { days(facts) }
        FernletFramedSection(header: Text(verbatim: CoachCheckInCopy.aboutYou)) {
            if let weight = facts.weight {
                row(.weight, WorldSprites.chart, title: String(localized: "Weight"), detail: CoachCheckInCopy.weight(weight, isDated: facts.isWeightDated))
            }
            measurements(facts)
            if let age = facts.age { row(.age, WorldSprites.calendar, tint: nil, title: String(localized: "Age"), detail: age.formatted()) }
            if let goal = facts.goal { row(.goal, WorldSprites.flag, tint: nil, title: String(localized: "Goal"), detail: goal) }
            if !facts.movements.isEmpty {
                row(.avoid, WorldSprites.grip, title: CoachCheckInCopy.movementsToAvoid, detail: CoachCheckInCopy.avoided(facts.movements, coach: coach))
            }
        }
        FernletFramedSection(header: Text(verbatim: CoachCheckInCopy.fromYou)) { note }
        if facts.hasInjuryNotes {
            FernletFramedSection(header: Text(verbatim: CoachCheckInCopy.offUnless)) { injuries(facts) }
        }
        CoachLinkNote(CoachCheckInCopy.neverGoIn(coach))
        if let problem = making.problem {
            CoachLinkNote(problem == .hasNothing ? CoachCheckInCopy.nothingYet : CoachCheckInCopy.cannotBeMade, fill: CoachLinkPalette.yellow)
                .accessibilityIdentifier("coachCheckIn.problem")
        }
    }

    private func days(_ facts: CoachCheckInFacts) -> some View {
        FernletFramedSection(header: Text(verbatim: CoachCheckInCopy.daysHeading(facts.dayCount))) {
            if !facts.workouts.isEmpty { row(.workouts, WorldSprites.dumbbell, title: String(localized: "Workouts"), detail: CoachCheckInCopy.workoutsDone(facts.workouts)) }
            if !facts.food.isEmpty { row(.food, WorldSprites.bowl, title: CoachCheckInCopy.foodLogs, detail: CoachLinkCopy.days(facts.food.count)) }
            if let sleep = facts.sleep {
                row(.sleep, WorldSprites.rest, title: String(localized: "Sleep"), detail: CoachCheckInCopy.nights(sleep.nights, fromHealth: facts.isSleepFromHealth))
            }
            if facts.water != nil { row(.water, WorldSprites.drop, tint: nil, title: String(localized: "Water"), detail: CoachLinkCopy.days(facts.waterDays)) }
        }
    }

    private func isOn(_ part: CheckIn.Part) -> Binding<Bool> { Binding { making.isOn(part) } set: { making.set(part, isOn: $0) } }

    private func row(_ part: CheckIn.Part, _ sprite: WorldSprite, tint: Color? = CoachLinkPalette.icon, title: String, detail: String) -> some View {
        Toggle(isOn: isOn(part)) { CoachCheckInRowWords(sprite: sprite, tint: tint, title: title, detail: detail) }
            .toggleStyle(FernletFramedToggleStyle())
            .accessibilityIdentifier("coachCheckIn.switch.\(part.rawValue)")
    }

    private func measurements(_ facts: CoachCheckInFacts) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            row(.measurements, WorldSprites.target, tint: WorldPalette.iconInk, title: CoachCheckInCopy.measurements, detail: CoachCheckInCopy.typeAny(dayCount: facts.dayCount))
            if making.isOn(.measurements) {
                CoachCheckInMeasureFields(waist: $making.choices.waist, upperArm: $making.choices.upperArm, inInches: facts.usesImperial)
                    .padding(.leading, 38).padding(.bottom, 13)
            }
        }
    }

    private var note: some View {
        VStack(alignment: .leading, spacing: 4) {
            row(.note, WorldSprites.pen, tint: nil, title: CoachCheckInCopy.shortNote, detail: CoachCheckInCopy.writeFresh)
            if making.isOn(.note) {
                SheetTextEditor(text: Binding { making.choices.note } set: { making.choices.note = String($0.prefix(CheckInLimits.noteLength)) },
                                verbatimPlaceholder: CoachCheckInCopy.noteFor(coach), minHeight: 96)
                    .padding(.bottom, 14)
                    .accessibilityIdentifier("coachCheckIn.note")
            }
        }
    }

    /// The words open the page and the switch switches, so they are two controls.
    private func injuries(_ facts: CoachCheckInFacts) -> some View {
        HStack(spacing: 0) {
            Button { making.path = [.injuries] } label: {
                CoachCheckInRowWords(sprite: WorldSprites.bandage, tint: nil, title: CoachCheckInCopy.injuryNotes, detail: CoachCheckInCopy.injuriesToPick(facts))
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("coachCheckIn.injuries")
            Toggle(isOn: isOn(.injuryNotes)) { Color.clear.frame(width: 1, height: 1).accessibilityLabel(Text(verbatim: CoachCheckInCopy.injuryNotes)) }
                .toggleStyle(FernletFramedToggleStyle())
                .fixedSize()
                .accessibilityIdentifier("coachCheckIn.switch.injuryNotes")
        }
    }
}

/// The boxes for a waist and an upper arm, and what is said about a number that can't be right.
struct CoachCheckInMeasureFields: View {
    @Binding var waist: String
    @Binding var upperArm: String
    let inInches: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        let problems = CoachCheckInMeasurement.allCases.compactMap(problem)
        VStack(alignment: .leading, spacing: 8) {
            layout {
                field(.waist, text: $waist)
                field(.upperArm, text: $upperArm)
            }
            ForEach(problems, id: \.self) {
                Text(verbatim: $0).font(FernletFramedFont.rowDetailBold).foregroundStyle(Color.terracottaInk).fernletWrappingText()
                    .accessibilityIdentifier("coachCheckIn.measureProblem")
            }
            if problems.isEmpty {
                Text(verbatim: CoachCheckInCopy.leaveEmpty).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
            }
        }
    }

    private func problem(with measurement: CoachCheckInMeasurement) -> String? {
        CoachCheckInCopy.problem(measurement.read(measurement == .waist ? waist : upperArm, inInches: inInches), of: measurement, inInches: inInches)
    }

    private func field(_ measurement: CoachCheckInMeasurement, text: Binding<String>) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10), name = measurement.what.shownName, unit = CoachCheckInCopy.unit(inInches: inInches)
        let problem = problem(with: measurement)
        return VStack(alignment: .leading, spacing: 5) {
            SectionLabel(Text(verbatim: name)).accessibilityHidden(true)
            HStack(spacing: 6) {
                TextField(text: text, prompt: .fieldPrompt(verbatim: "")) { Text(verbatim: name) }
                    .font(FernletFramedFont.field)
                    .foregroundStyle(WorldPalette.bark)
                    .keyboardType(.decimalPad)
                    .frame(minHeight: 44)
                    .accessibilityLabel(Text(verbatim: "\(name), \(unit)"))
                    .accessibilityHint(Text(verbatim: problem ?? ""))
                    .accessibilityIdentifier("coachCheckIn.measure.\(measurement.rawValue)")
                Text(verbatim: unit).font(FernletFramedFont.rowValue).foregroundStyle(WorldPalette.dim).accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .background(WorldPalette.paperLight, in: shape)
            .overlay(shape.strokeBorder(problem == nil ? WorldPalette.ink : Color.terracottaInk, lineWidth: 2))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
