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
            .background { DuoLayoutProbe(layout: $layout) }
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
            let found = context.hinge != nil
            if hasHinge != found { hasHinge = found }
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
