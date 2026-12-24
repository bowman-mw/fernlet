import SwiftUI

/// Fernlet on Apple Watch (watch plan step 8): it runs a workout the iPhone planned, and the iPhone saves it.
///
/// The target links one package product, `WatchReady` (the portable value types), and compiles the guided run's
/// shared files, so both devices walk a workout by the same rules. It stores nothing in Apple Health and has no
/// network code of its own; `WatchBoundaryTests` holds both.
@main
struct FernletWatchApp: App {
    /// Made with the app, so a plan the iPhone sent while it was closed is taken in at once. What changes in it redraws the
    /// faces and cards (step 11).
    @State private var keeper = WatchPieceReloads.followedKeeper()
    /// Whether Apple's street map can load.
    @State private var connection = WatchConnection()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(keeper)
                .environment(connection)
        }
        // A list for the faces and cards, or the word that a bottle was counted, with Fernlet off screen (step 11).
        .backgroundTask(.watchConnectivity) { await keeper.takeWhatCame() }
    }
}

/// The workout under way or just finished, else the first page.
struct WatchRootView: View {
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.scenePhase) private var scenePhase
    /// The page turned to outside a workout, and what is opened over it: the pages Start opens before a workout outdoors
    /// (watch plan step 10) and Today's own (step 11). Gone once a run starts.
    @State private var route = WatchHomeRoute()
    /// The page a face's piece, a card or a control asked for (step 11), taken in outside a workout only, and gone once
    /// ``route`` has it.
    @State private var page: WatchDoor?
    private let doorway = WatchDoorway.shared

    var body: some View {
        NavigationStack(path: $route.path) {
            Group {
                if let run = keeper.carrier.run {
                    if run.isDone { WatchFinishView(run: run) } else { WatchRunView(run: run) }
                } else if keeper.carrier.continuedOnPhone {
                    WatchContinuedView(title: keeper.carrier.continuedTitle)
                } else if keeper.carrier.needsUpdate {
                    WatchUpdateView()
                } else {
                    WatchHomePages(route: $route)
                }
            }
            .navigationDestination(for: WatchHomeRoute.Step.self) { step in opened(step) }
        }
        .onChange(of: keeper.carrier.run?.sessionID) { route.runChanged() }
        .onChange(of: keeper.carrier.canStart) { if !keeper.carrier.canStart { route.cannotStart() } }
        .sheet(isPresented: isAsking) {
            if let run = keeper.carrier.run, let lift = run.exercises.first(where: { $0.id == keeper.liftAsked }) {
                WatchLiftFeelView(name: lift.displayedName, title: run.title, nextRep: GuidedWorkoutRunState.nextRep(of: lift),
                                  rest: run.isBetweenLifts && !run.isPaused ? run.restWindow : nil)
                    // A superset's next lift is a question of its own.
                    .id(lift.id)
            }
        }
        .sensoryFeedback(trigger: keeper.cue) { _, cue in cue.playedHere ? nil : cue.feedback }
        .onChange(of: scenePhase, initial: true) { _, phase in
            keeper.sceneChanged(isActive: phase == .active)
            if phase == .background { keeper.sceneLeft() }
        }
        .onOpenURL { url in if let door = WatchDoor(url) { doorway.ask(for: door) } }
        .onChange(of: doorway.asked, initial: true) {
            if doorway.asked != nil { page = doorway.answer(duringWorkout: keeper.carrier.run != nil) }
        }
        .onChange(of: page, initial: true) {
            guard let door = page else { return }
            route.open(door)
            page = nil
        }
        // Only once Fernlet is on screen: watchOS also builds the scene in the background, where it asks nothing.
        .task(id: scenePhase) { if scenePhase == .active { await keeper.askLocationAtOpening() } }
    }

    /// A page opened over the first two.
    @ViewBuilder private func opened(_ step: WatchHomeRoute.Step) -> some View {
        switch step {
        case .outdoor(let step): outdoorPage(step)
        case .today(.water): WatchWaterPage(close: close)
        case .today(.feeling): WatchFeelingPage(close: close)
        case .today(.breathe): WatchSlowBreathingPage(close: close)
        case .today(.grounding): WatchGroundingPage(close: close)
        }
    }

    private func close() { route.path = [] }

    /// A page Start opened, for the plan on offer.
    @ViewBuilder private func outdoorPage(_ step: WatchOutdoorStep) -> some View {
        let title = keeper.carrier.plan?.title ?? ""
        switch step {
        case .question: WatchOutdoorQuestionView(title: title) { route.path.append(.outdoor($0)) }
        case .locationOff(let isApproximate): WatchLocationOffView(title: title, isApproximate: isApproximate)
        }
    }

    private var isAsking: Binding<Bool> {
        Binding { keeper.liftAsked != nil } set: { if !$0 { keeper.answerLift(nil) } }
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
