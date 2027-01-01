import FernletDomainModel
import Foundation
import Observation
import SwiftUI
import WatchKit
import os

/// The watch app's one holder of the plan and the run: it keeps ``WatchRunCarrier`` in a file on the watch, hands it
/// what the iPhone sends, and sends back every change. The rules themselves are the carrier's.
///
/// After every change it has the workout session follow the run (``WatchSessionRules``), and counts down to the end of
/// a hold or a rest itself rather than on a screen, so a timed step moves on and the wrist is tapped with the screen
/// off too, while the session keeps the app running.
///
/// The heart-rate numbers the iPhone sends with the plan and while a workout runs are the carrier's, kept in its file
/// with the workout and deleted when it ends (owner, 2026-12-20, pick A). Each reading goes to the
/// ``WatchHeartRateFollower``, which marks a lift the heart rate stayed high in, so the run offers to ease off (pick B),
/// taps the wrist when it drifts out of a cardio part's range with the iPhone's "Zone nudges" on (pick C), and keeps the
/// summary that leaves with the finished workout (D).
///
/// A run outdoors (watch plan step 10) has its line recorded here, the watch always recording the run it carries (pick
/// D): ``WatchLocation`` reads only while the run is on its measured parts, each reading goes into a ``WatchRouteLine``
/// by the iPhone's rules (J), whose metres the round line shows (C), and the line so far is kept in its own file about
/// once a minute, so a relaunch goes on from it. A natural finish keeps the line's summary and bytes with the waiting
/// run in the carrier (F); any other end, and the iPhone taking the run back (G), deletes it. The summary goes with the
/// finished run's state, and the line as a file beside it, always (E), each time the run is sent; the iPhone says the
/// run is saved only once it has both, and the carrier then lets both go.
///
/// The map (watch plan step 10b) reads its plain values here, and never touches the line to the iPhone: ``mapArea``, the
/// forest, water and worn paths near the person with Sprout's look; ``position`` and ``heading``; ``locationAccess``; and
/// ``arrival`` with the plan on offer. ``WatchMapHolder`` says when the piece is asked for and how long it is kept.
///
/// The ground of the offline topographic map (step 10c) comes beside the piece and goes with it: ``topo`` holds it, and
/// ``WatchTopoKeeper/cut`` is what a map draws from.
///
/// "Back to start" (step 10b, pick G) follows the line recorded so far, with no iPhone and no connection: the page reads
/// ``wayBack`` and ``canGoBack``, and starts and stops it. The rules are ``WatchWayBack``'s; its taps are given here, so
/// they come with the wrist down too.
@Observable
final class WatchRunKeeper {
    private(set) var carrier: WatchRunCarrier
    /// The iPhone would get a live message now.
    private(set) var isPhoneInReach = false
    /// The finished run on screen was sent before and is being sent again.
    private(set) var isSendingAgain = false
    /// The lift "How was the last rep?" is asking about.
    private(set) var liftAsked: UUID?
    /// The tap on the wrist to give, counted so the same one can follow itself.
    private(set) var cue = WatchCue()
    /// The metres the outdoor run under way has covered; nil before the first good reading, and for a run indoors.
    private(set) var metres: Double?
    /// The line of the outdoor run under way, for the map to draw: one stretch for each part recorded without a gap, empty
    /// for a run indoors. It grows with ``metres`` and ``position``, which are what a view watches.
    var line: [ArraySlice<GeoPoint>] { route?.stretches ?? [] }
    /// Whether there is a line to go back along: an outdoor run under way with two points recorded.
    private(set) var canGoBack = false
    /// Going back to the start, or nil when not. After arriving it stays ``WatchWayBack/arrivedSeconds`` for "Back at the
    /// start", no longer ``WatchWayBack/isFollowing``.
    private(set) var wayBack: WatchWayBack?
    /// Whether the person is on the way back, so the button is lit and stops it.
    var isGoingBack: Bool { wayBack?.isFollowing == true }
    /// Takes "Back at the start" away again.
    @ObservationIgnored private var arrivalEnd: Task<Void, Never>?
    /// The piece of the map near the person, or nil while there is none: draw plain ground.
    var mapArea: WatchMapArea? { map.area }
    /// Where the person is, from the latest good reading; nil before one. In memory alone.
    var position: GeoPoint? { map.here }
    /// Which way the pointer looks, in degrees from north; nil when neither the compass nor movement says.
    private(set) var heading: Double?
    /// What Fernlet may read of location, as watchOS last said. The map needs ``WatchLocationAccess/precise``.
    private(set) var locationAccess = WatchLocationAccess.notAsked
    /// The place the plan on offer goes with ("At the gym", "At home"); nil for none, and with no plan to start.
    var arrival: WatchContext.Arrival.Place? { carrier.canStart ? arriving.place : nil }
    private var map = WatchMapHolder()
    /// The topographic ground near the person, kept as the piece is.
    @ObservationIgnored let topo: WatchTopoKeeper
    private var arriving = WatchArrivalHolder()
    @ObservationIgnored private let mapFile: WatchMapFile
    /// The workout the piece in the file belongs to, and that piece, so it is written once.
    @ObservationIgnored private var mapKept: WatchMapFile.Kept?
    /// The pages showing the map on screen, as they say themselves.
    @ObservationIgnored private var mapPages: Set<UUID> = []
    @ObservationIgnored private let file: AppGroupRunStateStore<WatchRunCarrier>
    @ObservationIgnored private let transport: any WatchTransport
    /// The everyday side (watch plan step 11): what the faces, cards and the Today page show, and what is logged there.
    let everyday: WatchEveryday
    /// The last context taken in. The iPhone hands the same one over again with a new list, and it is not answered twice.
    @ObservationIgnored private var lastContext: Data?
    /// The Apple Health workout session that keeps the app running with the wrist down.
    @ObservationIgnored private let workout = WatchWorkoutSession()
    /// What the heart rate shows in the run under way, in memory.
    @ObservationIgnored private var follower = WatchHeartRateFollower()
    /// Location, for a run outdoors.
    @ObservationIgnored private let location = WatchLocation()
    /// The line of the outdoor run under way, and its file.
    @ObservationIgnored private var route: WatchRouteLine?
    @ObservationIgnored private let routeFile: WatchRouteFile
    /// The countdown to the next hold or rest end, and that end.
    @ObservationIgnored private var countdown: Task<Void, Never>?
    @ObservationIgnored private var countdownEnd: Date?
    /// Whether the app is on screen. With the wrist down the keeper taps the wrist itself.
    @ObservationIgnored private var isInFront = true
    /// Counts a lift's tempo while its set is done (roadmap N15).
    private let tempo = WatchTempoCounter()
    private static let log = Logger(subsystem: "MBO.Fernlet", category: "watch-run")

    init(transport: any WatchTransport = WatchConnectivityLink(), directory: URL = .applicationSupportDirectory,
         container: URL? = WatchGroup.folder) {
        self.transport = transport
        everyday = WatchEveryday(transport: transport, container: container ?? directory, directory: directory)
        file = AppGroupRunStateStore(directory: directory)
        routeFile = WatchRouteFile(directory: directory)
        mapFile = WatchMapFile(directory: directory)
        topo = WatchTopoKeeper(directory: directory)
        carrier = file.read() ?? WatchRunCarrier()
        transport.onMessage = { [weak self] in self?.receive($0) }
        transport.onChange = { [weak self] in self?.reachChanged() }
        workout.onReading = { [weak self] in self?.heard($0) }
        location.onReading = { [weak self] in self?.located($0) }
        location.onHeading = { [weak self] in self?.heading = $0 }
        tempo.onTap = { WKInterfaceDevice.current().play(Self.haptic(for: $0)) }
        location.onAccess = { [weak self] in self?.locationAccess = $0 }
        locationAccess = location.access
        WatchWater.count(through: { [weak self] in await self?.everyday.tapWaterAndHandOver($0) ?? false })
        everyday.belong(to: carrier.linkID)
        everyday.note(carrier)
        transport.start()
        isPhoneInReach = transport.isReachable
        followRoute()
        followMap()
        follow()
    }

    /// The countdowns end with the keeper (the memory wall's ML1).
    isolated deinit {
        countdown?.cancel()
        arrivalEnd?.cancel()
    }

    /// The app came on screen or left it (the wrist went down).
    func sceneChanged(isActive: Bool) {
        let cameUp = isActive && !isInFront
        isInFront = isActive
        location.showMap(!mapPages.isEmpty && isInFront)
        guard isActive else { return }
        // The widgets may have counted a bottle, and the day may be another one.
        everyday.refresh()
        // The choice is read with the rest, after the watch's first unlock.
        followTempo()
        if cameUp { map.opened() }
        askForMap()
    }

    /// watchOS woke Fernlet, off screen, for something the iPhone sent: it runs only until this returns, so this waits for
    /// the message to be handed over, for ``wakeWait`` at most.
    func takeWhatCame() async {
        for _ in 0..<Self.wakeTries {
            do {
                try await Task.sleep(for: Self.wakeWait / Self.wakeTries)
            } catch {
                return
            }
            if !transport.isExpectingMore { return }
        }
    }

    private static let wakeWait = Duration.seconds(5)
    private static let wakeTries = 20

    /// Fernlet left the screen for good (not only the wrist going down): outside a workout outdoors the piece of the map
    /// and the position go.
    func sceneLeft() {
        guard WatchMapHolder.session(of: carrier.run) == nil else { return }
        map.forget()
        topo.forget()
        heading = nil
    }

    /// Asks watchOS about location the first time Fernlet opens on the watch (step 10b, pick L). Nothing once it was asked.
    func askLocationAtOpening() async {
        guard location.access == .notAsked else { return }
        locationAccess = await location.ask()
        askForMap()
    }

    /// The map of `page` came on screen or left it: location and the compass are read while one shows. Told by page, since
    /// one that leaves can say so after the next has come.
    func showMap(_ shown: Bool, on page: UUID) {
        if shown { mapPages.insert(page) } else { mapPages.remove(page) }
        location.showMap(!mapPages.isEmpty && isInFront)
    }

    /// Whether Start asks "Going outside?" first (``WatchRunCarrier/asksGoingOutside(canRun:)``).
    var asksGoingOutside: Bool { carrier.asksGoingOutside(canRun: WatchWorkoutSession.canRun) }

    /// Asks watchOS about location at the first outdoor tap, and says what Fernlet may read.
    func askLocation() async -> WatchLocationAccess { await location.ask() }

    /// Starts the plan, outdoors as `outdoor` (nil: inside). False when there is none to start.
    func start(outdoor: GuidedOutdoorActivity? = nil) -> Bool {
        guard let run = carrier.start(now: Date(), outdoor: outdoor) else { return false }
        liftAsked = nil
        isSendingAgain = false
        give(.start)
        arriving = WatchArrivalHolder()
        if run.outdoor != nil { map.startedOutdoors() }
        keepAndSend([.state(run)])
        askForMap()
        return true
    }

    /// Makes one change to the run, and asks about the lift it finished. False when nothing moved.
    func move(_ change: (inout GuidedWorkoutRunState) -> Void) -> Bool {
        guard let before = carrier.run else { return false }
        noteHeartRate()
        guard let run = carrier.move(change) else { return false }
        if let lift = run.liftToAskAbout(after: before) { liftAsked = lift }
        if run.isFinishedNaturally { give(.success) }
        keepAndSend([.state(run)])
        return true
    }

    /// A person's tap on one of the run's buttons: the change, then a light tap on the wrist.
    func tap(_ change: (inout GuidedWorkoutRunState) -> Void) {
        if move(change), carrier.run?.isDone == false { give(.selection) }
    }

    /// "Done set" or "Done drop". The second tap of a double tap does nothing (``GuidedWorkoutRunState/isRepeatTap(at:)``).
    func tapDone(now: Date) {
        guard carrier.run?.isRepeatTap(at: now) != true else { return }
        tap { $0.markSetDone(now: now) }
    }

    /// Moves on from a timed step whose countdown has run out, if it is still the one at `end`.
    private func holdEnded(at end: Date, now: Date) {
        guard let run = carrier.run, !run.isPaused, run.holdWindow?.upperBound == end, now >= end else { return }
        if move({ $0.markSetDone(now: now) }), carrier.run?.isDone == false { give(.start) }
    }

    /// The rest's countdown has run out. The rest goes on until the person ends it, as on the iPhone.
    private func restEnded(at end: Date) {
        guard let run = carrier.run, run.isResting, !run.isPaused, run.restEndsAt == end else { return }
        give(.success)
    }

    /// Keeps how the lift's last rep went, and closes the question; nil closes it, and any after it, with
    /// whatever was kept so far.
    /// `asksHowFar` keeps it open for how far a missed rep got: the miss is kept already. After a superset the next of
    /// its lifts is asked about then.
    func answerLift(_ note: LastRepNote?, asksHowFar: Bool = false) {
        guard let lift = liftAsked, let note else {
            liftAsked = nil
            return
        }
        defer { if !asksHowFar { liftAsked = carrier.run?.liftToAskAbout(next: lift) } }
        let answer: (inout GuidedWorkoutRunState) -> Void = {
            $0.setLastRep(note.rawValue, effort: note.effort.rawValue, forExercise: lift)
        }
        if carrier.run?.isDone == true {
            answerFinish(answer)
        } else if move(answer) {
            give(.selection)
        }
    }

    /// Adds an answer to the finished run and sends it once more.
    func answerFinish(_ answer: (inout GuidedWorkoutRunState) -> Void) {
        guard let run = carrier.answerFinish(answer) else { return }
        give(.selection)
        keepAndSend([.state(run)])
    }

    /// Leaves the finish screen's question, answered or not.
    func settleFinish() {
        carrier.settleFinish()
        keepAndSend([])
    }

    /// Closes the last screen of a finished run.
    func close() {
        carrier.close()
        isSendingAgain = false
        keepAndSend([])
    }

    /// The heart-rate line on a cardio part at `now`, or nil when there is none to show
    /// (``WatchSessionRules/heartRateLine(for:ranges:reading:now:)``).
    func heartRateLine(at now: Date) -> WorkoutRunZone? {
        WatchSessionRules.heartRateLine(for: carrier.run, ranges: carrier.zones?.ranges, reading: workout.freshReading(at: now), now: now)
    }

    /// When the latest heart-rate reading came, so the screen looks again once it is too old.
    var latestReadingAt: Date? { workout.reading?.at }

    private func receive(_ data: Data) {
        guard data != lastContext else { return }
        noteHeartRate()
        let before = carrier, now = Date(), reading = WatchLink.read(data)
        if case .message(let head, let opened) = reading {
            switch head.kind {
            case WatchLink.Kind.map: return takeMap(head, opened)
            case WatchLink.Kind.topo: return takeTopo(head, opened)
            case WatchLink.Kind.list: return everyday.hear(head, opened)
            case WatchLink.Kind.context: lastContext = data
            default: break
            }
        }
        let replies = carrier.receive(reading, now: now)
        // The iPhone was erased: the map goes with the rest.
        if carrier.linkID != before.linkID { map = WatchMapHolder() }
        if carrier.linkID != before.linkID { topo.erase() }
        everyday.belong(to: carrier.linkID)
        hearContext(reading, now: now)
        // The iPhone may have moved or ended the run under the question.
        if let lift = liftAsked, carrier.run?.exercises.contains(where: { $0.id == lift }) != true { liftAsked = nil }
        if carrier != before || !replies.isEmpty { keepAndSend(replies) }
        // The iPhone spoke, so what it has not said it has goes again: after a decoy, this is how it hears of it.
        _ = everyday.sendLogged()
    }

    /// Back in reach: the iPhone gets what it may have missed, and takes each run once.
    private func reachChanged() {
        isPhoneInReach = transport.isReachable
        // Before the iPhone is within reach too: a bottle waits in the system's queue, not only here.
        _ = everyday.sendLogged()
        // Out of reach again before the iPhone's word: the run is waiting here, not on its way.
        isSendingAgain = isPhoneInReach && carrier.isRunWaiting
        guard isPhoneInReach else { return }
        send(carrier.unsent.map(WatchRunCarrier.Reply.state))
        // A piece wanted while the iPhone was away: at an outdoor Start out of reach, or a kilometre on.
        askForMap()
    }

    /// The file first: a change the iPhone has heard of must outlive the app here.
    private func keepAndSend(_ replies: [WatchRunCarrier.Reply]) {
        followRoute()
        followMap()
        if !file.write(carrier) { Self.log.error("the watch's run was not kept") }
        everyday.note(carrier)
        send(replies)
        follow()
    }

    // MARK: Heart rate

    /// Hands the carrier what the heart rate showed so far, so a change that finishes the run carries it.
    private func noteHeartRate() {
        guard let sessionID = follower.sessionID else { return }
        carrier.noteHeartRate(follower.summary, for: sessionID)
    }

    /// A heart-rate reading from the session: a lift it stayed high in is marked on the run, so the rest after it
    /// offers to ease off, and a drift out of a cardio part's range taps the wrist when the iPhone's switch is on.
    private func heard(_ reading: WatchHeartRateReading) {
        guard carrier.readsHeartRate, let run = carrier.run, !run.isDone else { return }
        let heard = follower.heard(reading, in: run, zones: carrier.zones?.ranges)
        if let band = heard.nudge { nudge(band) }
        // Marked without a tap: the offer is there when the person looks.
        if let lifts = heard.hotLifts { _ = move { $0.noteHotLifts(lifts) } }
    }

    /// The zone tap: one light tap, and the iPhone's words for VoiceOver.
    private func nudge(_ band: WorkoutRunZone.Band) {
        give(.selection)
        let words = band == .high
            ? LocalizedStringResource("Heart rate a little high.", comment: "VoiceOver, guided cardio: spoken with the opt-in zone nudge when the heart rate has sat above the target range for a while. Gentle — never a warning.")
            : LocalizedStringResource("Heart rate a little low.", comment: "VoiceOver, guided cardio: spoken with the opt-in zone nudge when the heart rate has sat below the target range for a while. Gentle — never a push.")
        WatchAnnouncer.say(words)
    }

    // MARK: With the wrist down

    // MARK: Outdoors

    /// Has the outdoor line follow the run, before the carrier is written: a run under way outdoors goes on with its
    /// line (from its file after a relaunch, unless the file can't be opened yet); a natural finish keeps the line with
    /// the waiting run; any other end, or the iPhone taking the run back, deletes it.
    private func followRoute() {
        let run = carrier.run
        if let line = route, line.sessionID != run?.sessionID || run?.isDone == true {
            if let run, run.sessionID == line.sessionID, run.isFinishedNaturally, let kept = line.finished(in: run) {
                carrier.keepRoute(kept)
            }
            dropRoute()
        }
        guard route == nil, let run, !run.isDone, run.outdoor != nil else {
            if route == nil, run?.isDone != false || run?.outdoor == nil { routeFile.remove() }
            return
        }
        switch routeFile.read() {
        case .found(let line) where line.sessionID == run.sessionID:
            route = line
            // Going back outlives a relaunch.
            wayBack = line.wayBack(here: nil, at: Date())
        case .later: return
        default: route = WatchRouteLine(for: run)
        }
        noteLine()
    }

    /// Notes what the screens show of the line.
    private func noteLine() {
        metres = route?.metres
        let leadsBack = route?.leadsBack == true
        if canGoBack != leadsBack { canGoBack = leadsBack }
    }

    private func dropRoute() {
        route = nil
        noteLine()
        endWayBack()
        routeFile.remove()
    }

    /// A reading: added to the line when it counts, and the line so far kept about once a minute.
    private func located(_ reading: RouteReading) {
        noteWhere(reading)
        followWayBack(reading)
        // The map on screen reads too: only a run being recorded has a line for it to join.
        guard location.isRecording else { return }
        guard let run = carrier.run, route?.record(reading, in: run) == true, let line = route else { return }
        noteLine()
        guard line.isSaveDue(at: reading.at) else { return }
        saveLine(at: reading.at)
    }

    private func saveLine(at date: Date) {
        guard let line = route else { return }
        if routeFile.write(line) { route?.savedAt = date } else { Self.log.info("the line so far was not kept yet") }
    }

    /// Whether the round line shows the distance for `run`: it is the outdoor run being recorded, on a part that is
    /// measured.
    func showsDistance(of run: GuidedWorkoutRunState) -> Bool {
        route?.sessionID == run.sessionID && GuidedOutdoorGate.isOnMeasuredPart(run)
    }

    // MARK: Back to start

    /// Goes back along the line recorded so far (pick G). False when there is none to follow.
    @discardableResult
    func goBack() -> Bool {
        guard !isGoingBack, carrier.run?.isDone == false, route?.beginWayBack() == true else { return false }
        arrivalEnd?.cancel()
        wayBack = route?.wayBack(here: map.here, at: Date())
        // At once, so a relaunch before the next save goes on with it.
        saveLine(at: Date())
        sayPlate()
        follow()
        return true
    }

    /// Stops going back by hand, without a tap or a word.
    func stopGoingBack() {
        guard wayBack != nil else { return }
        route?.endWayBack()
        endWayBack()
        saveLine(at: Date())
        follow()
    }

    /// Going back is over, and so is "Back at the start".
    private func endWayBack() {
        arrivalEnd?.cancel()
        arrivalEnd = nil
        if wayBack != nil { wayBack = nil }
    }

    /// Hands a reading to the way back, and gives the tap it calls for.
    private func followWayBack(_ reading: RouteReading) {
        guard isGoingBack, let tap = wayBack?.heard(reading) else { return }
        switch tap {
        case .strayed: give(.start)
        case .rejoined: give(.selection)
        case .arrived:
            give(.success)
            arrivedBack()
        }
        sayPlate()
    }

    /// The person is back at the start: the plate says so for ten seconds, and the run goes on until they end it.
    private func arrivedBack() {
        route?.endWayBack()
        saveLine(at: Date())
        follow()
        arrivalEnd = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(WatchWayBack.arrivedSeconds))
            } catch {
                return
            }
            self?.endWayBack()
        }
    }

    /// Has VoiceOver say the top plate's line, when it is another one than before; not each time the distance goes down.
    private func sayPlate() {
        guard let plate = wayBack?.plate else { return }
        WatchAnnouncer.say(WatchWords.wayBack(plate, imperial: carrier.usesImperial, locale: .current))
    }

    // MARK: The map and arriving

    /// Notes where the watch is, lets go of a workout suggested for a place the person left, and asks for the map when due.
    private func noteWhere(_ reading: RouteReading) {
        guard map.located(reading) else { return }
        if let offer = arriving.located(reading), carrier.passUp(offer) { keepAndSend([]) }
        askForMap()
    }

    /// Asks the iPhone for the piece of the map near here, when one is due (``WatchMapHolder/ask(now:isInReach:)``).
    private func askForMap() {
        guard let linkID = carrier.linkID, var ask = map.ask(now: Date(), isInReach: isPhoneInReach) else { return }
        ask.topoLacks = topo.lacks(askingAt: ask.point)
        let head = WatchMessageHead(kind: WatchLink.Kind.needMap, sender: GuidedWorkoutRunState.CarrierToken.watch,
                                    linkID: linkID, sentAt: Date())
        guard let data = try? WatchLink.write(head, ask), transport.send(data, as: .live) else {
            map.notSent()
            return
        }
    }

    /// Takes in the iPhone's answer, and keeps it with a workout outdoors.
    private func takeMap(_ head: WatchMessageHead, _ opened: Data) {
        guard head.sender == GuidedWorkoutRunState.CarrierToken.phone, head.linkID == carrier.linkID,
              let piece = WatchLink.body(WatchMapPiece.self, of: opened), map.take(piece) else { return }
        followMap()
    }

    /// Takes in the topographic ground, which the iPhone sends after the piece and only when it has any.
    private func takeTopo(_ head: WatchMessageHead, _ opened: Data) {
        guard head.sender == GuidedWorkoutRunState.CarrierToken.phone, head.linkID == carrier.linkID,
              let body = WatchLink.body(WatchTopoBody.self, of: opened) else { return }
        topo.take(body)
    }

    /// Has the map's file follow the run: the piece held is kept with a workout under way outdoors, and read back after a
    /// relaunch; at its end, or once the iPhone took it back, the file goes. The piece on screen then follows the rule for
    /// outside a workout.
    private func followMap() {
        topo.follow(WatchMapHolder.session(of: carrier.run), staysOpen: isInFront)
        guard let session = WatchMapHolder.session(of: carrier.run) else {
            mapKept = nil
            mapFile.remove()
            // Ended with the app off screen, nothing shows the map: it goes from memory too.
            if !isInFront { map.forget() }
            return
        }
        if map.area == nil, let kept = mapFile.read(for: session) {
            if map.restore(kept) {
                mapKept = WatchMapFile.Kept(sessionID: session, piece: kept)
            } else {
                // Of a map deleted on the iPhone while the watch couldn't open the file.
                mapFile.remove()
            }
        }
        guard let piece = map.area?.piece, mapKept != WatchMapFile.Kept(sessionID: session, piece: piece) else { return }
        if mapFile.write(piece, for: session) {
            mapKept = WatchMapFile.Kept(sessionID: session, piece: piece)
        } else {
            Self.log.info("the map was not kept with the workout yet")
        }
    }

    /// Notes what a context says about arriving, and lets the piece of a map deleted on the iPhone go, here and in the file.
    private func hearContext(_ reading: WatchLink.Reading, now: Date) {
        guard case .message(let head, let opened) = reading, head.kind == WatchLink.Kind.context,
              head.sender == GuidedWorkoutRunState.CarrierToken.phone,
              let context = WatchLink.body(WatchContext.self, of: opened) else { return }
        topo.hear(mapID: context.mapID)
        if map.hear(mapID: context.mapID) {
            mapKept = nil
            mapFile.remove()
            askForMap()
        }
        arriving.hear(context, sentAt: head.sentAt, now: now, here: map.here)
    }

    // MARK: Following the run

    /// Has the workout session, the heart-rate follower, location and the countdown follow the run as it is now.
    private func follow() {
        workout.follow(WatchSessionRules.wanted(for: carrier))
        location.follow(recording: route != nil && WatchSessionRules.wantsLocation(for: carrier.run, isGoingBack: isGoingBack))
        follower.runChanged(to: carrier.run, zones: carrier.zones?.ranges, kept: carrier.heartRateShown, at: Date())
        armCountdown(now: Date())
        followTempo()
    }

    // MARK: Tempo

    /// Whether the watch counts a lift's tempo: the person's last "Stop tempo" or "Use tempo".
    var usesTempo: Bool { everyday.kept.usesTempo }

    /// The tempo being counted on the set of `run` on screen, or nil for none.
    func tempoCount(for run: GuidedWorkoutRunState) -> WatchTempoCounter.Count? {
        guard let count = tempo.count, count.place == .init(step: run.currentExercise?.id ?? UUID(), set: run.currentSet) else { return nil }
        return count
    }

    /// Stops or starts counting, now and in later workouts.
    func useTempo(_ isOn: Bool) {
        everyday.useTempo(isOn)
        followTempo()
        give(.selection)
    }

    /// The person needs longer: the five seconds again.
    func restartTempo() {
        tempo.restart()
        give(.selection)
    }

    private func followTempo() { tempo.follow(carrier.run, isOn: usesTempo) }

    /// Counts down to the next hold or rest end, unless it already does. A rest already over was tapped for when it
    /// ended; a hold already over still moves on, at once.
    private func armCountdown(now: Date) {
        let end = WatchSessionRules.nextDeadline(of: carrier.run)
        guard end != countdownEnd else { return }
        countdown?.cancel()
        countdownEnd = end
        guard let end, end > now || carrier.run?.isResting == false else {
            countdown = nil
            return
        }
        countdown = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            } catch {
                return
            }
            self?.countdownEnded(at: end)
        }
    }

    /// The countdown to `end` ran out: the hold moves on, or the rest's tap is given.
    private func countdownEnded(at end: Date) {
        countdown = nil
        if carrier.run?.isResting == true { restEnded(at: end) } else { holdEnded(at: end, now: Date()) }
    }

    /// A light tap under the person's own on a page of today, or one of a breath's; `done` is the one that
    /// ends a breathing session (watch plan step 11).
    func tapWrist(done: Bool = false) { give(done ? .success : .selection) }

    /// A tap on the wrist: on screen it is the root view's to play, with the wrist down the keeper's.
    private func give(_ feedback: SensoryFeedback) {
        cue.give(feedback, playedHere: !isInFront)
        guard !isInFront else { return }
        WKInterfaceDevice.current().play(Self.haptic(for: feedback))
    }

    /// The watch's own tap for each of the app's three.
    private static func haptic(for feedback: SensoryFeedback) -> WKHapticType {
        if feedback == .start { return .start }
        if feedback == .success { return .success }
        return .click
    }

    /// The tempo's taps: one for the slow part, one for the fast, a light click for the seconds between, and a longer one
    /// after the last planned rep. Played here with the screen on too, where a view would miss one on another page.
    private static func haptic(for tap: LiftTempoClock.Tap) -> WKHapticType {
        switch tap {
        case .lowering: .directionDown
        case .lifting: .directionUp
        case .click: .click
        case .plannedRepsDone: .stop
        }
    }

    private func send(_ replies: [WatchRunCarrier.Reply]) {
        for reply in replies {
            switch reply {
            case .ready(let plan): send(WatchLink.Kind.ready, WatchNothing(), about: plan, as: .result)
            case .needPlan: send(WatchLink.Kind.needPlan, WatchNothing(), about: nil, as: .result)
            case .answer(let answer): send(WatchLink.Kind.answer, answer, about: nil, as: .live)
            case .state(let run):
                send(WatchLink.Kind.state, carrier.stateBody(for: run), about: run, as: run.isDone ? .result : .latest)
                // The line goes with its finished run, again whenever the run does; one still on its way is not doubled.
                if let line = carrier.routeBody(for: run) {
                    send(WatchLink.Kind.route, line, about: run, as: .route(run.sessionID))
                }
            }
        }
    }

    private func send<Body: Encodable>(
        _ kind: String, _ body: Body, about run: GuidedWorkoutRunState?, as delivery: WatchDelivery
    ) {
        let watch = GuidedWorkoutRunState.CarrierToken.watch, link = carrier.linkID ?? UUID()
        let head = run.map { WatchMessageHead.about($0, kind: kind, sender: watch, linkID: link, now: Date()) }
            ?? WatchMessageHead(kind: kind, sender: watch, linkID: link, sentAt: Date())
        do {
            let data = try WatchLink.write(head, body)
            // The run under way goes at once, and stays as the latest for an iPhone out of reach.
            let wentLive = delivery == .latest && transport.send(data, as: .live)
            let kept = transport.send(data, as: delivery)
            if !wentLive, !kept { Self.log.info("\(kind, privacy: .public) was not handed over") }
        } catch {
            Self.log.error("\(kind, privacy: .public) could not be written")
        }
    }
}

/// The next tap on the wrist: which one, and how many there have been.
struct WatchCue: Equatable {
    private(set) var count = 0
    private(set) var feedback = SensoryFeedback.selection
    /// The keeper played it already, with the wrist down; the screen must not play it again.
    private(set) var playedHere = false

    mutating func give(_ feedback: SensoryFeedback, playedHere: Bool) {
        self.feedback = feedback
        self.playedHere = playedHere
        count += 1
    }
}
