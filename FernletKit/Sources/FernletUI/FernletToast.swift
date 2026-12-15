//
//  FernletToast.swift
//  FernletUI
//
//  The logged strip (Game feel item 2, approved 2026-12-02, pick T1): one framed strip for every
//  "logged" note in the app. An icon, what was logged, a second line, up to three chips of what was
//  gained ("+26 P"), Undo on the right, and a tap on the strip for the one follow-up (Adjust). The
//  meal toast and the map's note both draw it; a logging sheet shows it through the presenter.
//

import SwiftUI

/// One chip on the strip: a short gain such as "+26 P".
public struct FernletToastChip {
    let text: Text
    let fill: Color?
    let ink: Color?

    /// - Parameters:
    ///   - text: The chip's words.
    ///   - fill: The chip's fill (the Food panel's protein, carbs or fat colour); nil is raised paper.
    ///   - ink: The chip's text colour; nil is the look's text.
    public init(_ text: Text, fill: Color? = nil, ink: Color? = nil) {
        self.text = text
        self.fill = fill
        self.ink = ink
    }
}

/// One more line under the strip, over a dotted rule: what else is true of what was logged, why, and one thing to do about it
/// (a household's "On the table for Maple Street", with Take off).
public struct FernletToastLine {
    let icon: AnyView
    let text: Text
    let detail: Text?
    let action: Text?
    let identifier: String
    let onAction: () -> Void

    /// - Parameters:
    ///   - text: What is said.
    ///   - detail: Why, smaller and under it.
    ///   - action: The button's word; nil draws none.
    ///   - identifier: The line's automation identifier; the button's is this plus ".action".
    ///   - onAction: What the button does.
    ///   - icon: The pixel icon before it.
    public init<Icon: View>(text: Text, detail: Text? = nil, action: Text? = nil, identifier: String, onAction: @escaping () -> Void = {},
                            @ViewBuilder icon: () -> Icon) {
        self.icon = AnyView(icon())
        self.text = text
        self.detail = detail
        self.action = action
        self.identifier = identifier
        self.onAction = onAction
    }
}

/// Draws a ``FernletToastLine``, in the strip and by itself: the words are one stop for VoiceOver, the button another. At
/// accessibility text sizes the button stands under the words.
public struct FernletToastLineRow: View {
    let line: FernletToastLine
    /// Set while VoiceOver's cursor is on the line, so the strip's owner can wait.
    @Binding var isUnderCursor: Bool
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var cursor: Part?

    /// The line's accessibility elements, for ``cursor``.
    private enum Part: Hashable {
        case words, action
    }

    /// - Parameters:
    ///   - line: What it says and does.
    ///   - isUnderCursor: Written true while VoiceOver's cursor is on it.
    public init(_ line: FernletToastLine, isUnderCursor: Binding<Bool> = .constant(false)) {
        self.line = line
        self._isUnderCursor = isUnderCursor
    }

    public var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            words
            if let action = line.action {
                Button(action: line.onAction) {
                    action
                        .font(FernletFramedFont.buttonSmall)
                        .foregroundStyle(look?.link ?? Color.moss)
                        .fernletWrappingText()
                        .multilineTextAlignment(stacked ? .leading : .trailing)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
                .accessibilityIdentifier(line.identifier + ".action")
                .accessibilityFocused($cursor, equals: .action)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .onChange(of: cursor) { _, part in isUnderCursor = part != nil }
        .onDisappear { isUnderCursor = false }
    }

    private var words: some View {
        HStack(spacing: 10) {
            line.icon.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                line.text
                    .font(FernletFramedFont.rowValueBold)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                if let detail = line.detail {
                    detail
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fernletWrappingText()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(line.identifier)
        .accessibilityFocused($cursor, equals: .words)
    }
}

/// What one logged strip shows and does.
///
/// ```swift
/// presenter.show(FernletToastItem(title: Text("Sleep logged"), detail: Text("7 h 20 min"),
///                                 spoken: spokenLine, onUndo: { store.removeSleep(id) }) {
///     WorldSpriteView(sprite: WorldSprites.moon, scale: 3)
/// })
/// ```
public struct FernletToastItem: Identifiable {
    public let id = UUID()
    let icon: AnyView?
    let title: Text
    let detail: Text?
    let chips: [FernletToastChip]
    let spoken: String?
    /// What the strip is known by, to a test and to whoever has to take down one of its own.
    public let identifier: String
    let landing: FernletFeedbackEvent?
    private(set) var onUndo: (() -> Void)?
    let tapLabel: Text?
    let tapIdentifier: String?
    private(set) var onTap: (() -> Void)?
    /// One more line under the strip, asked for each time the strip draws, so it says how things stand now. Nil, or answering
    /// nil: the strip is the plain one.
    public var line: (@MainActor @Sendable () -> FernletToastLine?)?

    /// - Parameters:
    ///   - title: What was logged ("Snack logged").
    ///   - detail: The second line (the meal's name, "0.6 km · 12 min").
    ///   - chips: Up to three gains; more are not drawn.
    ///   - spoken: The already-localized sentence VoiceOver hears when the presenter shows the strip.
    ///   - identifier: The strip's automation identifier; Undo's is this plus ".undo".
    ///   - landing: The one haptic the presenter lands the strip with; nil plays nothing.
    ///   - onUndo: Undo; nil draws no Undo button.
    ///   - tapLabel: The tap's name ("Adjust"): its VoiceOver hint, its Voice Control name, and its own
    ///     button at accessibility text sizes. A tap needs one.
    ///   - tapIdentifier: The tap's automation identifier; nil is `identifier` plus ".tap".
    ///   - onTap: The follow-up a tap on the strip opens; nil makes the strip plain words.
    ///   - icon: The strip's pixel icon. Asked for, so a lone trailing closure is always the icon and
    ///     never Undo or the tap; `EmptyView()` draws none.
    public init<Icon: View>(title: Text, detail: Text? = nil, chips: [FernletToastChip] = [], spoken: String? = nil,
                            identifier: String = "fernletToast", landing: FernletFeedbackEvent? = .done,
                            onUndo: (() -> Void)? = nil, tapLabel: Text? = nil, tapIdentifier: String? = nil,
                            onTap: (() -> Void)? = nil, @ViewBuilder icon: () -> Icon) {
        self.icon = Icon.self == EmptyView.self ? nil : AnyView(icon())
        self.title = title
        self.detail = detail
        self.chips = Array(chips.prefix(3))
        self.spoken = spoken
        self.identifier = identifier
        self.landing = landing
        self.onUndo = onUndo
        self.tapLabel = tapLabel
        self.tapIdentifier = tapIdentifier
        self.onTap = tapLabel == nil ? nil : onTap
    }

    /// The same strip, with `close` run before Undo and before the tap: a hosted strip leaves the
    /// screen as either is used.
    func closing(_ close: @escaping () -> Void) -> FernletToastItem {
        var copy = self
        if let onUndo {
            copy.onUndo = {
                close()
                onUndo()
            }
        }
        if let onTap {
            copy.onTap = {
                close()
                onTap()
            }
        }
        return copy
    }
}

/// The logged strip itself: paper in the 2-pt ink frame with the solid shadow.
///
/// Purely a drawing: the view that shows it owns how long it stays. At accessibility text sizes the
/// buttons stack full width under the words and the tap becomes its own button, so nobody has to
/// find a hidden tap. Without the framed look it is a plain rounded card with the same parts.
public struct FernletToast: View {
    let item: FernletToastItem
    /// Set while VoiceOver's cursor is on any part of the strip, so its owner's timer can wait.
    @Binding var isUnderCursor: Bool
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var cursor: Part?
    /// Whether the cursor is on the strip's extra line.
    @State private var isLineUnderCursor = false

    /// The strip's accessibility elements, for ``cursor``.
    private enum Part: Hashable {
        case words, undo, tap
    }

    /// - Parameters:
    ///   - item: What the strip shows and does.
    ///   - isUnderCursor: Written true while VoiceOver's cursor is on the strip.
    public init(_ item: FernletToastItem, isUnderCursor: Binding<Bool> = .constant(false)) {
        self.item = item
        self._isUnderCursor = isUnderCursor
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius, style: .continuous)
        let line = item.line?()
        Group {
            if let line {
                VStack(alignment: .leading, spacing: 8) {
                    strip
                    VStack(alignment: .leading, spacing: 4) {
                        FernletDottedRule()
                        FernletToastLineRow(line, isUnderCursor: $isLineUnderCursor)
                    }
                }
            } else {
                strip
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .background(look?.paper ?? Color.cream, in: shape)
        .overlay(shape.strokeBorder(look?.ink ?? Color.bark.opacity(0.1), lineWidth: look == nil ? 1 : FernletFramedLook.frameWidth))
        .background { if let look { shape.fill(look.shadow).offset(y: 3) } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(item.identifier)
        .onChange(of: cursor) { _, part in isUnderCursor = part != nil || isLineUnderCursor }
        .onChange(of: isLineUnderCursor) { _, isOnLine in isUnderCursor = isOnLine || cursor != nil }
        // The strip can leave while focused (Undo, a newer log); the wait must not outlive it.
        .onDisappear { isUnderCursor = false }
    }

    /// The words and the buttons, without the extra line.
    @ViewBuilder
    private var strip: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                words(isButton: false)
                tapButton
                undoButton(expands: true)
            }
        } else {
            HStack(spacing: 10) {
                words(isButton: item.onTap != nil)
                undoButton(expands: false)
            }
        }
    }

    /// The icon and the lines; one button when the strip has a tap and the text is not at an
    /// accessibility size.
    @ViewBuilder
    private func words(isButton: Bool) -> some View {
        if isButton, let onTap = item.onTap, let tapLabel = item.tapLabel {
            Button(action: onTap) { wordsLabel(showsPen: true) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(tapLabel)
                .accessibilityInputLabels([tapLabel, item.title])
                .accessibilityIdentifier(item.tapIdentifier ?? item.identifier + ".tap")
                .accessibilityFocused($cursor, equals: .words)
        } else {
            wordsLabel(showsPen: false)
                .accessibilityElement(children: .combine)
                .accessibilityFocused($cursor, equals: .words)
        }
    }

    private func wordsLabel(showsPen: Bool) -> some View {
        HStack(spacing: 10) {
            if let icon = item.icon {
                icon.accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                item.title
                    .font(FernletFramedFont.bodyBold)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                if let detail = item.detail {
                    detail
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fernletWrappingText()
                }
                if !item.chips.isEmpty {
                    chipRow(showsPen: showsPen)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    /// The gains, and after them the small pen that says the strip can be tapped.
    private func chipRow(showsPen: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(item.chips.enumerated()), id: \.offset) { _, chip in
                chip.text
                    .font(FernletFramedFont.tag.monospacedDigit())
                    .foregroundStyle(chip.ink ?? look?.text ?? Color.bark)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(chip.fill ?? look?.raised ?? Color.parchment, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(look?.ink ?? Color.clear, lineWidth: 1.5))
            }
            if showsPen {
                FernletIcon(.pen, scale: 2).padding(.leading, 2)
            }
        }
        .padding(.top, 2)
    }

    /// The tap as its own button (accessibility text sizes only).
    @ViewBuilder
    private var tapButton: some View {
        if let onTap = item.onTap, let tapLabel = item.tapLabel {
            Button(action: onTap) { tapLabel.frame(maxWidth: .infinity) }
                .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                .accessibilityIdentifier(item.tapIdentifier ?? item.identifier + ".tap")
                .accessibilityFocused($cursor, equals: .tap)
        }
    }

    @ViewBuilder
    private func undoButton(expands: Bool) -> some View {
        if let onUndo = item.onUndo {
            Button(action: onUndo) {
                Text(verbatim: FernletUICopy.undo).frame(maxWidth: expands ? .infinity : nil)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
            .accessibilityIdentifier(item.identifier + ".undo")
            .accessibilityFocused($cursor, equals: .undo)
        }
    }
}

// MARK: - Presenter

/// Shows one logged strip at a time for the screen that owns it.
///
/// The app's root holds one and puts it in the environment (``SwiftUICore/EnvironmentValues/fernletToastPresenter``);
/// a logging sheet calls ``show(_:)`` after Save. A newer strip replaces an older one. The strip
/// stays five seconds, the stretched action window under VoiceOver or Switch Control, and longer
/// still while VoiceOver's cursor is on it.
@MainActor
@Observable
public final class FernletToastPresenter {
    /// The strip on screen, if any.
    public private(set) var current: FernletToastItem?
    /// Whether VoiceOver's cursor is on the strip (written by ``FernletToastHost``).
    public var isUnderCursor = false
    /// Runs as a strip is shown, so a screen that also draws an older note of its own can clear it.
    @ObservationIgnored public var onShow: (() -> Void)?
    @ObservationIgnored private var timer: Task<Void, Never>?

    /// The most seconds a strip waits past its window while VoiceOver's cursor is on it.
    public static let cursorHoldLimit = 300

    public init() {}

    /// The strip's pending take-down ends with the presenter (the memory wall's ML1).
    isolated deinit {
        timer?.cancel()
    }

    /// Shows `item`, replacing any strip already up: plays its landing haptic, speaks its sentence,
    /// and takes it down when its window ends.
    public func show(_ item: FernletToastItem) {
        onShow?()
        current = item
        if let landing = item.landing { FernletFeedback.system.play(landing) }
        if let spoken = item.spoken { FernletAnnouncer.system.announce(.status, resolved: spoken) }
        let window = FernletDismissalWindow.system.window(
            standard: .seconds(5), assistive: FernletDismissalWindow.assistiveActionWindow)
        timer?.cancel()
        timer = Task { [weak self] in
            do {
                try await Task.sleep(for: window)
                // Never pull the strip out from under VoiceOver's cursor: wait, a second at a time.
                for _ in 0..<Self.cursorHoldLimit where self?.isUnderCursor == true {
                    try await Task.sleep(for: .seconds(1))
                }
            } catch {
                // Cancelled: a newer strip replaced this one and owns the slot now.
                return
            }
            self?.dismiss(item.id)
        }
    }

    /// Takes the strip down: the one with `id`, or whichever is up when `id` is nil.
    public func dismiss(_ id: UUID? = nil) {
        guard id == nil || current?.id == id else { return }
        current = nil
        isUnderCursor = false
    }
}

public extension EnvironmentValues {
    /// The presenter a screen shows a logged strip through; nil where no strip can be shown.
    @Entry var fernletToastPresenter: FernletToastPresenter? = nil
}

/// Draws a presenter's strip where the owner places it (the bottom slot above the item bar). Undo
/// and the tap take the strip down before they run.
public struct FernletToastHost: View {
    let presenter: FernletToastPresenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ presenter: FernletToastPresenter) {
        self.presenter = presenter
    }

    public var body: some View {
        @Bindable var presenter = presenter
        ZStack {
            if let item = presenter.current {
                FernletToast(item.closing { presenter.dismiss(item.id) }, isUnderCursor: $presenter.isUnderCursor)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .id(item.id)
            }
        }
        .animation(.easeOut(duration: 0.2), value: presenter.current?.id)
    }
}
