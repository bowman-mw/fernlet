import FernletLook
import FernletUI
import SwiftUI

/// The clock arithmetic behind Settings' time chips: a time of day is stored as minutes after midnight,
/// so it is the same wall-clock time every day and in every time zone.
nonisolated enum SettingsClock {
    /// Minutes in a day.
    static let day = 24 * 60

    /// `minutes` folded into one day (a stored value is never trusted to be in range).
    static func folded(_ minutes: Int) -> Int {
        ((minutes % day) + day) % day
    }

    /// `minutes` moved by `step`, wrapping around midnight.
    static func step(_ minutes: Int, by step: Int) -> Int {
        folded(minutes + step)
    }

    /// The time as the phone writes it ("10:30 PM", "22:30").
    static func text(_ minutes: Int, calendar: Calendar = .current) -> String {
        let value = folded(minutes)
        let date = calendar.date(bySettingHour: value / 60, minute: value % 60, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    /// Whether `locale` writes times with AM and PM.
    static func usesTwelveHours(_ locale: Locale) -> Bool {
        (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "").contains("a")
    }

    /// The wheel's minutes: every five, plus a stored minute between them (10:32 shows as it is until changed).
    static func minuteChoices(including minutes: Int) -> [Int] {
        let current = folded(minutes) % 60
        return Array(Set(stride(from: 0, to: 60, by: 5)).union([current])).sorted()
    }

    /// The hour on a twelve-hour wheel (12, 1 … 11) for an hour of the day.
    static func twelveHour(_ hour: Int) -> Int {
        hour % 12 == 0 ? 12 : hour % 12
    }

    /// The hour of the day for a twelve-hour wheel's hour and half of the day.
    static func hourOfDay(twelveHour: Int, afternoon: Bool) -> Int {
        (twelveHour % 12) + (afternoon ? 12 : 0)
    }
}

/// A time-of-day row on a Settings page (game feel, item 3, pick P1): the row's icon and name, then the
/// time on a framed chip. Tapping the chip turns it sage and opens a tray under the row with a wheel in
/// the World's colours (hours, minutes in 5-minute steps, AM/PM where the phone uses it); every turn
/// saves at once, as the system picker it replaces did. Done, or a second tap on the chip, closes it.
///
/// VoiceOver hears "Bedtime, 10:30 PM, adjustable": swiping up or down moves it 5 minutes, a double tap
/// opens the tray. Voice Control says "Tap Bedtime".
struct SettingsTimeRow: View {
    let title: LocalizedStringKey
    let sprite: WorldSprite
    @Binding var minutes: Int
    let identifier: String
    /// Extra Voice Control names besides the title ("Wake" for Wake-up).
    var inputLabels: [Text] = []
    @State private var isOpen = false
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                                             : AnyLayout(HStackLayout(spacing: 12))
            layout {
                HStack(spacing: 12) {
                    SettingsRowIcon(sprite: sprite)
                    Text(title)
                        .font(FernletFramedFont.rowTitle)
                        .foregroundStyle(look?.text ?? Color.bark)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                chip
            }
            // One element for the whole row, name and chip together, so the drawn name sits inside the
            // element that speaks it. Hidden, with the chip alone carrying it, the name was text on
            // screen that no element held (2026-12-02, Settings › Appearance's audit).
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(title))
            .accessibilityValue(Text(verbatim: time))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle() }
            .accessibilityAdjustableAction { direction in
                minutes = SettingsClock.step(minutes, by: direction == .increment ? 5 : -5)
            }
            .accessibilityInputLabels([Text(title)] + inputLabels)
            .accessibilityIdentifier(identifier)
            if isOpen {
                SettingsTimeTray(minutes: $minutes) { toggle() }
                    .transition(.opacity)
            }
        }
        .padding(.vertical, 8)
    }

    /// The time as the chip writes it and VoiceOver says it.
    private var time: String { SettingsClock.text(minutes) }

    /// The chip a finger taps. The row above is its accessibility element.
    private var chip: some View {
        Button(action: toggle) {
            Text(verbatim: time)
        }
        .buttonStyle(SettingsTimeChipStyle(isOpen: isOpen))
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { isOpen.toggle() }
    }
}

/// The framed time chip: the time in Fraunces on raised paper in the ink frame, sage with a moss ring
/// while its tray is open.
struct SettingsTimeChipStyle: ButtonStyle {
    let isOpen: Bool

    func makeBody(configuration: Configuration) -> some View {
        ChipBody(configuration: configuration, isOpen: isOpen)
    }

    /// Nested so the style can read the look.
    private struct ChipBody: View {
        let configuration: ButtonStyleConfiguration
        let isOpen: Bool
        @Environment(\.fernletFramedLook) private var look

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 8)
            configuration.label
                .font(.custom(FernletFontName.frauncesSemiBold, size: 18, relativeTo: .body))
                .monospacedDigit()
                .foregroundStyle(look?.text ?? Color.bark)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(minHeight: 44)
                .background(isOpen ? (look?.sage ?? Color.cream) : (look?.raised ?? Color.cream), in: shape)
                .overlay { if isOpen { shape.inset(by: 3).strokeBorder(look?.mark ?? Color.moss, lineWidth: 1.5) } }
                .overlay(shape.strokeBorder(look?.ink ?? Color.bark, lineWidth: FernletFramedLook.frameWidth))
                .offset(y: configuration.isPressed ? 2 : 0)
                .background { shape.fill(look?.shadow ?? Color.bark).offset(y: 2) }
                .contentShape(shape)
        }
    }
}

/// The tray under a time chip: one wheel column for hours, one for minutes and, on a twelve-hour phone,
/// one for AM/PM, the chosen row on a framed sage band; then Done.
struct SettingsTimeTray: View {
    @Binding var minutes: Int
    let onDone: () -> Void
    @Environment(\.locale) private var locale
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let twelve = SettingsClock.usesTwelveHours(locale)
        VStack(alignment: .trailing, spacing: 8) {
            HStack(spacing: 6) {
                SettingsWheelColumn(label: "Hour", values: twelve ? Array(1...12) : Array(0...23),
                                    selection: hourBinding(twelve: twelve)) { Text($0, format: .number) }
                SettingsWheelColumn(label: "Minute", values: SettingsClock.minuteChoices(including: minutes),
                                    selection: minuteBinding) { Text($0, format: .number.precision(.integerLength(2)).grouping(.never)) }
                if twelve {
                    SettingsWheelColumn(label: "AM or PM", values: [0, 1], selection: afternoonBinding) { value in
                        Text(verbatim: value == 0 ? Calendar.current.amSymbol : Calendar.current.pmSymbol)
                    }
                }
            }
            Button("Done", action: onDone)
                .font(FernletFramedFont.buttonSmall)
                .foregroundStyle(look?.link ?? Color.moss)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier("settings.timeTray.done")
        }
        .padding(10)
        .background(look?.raised ?? Color.cream, in: RoundedRectangle(cornerRadius: 10))
    }

    private var hour: Int { SettingsClock.folded(minutes) / 60 }
    private var minute: Int { SettingsClock.folded(minutes) % 60 }

    private func hourBinding(twelve: Bool) -> Binding<Int> {
        Binding(
            get: { twelve ? SettingsClock.twelveHour(hour) : hour },
            set: { picked in
                let newHour = twelve ? SettingsClock.hourOfDay(twelveHour: picked, afternoon: hour >= 12) : picked
                minutes = newHour * 60 + minute
            }
        )
    }

    private var minuteBinding: Binding<Int> {
        Binding(get: { minute }, set: { minutes = hour * 60 + $0 })
    }

    private var afternoonBinding: Binding<Int> {
        Binding(get: { hour >= 12 ? 1 : 0 },
                set: { minutes = SettingsClock.hourOfDay(twelveHour: SettingsClock.twelveHour(hour), afternoon: $0 == 1) * 60 + minute })
    }
}

/// One wheel column: the values in a column that snaps row by row, the chosen one on a framed sage band
/// in the middle, two neighbours above and below. VoiceOver hears one adjustable element ("Hour, 10").
struct SettingsWheelColumn: View {
    let label: LocalizedStringKey
    let values: [Int]
    @Binding var selection: Int
    let text: (Int) -> Text
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 34
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(values, id: \.self) { value in
                    text(value)
                        .font(.custom(FernletFontName.frauncesSemiBold, size: 18, relativeTo: .body))
                        .monospacedDigit()
                        .foregroundStyle(value == selection ? (look?.text ?? Color.bark) : (look?.dim ?? Color.slate))
                        .frame(maxWidth: .infinity, minHeight: rowHeight)
                        .contentShape(Rectangle())
                        .onTapGesture { selection = value }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: Binding(get: { Optional(selection) }, set: { if let picked = $0 { selection = picked } }))
        .contentMargins(.vertical, rowHeight * 2, for: .scrollContent)
        .frame(height: rowHeight * 5)
        .background { band }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(text(selection))
        .accessibilityAdjustableAction { direction in
            guard let index = values.firstIndex(of: selection) else { return }
            let next = direction == .increment ? index + 1 : index - 1
            if values.indices.contains(next) { selection = values[next] }
        }
    }

    /// The framed sage band behind the chosen row.
    private var band: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(look?.sage ?? Color.cream)
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(look?.ink ?? Color.bark, lineWidth: FernletFramedLook.frameWidth))
            .frame(height: rowHeight)
    }
}
