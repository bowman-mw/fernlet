//
//  FernletPrompt.swift
//  FernletUI
//
//  The framed prompt (Game feel item 2, approved 2026-12-02, picks D1 and N1), in place of the system
//  alert and the system list of choices: paper in the 2-pt ink frame over the dimmed screen. An
//  everyday question has Sprout asking beside it; an everyday note has a pixel icon in Sprout's place;
//  a serious prompt is plain. Private pages and First Aid make every prompt plain
//  (``SwiftUICore/View/fernletPlainPrompts()``). Without the framed look, and on the Mac, it is the system alert.
//

import SwiftUI

// MARK: - Tone, buttons

/// How a prompt is dressed. Which prompts are serious is the owner's list (2026-12-02).
nonisolated public enum FernletPromptTone: Sendable {
    /// An everyday question: Sprout asks. A tap outside is the way out.
    case ask
    /// An everyday note that something didn't work: a pixel bandage in Sprout's place.
    case problem
    /// An everyday note of a fact: a pixel icon in Sprout's place.
    case fact
    /// Serious: plain, no Sprout and no icon, buttons stacked, closed only by a button.
    case serious

    /// Whether the prompt is plain and needs a button to close.
    public var isSerious: Bool { self == .serious }
}

/// What a prompt button does.
nonisolated public enum FernletPromptRole: Sendable {
    /// One of several ordinary answers: a paper button. A prompt's only plain button is drawn as its
    /// main answer.
    case plain
    /// The main answer among several ("Save"): the accent button.
    case main
    /// The way out: a paper button, on the left of a pair and last in a stack.
    case cancel
    /// Removes, forgets, blocks or reports: the brick button.
    case destructive
}

/// One answer on a framed prompt.
///
/// ```swift
/// FernletPromptButton("Keep it", role: .cancel) {}
/// FernletPromptButton("Remove", role: .destructive) { remove(workout) }
/// ```
///
/// The title is display text: a `LocalizedStringKey` harvested into the caller's catalog, or a `Text`
/// the caller already resolved. Every button closes the prompt, then runs its action.
public struct FernletPromptButton {
    let title: Text
    let role: FernletPromptRole
    let icon: AnyView?
    let identifier: String?
    let action: () -> Void

    /// - Parameters:
    ///   - title: The button's words, already a `Text`.
    ///   - role: The way out, a removal, the main answer, or one answer of several.
    ///   - identifier: The button's automation identifier.
    ///   - action: Runs after the prompt has closed.
    public init(_ title: Text, role: FernletPromptRole = .plain, identifier: String? = nil,
                action: @escaping () -> Void = {}) {
        self.title = title
        self.role = role
        self.icon = nil
        self.identifier = identifier
        self.action = action
    }

    /// The localizing form: `title` is harvested into the calling target's string catalog.
    public init(_ title: LocalizedStringKey, role: FernletPromptRole = .plain, identifier: String? = nil,
                action: @escaping () -> Void = {}) {
        self.init(Text(title), role: role, identifier: identifier, action: action)
    }

    /// A button with a pixel icon before its words, for a list of choices ("Take photo"). The action
    /// is asked for here, so a lone trailing closure always means the action and never the icon.
    ///
    /// - Parameters:
    ///   - title: The button's words, already a `Text`.
    ///   - role: The way out, a removal, the main answer, or one answer of several.
    ///   - identifier: The button's automation identifier.
    ///   - action: Runs after the prompt has closed.
    ///   - icon: The pixel icon.
    public init(_ title: Text, role: FernletPromptRole = .plain, identifier: String? = nil,
                action: @escaping () -> Void, @ViewBuilder icon: () -> some View) {
        self.title = title
        self.role = role
        self.icon = AnyView(icon())
        self.identifier = identifier
        self.action = action
    }

    /// The localizing form of the button with an icon.
    public init(_ title: LocalizedStringKey, role: FernletPromptRole = .plain, identifier: String? = nil,
                action: @escaping () -> Void, @ViewBuilder icon: () -> some View) {
        self.init(Text(title), role: role, identifier: identifier, action: action, icon: icon)
    }
}

/// Builds a prompt's buttons, with `if`, `if`/`else` and `for` as in a view builder.
@resultBuilder
public enum FernletPromptButtons {
    public static func buildExpression(_ button: FernletPromptButton) -> [FernletPromptButton] { [button] }
    public static func buildExpression(_ buttons: [FernletPromptButton]) -> [FernletPromptButton] { buttons }
    public static func buildBlock(_ parts: [FernletPromptButton]...) -> [FernletPromptButton] { parts.flatMap(\.self) }
    public static func buildOptional(_ part: [FernletPromptButton]?) -> [FernletPromptButton] { part ?? [] }
    public static func buildEither(first part: [FernletPromptButton]) -> [FernletPromptButton] { part }
    public static func buildEither(second part: [FernletPromptButton]) -> [FernletPromptButton] { part }
    public static func buildArray(_ parts: [[FernletPromptButton]]) -> [FernletPromptButton] { parts.flatMap(\.self) }
}

/// How a prompt's buttons are laid out and which one is the way out, apart from the view so the
/// rules can be tested.
nonisolated public enum FernletPromptArrangement {
    /// Two answers sit side by side on an everyday prompt at ordinary text sizes; everything else stacks.
    public static func isSideBySide(count: Int, tone: FernletPromptTone, isAccessibilitySize: Bool) -> Bool {
        count == 2 && !tone.isSerious && !isAccessibilitySize
    }

    /// The order the buttons are drawn in, as indices into `roles`: side by side the way out comes
    /// first (the left); stacked it comes last. The other buttons keep the caller's order.
    public static func order(_ roles: [FernletPromptRole], sideBySide: Bool) -> [Int] {
        let ways = roles.indices.filter { roles[$0] == .cancel }
        let answers = roles.indices.filter { roles[$0] != .cancel }
        return sideBySide ? ways + answers : answers + ways
    }

    /// The button the two-finger scrub stands for: the way out, or a prompt's only button.
    public static func wayOut(_ roles: [FernletPromptRole]) -> Int? {
        roles.firstIndex(of: .cancel) ?? (roles.count == 1 ? 0 : nil)
    }

    /// The button a tap outside the prompt stands for: the way out of an everyday prompt. A serious
    /// prompt needs a button.
    public static func outsideTap(_ roles: [FernletPromptRole], tone: FernletPromptTone) -> Int? {
        tone.isSerious ? nil : wayOut(roles)
    }

    /// Whether a button is drawn as the main answer: marked so, or the prompt's only plain button.
    public static func isMain(_ index: Int, in roles: [FernletPromptRole]) -> Bool {
        roles[index] == .main || (roles[index] == .plain && roles.filter { $0 == .plain || $0 == .main }.count == 1)
    }
}

// MARK: - Environment

/// Draws what stands beside an everyday prompt's words: Sprout for a question, a pixel icon for a
/// note. The app installs one at its root; this module never draws the companion or a sprite itself.
public struct FernletPromptArt: Sendable {
    /// The art for `tone`, or nil for none. Never asked for ``FernletPromptTone/serious``.
    public let render: @MainActor @Sendable (FernletPromptTone) -> AnyView?

    public init(_ render: @escaping @MainActor @Sendable (FernletPromptTone) -> AnyView?) {
        self.render = render
    }
}

public extension EnvironmentValues {
    /// Draws Sprout and the note icons on everyday prompts; nil leaves every prompt without art.
    @Entry var fernletPromptArt: FernletPromptArt? = nil
    /// Whether every prompt raised from here is plain (Private pages, First Aid).
    @Entry var fernletPromptsArePlain: Bool = false
}

/// The one text field a prompt can carry ("Rename this place").
struct FernletPromptField {
    let text: Binding<String>
    let prompt: Text
}

extension Text {
    /// ``fieldPrompt(_:)`` for a placeholder that is already a `Text`: italic in full-strength slate, as
    /// every field prompt is (the system placeholder colour is 1.71:1 on cream).
    static func fieldPrompt(resolved text: Text) -> Text {
        text.italic().foregroundStyle(Color.slate)
    }
}

public extension View {
    /// Makes every prompt raised from this view and below it plain, whatever it asks: no Sprout, no
    /// icon, closed only by a button. For Private pages and First Aid, where Sprout stays quiet.
    func fernletPlainPrompts() -> some View {
        environment(\.fernletPromptsArePlain, true)
    }

    /// Raises a framed prompt while `isPresented` is true, shaped as `alert(_:isPresented:actions:message:)`.
    ///
    /// - Parameters:
    ///   - title: The question or the note, already a `Text`.
    ///   - isPresented: Shows the prompt while true; any button sets it false.
    ///   - tone: Everyday (`.ask`, `.problem`, `.fact`) or `.serious`.
    ///   - actions: The buttons.
    ///   - message: The line under the title; nil for none.
    func fernletPrompt(_ title: Text, isPresented: Binding<Bool>, tone: FernletPromptTone,
                       @FernletPromptButtons actions: @escaping () -> [FernletPromptButton],
                       message: @escaping () -> Text? = { nil }) -> some View {
        modifier(FernletPromptModifier(title: title, isPresented: isPresented, tone: tone, field: nil,
                                       buttons: actions, message: message))
    }

    /// The localizing form: `title` is harvested into the calling target's string catalog.
    func fernletPrompt(_ title: LocalizedStringKey, isPresented: Binding<Bool>, tone: FernletPromptTone,
                       @FernletPromptButtons actions: @escaping () -> [FernletPromptButton],
                       message: @escaping () -> Text? = { nil }) -> some View {
        fernletPrompt(Text(title), isPresented: isPresented, tone: tone, actions: actions, message: message)
    }

    /// Raises a framed prompt about `data` while `isPresented` is true and `data` is not nil, shaped as
    /// `alert(_:isPresented:presenting:actions:message:)`.
    func fernletPrompt<T>(_ title: Text, isPresented: Binding<Bool>, presenting data: T?, tone: FernletPromptTone,
                          @FernletPromptButtons actions: @escaping (T) -> [FernletPromptButton],
                          message: @escaping (T) -> Text? = { _ in nil }) -> some View {
        modifier(FernletPromptModifier(title: title, isPresented: isPresented, tone: tone, field: nil,
                                       buttons: { data.map(actions) ?? [] }, message: { data.flatMap(message) }))
    }

    /// The localizing form of the `presenting:` prompt.
    func fernletPrompt<T>(_ title: LocalizedStringKey, isPresented: Binding<Bool>, presenting data: T?,
                          tone: FernletPromptTone,
                          @FernletPromptButtons actions: @escaping (T) -> [FernletPromptButton],
                          message: @escaping (T) -> Text? = { _ in nil }) -> some View {
        fernletPrompt(Text(title), isPresented: isPresented, presenting: data, tone: tone, actions: actions,
                      message: message)
    }

    /// Raises a framed prompt with a view of the caller's between its words and its buttons ("Add 1 thing you have that it
    /// doesn't", a tick box). Without the framed look it is the system alert, which can't hold it.
    ///
    /// - Parameters:
    ///   - title: The prompt's title.
    ///   - isPresented: Whether the prompt is up; set to false as it closes.
    ///   - tone: What kind of question it is, which the framed look draws.
    ///   - accessory: What stands above the buttons; nil for none.
    ///   - actions: The buttons, in order.
    ///   - message: The words under the title; nil, the default, for none.
    func fernletPrompt(_ title: Text, isPresented: Binding<Bool>, tone: FernletPromptTone, accessory: AnyView?,
                       @FernletPromptButtons actions: @escaping () -> [FernletPromptButton],
                       message: @escaping () -> Text? = { nil }) -> some View {
        modifier(FernletPromptModifier(title: title, isPresented: isPresented, tone: tone, field: nil,
                                       buttons: actions, message: message, accessory: accessory))
    }

    /// Raises a framed prompt with one text field above its buttons.
    ///
    /// - Parameters:
    ///   - title: The prompt's title.
    ///   - isPresented: Whether the prompt is up; set to false as it closes.
    ///   - tone: What kind of question it is, which the framed look draws.
    ///   - text: What the person types.
    ///   - fieldPrompt: The field's placeholder.
    ///   - actions: The buttons, in order.
    ///   - message: The words under the title; nil, the default, for none.
    func fernletPrompt(_ title: Text, isPresented: Binding<Bool>, tone: FernletPromptTone, text: Binding<String>,
                       fieldPrompt: Text, @FernletPromptButtons actions: @escaping () -> [FernletPromptButton],
                       message: @escaping () -> Text? = { nil }) -> some View {
        modifier(FernletPromptModifier(title: title, isPresented: isPresented, tone: tone,
                                       field: FernletPromptField(text: text, prompt: fieldPrompt),
                                       buttons: actions, message: message))
    }
}

/// Implements the `fernletPrompt` modifiers: the framed prompt under the look, the system alert without it.
struct FernletPromptModifier: ViewModifier {
    let title: Text
    @Binding var isPresented: Bool
    let tone: FernletPromptTone
    let field: FernletPromptField?
    let buttons: () -> [FernletPromptButton]
    let message: () -> Text?
    var accessory: AnyView?
    @Environment(\.fernletFramedLook) private var look

    func body(content: Content) -> some View {
        if look != nil, FernletClearCoverSupport.isAvailable {
            content.modifier(FernletClearCover(isPresented: $isPresented) { close in
                FernletPromptCover(title: title, message: message(), tone: tone, field: field,
                                   buttons: buttons(), close: close, accessory: accessory)
            })
        } else {
            content.alert(title, isPresented: $isPresented) {
                if let field { TextField(text: field.text, prompt: .fieldPrompt(resolved: field.prompt)) { field.prompt } }
                ForEach(Array(buttons().enumerated()), id: \.offset) { _, button in
                    Button(role: Self.systemRole(button.role), action: button.action) { button.title }
                }
            } message: {
                if let message = message() { message }
            }
        }
    }

    /// The system alert's role for one of ours.
    private static func systemRole(_ role: FernletPromptRole) -> ButtonRole? {
        switch role {
        case .cancel: .cancel
        case .destructive: .destructive
        case .plain, .main: nil
        }
    }
}

// MARK: - The prompt on screen

/// The prompt over the dimmed screen.
struct FernletPromptCover: View {
    let title: Text
    let message: Text?
    let tone: FernletPromptTone
    let field: FernletPromptField?
    let buttons: [FernletPromptButton]
    let close: FernletCoverClose
    var accessory: AnyView?
    @State private var hasAppeared = false
    /// What the prompt showed while it had something to show. A prompt about an item loses the item
    /// the moment a button is used; it keeps drawing these until it has left, as a system alert does.
    @State private var held: Held?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.fernletPromptsArePlain) private var isPlainHere
    /// On an open folding iPhone the prompt stands right of the fold, so none of its buttons lies across it.
    @Environment(\.fernletFold) private var fold

    /// A prompt's words and buttons, held while it closes.
    private struct Held {
        let title: Text
        let message: Text?
        let buttons: [FernletPromptButton]
    }

    /// The tone as drawn: serious wherever prompts are plain.
    private var shownTone: FernletPromptTone { isPlainHere ? .serious : tone }

    /// The words and buttons to draw: the caller's, or the last it gave once it gives none.
    private var shown: Held {
        let live = Held(title: title, message: message, buttons: buttons)
        return buttons.isEmpty ? (held ?? live) : live
    }

    var body: some View {
        let shown = shown
        let buttons = shown.buttons
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { use(FernletPromptArrangement.outsideTap(buttons.map(\.role), tone: shownTone), in: buttons) }
                .accessibilityHidden(true)
            FernletPromptPanel(title: shown.title, message: shown.message, tone: shownTone, field: field, buttons: buttons, close: close,
                               accessory: accessory)
                .frame(maxWidth: 360)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .scaleEffect(hasAppeared || reduceMotion ? 1 : 0.94)
                .opacity(hasAppeared ? 1 : 0)
                .padding(.leading, fold.foldX ?? 0)
        }
        .fernletFullWidthOnFold()
        .accessibilityAction(.escape) { use(FernletPromptArrangement.wayOut(buttons.map(\.role)), in: buttons) }
        .onAppear {
            held = Held(title: title, message: message, buttons: self.buttons)
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { hasAppeared = true }
        }
        .onChange(of: self.buttons.count) { _, count in
            if count > 0 { held = Held(title: title, message: message, buttons: self.buttons) }
        }
    }

    /// Closes the prompt as button `index` of `buttons` would.
    private func use(_ index: Int?, in buttons: [FernletPromptButton]) {
        guard let index, buttons.indices.contains(index) else { return }
        close(then: buttons[index].action)
    }
}

/// The prompt's paper: the art and the words, the field, the buttons.
struct FernletPromptPanel: View {
    let title: Text
    let message: Text?
    let tone: FernletPromptTone
    let field: FernletPromptField?
    let buttons: [FernletPromptButton]
    let close: FernletCoverClose
    var accessory: AnyView?
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.fernletPromptArt) private var art
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var isTitleFocused: Bool
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius, style: .continuous)
        let ink = look?.ink ?? Color.bark
        VStack(alignment: .leading, spacing: 14) {
            FernletCappedHeight() {
                // The scroll view clips at its edges: the room above is for the "?" badge that stands
                // proud of the art square, the room below for the square's drop shadow.
                ScrollView { words.padding(.top, 8).padding(.bottom, 3) }.scrollBounceBehavior(.basedOnSize)
            }
            if let field { fieldView(field) }
            if let accessory { accessory }
            buttonStack
        }
        .padding([.horizontal, .bottom], 16)
        .padding(.top, 8)
        .background(look?.paper ?? Color.cream, in: shape)
        .overlay(shape.strokeBorder(ink, lineWidth: FernletFramedLook.frameWidth))
        .background { shape.fill(ink).offset(y: 3) }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("fernletPrompt")
        .onAppear {
            isTitleFocused = true
            isFieldFocused = field != nil
        }
    }

    /// The art in its framed square, then the title and the message; the square moves above the words
    /// at accessibility text sizes and keeps its size.
    private var words: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                             : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            if !tone.isSerious, let look, let drawn = art?.render(tone) {
                FernletPromptArtSquare(art: drawn, tone: tone, look: look)
            }
            VStack(alignment: .leading, spacing: 6) {
                title
                    .font(FernletFramedFont.cardTitle)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($isTitleFocused)
                if let message {
                    message
                        .font(FernletFramedFont.body)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fernletWrappingText()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func fieldView(_ field: FernletPromptField) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return TextField(text: field.text, prompt: .fieldPrompt(resolved: field.prompt)) { field.prompt }
            .font(FernletFramedFont.field)
            .foregroundStyle(look?.text ?? Color.bark)
            .focused($isFieldFocused)
            .submitLabel(.done)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(look?.raised ?? Color.parchment, in: shape)
            .overlay(shape.strokeBorder(look?.ink ?? Color.bark, lineWidth: FernletFramedLook.frameWidth))
            .accessibilityIdentifier("fernletPrompt.field")
    }

    private var buttonStack: some View {
        let roles = buttons.map(\.role)
        let sideBySide = FernletPromptArrangement.isSideBySide(
            count: buttons.count, tone: tone, isAccessibilitySize: dynamicTypeSize.isAccessibilitySize)
        let layout = sideBySide ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
        let hasIcons = buttons.contains { $0.icon != nil }
        return layout {
            ForEach(FernletPromptArrangement.order(roles, sideBySide: sideBySide), id: \.self) { index in
                let button = buttons[index]
                Button { close(then: button.action) } label: {
                    HStack(spacing: 10) {
                        if let icon = button.icon { icon.accessibilityHidden(true) }
                        button.title
                        if hasIcons { Spacer(minLength: 0) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(FernletPromptButtonStyle(role: button.role, isMain: FernletPromptArrangement.isMain(index, in: roles)))
                .fernletIdentifier(button.identifier)
            }
        }
    }
}

/// Sprout's framed square beside the words, with a small question mark when Sprout is asking; a note's
/// icon sits in the same square, on the warning tint when something didn't work.
struct FernletPromptArtSquare: View {
    let art: AnyView
    let tone: FernletPromptTone
    let look: FernletFramedLook

    /// A pixel question mark.
    static let question = [".kkk.", "k...k", "...k.", "..k..", ".....", "..k.."]

    var body: some View {
        ZStack { art }
            .frame(width: 56, height: 56)
            .fernletFramed(look, fill: tone == .problem ? look.warn : look.raised, cornerRadius: 9)
            .overlay(alignment: .topTrailing) {
                if tone == .ask { badge.offset(x: 8, y: -8) }
            }
            .accessibilityHidden(true)
    }

    private var badge: some View {
        Canvas { canvas, _ in
            for (row, line) in Self.question.enumerated() {
                for (column, pixel) in line.enumerated() where pixel == "k" {
                    canvas.fill(Path(CGRect(x: 6 + CGFloat(column) * 2, y: 5 + CGFloat(row) * 2, width: 2, height: 2)),
                                with: .color(look.text))
                }
            }
        }
        .frame(width: 22, height: 22)
        .background(look.raised, in: Circle())
        .overlay(Circle().strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth))
    }
}

/// A prompt's button: the framed plate (`.pxbtn`) in the accent for the main answer, brick for a
/// removal, raised paper for the way out and for one answer of several.
struct FernletPromptButtonStyle: ButtonStyle {
    let role: FernletPromptRole
    let isMain: Bool

    /// The brick of a removal and its cream ink (the walk bar's End button, AA in both modes).
    static let brick = Color(red: 0.604, green: 0.290, blue: 0.192)
    static let onBrick = Color(red: 1, green: 0.965, blue: 0.902)

    func makeBody(configuration: Configuration) -> some View {
        Plate(role: role, isMain: isMain, configuration: configuration)
    }

    /// Nested so the style can read the look: a `ButtonStyle` itself has no environment.
    private struct Plate: View {
        let role: FernletPromptRole
        let isMain: Bool
        let configuration: ButtonStyleConfiguration
        @Environment(\.fernletFramedLook) private var look

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10)
            let ink = look?.ink ?? Color.bark
            configuration.label
                .font(FernletFramedFont.button)
                .multilineTextAlignment(.center)
                .foregroundStyle(colors.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .frame(minHeight: 44)
                .background(colors.fill, in: shape)
                .overlay(alignment: .bottom) { Color.black.opacity(0.18).frame(height: 3) }
                .clipShape(shape)
                .overlay(shape.strokeBorder(ink, lineWidth: FernletFramedLook.frameWidth))
                .background { shape.fill(ink.opacity(0.3)).offset(y: 3) }
                .contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.78 : 1)
        }

        private var colors: (fill: Color, ink: Color) {
            if role == .destructive { return (FernletPromptButtonStyle.brick, FernletPromptButtonStyle.onBrick) }
            if isMain { return (look?.accent ?? Color.mossFill, look?.onAccent ?? Color.onMoss) }
            return (look?.raised ?? Color.cream, look?.text ?? Color.bark)
        }
    }
}
