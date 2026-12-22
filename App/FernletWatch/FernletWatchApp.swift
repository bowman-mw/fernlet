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

/// The workout under way or just finished, else the first page.
struct WatchRootView: View {
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.scenePhase) private var scenePhase
    /// The pages Start opened before a workout outdoors (watch plan step 10). Gone once a run starts.
    @State private var outdoorSteps: [WatchOutdoorStep] = []

    var body: some View {
        NavigationStack(path: $outdoorSteps) {
            Group {
                if let run = keeper.carrier.run {
                    if run.isDone { WatchFinishView(run: run) } else { WatchRunView(run: run) }
                } else if keeper.carrier.continuedOnPhone {
                    WatchContinuedView(title: keeper.carrier.continuedTitle)
                } else if keeper.carrier.needsUpdate {
                    WatchUpdateView()
                } else {
                    WatchHomeView { outdoorSteps = [.question] }
                }
            }
            .navigationDestination(for: WatchOutdoorStep.self) { step in outdoorPage(step) }
        }
        .onChange(of: keeper.carrier.run?.sessionID) { outdoorSteps = [] }
        .onChange(of: keeper.carrier.canStart) { if !keeper.carrier.canStart { outdoorSteps = [] } }
        .sheet(isPresented: isAsking) {
            if let run = keeper.carrier.run, let lift = run.exercises.first(where: { $0.id == keeper.liftAsked }) {
                WatchLiftFeelView(name: lift.displayedName, title: run.title)
            }
        }
        .sensoryFeedback(trigger: keeper.cue) { _, cue in cue.playedHere ? nil : cue.feedback }
        .onChange(of: scenePhase, initial: true) { _, phase in
            keeper.sceneChanged(isActive: phase == .active)
            if phase == .background { keeper.sceneLeft() }
        }
        // Only once Fernlet is on screen: watchOS also builds the scene in the background, where it asks nothing.
        .task(id: scenePhase) { if scenePhase == .active { await keeper.askLocationAtOpening() } }
    }

    /// A page Start opened, for the plan on offer.
    @ViewBuilder private func outdoorPage(_ step: WatchOutdoorStep) -> some View {
        let title = keeper.carrier.plan?.title ?? ""
        switch step {
        case .question: WatchOutdoorQuestionView(title: title) { outdoorSteps.append($0) }
        case .locationOff(let isApproximate): WatchLocationOffView(title: title, isApproximate: isApproximate)
        }
    }

    private var isAsking: Binding<Bool> {
        Binding { keeper.liftAsked != nil } set: { if !$0 { keeper.answerLift(nil) } }
    }
}

/// The first page: today's workout, ready to start, or what to do to get one.
struct WatchHomeView: View {
    /// Opens "Going outside?", for a plan the iPhone would ask about (watch plan step 10).
    let askGoingOutside: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper
    /// Finished workouts on the watch before the page says so.
    private static let nearlyFull = 3

    var body: some View {
        let carrier = keeper.carrier
        // Full by size too (1 MB, step 9's pick G), which can come before the count.
        let isNearlyFull = carrier.waiting.count >= Self.nearlyFull || carrier.isFull
        WatchPage {
            if isNearlyFull { waiting(carrier.waiting.count, isFull: carrier.isFull) }
            if let plan = carrier.plan {
                Button {
                    if keeper.asksGoingOutside { askGoingOutside() } else if !keeper.start() { return }
                } label: {
                    WatchRow(name: plan.title, end: Text("Start"), isOn: carrier.canStart)
                }
                .buttonStyle(.plain)
                .disabled(!carrier.canStart)
                .handGestureShortcut(.primaryAction)
                .accessibilityIdentifier("watch.home.start")
            } else if !isNearlyFull {
                Text("No workout ready", comment: "Apple Watch, first page: there is no workout to start.").watchHeading()
                Text("Approve today’s workout on your iPhone, and it shows up here.", comment: "Apple Watch, first page: under 'No workout ready'.").watchLine()
            }
        } buttons: {
            if isNearlyFull {
                Text("Nothing is deleted", comment: "Apple Watch: under 'Reconnect your iPhone soon'. The waiting workouts stay on the watch.").watchLine()
            }
        }
        .modifier(WatchTitle(title: Text("Fernlet"), color: isNearlyFull ? WatchLook.gold : WatchLook.moss))
    }

    @ViewBuilder private func waiting(_ count: Int, isFull: Bool) -> some View {
        let room = isFull ? 0 : WatchRunCarrier.maxWaiting - count
        Text("Reconnect your iPhone soon", comment: "Apple Watch, first page: finished workouts are waiting for the iPhone and space is running short.").watchHeading()
        Text("\(count) workouts are waiting on this watch.", comment: "Apple Watch, first page: finished workouts the iPhone has not taken in yet.").watchLine()
        if room > 0 {
            Text("There’s room for \(room) more.", comment: "Apple Watch, first page: how many more finished workouts the watch can hold.").watchLine()
        }
    }
}

/// The run was picked up on the iPhone.
struct WatchContinuedView: View {
    let title: String
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        WatchPage {
            Text("Continued on iPhone", comment: "Apple Watch: the workout was picked up on the iPhone.").watchHeading()
            Text("You picked it up on your iPhone, so what this watch recorded after that isn’t used.", comment: "Apple Watch: under 'Continued on iPhone'.").watchLine()
        } buttons: {
            Button("OK", action: keeper.close).buttonStyle(WatchButtonStyle())
        }
        .modifier(WatchTitle(title: Text(verbatim: title), color: WatchLook.dim))
    }
}

/// The iPhone's Fernlet is newer than this one can read.
struct WatchUpdateView: View {
    var body: some View {
        WatchPage {
            Text("Update Fernlet", comment: "Apple Watch: the iPhone's Fernlet is newer than the watch's.").watchHeading()
            Text("Your iPhone has a newer version. Update Fernlet on this watch to go on.", comment: "Apple Watch: under 'Update Fernlet'.").watchLine()
        } buttons: {
            EmptyView()
        }
        .modifier(WatchTitle(title: Text("Fernlet"), color: WatchLook.gold))
    }
}
