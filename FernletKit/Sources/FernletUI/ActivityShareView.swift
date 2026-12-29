//
//  ActivityShareView.swift
//  FernletUI
//
//  The single system-share-sheet wrapper. It used to exist as two private copies in the app target
//  (Privacy & Data's data export, which had the completion hook, and the proximity connection-log
//  export, which didn't); hoisting it here gave the trainer/nutritionist summary — the third share
//  surface, previously a `ShareLink` with no completion callback at all — the same cleanup seam.
//
//  iOS only, the whole file: the Mac has no `UIActivityViewController`. A Mac host shares a file with
//  `ShareLink` or saves it with `fileExporter`.
//

#if os(iOS)
import SwiftUI
import UIKit

/// Presents the system share sheet (`UIActivityViewController`) for an already-written file.
///
/// SwiftUI's `ShareLink` is deliberately not used by this app's export surfaces: it has no completion
/// callback, and the files Fernlet shares are *plaintext* exports of the user's decrypted data written
/// into tmp/. ``onFinish`` is that missing seam — `completionWithItemsHandler` fires on BOTH the shared
/// and cancelled paths, and only after the chosen activity has finished reading the item, so deleting
/// the file there can't strand a half-shared export or race a still-in-flight copy. Callers sharing
/// nothing sensitive can leave `onFinish` at its no-op default.
///
/// Present it through `.sheet(item:)` with an `Identifiable` payload carrying the file URL, so
/// re-sharing the same file re-presents. Main-actor-bound, like every `UIViewControllerRepresentable`.
public struct ActivityShareView: UIViewControllerRepresentable {
    /// The activity items handed to `UIActivityViewController` — in practice a single file URL.
    public let items: [Any]
    /// Cleanup seam run once the sheet completes or is cancelled, after the activity has read `items`.
    public var onFinish: () -> Void
    /// Told, just before ``onFinish``, whether the person went through with an activity (`false` = cancelled),
    /// for a screen that says "shared" afterwards.
    public var onOutcome: (Bool) -> Void

    /// - Parameters:
    ///   - items: Activity items to share; Fernlet's callers all pass exactly one file URL. Must not
    ///     be empty — an empty sheet presents and immediately fires ``onFinish``, so a cleanup seam
    ///     would delete a plaintext export the user never received.
    ///   - onFinish: Runs on completion or cancellation. Defaults to a no-op for non-sensitive shares.
    ///   - onOutcome: Runs just before `onFinish` with whether an activity completed. Defaults to a no-op.
    public init(items: [Any], onFinish: @escaping () -> Void = {}, onOutcome: @escaping (Bool) -> Void = { _ in }) {
        // R5: a side-effect-free entry assertion (a pure `isEmpty` read), matching HeaderActionButton.
        // Release still degrades to an empty sheet rather than trapping.
        assert(items.isEmpty == false, "share sheet needs at least one item")
        self.items = items
        self.onFinish = onFinish
        self.onOutcome = onOutcome
    }

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in
            onOutcome(completed)
            onFinish()
        }
        return controller
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif
