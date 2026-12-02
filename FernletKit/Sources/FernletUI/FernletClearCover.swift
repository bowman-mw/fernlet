//
//  FernletClearCover.swift
//  FernletUI
//
//  How the paper menu and the framed prompt get above everything on screen (Game feel item 2): a
//  full-screen cover with a clear background, raised and lowered with no slide. A cover is presented
//  over whatever is on screen (a panel, a sheet, a focused flow), is modal to VoiceOver by itself, and
//  inherits the presenting view's environment, so the framed look and the pixel icons reach it.
//

import SwiftUI

/// Closes a clear cover, then runs `then` once the cover is really gone.
///
/// A row or button that opens something else (a sheet, the camera, another prompt) must wait for
/// the cover to leave first: two presentations cannot start in the same instant.
public struct FernletCoverClose {
    let run: (_ then: (() -> Void)?) -> Void

    /// Closes the cover and, after it has left the screen, runs `then`.
    public func callAsFunction(then: (() -> Void)? = nil) {
        run(then)
    }
}

/// What a cover's own row or button asked to run once the cover has left. A reference, so writing
/// it redraws nothing.
final class FernletCoverAfterwards {
    var action: (() -> Void)?
}

/// Presents `cover` over everything while `isPresented` is true: clear behind it, no slide in or out.
/// The cover's content draws its own backdrop and its own appearing motion.
struct FernletClearCover<Cover: View>: ViewModifier {
    @Binding var isPresented: Bool
    @ViewBuilder let cover: (FernletCoverClose) -> Cover
    /// What the cover is really doing; follows `isPresented` inside a transaction with no animation.
    @State private var isShown = false
    @State private var afterwards = FernletCoverAfterwards()

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $isShown, onDismiss: finish) {
                cover(FernletCoverClose { then in
                    afterwards.action = then
                    isPresented = false
                })
                .presentationBackground(.clear)
            }
            .onChange(of: isPresented, initial: true) { _, wanted in show(wanted) }
            .onChange(of: isShown) { _, shown in
                // The system took the cover down itself (the escape gesture): tell the owner.
                if !shown, isPresented { isPresented = false }
            }
    }

    /// Raises or lowers the cover without the system's slide.
    private func show(_ wanted: Bool) {
        guard isShown != wanted else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { isShown = wanted }
    }

    /// The cover has left: run what its row or button asked for.
    private func finish() {
        let action = afterwards.action
        afterwards.action = nil
        action?()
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
