import FernletUI
import SwiftUI

/// One framed slot: a pixel icon over a name. The chosen slot is sage with an accent ring.
///
/// The logging sheets' picker for a handful of choices that each have a picture (owner, 2026-12-02):
/// sleep quality's four moons, and Suggest workout's "How are you feeling?". The tile is raised paper in
/// a 2-pt ink frame with the framed chips' solid shadow; the name sits under it in bold. Put the slots
/// of one choice in a ``LogSheetSlotRow``: equal columns, or full-width rows at the accessibility text
/// sizes, where the icon gives way and the name sits inside the frame.
///
/// One `Button` per slot, named by `label`, with `.isSelected` on the chosen one; the icon says nothing
/// to VoiceOver. The slot plays no feedback: the caller does, as the chips do
/// (`FernletFeedback.system.select(_:in:)`).
struct LogSheetSlot: View {
    private let sprite: WorldSprite?
    private let label: Text
    private let isSelected: Bool
    private let spriteScale: CGFloat
    private let action: () -> Void
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isEnabled) private var isEnabled

    /// The tile's height at the standard text sizes.
    static let tileHeight: CGFloat = 60
    /// A stacked slot's least height (the accessibility text sizes): a framed row.
    static let stackedMinHeight: CGFloat = 54
    /// The frame's corners.
    static let cornerRadius: CGFloat = 8

    /// - Parameters:
    ///   - sprite: The slot's pixel icon, or nil for a slot with a name alone.
    ///   - label: The slot's name, drawn under the tile and read by VoiceOver.
    ///   - isSelected: Whether this is the chosen slot.
    ///   - spriteScale: Points per sprite pixel.
    ///   - action: What a tap does. The caller sets the choice and plays the feedback.
    init(sprite: WorldSprite?, label: Text, isSelected: Bool, spriteScale: CGFloat = 3, action: @escaping () -> Void) {
        self.sprite = sprite
        self.label = label
        self.isSelected = isSelected
        self.spriteScale = spriteScale
        self.action = action
    }

    var body: some View {
        Button(action: action) { face }
            .buttonStyle(LogSheetSlotPressStyle())
            .opacity(isEnabled ? 1 : 0.4)
            .accessibilityLabel(label)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The tile over the name; at the accessibility text sizes the name alone, inside the frame. Only
    /// the tile is conditional, so the name is the same view at every text size.
    private var face: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        return VStack(spacing: 5) {
            if !stacked { tile }
            label
                .font(FernletFramedFont.chip)
                .foregroundStyle(look?.text ?? WorldPalette.bark)
                .multilineTextAlignment(stacked ? .leading : .center)
                .lineLimit(stacked ? nil : 2)
                .minimumScaleFactor(stacked ? 1 : 0.85)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, stacked ? 14 : 0)
                .padding(.vertical, stacked ? 10 : 0)
                .frame(maxWidth: .infinity, minHeight: stacked ? Self.stackedMinHeight : nil,
                       alignment: stacked ? .leading : .center)
                .background { if stacked { LogSheetSlotPlate(isSelected: isSelected) } }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    /// The framed tile with the icon in its centre.
    private var tile: some View {
        ZStack {
            LogSheetSlotPlate(isSelected: isSelected)
            if let sprite {
                WorldSpriteView(sprite: sprite, scale: spriteScale, tint: Self.tint(for: sprite))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.tileHeight)
    }

    /// The one colour a sprite is drawn in on a slot, or nil for the sprite's own colours. An all-white
    /// sprite (the ones drawn for accent fills: the dumbbell, the runner) would vanish on the slot's
    /// paper, so it takes the icon ink.
    static func tint(for sprite: WorldSprite) -> Color? {
        guard LogSheetSprites.isWhiteOnly(sprite) else { return nil }
        return WorldPalette.iconInk
    }
}

/// The slots of one choice: a row of equal columns, their tiles level; one under another at the
/// accessibility text sizes. One layout over one set of slots, so a slot keeps its identity when the
/// text size crosses the line.
struct LogSheetSlotRow<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// - Parameters:
    ///   - spacing: The gap between slots.
    ///   - content: The ``LogSheetSlot``s, in order.
    init(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: spacing))
            : AnyLayout(HStackLayout(alignment: .top, spacing: spacing))
        layout { content }
    }
}

/// A slot's frame: raised paper (sage when chosen) in a 2-pt ink frame over the chips' solid 2-pt
/// shadow, with an inner 2-pt accent ring on the chosen one. Decoration.
private struct LogSheetSlotPlate: View {
    let isSelected: Bool
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let radius = LogSheetSlot.cornerRadius
        let width = FernletFramedLook.frameWidth
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(look?.shadow ?? WorldPalette.ink.opacity(0.22)).offset(y: 2)
            shape.fill(isSelected ? (look?.sage ?? WorldPalette.sage) : (look?.raised ?? WorldPalette.paperLight))
            shape.strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: width)
            if isSelected {
                RoundedRectangle(cornerRadius: radius - width, style: .continuous)
                    .strokeBorder(look?.accent ?? WorldPalette.accent, lineWidth: width)
                    .padding(width)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A slot under a finger: it dims, as a framed chip does.
private struct LogSheetSlotPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// The sprites the logging sheets add.
nonisolated enum LogSheetSprites {
    /// The lit side of a sleep moon.
    private static let moonLit: UInt32 = 0xF6DC8A
    /// The unlit side of a sleep moon.
    private static let moonUnlit: UInt32 = 0x6E5A8A

    /// Morning's sun, half over the horizon (the care board's Morning strip).
    static let sunrise = WorldSprite(rows: ["....y....", ".y.....y.", "...yyy...", "..yyyyy..", "yyyyyyyyy"],
                                     palette: ["y": 0xD9962A])
    /// Three dots: "more", or no fixed choice.
    static let dots = WorldSprite(rows: ["kk.kk.kk", "kk.kk.kk"], palette: ["k": WorldSprite.ink])
    /// A red push pin, seen from the front (the care board's notes).
    static let pushPin = WorldSprite(rows: [".kkkk.", "kRhRRk", "kRRRRk", ".kkkk.", "..kk..", "..kk.."],
                                     palette: ["R": 0xC8553D, "h": 0xF2B39C, "k": WorldSprite.ink])
    /// Poor sleep: a thin lit edge.
    static let moonPoor = moon(["....kkk....", "..kkknkkk..", ".kknnnnykk.", ".knnnnnnyk.", "kknnnnnnykk", "knnnnnnnyyk",
                                "kknnnnnnykk", ".knnnnnnyk.", ".kknnnnykk.", "..kkknkkk..", "....kkk...."])
    /// Ok sleep: under half lit.
    static let moonOk = moon(["....kkk....", "..kkknkkk..", ".kknnnyykk.", ".knnnnyyyk.", "kknnnnyyykk", "knnnnnyyyyk",
                              "kknnnnyyykk", ".knnnnyyyk.", ".kknnnyykk.", "..kkknkkk..", "....kkk...."])
    /// Good sleep: nearly full.
    static let moonGood = moon(["....kkk....", "..kkkykkk..", ".kknyyyykk.", ".knyyyyyyk.", "kknyyyyyykk", "knnyyyyyyyk",
                                "kknyyyyyykk", ".knyyyyyyk.", ".kknyyyykk.", "..kkkykkk..", "....kkk...."])
    /// Great sleep: the full moon.
    static let moonGreat = moon(["....kkk....", "..kkkykkk..", ".kkyyyyykk.", ".kyyyyyyyk.", "kkyyyyyyykk", "kyyyyyyyyyk",
                                 "kkyyyyyyykk", ".kyyyyyyyk.", ".kkyyyyykk.", "..kkkykkk..", "....kkk...."])

    /// Every sprite here, for a test that checks each is well formed.
    static let all: [WorldSprite] = [sunrise, dots, pushPin, moonPoor, moonOk, moonGood, moonGreat]

    /// An 11 × 11 moon in the sleep moons' three colours.
    private static func moon(_ rows: [String]) -> WorldSprite {
        WorldSprite(rows: rows, palette: ["k": WorldSprite.ink, "n": moonUnlit, "y": moonLit])
    }

    /// Whether every pixel of `sprite` is white: art drawn for an accent fill, invisible on paper.
    static func isWhiteOnly(_ sprite: WorldSprite) -> Bool {
        guard !sprite.palette.isEmpty else { return false }
        return sprite.palette.values.allSatisfy { $0 == 0xFFFFFF }
    }
}
