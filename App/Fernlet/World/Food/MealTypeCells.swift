import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// Log meal's "Meal" section under the World look (owner, 2026-12-02): the section label with what is
/// chosen at its end, over the five meal cells. It replaced the "Meal type" dropdown there.
///
/// The model is the dropdown's: `selection` nil is Auto, and Auto's cell is `inferred` (typed slot
/// words first, then the clock). With Auto the end of the label reads "Auto · Dinner"; with the
/// person's own pick it reads the meal and offers "Back to Auto"; with neither (another day, no slot
/// word) it reads "Pick a meal" and no cell is chosen.
struct MealTypeSection: View {
    /// The person's own pick; nil is Auto.
    @Binding var selection: MealType?
    /// The slot Auto would file the meal under now; nil when Auto can't tell.
    let inferred: MealType?
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// How far "Back to Auto" reaches past its words, so a small line is still a 44-pt target.
    private static let linkReach: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            MealTypeCells(chosen: selection ?? inferred) { type in
                let choice: MealType? = type
                FernletFeedback.system.select(choice, in: &selection)
            }
        }
    }

    /// The label and the state on one line; the state under the label at the accessibility sizes.
    private var header: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                             : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        return layout {
            SectionLabel("Meal")
            state.frame(maxWidth: .infinity, alignment: stacked ? .leading : .trailing)
        }
    }

    /// What is chosen, in words. The person's own pick is followed by "Back to Auto" (under it at the
    /// accessibility sizes, where the two would not share a line).
    @ViewBuilder private var state: some View {
        if let selection {
            let stacked = dynamicTypeSize.isAccessibilitySize
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                 : AnyLayout(HStackLayout(alignment: .center, spacing: 6))
            layout {
                stateText(Text(verbatim: selection.displayName))
                if !stacked { stateText(Text(verbatim: "\u{00B7}")).accessibilityHidden(true) }
                backToAuto
            }
        } else if let inferred {
            stateText(Text("Auto \u{00B7} \(inferred.displayName)"))
        } else {
            stateText(Text("Pick a meal"))
        }
    }

    private func stateText(_ text: Text) -> some View {
        text
            .font(FernletFramedFont.note)
            .foregroundStyle(look?.link ?? Color.moss)
            .fernletWrappingText()
    }

    /// The small text button that hands the choice back to Auto. Its target reaches past its words
    /// without making the line taller, so the cells never move when it appears.
    private var backToAuto: some View {
        Button {
            let auto: MealType? = nil
            FernletFeedback.system.select(auto, in: &selection)
        } label: {
            Text("Back to Auto")
                .font(FoodFont.noteStrong)
                .foregroundStyle(look?.link ?? Color.moss)
                .padding(Self.linkReach)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-Self.linkReach)
    }
}

/// The five meal cells: one framed strip split by ink rules into Breakfast, Lunch, Dinner, Snack and a
/// narrower More, each a pixel icon over the meal's name. The chosen cell is filled with the accent.
///
/// More opens a menu with Pre-workout and Post-workout, and is the filled cell while one of them is
/// chosen. Each cell is a button named by its meal, selected when chosen. At the accessibility text
/// sizes the cells wrap, without their icons: a row of three and a row of two, and rows of two at the
/// two largest sizes, where "Breakfast" no longer fits a third of the strip. The cells play no
/// feedback: the caller sets the choice and ticks.
struct MealTypeCells: View {
    /// The chosen meal, the person's or Auto's; nil chooses no cell.
    let chosen: MealType?
    /// A cell (or a row of More's menu) was tapped.
    let onPick: (MealType) -> Void
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme

    /// The four cells with a place of their own, in order.
    static let mainTypes: [MealType] = [.breakfast, .lunch, .dinner, .snack]
    /// The meals under More, in menu order.
    static let moreTypes: [MealType] = [.preWorkout, .postWorkout]
    /// More's width beside the four equal cells.
    static let moreWidth: CGFloat = 56
    /// The strip's corners.
    static let cornerRadius: CGFloat = 8
    /// The room every cell gives its icon, so the five names sit on one line.
    private static let iconHeight: CGFloat = 16

    var body: some View {
        let columns = MealTypeCellsLayout.columns(for: dynamicTypeSize)
        let stacked = columns != nil
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        MealTypeCellsLayout(columns: columns, moreWidth: Self.moreWidth) {
            ForEach(Array(Self.mainTypes.enumerated()), id: \.element) { index, type in
                slot(index: index, isChosen: chosen == type, columns: columns) { mainCell(type, stacked: stacked) }
            }
            slot(index: Self.mainTypes.count, isChosen: moreIsChosen, columns: columns) { moreCell(stacked: stacked) }
        }
        .background(look?.raised ?? WorldPalette.paperLight)
        .clipShape(shape)
        .overlay(shape.strokeBorder(ink, lineWidth: FernletFramedLook.frameWidth))
        .background { shape.fill(look?.shadow ?? WorldPalette.ink.opacity(0.22)).offset(y: 2) }
        // The dropdown's identifier, on every cell.
        .accessibilityIdentifier("mealComposer.mealType")
    }

    /// Whether the chosen meal is one of More's.
    private var moreIsChosen: Bool {
        guard let chosen else { return false }
        return Self.moreTypes.contains(chosen)
    }

    private var ink: Color { look?.ink ?? WorldPalette.ink }

    /// One cell's place in the strip: the accent when chosen, and the ink rules that split it from the
    /// cell before it and (wrapped) the row above it.
    private func slot<Cell: View>(index: Int, isChosen: Bool, columns: Int?, @ViewBuilder cell: () -> Cell) -> some View {
        let rules = MealTypeCellsLayout.rules(at: index, columns: columns)
        let width = FernletFramedLook.frameWidth
        return cell()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isChosen ? (look?.accent ?? Color.mossFill) : Color.clear)
            .overlay(alignment: .leading) { if rules.leading { ink.frame(width: width).accessibilityHidden(true) } }
            .overlay(alignment: .top) { if rules.top { ink.frame(height: width).accessibilityHidden(true) } }
    }

    /// One of the four meals: a button that picks it.
    private func mainCell(_ type: MealType, stacked: Bool) -> some View {
        let isChosen = chosen == type
        return Button { onPick(type) } label: {
            face(sprite: Self.sprite(for: type), name: Text(verbatim: type.displayName), isChosen: isChosen, stacked: stacked)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: type.displayName))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    /// More: the paper menu with the two workout meals, each with its meal type's icon.
    private func moreCell(stacked: Bool) -> some View {
        FernletMenu {
            for type in Self.moreTypes {
                FernletMenuButton(Text(verbatim: type.displayName), isSelected: chosen == type) { onPick(type) } icon: {
                    MealTypeIcon(type: type)
                }
            }
        } label: {
            face(sprite: LogSheetSprites.dots, name: Text("More"), isChosen: moreIsChosen, stacked: stacked)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More meal types")
        .accessibilityValue(Text(verbatim: moreIsChosen ? (chosen?.displayName ?? "") : ""))
        .accessibilityAddTraits(moreIsChosen ? .isSelected : [])
    }

    /// A cell's icon over its name; the name alone at the accessibility text sizes. Only the icon is
    /// conditional, so the name is the same view at every text size.
    private func face(sprite: WorldSprite, name: Text, isChosen: Bool, stacked: Bool) -> some View {
        VStack(spacing: 4) {
            if !stacked {
                WorldSpriteView(sprite: sprite, scale: 2, tint: tint(for: sprite, isChosen: isChosen))
                    .frame(height: Self.iconHeight)
            }
            name
                .font(stacked ? FernletFramedFont.chip : FernletFramedFont.tag)
                .foregroundStyle(isChosen ? (look?.onAccent ?? Color.onMoss) : (look?.text ?? WorldPalette.bark))
                .multilineTextAlignment(.center)
                .lineLimit(stacked ? 2 : 1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minHeight: stacked ? 48 : 52)
        .contentShape(Rectangle())
    }

    /// The one colour an icon is drawn in, or nil for its own colours. A one-colour icon takes the
    /// accent's ink on the chosen cell and the icon ink on dark paper; the cookie keeps its colours.
    private func tint(for sprite: WorldSprite, isChosen: Bool) -> Color? {
        guard sprite.palette.count == 1 else { return nil }
        if isChosen { return look?.onAccent ?? Color.onMoss }
        return colorScheme == .dark ? WorldPalette.iconInk : nil
    }

    /// A meal's icon. More's own icon is the three dots.
    static func sprite(for type: MealType) -> WorldSprite {
        switch type {
        case .breakfast: LogSheetSprites.sunrise
        case .lunch: MealCellSprites.sun
        case .dinner: MealCellSprites.moon
        case .snack: WorldSprites.cookie
        case .preWorkout, .postWorkout: LogSheetSprites.dots
        }
    }
}

/// The sun and the moon as the meal cells draw them: the shared shapes (`WorldSprites.sun`,
/// `WorldSprites.moon`) in colours that show on raised paper. The shared moon is cream, drawn for a
/// night sky, and would vanish on a light cell; the sun takes the sunrise's amber so Breakfast and Lunch
/// match. The approved sheet drew them in these colours.
nonisolated enum MealCellSprites {
    /// Lunch: the sun in the sunrise's amber.
    static let sun = WorldSprite(rows: WorldSprites.sun.rows, palette: ["y": 0xD9962A])
    /// Dinner: the crescent in the sleep moons' dusk purple.
    static let moon = WorldSprite(rows: WorldSprites.moon.rows, palette: ["m": 0x6E5A8A])
}

/// How the meal cells share the strip: one row, four equal cells and a narrower last one; at the
/// accessibility text sizes, rows of `columns` cells that share their row equally (three then two; at
/// the two largest sizes two, two and one).
///
/// One layout over one set of cells, so a cell keeps its identity when the text size crosses the line.
/// Every cell fills its place, and a row is as tall as its tallest cell.
struct MealTypeCellsLayout: Layout {
    /// Cells per wrapped row; nil keeps them all in one row.
    var columns: Int?
    /// The last cell's width in the one-row arrangement.
    var moreWidth: CGFloat

    /// The width assumed when none is proposed.
    private static let fallbackWidth: CGFloat = 320

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? Self.fallbackWidth
        return CGSize(width: width, height: rowHeights(of: subviews, in: width).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = Self.rows(count: subviews.count, columns: columns)
        var y = bounds.minY
        for (row, height) in zip(rows, rowHeights(of: subviews, in: bounds.width)) {
            var x = bounds.minX
            for (index, width) in zip(row, widths(cells: row.count, in: bounds.width)) {
                subviews[index].place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                                      proposal: ProposedViewSize(width: width, height: height))
                x += width
            }
            y += height
        }
    }

    /// Each row's height: its tallest cell at the width it gets.
    private func rowHeights(of subviews: Subviews, in width: CGFloat) -> [CGFloat] {
        Self.rows(count: subviews.count, columns: columns).map { row in
            zip(row, widths(cells: row.count, in: width))
                .map { index, width in subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
                .max() ?? 0
        }
    }

    private func widths(cells: Int, in total: CGFloat) -> [CGFloat] {
        Self.widths(cells: cells, in: total, wraps: columns != nil, moreWidth: moreWidth)
    }

    /// Cells per wrapped row at `size`: nil (one row) at the standard sizes, three at the first three
    /// accessibility sizes, two at the two largest.
    static func columns(for size: DynamicTypeSize) -> Int? {
        guard size.isAccessibilitySize else { return nil }
        return size >= .accessibility4 ? 2 : 3
    }

    /// The cells of each row, by index: all in one row, or rows of `columns`.
    static func rows(count: Int, columns: Int?) -> [Range<Int>] {
        guard count > 0 else { return [] }
        guard let columns, columns > 0 else { return [0..<count] }
        return stride(from: 0, to: count, by: columns).map { $0..<min($0 + columns, count) }
    }

    /// The widths of a row's `cells` cells across `total`. Wrapped, they share it equally; in the one
    /// row the last cell takes `moreWidth` (never more than an equal share) and the others the rest.
    static func widths(cells: Int, in total: CGFloat, wraps: Bool, moreWidth: CGFloat) -> [CGFloat] {
        guard cells > 0 else { return [] }
        let share = max(total, 0) / CGFloat(cells)
        guard !wraps, cells > 1 else { return Array(repeating: share, count: cells) }
        let last = min(max(moreWidth, 0), share)
        let others = (max(total, 0) - last) / CGFloat(cells - 1)
        return Array(repeating: others, count: cells - 1) + [last]
    }

    /// Which ink rules the cell at `index` draws: one on its leading edge unless it starts a row, and
    /// one on its top edge when it sits in a wrapped row under another.
    static func rules(at index: Int, columns: Int?) -> (leading: Bool, top: Bool) {
        guard let columns, columns > 0 else { return (index > 0, false) }
        return (index % columns != 0, index >= columns)
    }
}
