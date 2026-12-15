import FernletDomainModel
import FernletUI
import SwiftUI

/// How much of a dish or product to log (owner, 2026-12-03, review page F7y3NznvgrXdvhHGwowksR): a framed
/// − 1 serving + with "Other…" after it, which opens the amount sheet. It starts on one serving wherever it
/// is drawn, so a log that leaves it alone takes the taps it always took.
///
/// "Other…" wraps under the stepper where the two do not share a line (the large text sizes). Where the
/// amount's words would be wider than the card (the two largest sizes, or a long unit at any accessibility
/// size), the stepper shows the number and the words follow under it.
///
/// With ``isNone``, a dish on the household's table (step 3b) starts at None, which lies below the first step. No other row has it.
struct AmountRow: View {
    @Binding var choice: ChosenAmount
    let subject: AmountSubject
    /// The stepper's spoken name.
    var spokenName: LocalizedStringKey = "How much?"
    /// The stepper's words when they are not the amount's own (a meal logged before amounts were kept).
    var spokenValue: String?
    /// Whether none of it was had; nil for a row that has no None.
    var isNone: Binding<Bool>?
    /// Opens the amount sheet; nil draws no "Other…".
    var onOther: (() -> Void)?
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            controls
            if isCompact {
                Text(verbatim: words)
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
                    // The stepper says it.
                    .accessibilityHidden(true)
            }
        }
    }

    /// The amount in words.
    private var words: String { atNone ? AddressedCopy.plain(HouseholdTableCopy.none) : spokenValue ?? AmountText.text(choice) }

    /// Whether the row is on None now.
    private var atNone: Bool { isNone?.wrappedValue == true }

    /// Whether the stepper shows the number alone.
    private var isCompact: Bool {
        guard spokenValue == nil, !atNone, dynamicTypeSize.isAccessibilitySize else { return false }
        // On a dish of the household's table, inside a sheet's card, more than one already is too wide a step earlier.
        if isNone != nil, dynamicTypeSize >= .accessibility3, choice.quantity > 1 { return true }
        return dynamicTypeSize >= .accessibility4 || choice.unit != .servings
    }

    /// What the stepper shows: the words, or the number alone where they would not fit.
    private var shown: Text { Text(verbatim: isCompact ? AmountText.field(choice) : words) }

    private var controls: some View {
        FlowLayout(spacing: 12) {
            stepper
            if let onOther {
                Button(action: onOther) {
                    Text("Other…")
                        .font(FernletFramedFont.buttonSmall)
                        .foregroundStyle(look?.link ?? Color.moss)
                        .frame(minHeight: 36)
                        .padding(.horizontal, 2)
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Other amount"))
                .accessibilityInputLabels([Text("Other"), Text("Other amount")])
                .accessibilityIdentifier("amount.other")
            }
        }
    }

    private var stepper: some View {
        FernletStepper(
            spokenName, value: shown,
            canDecrement: !atNone && (isNone != nil || choice.stepped(up: false, of: subject) != nil),
            canIncrement: atNone || choice.stepped(up: true, of: subject) != nil,
            onDecrement: { step(up: false) },
            onIncrement: { step(up: true) }
        )
        .accessibilityValue(Text(verbatim: words))
        .accessibilityIdentifier("amount.stepper")
    }

    /// One step along the amount's own ladder. Below its first step lies None, where the row has one; and from None the first
    /// step is the ladder's first.
    private func step(up: Bool) {
        guard let isNone else {
            choice = choice.stepped(up: up, of: subject) ?? choice
            return
        }
        if isNone.wrappedValue {
            guard up else { return }
            choice = ChosenAmount(quantity: 0, unit: choice.unit).stepped(up: true, of: subject) ?? .oneServing
            isNone.wrappedValue = false
        } else if let stepped = choice.stepped(up: up, of: subject) {
            choice = stepped
        } else if !up {
            isNone.wrappedValue = true
        }
    }
}

/// The amount on top of a Log menu's meals: a small heading over the row.
struct AmountMenuHeader: View {
    @Binding var choice: ChosenAmount
    let subject: AmountSubject
    let onOther: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("How much?")
                .font(FernletFramedFont.sectionLabel)
                .textCase(.uppercase)
                .kerning(0.8)
                .foregroundStyle(look?.dim ?? Color.slate)
                .accessibilityAddTraits(.isHeader)
            AmountRow(choice: $choice, subject: subject, onOther: onOther)
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
