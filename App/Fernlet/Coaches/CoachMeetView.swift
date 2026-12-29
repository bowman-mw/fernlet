import FernletCoachPairing
import FernletLook
import FernletUI
import ProximityKit
import SwiftUI

/// Meeting a coach near by, over the whole screen: the wooden plate, and the page ``CoachMeeting`` is on.
///
/// It makes the meeting as it opens and ends it as it closes. It closes itself when the meeting is stopped, by a
/// decoy or a wipe, and where there must be none.
struct CoachMeetView: View {
    let store: FernletStore
    /// Makes the meeting; a test scene brings its own radio.
    var make: @MainActor (FernletStore) -> CoachMeeting? = { CoachMeeting.make(store: $0) }
    /// Whether the camera may run; nil keeps its frame empty.
    var readiness: () async -> HouseholdCameraReadiness? = { await HouseholdCodeCamera.readiness() }
    /// "See your coaches": called just before ``onClose``, for whoever can show them.
    var onSeeCoaches: (() -> Void)?
    /// "See the copy", with the coach's own id and the copy's: called just before ``onClose``, for whoever can show it. Without it there is no such button.
    var onSeeCopy: ((UUID, UUID) -> Void)?
    /// A check-in to hand over in this meeting. Its pages stand in for the meeting's own while it has one.
    var checkIn: CoachCheckInHandOver?
    let onClose: () -> Void
    @State private var meeting: CoachMeeting?
    @State private var presenter = CoachLinkPresenter(request: CoachLinkRequest())
    @State private var question: CoachMeetQuestion?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        WorldPanelFrame(panel: .settings, title: title, icon: FriendsSprites.people, onClose: close) {
            if let meeting, !meeting.isStopped, store.mayShowCoaches {
                if let page = checkIn?.page(in: meeting) {
                    checkInPage(page, of: meeting).id(page.id)
                } else {
                    page(of: meeting).id(meeting.page.id)
                }
            }
        }
        .modifier(CoachLinkHost(presenter: presenter, store: store, onMealsLogged: .none, onRecheck: {}, onClosed: closedQuestions))
        .onAppear(perform: begin)
        .onDisappear { if !presenter.isUp { meeting?.stop() } }
        .onChange(of: meeting?.isStopped) { _, isStopped in if isStopped == true { close() } }
        .onChange(of: store.mayShowCoaches) { _, mayShow in if !mayShow { close() } }
        .onChange(of: scenePhase) { _, phase in follow(phase) }
        .onChange(of: meeting?.items.map(\.reply)) { _, _ in lookForQuestion() }
        .onChange(of: meeting?.page) { _, _ in giveCheckIn() }
        .onChange(of: meeting?.checkIn) { _, _ in giveCheckIn() }
        .onChange(of: meeting?.connectedCoachID) { _, _ in giveCheckIn() }
        .accessibilityIdentifier("coachMeet")
    }

    // MARK: Opening and closing

    private func begin() {
        guard meeting == nil else { return }
        meeting = store.mayShowCoaches ? make(store) : nil
        if meeting == nil { onClose() } else { giveCheckIn() }
    }

    private func giveCheckIn() {
        if let meeting { checkIn?.follow(meeting) }
    }

    private func close() {
        presenter.dismissAll()
        meeting?.stop()
        onClose()
    }

    private func follow(_ phase: ScenePhase) {
        switch phase {
        case .background: meeting?.appWentToBackground()
        case .active:
            meeting?.appBecameActive()
            if meeting?.page == .cameraOff { Task { await lookAtCamera() } }
        case .inactive: break
        @unknown default: break
        }
    }

    /// Back from the iPhone's Settings, the camera may be allowed.
    private func lookAtCamera() async {
        guard await readiness() == .ready, let meeting, meeting.page == .cameraOff else { return }
        meeting.scanAgain()
    }

    // MARK: What the person has to decide

    private func lookForQuestion() {
        question = meeting.flatMap { CoachMeetQuestion($0.items, store: store) }
    }

    private func choose(_ question: CoachMeetQuestion) {
        presenter.show(question.arrival, url: question.url, store: store)
    }

    /// The questions' sheet, and the plan's page after it, have closed.
    private func closedQuestions() {
        guard let question, question.isDecided(saidNo: presenter.saidNo, store: store) else { return lookForQuestion() }
        meeting?.decisionMade(on: question.id)
        lookForQuestion()
    }

    // MARK: The pages

    private var title: String {
        guard let meeting, let name = meeting.coachName.map(CoachMeetName.inSentence) else { return CoachMeetCopy.connect }
        if checkIn?.page(in: meeting) != nil { return CoachLinkCopy.titled(name) }
        return switch meeting.page {
        case .nobody, .list, .waitingForCoach, .declined, .unreached: CoachMeetCopy.connect
        case .scan, .cameraOff, .codeExpired, .compare, .mismatch, .pairingStopped, .notSaved, .coachesFull, .sameCoach, .notSame:
            CoachMeetCopy.pairWith(name)
        case .paired, .pairedAgain, .working, .arrived, .cutOff, .noRoom, .oldSelf, .oldCoach, .removedDevice, .notExpected: CoachLinkCopy.titled(name)
        }
    }

    @ViewBuilder private func page(of meeting: CoachMeeting) -> some View {
        let name = meeting.coachName ?? ""
        switch meeting.page {
        case .nobody: CoachMeetNobodyPage()
        case .list(let knowsSomeone): CoachMeetListPage(rows: meeting.rows, knowsSomeone: knowsSomeone, onChoose: meeting.choose)
        case .waitingForCoach:
            CoachMeetWaitingPage(name: name, number: meeting.coachNumber ?? "", ownName: store.resolvedProximityDisplayName, onCancel: meeting.backToList)
        case .scan(let isChecking):
            CoachMeetScanPage(name: name, isChecking: isChecking, readiness: readiness, onCode: meeting.scanned, onRefused: meeting.cameraRefused,
                              onCancel: meeting.backToList)
        case .cameraOff: CoachMeetCameraOffPage(name: name, onClose: close)
        case .compare(let code, let isWaiting):
            CoachMeetCheckPage(name: name, code: code, isWaiting: isWaiting, onMatch: { meeting.theyMatch(code) }, onDifferent: meeting.theyAreDifferent)
        case .paired: CoachMeetPairedPage(name: name, onDone: close)
        case .sameCoach(let question): CoachMeetSamePage(question: question) { meeting.answer(question, isSame: $0) }
        case .pairedAgain: CoachMeetPairedAgainPage(name: name, onDone: close)
        default: laterPage(of: meeting, name: name)
        }
    }

    private func checkInPage(_ page: CoachCheckInHandOver.Page, of meeting: CoachMeeting) -> some View {
        CoachCheckInHandOverPage(page: page, name: meeting.coachName ?? "", onAgain: { checkIn?.tryAgain(in: meeting) },
                                 onDone: { if checkIn?.read(in: meeting) != true { close() } }, onClose: close)
    }

    @ViewBuilder private func laterPage(of meeting: CoachMeeting, name: String) -> some View {
        let coach = CoachMeetName.inSentence(name)
        if case .working = meeting.page {
            CoachMeetWorkingPage(name: name, things: meeting.things, onStop: meeting.backToList)
        } else if case .arrived = meeting.page {
            CoachMeetArrivedPage(name: name, things: meeting.things, hasAll: meeting.isEverythingHere, question: question, onChoose: choose,
                                 onSeeCopy: seeCopy(from: meeting), onDone: close)
        } else if case .cutOff(let mayComeBack) = meeting.page {
            CoachMeetCutOffPage(name: name, things: meeting.things, mayComeBack: mayComeBack, onAgain: meeting.tryAgain, onClose: close)
        } else if case .noRoom = meeting.page {
            CoachMeetNoRoomPage(name: name, things: meeting.things, onAgain: meeting.tryAgain, onClose: close)
        } else if case .oldSelf = meeting.page {
            CoachMeetUpdatePage(name: name, things: meeting.things, onClose: close)
        } else if let ending = CoachMeetEnding(meeting.page, coach: coach) {
            CoachMeetEndingPage(ending: ending, coach: coach) { act($0, meeting) }
        }
    }

    private func seeCopy(from meeting: CoachMeeting) -> ((UUID) -> Void)? {
        guard let onSeeCopy, let coach = meeting.coachID else { return nil }
        return { copy in
            onSeeCopy(coach, copy)
            close()
        }
    }

    private func act(_ act: CoachMeetEnding.Act, _ meeting: CoachMeeting) {
        switch act {
        case .tryAgain: meeting.tryAgain()
        case .lookAgain: meeting.backToList()
        case .scanAgain: meeting.scanAgain()
        case .pairAgain: meeting.pairAgain()
        case .seeCoaches:
            onSeeCoaches?()
            close()
        case .close: close()
        }
    }
}
