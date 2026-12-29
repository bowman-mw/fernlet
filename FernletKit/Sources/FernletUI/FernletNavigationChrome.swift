//
//  FernletNavigationChrome.swift
//  FernletUI
//
//  The platform navigation seam: what a page that draws its own title and Back asks of the system's
//  navigation bar. On the Mac there is no such bar and no edge swipe: a pushed page's Back sits in the
//  window's toolbar, so that is what a page with its own Back hides.
//

import SwiftUI

#if os(iOS)
import UIKit

extension View {
    /// Hides the system navigation bar of a page that draws its own title and Back.
    func fernletHidesNavigationBar() -> some View {
        toolbar(.hidden, for: .navigationBar)
    }

    /// Draws the navigation title in the bar, never large above the page.
    func fernletInlineNavigationTitle() -> some View {
        navigationBarTitleDisplayMode(.inline)
    }
}

public extension View {
    /// Keeps the edge swipe going back on a page that hides its navigation bar and draws its own Back:
    /// a page pushed inside a sheet's own stack (Log meal › Scan a food, Log workout › an exercise's
    /// sets), where no plate manages the stack. UIKit refuses its interactive pop while the bar is
    /// hidden; this installs the shared delegate that allows it whenever there is a page to go back to.
    /// Plate pages (``fernletPushedPage(_:)``) already have it.
    func fernletEdgeSwipeBack() -> some View {
        background { FernletEdgeSwipeBackInstaller().frame(width: 0, height: 0).accessibilityHidden(true) }
    }
}

/// Keeps the edge swipe going back on a page whose navigation bar is hidden. UIKit refuses its
/// interactive pop whenever the bar is hidden, so a pushed page that hands its bar to the plate would
/// lose the swipe; this one shared delegate allows it whenever there is a page to go back to and no
/// transition is already running (the two conditions UIKit's own delegate checks).
final class FernletEdgeSwipeBack: NSObject, UIGestureRecognizerDelegate {
    /// The one delegate every plate-managed stack shares; it lives for the whole run.
    static let shared = FernletEdgeSwipeBack()

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let navigation = gestureRecognizer.view?.next as? UINavigationController else { return false }
        return navigation.viewControllers.count > 1 && navigation.transitionCoordinator == nil
    }
}

/// Installs ``FernletEdgeSwipeBack`` on the navigation controller of the page it sits in, each time the
/// page appears.
struct FernletEdgeSwipeBackInstaller: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> InstallerController {
        InstallerController()
    }

    func updateUIViewController(_ controller: InstallerController, context: Context) {}

    /// An empty child of the page's hosting controller, there to reach its navigation controller.
    final class InstallerController: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let recognizer = navigationController?.interactivePopGestureRecognizer else { return }
            recognizer.delegate = FernletEdgeSwipeBack.shared
            recognizer.isEnabled = true
        }
    }
}
#else
extension View {
    /// Hides the system's Back on a page that draws its own; the window's toolbar stays, since it is the
    /// window's and not the page's.
    func fernletHidesNavigationBar() -> some View {
        navigationBarBackButtonHidden(true)
    }

    /// Does nothing on the Mac, whose window titles are always inline.
    func fernletInlineNavigationTitle() -> some View { self }
}

public extension View {
    /// Does nothing on the Mac, which has no edge swipe to keep.
    func fernletEdgeSwipeBack() -> some View { self }
}
#endif
