import SwiftUI
import FernletScoring
import FernletUI
import FernletDomainModel

/// Settings › Appearance › Companion feelings: the hunger-and-thirst cues switch and the bedtime
/// window (owner decision 2026-09-24).
///
/// Binds the three device-local `CompanionEmotionPreferences` keys directly through `@AppStorage`,
/// so Home redraws the companion the moment one changes; `onChange` lets the sheet republish the
/// widget snapshot, whose emotion timeline is built from the same keys.
///
/// The cue switch is the person's answer to a real tension: hungry and thirsty come from LOGGING
/// gaps, not from anything the app knows about their body, so they must stay gentle — waking hours
/// only, silent when unwell or resting, quiet in the evening — and they must be easy to turn off
/// entirely. Nothing here syncs.
///
/// World build (`b2-settings-appearance`, approved 2026-10-23): the switch and the two times are
/// framed rows on one card, the cue's line under its name, the bedtime note under the card. Game feel,
/// item 3 (approved 2026-12-02): each row has its pixel icon, the two times are framed chips that open
/// the World wheel (``SettingsTimeRow``) in place of the system pickers, and the long lines show a short
/// version with More.
struct CompanionFeelingsSettingsCard: View {
    /// The companion's name as every screen says it, for the "talks in panels" switch.
    var companionName: String = CompanionName.standard
    /// Called after any change, so the widget's emotion timeline is republished at once.
    var onChange: () -> Void = {}

    @AppStorage(CompanionEmotionPreferences.appetiteCuesKey) private var appetiteCuesEnabled = true
    @AppStorage(CompanionEmotionPreferences.bedtimeMinuteKey) private var bedtimeMinute = CompanionSleepWindow.standard.bedtimeMinute
    @AppStorage(CompanionEmotionPreferences.wakeMinuteKey) private var wakeMinute = CompanionSleepWindow.standard.wakeMinute
    /// Whether the companion says a line on a panel's plate (game feel item 1, the owner-reviewed pick W1):
    /// `WorldPlateVoice`'s device-local switch, on until turned off. The plate reads it each time it would speak.
    @AppStorage(WorldPlateVoice.enabledKey) private var plateLinesEnabled = true

    /// The person's term of address, for the cue switch's line.
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    /// The World's framed look; nil draws the same rows on today's cream card.
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Game feel, item 3 (approved 2026-12-02): the first sentence, with the privacy sentence
            // behind More (the owner's pick Q3); VoiceOver always hears all of it.
            SettingsMoreText(short: "Your companion shows how it feels — sleepy at bedtime, happy on a bright day, sad with you on a hard one.",
                             full: "Your companion shows how it feels — sleepy at bedtime, happy on a bright day, sad with you on a hard one. Its feelings are worked out on this phone and are never synced or sent to friends.")
                .padding(.horizontal, 4)
            FernletFramedSection(header: nil) {
                appetiteCuesRow
                plateLinesRow
                bedtimeRow
                wakeRow
            }
            SettingsMoreText(short: "Your companion gets sleepy at bedtime and wakes with you.",
                             full: "Your companion gets sleepy at bedtime and wakes with you. It never mentions food or water in the last hour and a half before bed.")
                .padding(.horizontal, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: appetiteCuesEnabled) { onChange() }
        .onChange(of: bedtimeMinute) { onChange() }
        .onChange(of: wakeMinute) { onChange() }
    }

    /// The cue switch: the onigiri, the name, and its short line with More (the whole line addressed to
    /// the person when opened, and always for VoiceOver).
    private var appetiteCuesRow: some View {
        Toggle(isOn: $appetiteCuesEnabled) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                WorldSpriteView(sprite: WorldSprites.onigiri, scale: 2)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hunger and thirst cues")
                        .font(FernletFramedFont.rowTitle)
                        .foregroundStyle(look?.text ?? Color.bark)
                    SettingsMoreText(short: Text("Your companion can look a little hungry or thirsty after a while."),
                                     full: Text(Self.appetiteCuesLine(addressing: termOfAddress)),
                                     font: FernletFramedFont.rowDetail)
                }
            }
            .padding(.vertical, 7)
        }
        .accessibilityLabel(Text("Hunger and thirst cues"))
        .accessibilityCustomContent("Details", Text(Self.appetiteCuesLine(addressing: termOfAddress)))
        .accessibilityIdentifier("settings.companionFeelings.appetiteCues")
    }

    /// "Sprout talks in panels": the speech bubble and the name. Off, the companion still stands on every
    /// panel's plate and still reacts; it only stops saying its line.
    private var plateLinesRow: some View {
        Toggle(isOn: $plateLinesEnabled) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                WorldSpriteView(sprite: FriendsSprites.bubble, scale: 2)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                Text("\(companionName) talks in panels")
                    .font(FernletFramedFont.rowTitle)
                    .foregroundStyle(look?.text ?? Color.bark)
            }
            .padding(.vertical, 7)
        }
        .accessibilityIdentifier("settings.companionFeelings.plateLines")
    }

    /// The cue switch's whole line, addressed to the person. The literal sits inside the addressed reader, the one
    /// shape `LocalizationBoundaryTests` can prove agrees with the profile's Sex in Spanish.
    static func appetiteCuesLine(addressing term: TermOfAddress) -> AttributedString {
        AddressedCopy.attributed("When it's been a while since a meal or some water, your companion can look a little hungry or thirsty — only in waking hours, never when you're unwell. Turn this off and it never will.", addressing: term)
    }

    /// Bedtime: the moon, the name, and the time on a framed chip that opens the World wheel (pick P1),
    /// in place of the system's compact time picker.
    private var bedtimeRow: some View {
        SettingsTimeRow(title: "Bedtime", sprite: WorldStampArt.moon, minutes: $bedtimeMinute,
                        identifier: "settings.companionFeelings.bedtime")
    }

    /// Wake-up, drawn as Bedtime is, with the sun.
    private var wakeRow: some View {
        SettingsTimeRow(title: "Wake-up", sprite: WorldSprites.sun, minutes: $wakeMinute,
                        identifier: "settings.companionFeelings.wake", inputLabels: [Text("Wake")])
    }
}
