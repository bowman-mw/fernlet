import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

/// The Today panel's top card (design `b1-today`, draft 2): the companion as it stands on the map, its
/// name and state, and Customize, which opens the same sheet as holding the companion on the map. It
/// replaces Home's companion section and its chip there; the companion itself lives on the map.
struct TodayCompanionCard: View {
    var store: FernletStore
    /// Whether the panel is on screen; off, the sprite's breath stops.
    var isActive: Bool
    let onCustomize: () -> Void
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            // The map's picture of it (W-06a): the same live state, look, pieces and night.
            let now = WorldCompanionLook.current(store: store, at: context.date, night: .map)
            let state = Self.dayWord(for: now)
            let sprite = WorldCompanionSprite(now: now, isActive: isActive)
            FernletCard {
                // At accessibility sizes the row stacks, so the name and Customize never break mid-word.
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) { sprite; title }
                        line(state)
                        customize
                    }
                } else {
                    HStack(spacing: 14) {
                        sprite
                        VStack(alignment: .leading, spacing: 3) { title; line(state) }
                        Spacer(minLength: 8)
                        customize
                    }
                }
            }
        }
    }

    /// The companion's name.
    private var title: some View {
        Text(verbatim: name)
            .font(.fernlet(.headerMedium))
            .foregroundStyle(look?.text ?? Color.bark)
            .fernletWrappingText()
    }

    /// The word the card writes for the companion at `now`: "Asleep" while its feeling hides the day (owner
    /// rule 2026-10-21: an asleep companion shows nothing of the day; state map `companion-emotion#0`, owner's
    /// pick 2026-12-01), else its drawn state. The same picture the sprite is drawn from, so the card and the
    /// map sleep together.
    ///
    /// - Parameter now: The companion as the card draws it.
    /// - Returns: The word, already localized.
    static func dayWord(for now: WorldCompanionNow) -> String {
        if let emotion = now.emotion, emotion.hidesTheDay { return emotion.displayName }
        return now.state.displayName
    }

    /// Its state (or "Asleep"), and the other way to customize it.
    private func line(_ word: String) -> some View {
        Text(verbatim: String(localized: "worldToday.companion.line", defaultValue: "\(word) · or hold it on the map",
                              comment: "World Today panel, companion card: the companion's state (or 'Asleep' while it sleeps), then how else to customize it (holding it on the map)"))
            .font(.fernlet(.bodySmall))
            .foregroundStyle(WorldPalette.dim)
            .fernletWrappingText()
    }

    /// The companion's name (``FernletStore/worldCompanionName``).
    private var name: String {
        store.worldCompanionName
    }

    /// The framed Customize chip.
    @ViewBuilder
    private var customize: some View {
        let chip = Button(action: onCustomize) {
            HStack(spacing: 6) {
                WorldPlaqueIcon(sprite: WorldSprites.pen, scale: 2)
                // Never broken mid-word ("Personaliza/r"): the line beside it wraps instead.
                Text("Customize").fixedSize(horizontal: true, vertical: false)
            }
                .font(.fernlet(.labelSmall).weight(.semibold))
                .foregroundStyle(look?.text ?? Color.slate)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                // The 44-pt height and its tap shape on the label: a plain button takes its hit region
                // from the label, so a height set outside the button drew 44 pt and answered on 30
                // (the Today audit's "Hit area is too small", 2026-11-30).
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Change how your companion looks")
        .accessibilityIdentifier("world.today.customize")
        if let look {
            chip.fernletFramed(look)
        } else {
            chip
        }
    }
}

/// The Today panel's gold hearts card (design `b1-today`, draft 2): shown only while a heart a friend
/// gave in person is gold, with the gold hearts, the lifted care score and when it fades. Display only:
/// the saved day score never changes (`GoldHeartRules`).
struct TodayGoldHeartsCard: View {
    let status: WorldStatus
    /// When the last gold heart fades.
    let until: Date
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Gold hearts")
                        .font(.fernlet(.headerMedium))
                        .foregroundStyle(look?.text ?? Color.bark)
                    Spacer(minLength: 8)
                    HStack(spacing: 3) {
                        ForEach(0..<status.goldHearts, id: \.self) { _ in
                            WorldSpriteView(sprite: WorldSprites.heart, scale: 3, variant: .heart(.gold))
                        }
                    }
                }
                Text(verbatim: String(localized: "worldToday.gold.line",
                            defaultValue: "Until \(until.formatted(date: .omitted, time: .shortened)), time with friends lifts your care score to \(status.livePercent)%.",
                            comment: "World Today panel, gold hearts card: the time the lift ends, then the care score a friend's in-person heart lifts it to. The time leads the sentence because some locales' short times end in a period (\"6:45 a.m.\"), which would double the full stop"))
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
            }
            .accessibilityElement(children: .combine)
        }
        .accessibilityIdentifier("world.today.goldHearts")
    }
}
