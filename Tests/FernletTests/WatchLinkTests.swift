import Foundation
import Testing
import FernletFoundation
import FernletDomainModel
@testable import Fernlet

/// What the iPhone and the Apple Watch say to each other, and what each does with it (watch plan step 8). No
/// watch and no WatchConnectivity: both ends are plain values here, and nothing in this file is proof on a watch.
@MainActor
enum WatchLinkFixture {
    typealias Run = GuidedWorkoutRunState
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    static func plan(session: UUID = UUID(), names: [String] = ["Squat", "Row"], sets: Int = 2) -> Run {
        Run(sessionID: session, committedDayKey: "2027-01-15", intensityRaw: "moderate", title: "Legs",
            suggestionExercisesText: names.joined(separator: "\n"), suggestionNotes: "", sessionKindRaw: "fullBody",
            exercises: names.map {
                Run.Exercise(name: $0, sets: sets, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 90,
                             blockRaw: Run.BlockToken.lifting)
            }, updatedAt: start)
    }

    static func message<Body: Encodable>(_ kind: String, _ body: Body, about run: Run? = nil, link: UUID,
                                         sender: String = Run.CarrierToken.phone, minReader: Int = 1) throws -> Data {
        var head = run.map { WatchMessageHead.about($0, kind: kind, sender: sender, linkID: link, now: start) }
            ?? WatchMessageHead(kind: kind, sender: sender, linkID: link, sentAt: start)
        head.minReaderVersion = minReader
        return try WatchLink.write(head, body)
    }

    static func context(_ desk: WatchDesk) throws -> Data {
        try message(WatchLink.Kind.context, desk.context, link: desk.linkID)
    }

    static func offer(_ desk: WatchDesk) throws -> Data {
        let run = try #require(desk.offered)
        return try message(WatchLink.Kind.plan, run, about: run, link: desk.linkID)
    }

    /// A desk and a watch that has its plan, ready to start.
    static func ready() throws -> (desk: WatchDesk, watch: WatchRunCarrier) {
        var desk = WatchDesk(), watch = WatchRunCarrier()
        #expect(desk.offer(plan()) == true)
        #expect(watch.receive(try context(desk), now: start) == [.needPlan])
        let offered = try #require(desk.offered)
        #expect(watch.receive(try offer(desk), now: start) == [.ready(offered)])
        #expect(desk.noteReady(.about(offered, kind: WatchLink.Kind.ready, sender: Run.CarrierToken.watch, linkID: desk.linkID, now: start)) == true)
        return (desk, watch)
    }

    /// Starts the watch's plan and returns the run.
    static func begin(_ watch: inout WatchRunCarrier) throws -> Run {
        let run = watch.start(now: start)
        return try #require(run)
    }

    /// Makes one change on the watch and returns the run.
    static func move(_ watch: inout WatchRunCarrier, _ change: (inout Run) -> Void) throws -> Run {
        let run = watch.move(change)
        return try #require(run)
    }

    /// Walks the watch's run to its natural end and returns it.
    static func finish(_ watch: inout WatchRunCarrier) throws -> Run {
        for step in 1...200 {
            guard let run = watch.run, !run.isDone else { break }
            _ = watch.move { $0.isResting ? $0.skipRest(now: at(Double(step))) : $0.markSetDone(now: at(Double(step))) }
        }
        let run = try #require(watch.run)
        #expect(run.isFinishedNaturally)
        return run
    }
}

// MARK: - The message

@MainActor
@Suite struct WatchLinkMessageTests {
    private typealias F = WatchLinkFixture

    @Test func aRunComesBackAsItWent() throws {
        var run = F.plan()
        run.authority = .init(carrierRaw: F.Run.CarrierToken.watch, epoch: 3, planRevision: 2)
        run.begin(now: F.start.addingTimeInterval(0.25))
        run.markSetDone(now: F.at(40.5))
        let link = UUID()
        guard case .message(let head, let opened) = WatchLink.read(try F.message(WatchLink.Kind.state, run, about: run, link: link)) else {
            Issue.record("the message did not open")
            return
        }
        #expect(head.kind == "state" && head.linkID == link && head.names(run) && head.seq == 0)
        // To the fraction of a second: a rest ends at the same instant on both.
        #expect(WatchLink.body(F.Run.self, of: opened) == run)
        #expect(WatchLink.body(WatchContext.self, of: opened) == nil)
    }

    @Test func aNewerFormIsHeldAndAnUnknownKindLeftAlone() throws {
        let link = UUID()
        guard case .tooNew = WatchLink.read(try F.message("state", WatchNothing(), link: link, minReader: 2)) else {
            Issue.record("a form this build cannot read was opened")
            return
        }
        guard case .unknownKind(let head) = WatchLink.read(try F.message("somethingNew", WatchNothing(), link: link)) else {
            Issue.record("a kind this build does not know was taken")
            return
        }
        #expect(head.kind == "somethingNew")
        guard case .unreadable = WatchLink.read(Data("not a message".utf8)) else {
            Issue.record("stray bytes were opened")
            return
        }
    }

    /// The words between the devices are frozen: an older build on the other wrist reads them.
    @Test func theTokensAreFrozen() {
        #expect(WatchLink.Kind.all == ["plan", "ready", "needPlan", "context", "state", "saved", "request", "answer", "zones",
                                       "route", "needMap", "map", "topo", "list", "logged"])
        #expect(WatchContext.Arrival.Place.allCases.map(\.rawValue) == ["gym", "home"])
        #expect(WatchFileTag.kindKey == "kind" && WatchFileTag.sessionKey == "session" && WatchFileTag.plan == "plan"
                    && WatchFileTag.route == "route" && WatchFileTag.topo == "topo")
        #expect(WatchLink.schemaVersion == 1 && WatchLink.readsThrough == 1)
    }

    /// The whole run goes with every change, so the largest one must fit a live message with room to spare: 90
    /// steps, each with a loaded lift's history, its rests and a written line, none alike.
    @Test func theLargestRunFitsALiveMessage() throws {
        var run = F.plan(names: (0..<90).map { "Exercise number \($0) with a long name" }, sets: 5)
        run.authority = .init(carrierRaw: F.Run.CarrierToken.watch, epoch: 900, planRevision: 40, seq: 500)
        run.authority?.appliedRequests = (0..<32).map { _ in UUID() }
        run.begin(now: F.start)
        for index in run.exercises.indices {
            let load = Double(20 + index)
            run.exercises[index].tracking = .init(
                targetReps: 8, rangeLow: load - 5, rangeHigh: load + 5, suggested: load, step: 2.5, unitRaw: "lb",
                equipmentRaw: "dumbbells", confidenceRaw: "good", askReasonOnOverride: true, calibrationRaw: nil,
                easierSession: false, compoundsBefore: 3)
            run.exercises[index].tracking?.actualReps = [8, 8, 7, 6, index % 9]
            run.exercises[index].tracking?.actualWeights = [load, load, load - 2.5, load - 5, load - 7.5]
            run.exercises[index].restTaken = [91 + index, 88, 102, 95 + index]
            run.exercises[index].writtenLine = "Written line \(index): slow on the way down, pause at the bottom"
            run.exercises[index].startedAt = F.at(Double(index) * 61.37)
            run.exercises[index].endedAt = F.at(Double(index) * 61.37 + 47.11)
        }
        let sent = try F.message(WatchLink.Kind.state, run, about: run, link: UUID())
        let raw = try JSONEncoder().encode(run)
        print("watch-link sizes: raw \(raw.count) B, sent \(sent.count) B")
        #expect(raw.count > 50_000, "the fixture is no longer a large run")
        #expect(sent.count < WatchLink.maxLiveBytes / 2)
    }
}

// MARK: - The watch's side

@MainActor
@Suite struct WatchRunCarrierTests {
    private typealias F = WatchLinkFixture

    @Test func theWatchStartsOnlyAPlanUnderACountingGrant() throws {
        var blank = WatchRunCarrier()
        #expect(blank.start(now: F.start) == nil)
        var (desk, watch) = try F.ready()
        #expect(watch.canStart)
        // The iPhone started it: the grant is fenced, and the plan is gone from the watch.
        let session = try #require(desk.offered?.sessionID)
        #expect(desk.startedHere(session) == true)
        #expect(watch.receive(try F.context(desk), now: F.start).isEmpty)
        #expect(!watch.canStart && watch.plan == nil)
    }

    @Test func aStartedRunIsTheWatchsAndCountsItsChanges() throws {
        var (_, watch) = try F.ready()
        let begun = try F.begin(&watch)
        #expect(begun.isCarriedByWatch && begun.startedAt == F.start && begun.authority?.seq == 1)
        #expect(watch.plan == nil && !watch.canStart)
        let moved = try F.move(&watch) { $0.markSetDone(now: F.at(30)) }
        #expect(moved.isResting && moved.authority?.seq == 2 && watch.run == moved)
        // Nothing moved, so there is nothing to send.
        #expect(watch.move { $0.markSetDone(now: F.at(31)) } == nil)
    }

    @Test func anOldFencedOrStrayPlanIsNotTaken() throws {
        var (desk, watch) = try F.ready()
        let first = try F.offer(desk)
        #expect(desk.offer(F.plan(session: try #require(desk.offered?.sessionID), names: ["Press"])) == true)
        #expect(watch.receive(try F.offer(desk), now: F.start) == [.ready(try #require(desk.offered))])
        #expect(watch.receive(first, now: F.start).isEmpty, "an older plan delivered late replaced a newer one")
        #expect(watch.plan?.exercises.first?.name == "Press")
        // Another pairing's plan, and a message that says it is from a watch.
        var other = WatchDesk()
        #expect(other.offer(F.plan()) == true)
        #expect(watch.receive(try F.offer(other), now: F.start).isEmpty)
        let offered = try #require(desk.offered)
        #expect(watch.receive(try F.message("plan", offered, about: offered, link: desk.linkID, sender: "watch"), now: F.start).isEmpty)
    }

    /// Losing the iPhone changes nothing, and a new plan does not disturb the run under way.
    @Test func aNewPlanWaitsBehindTheRunUnderWay() throws {
        var (desk, watch) = try F.ready()
        let begun = try F.begin(&watch)
        #expect(desk.offer(F.plan(names: ["Press"])) == true)
        #expect(watch.receive(try F.context(desk), now: F.start) == [.state(begun), .needPlan])
        #expect(watch.receive(try F.offer(desk), now: F.start) == [.ready(try #require(desk.offered))])
        #expect(watch.run == begun && !watch.canStart)
        _ = try F.finish(&watch)
        #expect(watch.canStart)
    }

    @Test func aRequestIsCarriedOutOnceAndAnswered() throws {
        var (desk, watch) = try F.ready()
        let begun = try F.begin(&watch)
        let request = F.Run.Request(id: UUID(), actionRaw: F.Run.RequestToken.setDone, seconds: nil, seenSeq: 1)
        let sent = try F.message(WatchLink.Kind.request, request, about: begun, link: desk.linkID)
        let first = watch.receive(sent, now: F.at(20))
        let moved = try #require(watch.run)
        #expect(moved.isResting && first == [.answer(.init(requestID: request.id, carriedOut: true)), .state(moved)])
        #expect(watch.receive(sent, now: F.at(21)) == first, "the same request twice is answered twice and done once")
        // Meant for a run that is not this one.
        desk = WatchDesk()
        let stray = F.plan()
        #expect(watch.receive(try F.message("request", request, about: stray, link: try #require(watch.linkID)), now: F.at(22))
                == [.answer(.init(requestID: request.id, carriedOut: false))])
    }

    @Test func aFinishedRunIsKeptUntilTheIPhoneSavedIt() throws {
        var (desk, watch) = try F.ready()
        _ = watch.start(now: F.start)
        let finished = try F.finish(&watch)
        #expect(watch.waiting == [finished])
        watch.close()
        #expect(watch.run == nil && watch.waiting == [finished], "closing the last screen let an unsaved workout go")
        // Every contact sends it again until it is saved.
        #expect(watch.receive(try F.context(desk), now: F.start) == [.state(finished)])
        desk.noteSaved(finished.sessionID)
        #expect(watch.receive(try F.message(WatchLink.Kind.saved, WatchNothing(), about: finished, link: desk.linkID), now: F.start).isEmpty)
        #expect(watch.waiting.isEmpty)
    }

    @Test func aRunEndedWithoutLoggingIsNotKept() throws {
        var (_, watch) = try F.ready()
        _ = watch.start(now: F.start)
        let ended = try F.move(&watch) { $0.end(now: F.at(9)) }
        #expect(ended.isDone && !ended.completedNaturally && watch.run == nil && watch.waiting.isEmpty)
    }

    /// Nothing is deleted to make room: at five waiting workouts the watch starts no other.
    @Test func fiveWaitingWorkoutsHoldTheNextStart() throws {
        var desk = WatchDesk(), watch = WatchRunCarrier()
        for round in 1...WatchRunCarrier.maxWaiting {
            #expect(desk.offer(F.plan(names: ["Lift \(round)"], sets: 1)) == true)
            _ = watch.receive(try F.context(desk), now: F.start)
            _ = watch.receive(try F.offer(desk), now: F.start)
            #expect(watch.start(now: F.start) != nil)
            _ = try F.finish(&watch)
        }
        #expect(desk.offer(F.plan()) == true)
        _ = watch.receive(try F.context(desk), now: F.start)
        _ = watch.receive(try F.offer(desk), now: F.start)
        #expect(watch.plan != nil && !watch.canStart && watch.waiting.count == 5)
    }

    /// Taking today's workout on the iPhone costs nothing of yesterday's, which is still waiting to be saved.
    @Test func takingOneSessionLeavesAnotherWaiting() throws {
        var (desk, watch) = try F.ready()
        _ = watch.start(now: F.start)
        let first = try F.finish(&watch)
        #expect(desk.offer(F.plan(names: ["Press"])) == true)
        _ = watch.receive(try F.context(desk), now: F.start)
        #expect(desk.startedHere(try #require(desk.offered?.sessionID)) == true)
        #expect(watch.receive(try F.context(desk), now: F.start) == [.state(first)])
        #expect(watch.waiting == [first] && desk.verdict(on: first, over: nil) == .save)
    }

    @Test func aRunPickedUpOnTheIPhoneIsGoneFromTheWatch() throws {
        var (desk, watch) = try F.ready()
        _ = watch.start(now: F.start)
        let session = try #require(desk.offered?.sessionID)
        #expect(desk.startedHere(session) == true)
        #expect(watch.receive(try F.context(desk), now: F.start).isEmpty)
        #expect(watch.run == nil && watch.continuedOnPhone)
        watch.close()
        #expect(!watch.continuedOnPhone)
    }

    /// Erasing Fernlet on the iPhone starts a new pairing, and the watch erases everything of the old one.
    @Test func aNewPairingErasesTheWatch() throws {
        var (_, watch) = try F.ready()
        _ = watch.start(now: F.start)
        _ = try F.finish(&watch)
        let fresh = WatchDesk()
        #expect(watch.receive(try F.context(fresh), now: F.start).isEmpty)
        var blank = WatchRunCarrier()
        blank.linkID = fresh.linkID
        #expect(watch == blank)
    }

    @Test func aMessageFromANewerFernletAsksForAnUpdate() throws {
        var watch = WatchRunCarrier()
        #expect(watch.receive(try F.message("plan", WatchNothing(), link: UUID(), minReader: 9), now: F.start).isEmpty)
        #expect(watch.needsUpdate)
    }

    @Test func whatTheWatchHoldsSurvivesItsFile() throws {
        var (_, watch) = try F.ready()
        _ = watch.start(now: F.start)
        let store = AppGroupRunStateStore<WatchRunCarrier>(directory: uniqueAppGroupDirectory())
        #expect(!store.hasFile && store.write(watch) && store.hasFile)
        var back = try #require(store.read())
        back.updatedAt = watch.updatedAt
        #expect(back == watch)
    }
}

// MARK: - The iPhone's side

@MainActor
@Suite struct WatchDeskTests {
    private typealias F = WatchLinkFixture

    @Test func everyOfferHasItsOwnHigherGrant() throws {
        var desk = WatchDesk()
        let session = UUID()
        #expect(desk.offer(F.plan(session: session)) == true)
        #expect(desk.context.offer == .init(sessionID: session, planRevision: 1, epoch: 1))
        // The same plan made again keeps its grant, though its steps have new ids.
        #expect(desk.offer(F.plan(session: session)) == false)
        #expect(desk.offer(F.plan(session: session, names: ["Press"])) == true)
        #expect(desk.context.offer == .init(sessionID: session, planRevision: 2, epoch: 2))
        #expect(desk.offer(F.plan()) == true)
        #expect(desk.lastEpoch == 3 && desk.offered?.authority?.planRevision == 1)
        #expect(desk.offer(nil) == true)
        #expect(desk.offer(nil) == false)
        #expect(desk.context.offer == nil)
        #expect(desk.fences.isEmpty, "a changed plan fenced a run the watch may have under way")
    }

    @Test func onlyTheExactPlanAndGrantCountAsReady() throws {
        var desk = WatchDesk()
        #expect(desk.offer(F.plan()) == true)
        let old = try #require(desk.offered)
        #expect(desk.offer(F.plan(session: old.sessionID, names: ["Press"])) == true)
        #expect(desk.noteReady(.about(old, kind: "ready", sender: "watch", linkID: desk.linkID, now: F.start)) == false)
        #expect(!desk.isReady)
        let new = try #require(desk.offered)
        #expect(desk.noteReady(.about(new, kind: "ready", sender: "watch", linkID: desk.linkID, now: F.start)) == true)
        #expect(desk.isReady)
    }

    @Test func aRunCountsByItsGrantThenItsChanges() throws {
        var (desk, watch) = try F.ready()
        let first = try F.begin(&watch)
        #expect(desk.verdict(on: first, over: nil) == .show)
        let second = try F.move(&watch) { $0.markSetDone(now: F.at(10)) }
        #expect(desk.verdict(on: second, over: first) == .show)
        #expect(desk.verdict(on: first, over: second) == .ignore, "a late copy went over a newer one")
        #expect(desk.verdict(on: second, over: second) == .ignore)
        // A grant never issued, and one the phone carries.
        var forged = second
        forged.authority?.epoch = 99
        #expect(desk.verdict(on: forged, over: first) == .ignore)
        forged = second
        forged.authority?.carrierRaw = F.Run.CarrierToken.phone
        #expect(desk.verdict(on: forged, over: first) == .ignore)
        forged.authority = nil
        #expect(desk.verdict(on: forged, over: nil) == .ignore)
        #expect(desk.startedHere(first.sessionID) == true)
        #expect(desk.verdict(on: second, over: nil) == .ignore, "a fenced grant counted")
    }

    @Test func aFinishIsSavedOnceAndAnsweredEveryTime() throws {
        var (desk, watch) = try F.ready()
        let begun = try F.begin(&watch)
        let finished = try F.finish(&watch)
        #expect(desk.verdict(on: finished, over: begun) == .save && desk.verdict(on: finished, over: nil) == .save)
        // While the iPhone has another workout under way, it is logged and that one left alone.
        let own = F.plan()
        #expect(desk.verdict(on: finished, over: own) == .saveQuietly && desk.verdict(on: begun, over: own) == .ignore)
        desk.noteSaved(finished.sessionID)
        #expect(desk.verdict(on: finished, over: nil) == .alreadySaved && desk.verdict(on: begun, over: nil) == .ignore)
        #expect(desk.offered == nil, "a saved workout is still on offer")
    }

    @Test func aRunGivenUpOnlyLeavesTheScreenItIsOn() throws {
        var (desk, watch) = try F.ready()
        let begun = try F.begin(&watch)
        let ended = try F.move(&watch) { $0.end(now: F.at(5)) }
        #expect(desk.verdict(on: ended, over: begun) == .show && desk.verdict(on: ended, over: nil) == .ignore)
        desk.noteSaved(UUID())
    }
}
