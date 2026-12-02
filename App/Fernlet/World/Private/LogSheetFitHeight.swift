import SwiftUI
import UIKit

// Sheets as tall as their content (owner, 2026-12-02): Sleep, Plan goals, Suggest workout, Personal
// care and Log meal open only as tall as their title, content and Save bar, with the map showing above.
// The person can still pull one to full height; with the keyboard up, at the accessibility text sizes,
// or when the content is taller than the screen, it is full height as every sheet was.
//
// Two halves. The sheet marks the content inside its `ScrollView` with `logSheetFitHeight()`, which
// reports that content's height and the scroll view's visible height. The presenter's chrome
// (`fernletSheetChrome(anchor:detents:fitsContent:)`) adds `logSheetFitsContent(_:)`, which knows the
// whole sheet's height: the sheet's height less the scroll view's is everything that does not scroll
// (grabber, header, Save bar), and the content's height plus that is the height the sheet needs.
// A sheet that pushes pages adds `logSheetFullHeight(when:)`, so a pushed page gets the whole sheet.

/// What a fitted sheet's scroll content reports about itself, in whole points.
nonisolated struct LogSheetFitMeasure: Equatable, Sendable {
    /// The scroll content's own height, its padding included.
    var content: CGFloat
    /// The scroll view's visible height, or nil when the content found no scroll view around it.
    var viewport: CGFloat?
}

/// The detents a fitted sheet offers, and the one it rests at.
nonisolated struct LogSheetFitPlan: Equatable, Sendable {
    /// The sheet's detents.
    let detents: Set<PresentationDetent>
    /// The detent the sheet is at.
    let selection: PresentationDetent
}

/// The arithmetic of a sheet as tall as its content, as pure values a test can read.
nonisolated enum LogSheetFit {
    /// What stands in for the grabber, header and Save bar when the content found no scroll view to
    /// measure them by: the band (21 pt), a one-line header and a Save bar, rounded up.
    static let fallbackChrome: CGFloat = 150
    /// How long a new height has to hold before the sheet takes it, in milliseconds. While a sheet is
    /// dragged its height and its scroll view's change together but are reported one after the other;
    /// a height read between the two is gone again by the next frame and must never move the sheet.
    static let settleMilliseconds = 100

    /// The measure of scroll content `content` points tall in a scroll view showing `viewport` points,
    /// rounded to whole points so a fraction of a point never counts as a change. Nil for content with
    /// no height yet.
    static func measure(content: CGFloat, viewport: CGFloat?) -> LogSheetFitMeasure? {
        guard content.isFinite, content > 0 else { return nil }
        let visible = viewport.flatMap { $0.isFinite && $0 > 0 ? $0.rounded() : nil }
        return LogSheetFitMeasure(content: content.rounded(.up), viewport: visible)
    }

    /// The height the sheet needs to show all of its content: the content's height plus everything that
    /// does not scroll (`sheetHeight` less the scroll view's visible height). Nil until both halves have
    /// reported, and for a reading in which the scroll view is taller than its sheet (one half of a
    /// resize, read before the other).
    static func height(measure: LogSheetFitMeasure?, sheetHeight: CGFloat?) -> CGFloat? {
        guard let measure, let sheetHeight, sheetHeight > 0 else { return nil }
        guard let viewport = measure.viewport else { return measure.content + fallbackChrome }
        guard sheetHeight >= viewport else { return nil }
        return (measure.content + sheetHeight - viewport).rounded(.up)
    }

    /// How much shorter than full height a fitted height has to be to be one. Closer than this the two detents are
    /// as good as one: the sheet would stop just short of full height, inset from the screen's edges, and could not
    /// be pulled the rest of the way.
    static let leastRise: CGFloat = 44

    /// Whether a sheet `fitHeight` tall is nearly full height (`fullHeight`, what a full-height sheet has inside its
    /// safe area) or taller than it. Never before both are known.
    static func fillsScreen(fitHeight: CGFloat?, fullHeight: CGFloat?) -> Bool {
        guard let fitHeight, let fullHeight, fullHeight > 0 else { return false }
        return fitHeight > fullHeight - leastRise
    }

    /// The sheet's detents. At the accessibility text sizes, and when the content fills the screen
    /// (``fillsScreen(fitHeight:fullHeight:)``): full height only, as every sheet was. Otherwise the
    /// fitted height and full height, resting at full height once the person pulled it up or the keyboard
    /// came up. Before the first measure the fitted detent is the half sheet, so the sheet never opens
    /// full height only to shrink.
    static func plan(fitHeight: CGFloat?, isExpanded: Bool, isAccessibilitySize: Bool,
                     fullHeight: CGFloat? = nil) -> LogSheetFitPlan {
        guard !isAccessibilitySize, !fillsScreen(fitHeight: fitHeight, fullHeight: fullHeight) else { return LogSheetFitPlan(detents: [.large], selection: .large) }
        let fitted = fitHeight.map { PresentationDetent.height($0) } ?? PresentationDetent.medium
        return LogSheetFitPlan(detents: [fitted, .large], selection: isExpanded ? .large : fitted)
    }
}

extension EnvironmentValues {
    /// Where a fitted sheet's scroll content reports its measure (``SwiftUICore/View/logSheetFitHeight()``).
    /// Nil in a sheet that is not fitted, where the report goes nowhere.
    @Entry var logSheetFitMeasure: Binding<LogSheetFitMeasure?>? = nil
    /// Whether a fitted sheet rests at full height, for a page that needs all of it
    /// (``SwiftUICore/View/logSheetFullHeight(when:)``). Nil in a sheet that is not fitted.
    @Entry var logSheetFitExpanded: Binding<Bool>? = nil
}

extension View {
    /// Marks the content inside a sheet's `ScrollView` as what the sheet's height should fit:
    ///
    /// ```swift
    /// ScrollView {
    ///     VStack { … }
    ///         .padding(20)
    ///         .logSheetFitHeight()
    /// }
    /// ```
    ///
    /// Put it after the content's padding, so the padding counts. It only measures: the presenter turns
    /// the fitting on (`fernletSheetChrome(anchor:detents:fitsContent:)`), and where it has not, this
    /// does nothing.
    func logSheetFitHeight() -> some View {
        modifier(LogSheetFitHeightModifier())
    }

    /// Sends a fitted sheet to full height when `condition` becomes true: for a sheet that pushes pages
    /// (Log meal's scanner, search and import), which would otherwise show in a sheet fitted to the page
    /// under them.
    ///
    /// ```swift
    /// NavigationStack(path: $path) { … }
    ///     .logSheetFullHeight(when: !path.isEmpty)
    /// ```
    ///
    /// The sheet stays at full height afterwards until the person pulls it down, as after the keyboard.
    /// In a sheet that is not fitted it does nothing.
    func logSheetFullHeight(when condition: Bool) -> some View {
        modifier(LogSheetFullHeightModifier(condition: condition))
    }

    /// The presenter's half of a sheet as tall as its content: with `isOn`, the sheet offers the height
    /// its content reports (``logSheetFitHeight()``) and full height, and goes to full height when the
    /// keyboard comes up. Apply it outside `fernletSheet()`, whose own full-height detent it replaces
    /// (the outer presentation modifier wins).
    func logSheetFitsContent(_ isOn: Bool) -> some View {
        modifier(LogSheetFitPresentation(isOn: isOn))
    }
}

/// Implements ``SwiftUICore/View/logSheetFitHeight()``: reports the content's height and its scroll view's
/// visible height, both read in one pass so they always belong together.
private struct LogSheetFitHeightModifier: ViewModifier {
    @Environment(\.logSheetFitMeasure) private var measure

    func body(content: Content) -> some View {
        content.onGeometryChange(for: Optional<LogSheetFitMeasure>.self) { proxy in
            LogSheetFit.measure(content: proxy.size.height, viewport: proxy.bounds(of: .scrollView)?.height)
        } action: { newValue in
            measure?.wrappedValue = newValue
        }
    }
}

/// Implements ``SwiftUICore/View/logSheetFullHeight(when:)``.
private struct LogSheetFullHeightModifier: ViewModifier {
    let condition: Bool
    @Environment(\.logSheetFitExpanded) private var isExpanded

    func body(content: Content) -> some View {
        content.onChange(of: condition, initial: true) { _, holds in
            guard holds else { return }
            isExpanded?.wrappedValue = true
        }
    }
}

/// Implements ``SwiftUICore/View/logSheetFitsContent(_:)``: nothing when off, so a sheet that is not
/// fitted keeps the one full-height detent `fernletSheet()` gives it.
private struct LogSheetFitPresentation: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.modifier(LogSheetFitDetents())
        } else {
            content
        }
    }
}

/// The fitted sheet's detents and the state behind them.
private struct LogSheetFitDetents: ViewModifier {
    /// What the scroll content last reported.
    @State private var measure: LogSheetFitMeasure?
    /// The whole sheet's height inside its safe area, as last laid out.
    @State private var sheetHeight: CGFloat?
    /// The height the sheet is fitted to: the first one read, then each later one that held
    /// (``LogSheetFit/settleMilliseconds``).
    @State private var fitHeight: CGFloat?
    /// Whether the sheet rests at full height: the person pulled it up, or the keyboard came up.
    @State private var isExpanded = false
    /// Whether the sheet has been at an accessibility text size since it opened. It is full height there, and stays
    /// so if the text is made smaller while it is open: it never shrinks under the person's hands.
    @State private var staysFullHeight = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        let candidate = LogSheetFit.height(measure: measure, sheetHeight: sheetHeight)
        let plan = LogSheetFit.plan(fitHeight: fitHeight, isExpanded: isExpanded,
                                    isAccessibilitySize: dynamicTypeSize.isAccessibilitySize || staysFullHeight,
                                    fullHeight: Self.fullHeight)
        content
            .environment(\.logSheetFitMeasure, $measure)
            .environment(\.logSheetFitExpanded, $isExpanded)
            .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { sheetHeight = $0 }
            // The first height is taken at once, so the sheet opens at it; a later one has to hold.
            .onChange(of: candidate, initial: true) { _, newValue in
                if fitHeight == nil { fitHeight = newValue }
            }
            .task(id: candidate) { await settle(on: candidate) }
            .onChange(of: dynamicTypeSize.isAccessibilitySize, initial: true) { _, isAccessibilitySize in
                if isAccessibilitySize { staysFullHeight = true }
            }
            // A field must never sit under the keyboard in a short sheet: full height, as today.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                isExpanded = true
            }
            .presentationDetents(plan.detents, selection: Binding(
                get: { plan.selection },
                set: { isExpanded = $0 == .large }
            ))
    }

    /// What a full-height sheet has inside its safe area: the window's height inside its own. Nil with no window yet.
    private static var fullHeight: CGFloat? {
        UIApplication.shared.connectedScenes.lazy
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaLayoutGuide.layoutFrame.height }
            .first
    }

    /// Fits the sheet to `candidate` once it has held for the settle time. A newer height cancels this
    /// wait (the task is keyed on the height), so only a height that stayed is taken.
    private func settle(on candidate: CGFloat?) async {
        guard let candidate, candidate != fitHeight else { return }
        do {
            try await Task.sleep(for: .milliseconds(LogSheetFit.settleMilliseconds))
        } catch {
            return
        }
        fitHeight = candidate
    }
}
