import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// Two answers side by side, neither chosen until the person taps one. The chosen one is filled, carries a
/// check and says it is selected. Where a word would break they go one over the other.
struct CoachLinkChoiceBar<Answer: Hashable>: View {
    /// One answer.
    struct Option: Identifiable {
        let answer: Answer
        let title: String
        /// The test token.
        let identifier: String
        var id: Answer { answer }
    }

    let options: [Option]
    /// The answer given, or nil.
    let chosen: Answer?
    let onChoose: (Answer) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
        let shape = RoundedRectangle(cornerRadius: 10)
        layout {
            ForEach(options) { option in segment(option) }
        }
        .fixedSize(horizontal: false, vertical: true)
        // The rule between the two is the ink behind them.
        .background(WorldPalette.ink)
        .clipShape(shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .accessibilityElement(children: .contain)
    }

    private func segment(_ option: Option) -> some View {
        let isOn = option.answer == chosen
        return Button { onChoose(option.answer) } label: {
            HStack(spacing: 6) {
                if isOn { FernletIcon(.check, scale: 2, tint: look?.onAccent ?? WorldPalette.onAccent) }
                Text(verbatim: option.title)
                    .font(FernletFramedFont.buttonSmall)
                    .foregroundStyle(isOn ? (look?.onAccent ?? WorldPalette.onAccent) : WorldPalette.bark)
                    .multilineTextAlignment(.center)
                    .fernletWrappingText()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 46, maxHeight: .infinity)
            .background(isOn ? (look?.accent ?? WorldPalette.moss) : WorldPalette.paperLight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(option.identifier)
    }
}

/// Three answers as rows with a checkbox, the first with a picture of the backup.
struct CoachLinkChoiceList<Answer: Hashable>: View {
    let options: [CoachLinkChoiceBar<Answer>.Option]
    let chosen: Answer?
    /// The exercise the first row's picture shows.
    let pictured: String
    let sex: BiologicalSex
    let onChoose: (Answer) -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        VStack(spacing: 0) {
            ForEach(options) { option in
                if option.id != options.first?.id { WorldPalette.rule.frame(height: 1) }
                row(option, hasPicture: option.id == options.first?.id)
            }
        }
        .background(WorldPalette.paperLight)
        .clipShape(shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .accessibilityElement(children: .contain)
    }

    private func row(_ option: CoachLinkChoiceBar<Answer>.Option, hasPicture: Bool) -> some View {
        let isOn = option.answer == chosen
        return Button { onChoose(option.answer) } label: {
            HStack(spacing: 12) {
                ShoppingCheckbox(isOn: isOn)
                Text(verbatim: option.title)
                    .font(isOn ? FernletFramedFont.bodyBold : FernletFramedFont.body)
                    .foregroundStyle(WorldPalette.bark)
                    .multilineTextAlignment(.leading)
                    .fernletWrappingText()
                    .frame(maxWidth: .infinity, alignment: .leading)
                if hasPicture { CoachLinkExercisePicture(name: pictured, sex: sex, width: 52) }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .frame(minHeight: 52)
            .background(isOn ? CoachLinkPalette.green : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(option.identifier)
    }
}
