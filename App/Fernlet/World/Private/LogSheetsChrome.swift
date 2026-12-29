import FernletLook
import FernletUI
import SwiftUI

/// A personal care task's pixel icon (World Review Batch 3, `b3-hygiene`), chosen from the task's
/// stored SF Symbol name, a frozen token the domain owns: brushing the tooth, skincare the drop,
/// sunscreen the star, the shower the tub, deodorant the leaf, flossing the floss case, the evening
/// skincare the moon. A task the person wrote themselves (any other symbol) gets the check.
enum PersonalCareSprites {
    /// The sprite for a task's `systemImage` token.
    static func sprite(forSymbol symbol: String) -> WorldSprite {
        switch symbol {
        case "mouth": WorldSprites.tooth
        case "checkmark.seal": WorldSprites.floss
        case "shower": WorldSprites.tub
        case "sparkle": WorldSprites.leaf
        case "sun.max": WorldSprites.drop
        case "drop": WorldSprites.star
        case "moon": WorldSprites.moon
        default: WorldSprites.check
        }
    }

    /// The ink a task's icon draws in: the dim token for the pale moon, which all but vanishes on
    /// light paper; the sprite's own colours (nil) for the rest.
    static func tint(forSymbol symbol: String) -> Color? {
        symbol == "moon" ? WorldPalette.dim : nil
    }
}

/// A sheet's date row in the World look (`b3-log-period`, `b3-log-intimacy`): the field's name in bold
/// ink on the left, the compact date picker on the right; stacked when the two don't fit side by side
/// (the largest text sizes).
struct PrivateDateRow<Picker: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let picker: Picker

    var body: some View {
        // Side by side while both fit, else the day under its name: one layout over the same two
        // views, so the audit's text-size pass follows "Date" across the line (`SpreadOrStackLayout`).
        SpreadOrStackLayout(spacing: 8, minimumGap: 20) {
            label
            picker
        }
    }

    /// The field's name.
    private var label: some View {
        Text(title)
            .font(FernletFramedFont.rowTitleBold)
            .foregroundStyle(WorldPalette.bark)
    }
}

/// A sheet's day as the framed date button (`ref-frames-period`, the frame rule: controls keep their
/// frames): the day in a framed paper button where iOS draws its grey pill. iOS's own compact date picker
/// lies over it, drawn clear (`colorMultiply(.clear)` keeps it tappable and readable by VoiceOver, where
/// an opacity of 0 would not), so a tap opens iOS's calendar as before and VoiceOver reads iOS's picker;
/// the framed words are decoration.
struct PrivateDateButton: View {
    /// The picker's name, for VoiceOver.
    let title: LocalizedStringKey
    @Binding var date: Date
    /// The days that may be picked (never the future).
    let range: PartialRangeThrough<Date>
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Text(date, format: .dateTime.month(.abbreviated).day().year())
            .font(FernletFramedFont.chip)
            .foregroundStyle(look?.text ?? WorldPalette.bark)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .fernletFrameRulePiece(.button, fill: look?.raised, cornerRadius: 10)
            .accessibilityHidden(true)
            .overlay {
                DatePicker(title, selection: $date, in: range, displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .tint(WorldPalette.mossInk)
                    .colorMultiply(.clear)
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("privateDate.button")
    }
}

/// The tick box at the end of a personal care row (`b3-hygiene`): an empty framed square, or the moss
/// square with a white pixel tick when the task is done. Decorative: the row says "completed" or
/// "not done yet" itself.
struct CareTickBox: View {
    let isDone: Bool

    /// The square's side, frame included.
    static let side: CGFloat = 28

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        Group {
            if isDone {
                WorldSpriteView(sprite: WorldSprites.check, scale: 2, tint: WorldPalette.onAccent)
                    .frame(width: Self.side, height: Self.side)
                    .background(WorldPalette.accent, in: shape)
            } else {
                Color.clear
                    .frame(width: Self.side, height: Self.side)
                    .background(WorldPalette.paperLight, in: shape)
            }
        }
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: 2.5))
        .accessibilityHidden(true)
    }
}

/// The Log period sheet's tick-box rows (owner, 2026-12-02: "they should be checkboxes instead of
/// toggles"): the row's name on the left and, on the trailing edge where the framed switch drew its
/// track, the framed square ``CareTickBox`` draws. The whole row is the control and is at least 44 pt
/// tall, so the 28-pt box is never the touch target, at any text size.
///
/// A `ToggleStyle`, so the sheet's `Toggle`s keep their bindings and VoiceOver still hears a switch
/// with the row's name and "on" or "off" (the system switch stands in for the row); Voice Control takes
/// the row's name as before. It plays no feedback, as the framed switch it replaces played none.
/// Without the framed look it draws what the sheet drew before: `FernletFramedToggleStyle`.
struct CareTickToggleStyle: ToggleStyle {
    /// A tick-box row's least height: the touch target.
    static let rowHeight: CGFloat = 44
    /// The air the box has above and below it inside a row of ``rowHeight``. A card of these rows
    /// gives it back to its own padding, so the frame sits the card's 14 pt from the box itself.
    static let air: CGFloat = (rowHeight - CareTickBox.side) / 2

    func makeBody(configuration: Configuration) -> some View {
        CareTickToggleRow(configuration: configuration)
    }
}

/// One tick-box row: a nested view because a `ToggleStyle` cannot read the environment.
private struct CareTickToggleRow: View {
    /// The toggle this row draws: its label and its on/off binding.
    let configuration: ToggleStyleConfiguration
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if look != nil {
            Button { configuration.isOn.toggle() } label: {
                HStack {
                    configuration.label
                    Spacer(minLength: 12)
                    CareTickBox(isDone: configuration.isOn)
                }
                .frame(minHeight: CareTickToggleStyle.rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // The system switch stands in for the row, stated outright so the stand-in can never be
            // drawn by this style again.
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
                    .toggleStyle(.switch)
            }
        } else {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(FernletFramedToggleStyle())
        }
    }
}
