// HouseholdGymPrompts.swift
// Fernlet
//
// The questions of the switch "This place is the household's" (step 3d; `h2`, `h3`, `h11`, `h12`): plain prompts with their answers
// stacked, closed only by a button. Cancel and Keep Maple Street's change nothing.

import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

extension View {
    /// Asks `ask` while it is set; `answer` hears anything but the way out.
    func householdGymPrompt(_ ask: Binding<HouseholdGymAsk?>, household: String, place: String,
                            answer: @escaping (HouseholdGymAnswer) -> Void) -> some View {
        modifier(HouseholdGymPrompt(ask: ask, household: household, place: place, answer: answer))
    }
}

/// Implements ``SwiftUICore/View/householdGymPrompt(_:household:place:answer:)``.
struct HouseholdGymPrompt: ViewModifier {
    @Binding var ask: HouseholdGymAsk?
    let household: String
    let place: String
    let answer: (HouseholdGymAnswer) -> Void
    /// "Add 1 thing you have that it doesn't", not ticked to begin with.
    @State private var adds = false

    func body(content: Content) -> some View {
        content
            .fernletPrompt(title, isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), tone: .serious,
                           accessory: accessory, actions: { buttons }, message: { message })
            .onChange(of: ask == nil) { adds = false }
    }

    private var title: Text {
        switch ask {
        case .putIn: Text(HouseholdGymCopy.putInTitle)
        case .useOwn: Text(HouseholdGymCopy.ownTitle)
        case .keepCopy: Text(HouseholdGymCopy.stopTitle(household))
        case .use, nil: Text(HouseholdGymCopy.useTitle(household))
        }
    }

    private var message: Text? {
        switch ask {
        case .putIn(let own): Text(HouseholdGymCopy.putInLine(household, amount: HouseholdGymWording.amount(own)))
        case .use(let list, let hasOwn, _): Text(verbatim: HouseholdGymWording.useLine(list, hasOwn: hasOwn))
        case .useOwn(let own): Text(verbatim: HouseholdGymWording.ownLine(own, place: place, household: household))
        case .keepCopy: Text(HouseholdGymCopy.stopLine(place, household: household))
        case nil: nil
        }
    }

    /// The tick box of `h3`, where the place's own list has something the household's hasn't.
    private var accessory: AnyView? {
        guard case .use(_, _, let missing) = ask, !missing.things.isEmpty else { return nil }
        return AnyView(HouseholdGymMissingRow(missing: missing, isOn: $adds))
    }

    @FernletPromptButtons
    private var buttons: [FernletPromptButton] {
        switch ask {
        case .putIn(let own):
            FernletPromptButton(Text(HouseholdGymCopy.putInMine), role: .main, identifier: "household.gym.putIn.mine") { answer(.on(.adding(own))) }
            FernletPromptButton(Text(HouseholdGymCopy.startEmpty), identifier: "household.gym.putIn.empty") { answer(.on(.asItIs)) }
            FernletPromptButton("Cancel", role: .cancel, identifier: "household.gym.cancel")
        case .use(_, _, let missing):
            FernletPromptButton(Text(HouseholdGymCopy.useIt), role: .main, identifier: "household.gym.use.yes") {
                answer(.on(adds ? .adding(missing) : .asItIs))
            }
            FernletPromptButton("Cancel", role: .cancel, identifier: "household.gym.cancel")
        case .useOwn:
            FernletPromptButton(Text(HouseholdGymCopy.useMine), role: .main, identifier: "household.gym.own.yes") { answer(.off) }
            FernletPromptButton(Text(HouseholdGymCopy.keepTheirs(household)), role: .cancel, identifier: "household.gym.own.no")
        case .keepCopy:
            FernletPromptButton(Text(HouseholdGymCopy.keepCopy), role: .main, identifier: "household.gym.stop.yes") { answer(.off) }
            FernletPromptButton(Text(HouseholdGymCopy.keepTheirs(household)), role: .cancel, identifier: "household.gym.own.no")
        case nil:
            [FernletPromptButton]()
        }
    }
}

/// "Add 1 thing you have that it doesn't", with what it is under it: a tick box, one stop to VoiceOver.
struct HouseholdGymMissingRow: View {
    /// What the place's own list has and the household's doesn't.
    let missing: HouseholdGymList
    @Binding var isOn: Bool
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        FernletFramedSection {
            Button {
                FernletFeedback.system.play(.tick)
                isOn.toggle()
            } label: {
                AdaptiveStack(spacing: 12, horizontalAlignment: .leading) {
                    HouseholdJoinTickBox(isOn: isOn)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(HouseholdGymCopy.addMissing(missing.things.count))
                            .font(FernletFramedFont.rowTitle)
                            .foregroundStyle(look?.text ?? WorldPalette.bark)
                            .fernletWrappingText()
                        Text(verbatim: HouseholdGymWording.names(missing.things, bar: missing.bar))
                            .font(FernletFramedFont.rowDetail)
                            .foregroundStyle(look?.dim ?? WorldPalette.dim)
                            .fernletWrappingText()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityIdentifier("household.gym.use.add")
        }
    }
}
