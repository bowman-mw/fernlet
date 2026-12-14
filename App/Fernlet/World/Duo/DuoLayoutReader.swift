import FernletUI
import SwiftUI

/// Publishes ``DuoLayout`` to everything inside it, from what iOS reports about the window, the fold and the hinge.
///
/// The content keeps one identity through every fold and unfold: only an environment value changes, so no page, text,
/// workout or timer is rebuilt. The reading happens in a clear background view. On an ordinary iPhone, or before
/// iOS 27.1, the value never changes from ``DuoLayout/phone``.
struct DuoLayoutReader: ViewModifier {
    @State private var layout = DuoLayout.phone

    func body(content: Content) -> some View {
        content
            .environment(\.duoLayout, layout)
            .environment(\.fernletFold, layout.fold)
            .background { DuoLayoutProbe(layout: $layout) }
            .task(id: layout.screen) { if !layout.isPhone { await DuoFocusKeeper.showFocusedField() } }
    }
}

/// Scrolls the field being typed in back into view after an iPhone Duo folds or unfolds. The keyboard stays up through a
/// fold, so iOS sees no reason to do it, and the new screen's shorter page can leave the words being typed out of sight.
@MainActor
enum DuoFocusKeeper {
    /// Long enough for the new screen's layout and the keyboard to settle.
    private static let settling: Duration = .milliseconds(700)

    static func showFocusedField() async {
        do { try await Task.sleep(for: settling) } catch { return }
        guard let field = focusedView() else { return }
        var parent = field.superview
        // Every scroll view the field is in, innermost first; a page is never this deep in views.
        for _ in 0..<200 {
            guard let view = parent else { return }
            if let scroll = view as? UIScrollView, scroll.isScrollEnabled {
                scroll.scrollRectToVisible(field.convert(field.bounds, to: scroll).insetBy(dx: 0, dy: -12), animated: true)
            }
            parent = view.superview
        }
    }

    /// The view with the keyboard, asked through the responder chain.
    private static func focusedView() -> UIView? {
        DuoFocusFinder.found = nil
        UIApplication.shared.sendAction(#selector(UIResponder.duoNoteFocus), to: nil, from: nil, for: nil)
        return DuoFocusFinder.found
    }
}

/// Where ``UIKit/UIResponder/duoNoteFocus()`` leaves what it found.
@MainActor
private enum DuoFocusFinder {
    static weak var found: UIView?
}

private extension UIResponder {
    /// Sent to no one in particular, so the first responder hears it.
    @objc func duoNoteFocus() {
        DuoFocusFinder.found = self as? UIView
    }
}

extension DuoLayout {
    /// The same answer for FernletUI's shared pieces, which cannot see this type.
    var fold: FernletFold {
        isPhone ? .none : FernletFold(foldX: foldX, isOuter: isOuter, stripHeight: Self.plateHeight, clockWidth: clockWidth)
    }
}

/// The clear view that reads the window. Takes no touches and is no element.
private struct DuoLayoutProbe: View {
    @Binding var layout: DuoLayout

    var body: some View {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            DuoHingeProbe(layout: $layout)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        #endif
    }
}

#if compiler(>=6.4)
/// Reads the fold's reserved region, active or not, and whether there is a hinge at all.
@available(iOS 27.1, *)
private struct DuoHingeProbe: View {
    @Binding var layout: DuoLayout
    @State private var hasHinge = false

    var body: some View {
        GeometryReader { proxy in
            let read = reading(proxy)
            Color.clear
                .onChange(of: read, initial: true) { _, new in
                    if layout != new { layout = new }
                }
        }
        .ignoresSafeArea(.keyboard)
        .onHingeChange { _, context in
            // Kept once seen: in the background iOS stops reporting the hinge, and the app switcher's picture (and the
            // moment of coming back) would fall to the iPhone layout.
            if !hasHinge, context.hinge != nil { hasHinge = true }
        }
    }

    /// The layout for this pass. The region comes in the safe area's coordinates; the rules use the whole window's.
    private func reading(_ proxy: GeometryProxy) -> DuoLayout {
        let safe = proxy.safeAreaInsets
        let size = CGSize(width: proxy.size.width + safe.leading + safe.trailing,
                          height: proxy.size.height + safe.top + safe.bottom)
        let fold = proxy.reservedRegions(kind: .division, options: .includeInactive).first?.frame
        return DuoLayout.make(size: size, fold: fold?.offsetBy(dx: safe.leading, dy: safe.top), hasHinge: hasHinge)
    }
}
#endif
