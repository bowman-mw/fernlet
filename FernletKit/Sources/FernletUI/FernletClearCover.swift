//
//  FernletClearCover.swift
//  FernletUI
//
//  How the paper menu and the framed prompt get above everything on screen (Game feel item 2): a
//  full-screen cover with a clear background, raised and lowered with no slide. A cover is presented
//  over whatever is on screen (a panel, a sheet, a focused flow), is modal to VoiceOver by itself, and
//  inherits the presenting view's environment, so the framed look and the pixel icons reach it.
//
//  The Mac has no full-screen cover, only sheets that hang inside the window, so nothing can be laid over
//  the whole window at a button's place. There the paper menu and the framed prompt stand aside for the
//  system's own menu and alert (``FernletClearCoverSupport``).
//

import SwiftUI

/// Lowers a clear cover, then runs `then` once the cover is really gone, then tells the owner.
///
/// The order is a system alert's, on purpose. The answer's action runs while the owner's
/// `isPresented` is still true, so state the owner clears when the flag goes false (a pending item
/// held by the binding's setter) is still there for the action to read. And it runs after the cover
/// has left the screen, so an answer that opens something else (a sheet, the camera, another
/// prompt) never starts a second presentation in the same instant.
public struct FernletCoverClose {
    let run: (_ then: (() -> Void)?) -> Void

    /// Lowers the cover and, after it has left the screen, runs `then`; the owner's flag goes false last.
    public func callAsFunction(then: (() -> Void)? = nil) {
        run(then)
    }
}

/// What a cover's own row or button asked to run once the cover has left. A reference, so writing
/// it redraws nothing.
final class FernletCoverAfterwards {
    var action: (() -> Void)?
}

/// Whether this platform can lay a clear cover over everything. The paper menu, the held view's menu and
/// the framed prompt ask it, with the framed look, before they choose their own drawing over the system's.
nonisolated enum FernletClearCoverSupport {
    #if os(iOS)
    static let isAvailable = true
    #else
    static let isAvailable = false
    #endif
}

/// Presents `cover` over everything while `isPresented` is true: clear behind it, no slide in or out.
/// The cover's content draws its own backdrop and its own appearing motion.
struct FernletClearCover<Cover: View>: ViewModifier {
    @Binding var isPresented: Bool
    @ViewBuilder let cover: (FernletCoverClose) -> Cover
    /// What the cover is really doing: raised when `isPresented` turns true, lowered by a row or
    /// button of its own (or by `isPresented` turning false), always inside a transaction with no animation.
    @State private var isShown = false
    @State private var afterwards = FernletCoverAfterwards()

    func body(content: Content) -> some View {
        content
            .fernletFullScreenCover(isPresented: $isShown, onDismiss: finish) {
                cover(FernletCoverClose { then in
                    afterwards.action = then
                    show(false)
                })
                .presentationBackground(.clear)
            }
            .onChange(of: isPresented, initial: true) { _, wanted in show(wanted) }
    }

    /// Raises or lowers the cover without the system's slide.
    private func show(_ wanted: Bool) {
        guard isShown != wanted else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { isShown = wanted }
    }

    /// The cover has left: run what its row or button asked for, then tell the owner it is down.
    private func finish() {
        let action = afterwards.action
        afterwards.action = nil
        action?()
        if isPresented { isPresented = false }
        // The owner may still want a prompt up (a second notice queued behind the first, a flag only
        // the owner can lower): follow its flag once the answer has settled, as a system alert does.
        Task { @MainActor in
            if isPresented { show(true) }
        }
    }
}

private extension View {
    #if os(iOS)
    /// The system's full-screen cover.
    func fernletFullScreenCover<Cover: View>(
        isPresented: Binding<Bool>, onDismiss: @escaping () -> Void, @ViewBuilder content: @escaping () -> Cover
    ) -> some View {
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss, content: content)
    }
    #else
    /// A sheet, the Mac's nearest: only reached if a caller skips ``FernletClearCoverSupport``.
    func fernletFullScreenCover<Cover: View>(
        isPresented: Binding<Bool>, onDismiss: @escaping () -> Void, @ViewBuilder content: @escaping () -> Cover
    ) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss, content: content)
    }
    #endif
}

extension View {
    /// Sets an automation identifier only when there is one, so a row or a button with none is still
    /// found by its words (as a system menu row or alert button is).
    @ViewBuilder
    func fernletIdentifier(_ identifier: String?) -> some View {
        if let identifier {
            accessibilityIdentifier(identifier)
        } else {
            self
        }
    }
}

/// Fits its one child between its ideal height and a ceiling: a short list keeps its own height, a
/// long one stops at the ceiling and scrolls inside. A layout rather than `ViewThatFits`, so the
/// child keeps one identity whichever way it fits.
struct FernletCappedHeight: Layout {
    /// The most height the child may take; nil takes what is offered.
    var ceiling: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let ideal = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        let limit = min(ceiling ?? .infinity, proposal.height ?? .infinity)
        return CGSize(width: ideal.width, height: min(ideal.height, limit))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
