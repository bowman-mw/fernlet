import SwiftUI

/// Fernlet on Apple Watch (watch plan step 8): it runs a workout the iPhone planned, and the iPhone saves it.
///
/// The target links one package product, `WatchReady` (the portable value types), and compiles the guided run's
/// shared files, so both devices walk a workout by the same rules. It stores nothing in Apple Health and has no
/// network code of its own; `WatchBoundaryTests` holds both.
@main
struct FernletWatchApp: App {
    /// Made with the app, so a plan the iPhone sent while it was closed is taken in at once.
    @State private var keeper = WatchRunKeeper()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(keeper)
        }
    }
}

/// The app's first screen: its name, until the home list is built.
struct WatchRootView: View {
    var body: some View {
        NavigationStack {
            Text(verbatim: "Fernlet")
                .font(.headline)
        }
    }
}
