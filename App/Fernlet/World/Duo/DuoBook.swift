import FernletLook
import FernletUI
import SwiftUI

/// The recipe book's index tabs (`duo-book-contents`).
nonisolated enum DuoBookTab: String, CaseIterable, Identifiable, Sendable {
    case recipes, planner, list

    var id: String { rawValue }
}

/// What the open iPhone Duo's recipe book shares with the pages pushed inside it: which tab was asked for, and which way a
/// recipe is turning. One object held by the book, so handing it to a page never gives the stack a new closure. A recipe
/// book with none (the one Home presents as a sheet, or another iPhone's) has no spreads.
@Observable
final class DuoBook {
    /// Whether the pages have the index tabs and the arrows to the other recipes: not a recipe opened straight from Food,
    /// which has no contents behind it.
    let isWhole: Bool

    init(isWhole: Bool = true) {
        self.isWhole = isWhole
    }

    /// Whether the planner or the list is open over the contents, and which. One pushed page shows either, so a tab turns
    /// it from one to the other under the same Back.
    var isToolOpen = false
    private(set) var tool = DuoBookTab.planner
    /// The recipe the arrows have turned to from the one that was opened; nil until they do. The pushed page reads it
    /// itself: swapping the stack's own item under a pushed page does not draw it again.
    var turnedTo: RecipeBookOpenTarget?
    /// Whether the last turn went on, and a count that starts each turn's leaf once.
    private(set) var turnsForward = true
    private(set) var turnCount = 0
    /// Set when a page asks to go back to the contents.
    var wantsContents = false

    /// Turns the open recipe's page to another recipe, a leaf swinging over.
    func turn(to target: RecipeBookOpenTarget, forward: Bool) {
        turnsForward = forward
        turnCount += 1
        turnedTo = target
    }

    /// A tab: the planner or the list takes the place of whatever page is open; Recipes goes back to the contents.
    func choose(_ tab: DuoBookTab) {
        guard tab != .recipes else { return wantsContents = true }
        tool = tab
        isToolOpen = true
    }
}

extension EnvironmentValues {
    /// The open recipe book, for the pages inside it.
    @Entry var duoBook: DuoBook?
    /// Whether this page is the book's planner or list, whose title the book gives.
    @Entry var duoIsToolPage = false
    /// What lies either side of the recipe on screen, for its arrows.
    @Entry var duoBookNeighbours = DuoBookNeighbours()
}

/// The recipes before and after the one on screen, in the contents' order, and where its pages fall.
nonisolated struct DuoBookNeighbours: Equatable, Sendable {
    /// A recipe beside this one.
    struct Neighbour: Equatable, Sendable {
        let target: RecipeBookOpenTarget
        let name: String
    }

    var previous: Neighbour?
    var next: Neighbour?
    /// The left page's number: 2 for the first recipe, two pages each.
    var leftPage = 2

    /// Where `id` stands among `recipes`, the contents' order. A recipe the contents do not show now (a search, a filter)
    /// has no neighbours, so an arrow never jumps somewhere the reader can't see.
    static func of(_ id: UUID, in recipes: [Neighbour]) -> DuoBookNeighbours {
        guard let index = recipes.firstIndex(where: { $0.target.id == id }) else { return DuoBookNeighbours() }
        return DuoBookNeighbours(previous: index > 0 ? recipes[index - 1] : nil,
                                 next: index + 1 < recipes.count ? recipes[index + 1] : nil,
                                 leftPage: 2 + 2 * index)
    }
}

/// Where the open book lies on the open screen: centred on the fold, its pages a little taller than wide.
nonisolated struct DuoBookFrame: Equatable, Sendable {
    /// One page.
    let page: CGSize
    /// The spine, from the page area's left edge.
    let spineX: CGFloat
    let top: CGFloat

    /// The index tabs stand outside the right page, the open one this wide.
    static let tabWidth: CGFloat = 34
    private static let margin: CGFloat = 12
    /// A page's width for its height: the Private books' shape.
    private static let ratio: CGFloat = 0.84

    /// The frame in a page area of `size` whose left edge is `originX` from the screen's.
    static func make(size: CGSize, foldX: CGFloat, originX: CGFloat) -> DuoBookFrame {
        let spine = foldX - originX
        let height = max(0, size.height - 2 * margin)
        // Both pages the same width, so the spine stays on the fold: the side with the tabs is the tighter one.
        let room = min(spine, size.width - spine) - tabWidth - margin
        return DuoBookFrame(page: CGSize(width: max(0, min(room, height * ratio)), height: height), spineX: spine, top: margin)
    }
}

/// The recipe book lying open on the unfolded iPhone Duo (`duo-book-contents`, `-recipe`, `-planner`, `-shopping`): two
/// paper pages with the spine on the fold, on a plank desk, the index tabs down its right edge. Each page scrolls by
/// itself. What stands on the pages is the iPhone's own content.
struct DuoBookSpread<Left: View, Right: View>: View {
    /// The tab that is open.
    let tab: DuoBookTab
    /// The left page's number; nil on the planner and the list, which have none.
    var leftPage: Int?
    /// Turning back and on: nil where there is nowhere to go.
    var previous: DuoBookTurnAction?
    var next: DuoBookTurnAction?
    let foldX: CGFloat
    /// What stays at the right page's foot while it scrolls (Start cooking).
    var pinned: AnyView?
    @ViewBuilder let left: Left
    @ViewBuilder let right: Right
    @Environment(\.duoBook) private var book
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The turn whose leaf has been drawn to its end.
    @State private var finishedTurn: Int?

    var body: some View {
        GeometryReader { proxy in
            let frame = DuoBookFrame.make(size: proxy.size, foldX: foldX, originX: proxy.frame(in: .global).minX)
            ZStack(alignment: .topLeading) {
                if let book, book.isWhole {
                    DuoBookTabs(open: tab) { book.choose($0) }
                        .offset(x: frame.spineX + frame.page.width - 3, y: frame.top + 18)
                }
                pages(frame)
                    .offset(x: frame.spineX - frame.page.width, y: frame.top)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .background { DuoDesk().ignoresSafeArea() }
        .onAppear { if finishedTurn == nil, !isTurning { finishedTurn = book?.turnCount } }
    }

    private func pages(_ frame: DuoBookFrame) -> some View {
        HStack(spacing: 0) {
            DuoBookPage(isLeft: true, number: leftPage, turn: previous, label: DuoCopy.leftPage) { left }
                .frame(width: frame.page.width, height: frame.page.height)
            DuoBookPage(isLeft: false, number: leftPage.map { $0 + 1 }, turn: next, pinned: pinned, label: DuoCopy.rightPage) { right }
                .frame(width: frame.page.width, height: frame.page.height)
                .overlay { leaf }
        }
        .background { DuoPageStack() }
        .simultaneousGesture(swipe)
    }

    /// A blank leaf swinging over the spine when this page was turned to. Reduce Motion shows the new page at once.
    @ViewBuilder private var leaf: some View {
        if let book, isTurning {
            PassportTurningLeaf(forward: book.turnsForward, onDone: { finishedTurn = book.turnCount }) { Color.clear }
                .id(book.turnCount)
        }
    }

    private var isTurning: Bool {
        guard let book, !reduceMotion, leftPage != nil, tab == .recipes else { return false }
        return book.turnCount > 0 && book.turnCount != finishedTurn
    }

    /// Sideways, and more sideways than up or down: the pages' own scrolling keeps the rest.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24).onEnded { value in
            let across = value.translation.width
            guard abs(across) > 60, abs(across) > 2 * abs(value.translation.height) else { return }
            (across < 0 ? next : previous)?.perform()
        }
    }
}

/// One way out of a page: what VoiceOver calls it, and what it does.
struct DuoBookTurnAction {
    /// "Next page: Overnight oats".
    let label: LocalizedStringResource
    let perform: () -> Void
}

/// One page's paper: its content scrolling inside it, its number and its arrow at the foot.
private struct DuoBookPage<Content: View>: View {
    let isLeft: Bool
    let number: Int?
    let turn: DuoBookTurnAction?
    var pinned: AnyView?
    /// "Left page", said as VoiceOver goes into it.
    let label: LocalizedStringResource
    @ViewBuilder let content: Content
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { content }
                    .padding(.top, 14)
                    .padding(.bottom, 14)
                    .padding(.leading, isLeft ? 14 : DuoLayout.foldMargin)
                    .padding(.trailing, isLeft ? DuoLayout.foldMargin : 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            if let pinned {
                pinned
                    .padding(.leading, isLeft ? 14 : DuoLayout.foldMargin)
                    .padding(.trailing, isLeft ? DuoLayout.foldMargin : 14)
                    .padding(.vertical, 8)
            }
            if number != nil { foot }
        }
        .background(paper)
        .clipShape(shape)
        .overlay(shape.strokeBorder(look?.ink ?? Color.bark, lineWidth: 3))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(label))
    }

    private var shape: UnevenRoundedRectangle {
        isLeft ? UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10, bottomTrailingRadius: 2, topTrailingRadius: 2)
            : UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 2, bottomTrailingRadius: 10, topTrailingRadius: 10)
    }

    /// Paper, shaded toward the spine.
    private var paper: some View {
        DuoBookPalette.paper
            .overlay(alignment: isLeft ? .trailing : .leading) {
                LinearGradient(colors: [DuoBookPalette.spineShade, .clear],
                               startPoint: isLeft ? .trailing : .leading, endPoint: isLeft ? .leading : .trailing)
                    .frame(width: 24)
            }
            .accessibilityHidden(true)
    }

    private var foot: some View {
        ZStack {
            if let number {
                Text(verbatim: number.formatted())
                    .font(FernletFramedFont.tag)
                    .foregroundStyle(look?.dim ?? Color.slate)
            }
            if let turn {
                Button(action: turn.perform) {
                    FernletIcon(isLeft ? .back : .chevron, scale: 2)
                        .frame(width: 32, height: 32)
                        .background(look?.raised ?? Color.cream, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(look?.ink ?? Color.bark, lineWidth: FernletFramedLook.frameWidth))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(turn.label))
                .accessibilityInputLabels([Text(turn.label), isLeft ? Text("Previous page") : Text("Next page")])
                .accessibilityIdentifier(isLeft ? "duoBook.previous" : "duoBook.next")
                .frame(maxWidth: .infinity, alignment: isLeft ? .leading : .trailing)
                .padding(.horizontal, 6)
            }
        }
        .frame(height: 46)
    }
}

/// The index tabs, their words running down the page (`duo-book-contents`).
private struct DuoBookTabs: View {
    let open: DuoBookTab
    let onChoose: (DuoBookTab) -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(DuoBookTab.allCases, id: \.self) { tab in
                Button { onChoose(tab) } label: { label(tab) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == open ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private func label(_ tab: DuoBookTab) -> some View {
        let shape = UnevenRoundedRectangle(bottomTrailingRadius: 8, topTrailingRadius: 8)
        return DuoDownwardText {
            name(tab)
                .font(FernletFramedFont.tag)
                .foregroundStyle(DuoBookPalette.tabInk)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.vertical, 12)
        // The tab's first 3 pt lie under the page's edge.
        .padding(.leading, 3)
        .frame(width: tab == open ? DuoBookFrame.tabWidth : 28)
        .frame(minHeight: 44)
        .background(color(tab), in: shape)
        .overlay(shape.strokeBorder(look?.ink ?? Color.bark, lineWidth: 3))
        // A thumb's width, past the tab's own edge.
        .padding(.trailing, 44 - DuoBookFrame.tabWidth)
        .contentShape(Rectangle())
    }

    private func name(_ tab: DuoBookTab) -> Text {
        switch tab {
        case .recipes: Text("Recipes")
        case .planner: Text("Planner")
        case .list: Text("List")
        }
    }

    private func color(_ tab: DuoBookTab) -> Color {
        switch tab {
        case .recipes: DuoBookPalette.recipesTab
        case .planner: DuoBookPalette.plannerTab
        case .list: DuoBookPalette.listTab
        }
    }
}

/// One line of text turned to run down the page, taking the room it then needs.
private struct DuoDownwardText<Words: View>: View {
    @ViewBuilder let words: Words

    var body: some View {
        DuoTurnedLayout { words.rotationEffect(.degrees(90)) }
    }
}

/// Swaps a child's width and height, for one drawn on its side.
private struct DuoTurnedLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: size.height, height: size.width)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified)
    }
}

/// The turned and unturned pages showing under the open ones: two edges, down and outward.
private struct DuoPageStack: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(DuoBookPalette.stackLow).padding(.horizontal, -6).offset(y: 6)
            RoundedRectangle(cornerRadius: 10).fill(DuoBookPalette.stackHigh).padding(.horizontal, -3).offset(y: 3)
        }
        .accessibilityHidden(true)
    }
}

/// The desk under the book: upright planks 18 pt wide.
private struct DuoDesk: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(DuoBookPalette.deskLight))
            for x in stride(from: CGFloat(18), to: size.width, by: 36) {
                context.fill(Path(CGRect(x: x, y: 0, width: 18, height: size.height)), with: .color(DuoBookPalette.deskDark))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The book's own colours (the drawing's, light and dark); everything on the pages uses the World's.
private enum DuoBookPalette {
    static let paper = WorldPalette.adaptive(light: 0xFFF6E2, dark: 0x2E261D)
    static let spineShade = WorldPalette.adaptive(light: 0x8A6A45, dark: 0x000000).opacity(0.35)
    static let deskLight = WorldPalette.adaptive(light: 0x7A5638, dark: 0x33251A)
    static let deskDark = WorldPalette.adaptive(light: 0x6E4C30, dark: 0x2C2016)
    static let stackHigh = WorldPalette.adaptive(light: 0xE2C893, dark: 0x5A4632)
    static let stackLow = WorldPalette.adaptive(light: 0x4A2E1C, dark: 0x120A04)
    static let recipesTab = WorldPalette.rgb(0x8DBB78)
    static let plannerTab = WorldPalette.rgb(0xE2B65E)
    static let listTab = WorldPalette.rgb(0xE5937A)
    static let tabInk = WorldPalette.rgb(0x3A2414)
}

/// The recipe book acting on what a page inside it asked ``DuoBook`` for.
struct DuoBookFollower: ViewModifier {
    let book: DuoBook
    @Binding var openedRecipe: RecipeBookOpenTarget?

    func body(content: Content) -> some View {
        content
            .onChange(of: book.wantsContents) { _, wants in
                guard wants else { return }
                book.wantsContents = false
                book.isToolOpen = false
                openedRecipe = nil
            }
            // The planner or the list takes the recipe's place, so Back from it is the contents.
            .onChange(of: book.isToolOpen) { _, isOpen in if isOpen { openedRecipe = nil } }
            // A recipe opened afresh starts at itself.
            .onChange(of: openedRecipe) { _, _ in book.turnedTo = nil }
    }
}

/// The pushed planner or list, whichever tab is open.
struct DuoBookToolPage<Page: View>: View {
    let book: DuoBook
    @ViewBuilder let page: (DuoBookTab) -> Page

    var body: some View {
        page(book.tool)
            .environment(\.duoBook, book)
            .environment(\.duoIsToolPage, true)
            .fernletPushedPage(book.tool == .planner ? "Meal planner" : "Shopping list")
    }
}

/// A planner's or list's own title for the panel's plate, except where ``DuoBookToolPage`` gives it.
struct DuoToolTitle: ViewModifier {
    let title: LocalizedStringResource
    @Environment(\.duoIsToolPage) private var isToolPage

    @ViewBuilder
    func body(content: Content) -> some View {
        if isToolPage { content } else { content.fernletPushedPage(title) }
    }
}

/// The pushed recipe page: the recipe that was opened, or the one the arrows have turned to since.
struct DuoBookRecipePage<Page: View>: View {
    let book: DuoBook
    let opened: RecipeBookOpenTarget
    @ViewBuilder let page: (RecipeBookOpenTarget) -> Page

    var body: some View {
        page(book.turnedTo ?? opened)
    }
}

/// A page's own heading, for the pages whose plate names only the book.
struct DuoBookHeading: View {
    let text: LocalizedStringResource

    init(_ text: LocalizedStringResource) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(RecipeType.cardTitle)
            .foregroundStyle(WorldPalette.bark)
            .accessibilityAddTraits(.isHeader)
    }
}
