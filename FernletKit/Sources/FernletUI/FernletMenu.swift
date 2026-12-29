//
//  FernletMenu.swift
//  FernletUI
//
//  The paper menu (Game feel item 2, approved 2026-12-02): framed paper with a row per choice, a pixel
//  icon where a row has one, a pixel check on the chosen row, brick ink on a row that removes or
//  reports. It opens from its button where the system menu opens, above the button when there is no
//  room below, and it does not dim the page. Without the framed look, and on the Mac, it is the system
//  `Menu`.
//

import SwiftUI

// MARK: - Rows

/// What a menu row does to the thing it names.
nonisolated public enum FernletMenuRole: Sendable {
    /// An ordinary choice.
    case plain
    /// Removes, forgets, blocks or reports: brick ink, icon and word.
    case destructive
}

/// One choice in a ``FernletMenu``.
///
/// ```swift
/// FernletMenuButton("Take a photo") { openCamera() } icon: { WorldSpriteView(sprite: .camera, scale: 2) }
/// FernletMenuButton(Text(verbatim: unit.name), isSelected: unit == chosen) { chosen = unit }
/// ```
///
/// The title is display text: a `LocalizedStringKey` harvested into the caller's catalog, or a `Text`
/// the caller already resolved. The icon is any view (the app passes a pixel sprite); a row without
/// one leaves the icon column empty when other rows have icons.
public struct FernletMenuButton {
    let title: Text
    /// A quieter second line under the title, when ``detail(_:)`` gave one.
    private(set) var detail: Text?
    let icon: AnyView?
    let role: FernletMenuRole
    let isSelected: Bool
    let identifier: String?
    let action: () -> Void

    /// - Parameters:
    ///   - title: The row's words, already a `Text`.
    ///   - role: `.destructive` for a row that removes, forgets, blocks or reports.
    ///   - isSelected: Draws the pixel check: the value a dropdown holds now.
    ///   - identifier: The row's automation identifier.
    ///   - action: Runs after the menu has closed.
    ///   - icon: The row's pixel icon.
    public init<Icon: View>(_ title: Text, role: FernletMenuRole = .plain, isSelected: Bool = false,
                            identifier: String? = nil, action: @escaping () -> Void,
                            @ViewBuilder icon: () -> Icon = { EmptyView() }) {
        self.title = title
        self.icon = Icon.self == EmptyView.self ? nil : AnyView(icon())
        self.role = role
        self.isSelected = isSelected
        self.identifier = identifier
        self.action = action
    }

    /// The localizing form: `title` is harvested into the calling target's string catalog.
    public init<Icon: View>(_ title: LocalizedStringKey, role: FernletMenuRole = .plain, isSelected: Bool = false,
                            identifier: String? = nil, action: @escaping () -> Void,
                            @ViewBuilder icon: () -> Icon = { EmptyView() }) {
        self.init(Text(title), role: role, isSelected: isSelected, identifier: identifier, action: action, icon: icon)
    }

    /// The same row with a quieter second line under its title: what the choice means.
    public func detail(_ text: Text?) -> FernletMenuButton {
        var copy = self
        copy.detail = text
        return copy
    }
}

/// A group of rows under a dotted rule, with an optional small heading ("Your size").
public struct FernletMenuSection {
    let header: Text?
    let rows: [FernletMenuRow]

    /// - Parameters:
    ///   - header: The group's heading; nil draws the rule alone.
    ///   - rows: The group's rows.
    public init(_ header: Text? = nil, @FernletMenuRows rows: () -> [FernletMenuRow]) {
        self.header = header
        self.rows = rows()
    }
}

/// A control of its own above a menu's choices (an amount over the meals it can be logged as), with the
/// dotted rule under it. It stays up while it is used; only a choice, or its own `close`, closes the menu.
///
/// Drawn by the paper menu alone: a system menu (no framed look) holds only choices, so it leaves the
/// control out and its choices act on the control's own starting value.
///
/// VoiceOver starts on the menu's choices. A control that is the whole menu (a filter panel) has no rule
/// under it, and says itself where VoiceOver starts.
public struct FernletMenuControl {
    let content: (FernletCoverClose) -> AnyView

    /// - Parameter content: The control. Its `close` lowers the menu and then runs what it is handed, for
    ///   a control that opens something of its own.
    public init<Content: View>(@ViewBuilder content: @escaping (_ close: FernletCoverClose) -> Content) {
        self.content = { AnyView(content($0)) }
    }
}

/// One line of a menu: a choice, a group's heading, a control, or the dotted rule between groups.
public struct FernletMenuRow {
    /// What the line is.
    enum Content {
        case button(FernletMenuButton)
        case header(Text)
        case control(FernletMenuControl)
        case divider
    }

    let content: Content

    /// The choice on this line, if it is one.
    var button: FernletMenuButton? {
        if case .button(let button) = content { return button }
        return nil
    }
}

/// Builds a menu's rows from ``FernletMenuButton``s and ``FernletMenuSection``s, with `if`, `if`/`else`
/// and `for` as in a view builder.
@resultBuilder
public enum FernletMenuRows {
    public static func buildExpression(_ button: FernletMenuButton) -> [FernletMenuRow] {
        [FernletMenuRow(content: .button(button))]
    }

    public static func buildExpression(_ section: FernletMenuSection) -> [FernletMenuRow] {
        guard !section.rows.isEmpty else { return [] }
        let heading = section.header.map { [FernletMenuRow(content: .header($0))] } ?? []
        return [FernletMenuRow(content: .divider)] + heading + section.rows
    }

    public static func buildExpression(_ control: FernletMenuControl) -> [FernletMenuRow] {
        [FernletMenuRow(content: .control(control)), FernletMenuRow(content: .divider)]
    }

    public static func buildExpression(_ rows: [FernletMenuRow]) -> [FernletMenuRow] { rows }
    public static func buildBlock(_ parts: [FernletMenuRow]...) -> [FernletMenuRow] { parts.flatMap(\.self) }
    public static func buildOptional(_ part: [FernletMenuRow]?) -> [FernletMenuRow] { part ?? [] }
    public static func buildEither(first part: [FernletMenuRow]) -> [FernletMenuRow] { part }
    public static func buildEither(second part: [FernletMenuRow]) -> [FernletMenuRow] { part }
    public static func buildArray(_ parts: [[FernletMenuRow]]) -> [FernletMenuRow] { parts.flatMap(\.self) }
}

// MARK: - Placement

/// Where an open menu sits, apart from its view so the rule can be tested.
nonisolated public enum FernletMenuPlacement {
    /// The gap between the button and its menu.
    public static let gap: CGFloat = 6
    /// The narrowest a menu draws.
    public static let minimumWidth: CGFloat = 180

    /// The menu's frame: under the button when it fits there, above it when it fits only there, and
    /// otherwise wherever keeps it whole inside `bounds`. Its trailing edge lines up with the
    /// button's when the button sits in the trailing half, its leading edge otherwise.
    ///
    /// - Parameters:
    ///   - anchor: The button's frame.
    ///   - size: The menu's size, already no larger than `bounds`.
    ///   - bounds: The room the menu may use.
    public static func frame(anchor: CGRect, size: CGSize, in bounds: CGRect) -> CGRect {
        let below = anchor.maxY + gap
        let above = anchor.minY - gap - size.height
        let top: CGFloat
        if below + size.height <= bounds.maxY {
            top = below
        } else if above >= bounds.minY {
            top = above
        } else {
            top = min(max(below, bounds.minY), bounds.maxY - size.height)
        }
        let trailing = anchor.midX > bounds.midX
        let wanted = trailing ? anchor.maxX - size.width : anchor.minX
        let left = min(max(wanted, bounds.minX), max(bounds.minX, bounds.maxX - size.width))
        return CGRect(origin: CGPoint(x: left, y: max(top, bounds.minY)), size: size)
    }
}

/// Places the menu panel beside its button's frame (``FernletMenuPlacement``), no larger than the room.
struct FernletMenuLayout: Layout {
    /// The button's frame in this layout's own space.
    let anchor: CGRect
    /// Take the full width (accessibility text sizes).
    let fillsWidth: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let panel = subviews.first else { return }
        let room = CGRect(origin: .zero, size: bounds.size).insetBy(dx: 8, dy: 8)
        let ideal = panel.sizeThatFits(.unspecified)
        let width = fillsWidth ? room.width : min(max(ideal.width, FernletMenuPlacement.minimumWidth), room.width)
        let fitted = panel.sizeThatFits(ProposedViewSize(width: width, height: nil))
        let size = CGSize(width: width, height: min(fitted.height, room.height))
        let frame = FernletMenuPlacement.frame(anchor: anchor, size: size, in: room)
        panel.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                    proposal: ProposedViewSize(frame.size))
    }
}

/// Holds a button's frame on screen without redrawing anything when the page scrolls.
final class FernletAnchorBox {
    var frame: CGRect = .zero
}

// MARK: - The menu

/// A button that opens the paper menu.
///
/// ```swift
/// FernletMenu {
///     for type in MealType.allCases {
///         FernletMenuButton(Text(verbatim: type.displayName)) { log(type) } icon: { MealTypeIcon(type) }
///     }
/// } label: {
///     Text("Log")
/// }
/// .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
/// ```
///
/// A button style set on the menu styles its label, as `.menuStyle(.button)` did for the system menu.
/// VoiceOver lands on the first row, or the chosen row; the two-finger scrub closes the menu. Picking
/// a row closes the menu and then runs the row's action.
public struct FernletMenu<Label: View>: View {
    let rows: () -> [FernletMenuRow]
    let label: Label
    /// The open state when something else can open the menu too; nil keeps it in `isOpen`.
    private let shared: Binding<Bool>?
    @State private var isOpen = false
    @State private var anchor = FernletAnchorBox()
    @Environment(\.fernletFramedLook) private var look

    /// - Parameters:
    ///   - rows: The menu's rows, read each time it opens.
    ///   - label: What the button shows.
    public init(@FernletMenuRows rows: @escaping () -> [FernletMenuRow], @ViewBuilder label: () -> Label) {
        self.rows = rows
        self.label = label()
        self.shared = nil
    }

    /// A menu something else can open too (a hint that points at it, the DEBUG gallery's screenshot):
    /// `isPresented` is the paper menu's open state. Without the framed look the system menu opens
    /// only by its own button.
    public init(isPresented: Binding<Bool>, @FernletMenuRows rows: @escaping () -> [FernletMenuRow],
                @ViewBuilder label: () -> Label) {
        self.rows = rows
        self.label = label()
        self.shared = isPresented
    }

    public var body: some View {
        if look != nil, FernletClearCoverSupport.isAvailable {
            let open = shared ?? $isOpen
            Button { open.wrappedValue = true } label: { label }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { anchor.frame = $0 }
                .modifier(FernletClearCover(isPresented: open) { close in
                    FernletMenuCover(rows: rows(), anchor: anchor.frame, close: close)
                })
        } else {
            Menu { FernletSystemMenuRows(rows: rows()) } label: { label }.fernletSystemMenuStyle()
        }
    }
}

private extension View {
    #if os(iOS)
    /// Leaves the system menu's label as it is.
    func fernletSystemMenuStyle() -> some View { self }
    #else
    /// Lets the menu's own button style dress its label, as the paper menu's does, without the Mac's
    /// pull-down arrow beside it.
    func fernletSystemMenuStyle() -> some View { menuStyle(.button).menuIndicator(.hidden) }
    #endif
}

public extension View {
    /// Opens the paper menu when this view is held, in place of the system context menu. The rows
    /// are also VoiceOver actions on the view, so nobody has to hold. Without the framed look it is
    /// the system `contextMenu`.
    ///
    /// - Parameters:
    ///   - addsActions: Pass false where the view already declares the same VoiceOver actions itself,
    ///     so each is offered once.
    ///   - rows: The menu's rows, read each time it opens.
    func fernletContextMenu(addsActions: Bool = true,
                            @FernletMenuRows rows: @escaping () -> [FernletMenuRow]) -> some View {
        modifier(FernletContextMenuModifier(rows: rows, addsActions: addsActions))
    }
}

/// Implements ``SwiftUICore/View/fernletContextMenu(rows:)``.
struct FernletContextMenuModifier: ViewModifier {
    let rows: () -> [FernletMenuRow]
    let addsActions: Bool
    @State private var isOpen = false
    @State private var anchor = FernletAnchorBox()
    @Environment(\.fernletFramedLook) private var look

    func body(content: Content) -> some View {
        if let look, FernletClearCoverSupport.isAvailable {
            content
                .overlay {
                    if isOpen {
                        RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius)
                            .fill(look.mark.opacity(0.2))
                            .allowsHitTesting(false)
                    }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { anchor.frame = $0 }
                .highPriorityGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                    FernletFeedback.system.play(.held)
                    isOpen = true
                })
                .accessibilityActions {
                    if addsActions { FernletSystemMenuRows(rows: rows().filter { $0.button != nil }) }
                }
                .modifier(FernletClearCover(isPresented: $isOpen) { close in
                    FernletMenuCover(rows: rows(), anchor: anchor.frame, close: close)
                })
        } else {
            content.contextMenu { FernletSystemMenuRows(rows: rows()) }
        }
    }
}

/// The rows as system buttons: the menu without the framed look, and a held view's VoiceOver actions.
struct FernletSystemMenuRows: View {
    let rows: [FernletMenuRow]

    var body: some View {
        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
            switch row.content {
            case .button(let button):
                Button(role: button.role == .destructive ? .destructive : nil, action: button.action) {
                    if button.isSelected {
                        SwiftUI.Label { button.title } icon: { Image(systemName: "checkmark") }
                    } else {
                        button.title
                    }
                }
            case .header(let text):
                text
            case .control:
                EmptyView()
            case .divider:
                Divider()
            }
        }
    }
}

// MARK: - The open menu

/// The open menu over the page: a clear backdrop that closes it, and the panel beside its button.
struct FernletMenuCover: View {
    let rows: [FernletMenuRow]
    /// The button's frame on screen.
    let anchor: CGRect
    let close: FernletCoverClose
    @State private var hasAppeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            FernletMenuLayout(anchor: anchor.offsetBy(dx: -origin.x, dy: -origin.y),
                              fillsWidth: dynamicTypeSize.isAccessibilitySize) {
                FernletMenuPanel(rows: rows, close: close)
                    .scaleEffect(hasAppeared || reduceMotion ? 1 : 0.94)
                    .opacity(hasAppeared ? 1 : 0)
            }
        }
        .background {
            Button { close() } label: { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .ignoresSafeArea()
                .accessibilityLabel(Text(verbatim: FernletUICopy.closeMenu))
                .accessibilityIdentifier("fernletMenu.close")
                .accessibilitySortPriority(-1)
        }
        .accessibilityAction(.escape) { close() }
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) { hasAppeared = true }
        }
    }
}

/// The menu's paper: its rows in a 2-pt ink frame with the solid shadow, scrolling inside when it is
/// taller than the room it was given, with the bottom edge shaded while there is more below.
struct FernletMenuPanel: View {
    let rows: [FernletMenuRow]
    let close: FernletCoverClose
    @State private var hasMoreBelow = false
    @Environment(\.fernletFramedLook) private var look
    @AccessibilityFocusState private var focusedRow: Int?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius, style: .continuous)
        let paper = look?.paper ?? Color.cream
        let ink = look?.ink ?? Color.bark
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(shownRows.enumerated()), id: \.offset) { index, row in
                    line(row, at: index)
                }
            }
            .padding(6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.containerSize.height < geometry.contentSize.height - 1
        } action: { _, more in
            hasMoreBelow = more
        }
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [ink.opacity(0), ink.opacity(0.22)], startPoint: .top, endPoint: .bottom)
                .frame(height: 16)
                .opacity(hasMoreBelow ? 1 : 0)
                .allowsHitTesting(false)
        }
        .background(paper)
        .clipShape(shape)
        .overlay(shape.strokeBorder(ink, lineWidth: FernletFramedLook.frameWidth))
        .background { shape.fill(look?.shadow ?? ink.opacity(0.22)).offset(y: 3) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("fernletMenu")
        .onAppear { focusedRow = firstFocus }
    }

    private var shownRows: [FernletMenuRow] { Self.shown(rows) }

    /// The rows without a rule that would open or close the menu (a section first, a control last).
    static func shown(_ rows: [FernletMenuRow]) -> [FernletMenuRow] {
        var shown = rows
        if case .divider = shown.first?.content { shown.removeFirst() }
        if case .divider = shown.last?.content { shown.removeLast() }
        return shown
    }

    /// Whether any row has an icon, so every row keeps the icon column.
    private var hasIcons: Bool {
        rows.contains { $0.button?.icon != nil }
    }

    /// The row VoiceOver starts on: the chosen one, or the first choice.
    private var firstFocus: Int? {
        shownRows.firstIndex { $0.button?.isSelected == true } ?? shownRows.firstIndex { $0.button != nil }
    }

    @ViewBuilder
    private func line(_ row: FernletMenuRow, at index: Int) -> some View {
        switch row.content {
        case .button(let button):
            Button { close(then: button.action) } label: {
                FernletMenuRowLabel(button: button, keepsIconColumn: hasIcons)
            }
            .buttonStyle(FernletMenuRowStyle())
            .accessibilityAddTraits(button.isSelected ? .isSelected : [])
            .fernletIdentifier(button.identifier)
            .accessibilityFocused($focusedRow, equals: index)
        case .header(let text):
            text
                .font(FernletFramedFont.sectionLabel)
                .textCase(.uppercase)
                .kerning(0.8)
                .foregroundStyle(look?.dim ?? Color.slate)
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
        case .control(let control):
            control.content(close)
        case .divider:
            FernletDottedRule()
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .accessibilityHidden(true)
        }
    }
}

/// One menu row's content: its icon, its words, and the pixel check when it is the chosen one.
struct FernletMenuRowLabel: View {
    let button: FernletMenuButton
    let keepsIconColumn: Bool
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let ink = button.role == .destructive ? Color.terracottaInk : (look?.text ?? Color.bark)
        HStack(spacing: 10) {
            if keepsIconColumn {
                ZStack { button.icon }
                    .frame(width: dynamicTypeSize.isAccessibilitySize ? 40 : 28)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                button.title
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(ink)
                button.detail?
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(look?.dim ?? Color.slate)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if button.isSelected {
                FernletIcon(.check, scale: 2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// A menu row under the finger: the sage fill of a pressed row.
struct FernletMenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Pressed(configuration: configuration)
    }

    /// Nested so the style can read the look: a `ButtonStyle` itself has no environment.
    private struct Pressed: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.fernletFramedLook) private var look

        var body: some View {
            configuration.label
                .background((look?.sage ?? Color.parchment).opacity(configuration.isPressed ? 1 : 0),
                            in: RoundedRectangle(cornerRadius: 7))
        }
    }
}
