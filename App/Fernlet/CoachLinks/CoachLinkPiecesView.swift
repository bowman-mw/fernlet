import FernletDomainModel
import FernletExerciseArt
import FernletLook
import FernletUI
import SwiftUI

/// The one sprite of the coach link pages the app did not draw before, from the approved drawings.
enum CoachLinkSprites {
    /// A shield: what Fernlet checks first.
    static let shield = WorldSprite(rows: ["kkkkkkkkk", "kGGGGGGGk", "kGGGGGGGk", "kGGGGGGGk", ".kGGGGGk.", "..kGGGk..", "...kkk..."],
                                    palette: ["k": WorldSprite.ink, "G": 0x72A364])
}

/// The colours of these pages that have a name in the drawings and not in the look.
enum CoachLinkPalette {
    /// The yellow of the hexagons, the reasons and the waiting card.
    static let yellow = WorldPalette.noteMorning
    /// The green of a note and of something saved.
    static let green = WorldPalette.sage
    /// An icon in a row.
    static let icon = WorldPalette.mossInk
}

/// A big yellow hexagon with an icon or a letter in it. Decoration: the words beside it say the same.
struct CoachLinkHexagon<Mark: View>: View {
    /// Its height.
    var height: CGFloat = 96
    var fill: Color = CoachLinkPalette.yellow
    @ViewBuilder let mark: Mark

    var body: some View {
        ZStack {
            WorldCornerHexShape().fill(fill)
            WorldCornerHexShape().stroke(WorldPalette.ink, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
            mark
        }
        .frame(width: height * 0.9, height: height)
        .accessibilityHidden(true)
    }
}

/// "!", "?" or an initial inside a hexagon, at one size whatever the text size: it is a picture.
struct CoachLinkMark: View {
    let text: String
    var size: CGFloat = 34

    var body: some View {
        Text(verbatim: text)
            .font(.custom(FernletFontName.frauncesSemiBold, size: size, relativeTo: .title))
            .dynamicTypeSize(.large)
            .foregroundStyle(WorldPalette.bark)
    }
}

/// A hexagon beside a sentence; at accessibility text sizes the sentence goes under it.
struct CoachLinkLead<Mark: View>: View {
    let text: String
    @ViewBuilder let mark: Mark
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            CoachLinkHexagon { mark }
            CoachLinkText(text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A sentence in the pages' body font.
struct CoachLinkText: View {
    let text: String
    var isQuiet = false

    init(_ text: String, isQuiet: Bool = false) {
        self.text = text
        self.isQuiet = isQuiet
    }

    var body: some View {
        Text(verbatim: text)
            .font(FernletFramedFont.body)
            .foregroundStyle(isQuiet ? WorldPalette.dim : WorldPalette.bark)
            .lineSpacing(3)
            .fernletWrappingText()
    }
}

/// A tinted note without a frame: green for something to know, yellow for a reason.
struct CoachLinkNote<Icon: View>: View {
    let text: String
    var fill: Color = CoachLinkPalette.green
    @ViewBuilder let icon: Icon

    var body: some View {
        HStack(spacing: 12) {
            icon
            Text(verbatim: text)
                .font(FernletFramedFont.notice)
                .foregroundStyle(WorldPalette.bark)
                .lineSpacing(2)
                .fernletWrappingText()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(fill, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}

extension CoachLinkNote where Icon == EmptyView {
    init(_ text: String, fill: Color = CoachLinkPalette.green) {
        self.init(text: text, fill: fill) { EmptyView() }
    }
}

/// A framed card on the sheet's paper.
struct CoachLinkCard<Content: View>: View {
    var fill: Color?
    var spacing: CGFloat = 12
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(fill ?? .clear, in: RoundedRectangle(cornerRadius: 12))
            .modifier(MoveInsetCardFrame())
    }
}

/// A plan's days as hexagons joined by small green dots, seven to a row (four at accessibility text sizes).
/// One picture to VoiceOver, which hears each day.
struct CoachLinkTrailView: View {
    let days: [CoachLinkTrailDay]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let columns = dynamicTypeSize.isAccessibilitySize ? 4 : CoachLinkTrail.length
        CoachLinkTrailLayout(columns: columns) {
            ForEach(days) { day in
                hexagon(day, isLast: day.id == days.last?.id || (day.id + 1).isMultiple(of: columns))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: days.map(\.spoken).joined(separator: ". ")))
        .accessibilityAddTraits(.isImage)
    }

    private func hexagon(_ day: CoachLinkTrailDay, isLast: Bool) -> some View {
        let isRest = day.kind == .rest
        return ZStack {
            WorldCornerHexShape().fill(isRest ? WorldPalette.paperShade.opacity(0.55) : WorldPalette.paperLight)
            WorldCornerHexShape().stroke(WorldPalette.ink, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            VStack(spacing: 2) {
                WorldSpriteView(sprite: Self.sprite(day.kind), scale: 2, tint: isRest ? WorldPalette.dim : WorldPalette.iconInk)
                    .frame(height: 18)
                Text(verbatim: day.number)
                    .font(FernletFramedFont.noteBold)
                    .foregroundStyle(WorldPalette.bark)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            // A number in a hexagon that is as wide as the screen lets it be; VoiceOver has the whole trail.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .overlay(alignment: .trailing) {
            if !isLast { CoachLinkPalette.icon.frame(width: 4, height: 4).offset(x: 5) }
        }
    }

    /// The icon of a kind of day.
    static func sprite(_ kind: CoachLinkTrailDay.Kind) -> WorldSprite {
        switch kind {
        case .lift: WorldSprites.dumbbell
        case .rest: WorldSprites.rest
        case .activity(let type): MoveActivitySprites.sprite(for: type) ?? WorldSprites.boot
        }
    }
}

/// Lays a trail's hexagons out in rows of `columns`, each as wide as its share.
struct CoachLinkTrailLayout: Layout {
    let columns: Int
    /// The gap between two hexagons, and between two rows.
    private static let gap: CGFloat = 6
    /// The widest a hexagon gets.
    private static let widest: CGFloat = 76
    /// A hexagon's height for its width.
    private static let slope: CGFloat = 1 / 0.866

    private func cell(in width: CGFloat) -> CGSize {
        let share = (width - Self.gap * CGFloat(columns - 1)) / CGFloat(max(columns, 1))
        let side = min(max(share, 0), Self.widest)
        return CGSize(width: side, height: side * Self.slope)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 340, height: 0)).width
        let rows = (subviews.count + columns - 1) / max(columns, 1)
        return CGSize(width: width, height: CGFloat(rows) * cell(in: width).height + CGFloat(max(rows - 1, 0)) * Self.gap)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let size = cell(in: bounds.width)
        for (index, subview) in subviews.enumerated() {
            let column = CGFloat(index % max(columns, 1)), row = CGFloat(index / max(columns, 1))
            subview.place(at: CGPoint(x: bounds.minX + column * (size.width + Self.gap), y: bounds.minY + row * (size.height + Self.gap)),
                          proposal: ProposedViewSize(size))
        }
    }
}

/// A plan's card: its name, one line about it, its trail, and what else the page puts under a rule.
struct CoachLinkPlanCard<Footer: View>: View {
    let title: String
    let detail: String
    let days: [CoachLinkTrailDay]
    @ViewBuilder let footer: Footer

    var body: some View {
        CoachLinkCard {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title)
                    .font(FernletFramedFont.cardTitle)
                    .foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
                Text(verbatim: detail)
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
            }
            .accessibilityElement(children: .combine)
            CoachLinkTrailView(days: days)
            footer
        }
    }
}

extension CoachLinkPlanCard where Footer == EmptyView {
    init(title: String, detail: String, days: [CoachLinkTrailDay]) {
        self.init(title: title, detail: detail, days: days) { EmptyView() }
    }
}

/// An icon and a line, as in a card's foot or the "If you keep it" rows.
struct CoachLinkIconLine: View {
    let sprite: WorldSprite
    var tint: Color?
    let text: String

    var body: some View {
        HStack(spacing: 14) {
            WorldSpriteView(sprite: sprite, scale: 2, tint: tint).frame(width: 22)
            CoachLinkText(text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// An exercise's drawing in a small frame, or the tool it is done with. Decoration beside its name.
struct CoachLinkExercisePicture: View {
    /// Fernlet's name for the exercise.
    let name: String
    let sex: BiologicalSex
    var width: CGFloat = 70
    @State private var still: CGImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        ZStack {
            WorldPalette.paperShade
            if let still {
                Image(decorative: still, scale: 1).resizable().scaledToFit()
            } else {
                EquipmentGlyph(item: ExerciseDemonstrationPlaceholder.glyph(for: WorkoutExerciseCatalog.exercise(named: name)))
                    .foregroundStyle(WorldPalette.iconInk)
            }
        }
        .frame(width: width, height: width * 0.75)
        .clipShape(shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .accessibilityHidden(true)
        .task(id: name) {
            still = ExerciseAnimationCatalog.entry(forExerciseName: name).flatMap {
                ExerciseAnimationCatalog.still(for: $0, character: ExerciseAnimationCharacter(sex: sex))
            }
        }
    }
}
