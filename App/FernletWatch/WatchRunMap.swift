import SwiftUI

/// The map during a workout outdoors (picks B, E and G): Back to start and ≡ on the right edge, and under the clock the
/// distance so far, or how the way back goes. The keeper gives the taps on the wrist and has VoiceOver say them.
struct WatchRunMap: View {
    let run: GuidedWorkoutRunState
    /// Whether this is the page turned to.
    let isInFront: Bool
    @Environment(WatchRunKeeper.self) private var keeper
    @State private var zoom = WatchMapZoom.near
    @State private var showsOptions = false

    var body: some View {
        WatchMapPage(zoom: $zoom, run: run, isInFront: isInFront, isCovered: showsOptions) {
            WatchMapTopPlate()
        } bottom: {
            EmptyView()
        } right: {
            WatchMapButton(symbol: "arrow.uturn.backward", name: keeper.isGoingBack ? WatchWords.stopGoingBack : WatchWords.backToStart,
                           isLit: keeper.isGoingBack, isOff: !keeper.isGoingBack && !keeper.canGoBack) {
                if keeper.isGoingBack { keeper.stopGoingBack() } else { keeper.goBack() }
            }
            .accessibilityIdentifier("watch.map.back")
            WatchMapButton(symbol: "line.3.horizontal", name: WatchWords.mapOptions) { showsOptions = true }
                .accessibilityIdentifier("watch.map.options")
        }
        .sheet(isPresented: $showsOptions) { WatchMapOptions(run: run) { showsOptions = false } }
    }
}

/// "2.4 km", or while going back "1.8 km back", "Off your line" or "Back at the start" in gold.
struct WatchMapTopPlate: View {
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.locale) private var locale

    var body: some View {
        let imperial = keeper.carrier.usesImperial
        if let back = keeper.wayBack {
            WatchPlate(isGold: true) { Text(WatchWords.wayBack(back.plate, imperial: imperial, locale: locale)).lineLimit(1) }
        } else {
            WatchPlate {
                Text(verbatim: keeper.metres.map { OutdoorDistance.text(metres: $0, imperial: imperial, locale: locale) }
                     ?? OutdoorDistance.finding(imperial: imperial))
                    .lineLimit(1)
            }
            // The map says it with where the person is.
            .accessibilityHidden(true)
        }
    }
}

/// ≡ (pick E): Pause or Resume, Back to start or Stop going back, and End workout with its question, all on one page.
struct WatchMapOptions: View {
    let run: GuidedWorkoutRunState
    let close: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper
    @State private var isEnding = false

    var body: some View {
        NavigationStack {
            WatchPage {
                if run.isPaused {
                    Button("Resume") { change { $0.resume(now: Date()) } }.accessibilityIdentifier("watch.mapOptions.resume")
                } else {
                    Button("Pause") { change { $0.pause(now: Date()) } }.accessibilityIdentifier("watch.mapOptions.pause")
                }
                Button(action: turn) { Text(keeper.isGoingBack ? WatchWords.stopGoingBack : WatchWords.backToStart) }
                    .disabled(!keeper.isGoingBack && !keeper.canGoBack)
                    .accessibilityIdentifier("watch.mapOptions.back")
                Button { isEnding = true } label: { Text("End workout", comment: "Apple Watch workout: the button that opens the question before ending early.") }
                    .buttonStyle(WatchButtonStyle(kind: .ending, fills: true))
                    .accessibilityIdentifier("watch.mapOptions.end")
            } buttons: {
                EmptyView()
            }
            .buttonStyle(WatchButtonStyle(fills: true))
            .lineLimit(1)
            .modifier(WatchTitle(title: Text(verbatim: run.title), isOpened: true))
        }
        .sheet(isPresented: $isEnding) {
            WatchQuestionView(question: .end, title: run.title) {
                isEnding = false
                change { $0.end(now: Date()) }
            }
        }
    }

    private func turn() {
        if keeper.isGoingBack { keeper.stopGoingBack() } else { keeper.goBack() }
        close()
    }

    private func change(_ change: (inout GuidedWorkoutRunState) -> Void) {
        keeper.tap(change)
        close()
    }
}
