import FernletLook
import FernletUI
import SwiftUI

/// The icons of the approved drawings that only these pages use.
enum CoachMeetSprites {
    /// A code that ran out.
    static let clock = WorldSprite(rows: ["..kkkkk..", ".kwwkwwk.", "kwwwkwwwk", "kwwwkwwwk", "kwwwkkkwk", "kwwwwwwwk", "kwwwwwwwk", ".kwwwwwk.", "..kkkkk.."],
                                   palette: ["k": WorldSprite.ink, "w": 0xFFFDF8])
    /// A day the coach changed. Always drawn in one tint.
    static let pencil = WorldSprite(rows: WorldPlatePainter.pencil, palette: ["p": WorldSprite.ink, "y": WorldSprite.ink, "k": WorldSprite.ink, "w": WorldSprite.ink])
}

/// The frame of every page where Fernlet meets a coach: what it says, and its buttons at the bottom. At
/// accessibility text sizes the buttons scroll with the page.
struct CoachMeetPage<Content: View, Footer: View>: View {
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let scrollsWhole = dynamicTypeSize.isAccessibilitySize
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    content
                    if scrollsWhole { buttons.padding(.top, 8) }
                }
                .padding(18)
            }
            .scrollBounceBehavior(.basedOnSize)
            if !scrollsWhole { buttons.padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 14) }
        }
        .fernletPageBackground()
    }

    private var buttons: some View {
        VStack(spacing: 12) { footer }.frame(maxWidth: .infinity)
    }
}

/// The middle of a page: a hexagon, a heading and a sentence.
struct CoachMeetHead<Mark: View>: View {
    let title: String
    /// The coach's name in ``title``.
    var coach = ""
    var sentence: String?
    var fill: Color = CoachLinkPalette.yellow
    @ViewBuilder let mark: Mark

    var body: some View {
        VStack(spacing: 10) {
            CoachLinkHexagon(height: 100, fill: fill) { mark }.padding(.top, 8).padding(.bottom, 4)
            CoachMeetHeading(title: title, coach: coach)
            if let sentence { CoachLinkText(sentence).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity)
    }
}

/// A page's heading. VoiceOver goes to it when the page comes up.
struct CoachMeetHeading: View {
    let title: String
    /// The coach's name in ``title``: only Fernlet's own words are kept whole, or one long name would shrink them all.
    var coach = ""
    @AccessibilityFocusState private var isFocused: Bool

    var body: some View {
        Text(verbatim: title)
            .shrinksToWholeWords(title.replacingOccurrences(of: coach, with: ""), font: CoachMeetFont.heading, alignment: .center)
            .foregroundStyle(WorldPalette.bark)
            .multilineTextAlignment(.center)
            .fernletWrappingText()
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($isFocused)
            .onAppear { isFocused = true }
    }
}

extension CoachMeetHead where Mark == WorldSpriteView {
    /// - Parameter scale: Points for one pixel of `sprite`.
    init(sprite: WorldSprite, scale: CGFloat = 5, tint: Color? = nil, title: String, coach: String = "", sentence: String? = nil,
         fill: Color = CoachLinkPalette.yellow) {
        self.init(title: title, coach: coach, sentence: sentence, fill: fill) { WorldSpriteView(sprite: sprite, scale: scale, tint: tint) }
    }
}

/// The two sizes these pages add to the framed look's.
enum CoachMeetFont {
    static let heading = Font.custom(FernletFontName.frauncesSemiBold, size: 24, relativeTo: .title2)
    static let digits = Font.custom(FernletFontName.frauncesSemiBold, size: 24, relativeTo: .title2)
}

/// Rows of one icon and one line each, in a frame.
struct CoachMeetLines: View {
    /// One row.
    struct Line: Identifiable {
        let sprite: WorldSprite
        var tint: Color? = CoachLinkPalette.icon
        let text: String
        var id: String { text }

        static func check(_ text: String) -> Line { Line(sprite: WorldSprites.check, text: text) }
        static func plans(_ text: String) -> Line { Line(sprite: WorldSprites.calendar, tint: nil, text: text) }
    }

    var header: String?
    let lines: [Line]

    var body: some View {
        FernletFramedSection(header: header.map { Text(verbatim: $0) }) {
            ForEach(lines) { line in
                HStack(spacing: 14) {
                    CoachMeetIcon(sprite: line.sprite, tint: line.tint)
                    CoachLinkText(line.text)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 11)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A row's icon: in one tint, or in its own colours, which stand on a small plaque in dark mode.
struct CoachMeetIcon: View {
    let sprite: WorldSprite
    var tint: Color?

    var body: some View {
        Group {
            if let tint { WorldSpriteView(sprite: sprite, scale: 2, tint: tint) } else { SettingsRowIcon(sprite: sprite) }
        }
        .frame(width: 24)
    }
}

/// A coach's letter in a small hexagon.
struct CoachMeetBadge: View {
    let name: String
    var height: CGFloat = 46
    var fill: Color = WorldPalette.sage

    var body: some View {
        CoachLinkHexagon(height: height, fill: fill) { CoachLinkMark(text: CoachMeetName.letter(name), size: height * 0.42) }
    }

    /// Two coaches under each other get two colours.
    static func fill(at place: Int) -> Color { place.isMultiple(of: 2) ? WorldPalette.sage : CoachLinkPalette.yellow }
}

/// What became of a row: a tick, or a cross while there is something to do. Its words say the same.
struct CoachMeetBox: View {
    let isDone: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        WorldSpriteView(sprite: isDone ? WorldSprites.check : WorldSprites.xx, scale: 2, tint: isDone ? CoachLinkPalette.icon : WorldPalette.iconInk)
            .frame(width: 28, height: 28)
            .background(isDone ? CoachLinkPalette.green : CoachLinkPalette.yellow, in: shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: 2))
            .accessibilityHidden(true)
    }
}

/// The quiet line at the foot of a page.
struct CoachMeetFoot: View {
    let text: String

    var body: some View {
        Text(verbatim: text).font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim).lineSpacing(2).fernletWrappingText()
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
