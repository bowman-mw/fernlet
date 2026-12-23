import FernletDomainModel
import FernletFoundation
import FernletPersistence
import Foundation
import HealthKitGateway
import Testing
@testable import Fernlet

/// Bottles, feelings and breathing sessions logged on the watch, both ends together (watch plan step 11, picks A, C, H and
/// I): the iPhone's store, and the watch app's own ``WatchEveryday`` and ``WatchRunCarrier``, over a line that can be cut.
/// WatchConnectivity itself is not here, so nothing in this file is proof on a watch.
@MainActor
@Suite(.serialized)
struct WatchLoggedTests {
    /// The line, cut or whole. What is sent while it is cut waits as the system would keep it: the latest pair one way, and
    /// what was queued the other way.
    @MainActor final class Line {
        @MainActor final class End: WatchTransport {
            var onMessage: ((Data) -> Void)?
            var onChange: (() -> Void)?
            var hasCounterpart = true
            var isReachable = true
            var onSend: ((Data, WatchDelivery) -> Bool)?
            var onDrop: (() -> Void)?
            func start() {}
            func send(_ data: Data, as delivery: WatchDelivery) -> Bool { onSend?(data, delivery) ?? false }
            func dropLogged() { onDrop?() }
        }

        let phone = End(), watch = End()
        var carrier = WatchRunCarrier()
        var everyday: WatchEveryday
        let folder: URL
        var isCut = false
        /// The latest pair for the watch, and the bytes the watch last answered a context for.
        private var pair: (context: Data, list: Data?)?
        private var lastContext: Data?
        /// What the watch queued for the iPhone.
        private(set) var queued: [Data] = []
        /// Every message in order of sending, for the watch and for the iPhone.
        private(set) var toWatch: [WatchMessageHead] = []
        private(set) var lists: [WatchListBody] = []
        private(set) var toPhone: [Data] = []

        init(folder: URL) {
            self.folder = folder
            everyday = WatchEveryday(transport: watch, container: folder.appendingPathComponent("shared"), directory: folder.appendingPathComponent("own"))
            phone.onSend = { [unowned self] in fromPhone($0, $1) }
            watch.onSend = { [unowned self] in fromWatch($0, $1) }
            watch.onDrop = { [unowned self] in queued = [] }
        }

        private func fromPhone(_ data: Data, _ delivery: WatchDelivery) -> Bool {
            switch delivery {
            case .latest: pair = (data, nil)
            case .latestWithList(let list): pair = (data, list)
            default: return !isCut
            }
            if case .message(let head, _) = WatchLink.read(data) { toWatch.append(head) }
            if let list = pair?.list, case .message(_, let opened) = WatchLink.read(list),
               let body = WatchLink.body(WatchListBody.self, of: opened) { lists.append(body) }
            if !isCut { bringPair() }
            return true
        }

        private func fromWatch(_ data: Data, _ delivery: WatchDelivery) -> Bool {
            guard case .logged = delivery else { return false }
            toPhone.append(data)
            if isCut { queued = [data] } else { phone.onMessage?(data) }
            return true
        }

        /// What the keeper does with a context and the list beside it (`WatchRunKeeper.receive`).
        func bringPair() {
            guard let pair else { return }
            if pair.context != lastContext {
                lastContext = pair.context
                _ = carrier.receive(pair.context, now: Date())
                everyday.belong(to: carrier.linkID)
                _ = everyday.sendLogged()
            }
            if let list = pair.list, case .message(let head, let opened) = WatchLink.read(list) { everyday.hear(head, opened) }
        }

        /// The line is whole again: what waited arrives, the watch's queue first when `watchFirst`.
        func meet(watchFirst: Bool = true) {
            isCut = false
            let waiting = queued
            queued = []
            if watchFirst { waiting.forEach { phone.onMessage?($0) } }
            bringPair()
            if !watchFirst { waiting.forEach { phone.onMessage?($0) } }
        }

        /// The watch app was closed and opened again.
        func relaunchWatch() {
            everyday = WatchEveryday(transport: watch, container: folder.appendingPathComponent("shared"), directory: folder.appendingPathComponent("own"))
            everyday.belong(to: carrier.linkID)
            lastContext = nil
        }
    }

    @MainActor final class Health: WatchMindfulSaving {
        private(set) var saved: [DateInterval] = []
        var failure: (any Error)?
        func saveMindfulSession(start: Date, end: Date) async throws {
            if let failure { throw failure }
            saved.append(DateInterval(start: start, end: end))
        }
    }

    /// The real store, whose writes can be made to fail.
    @MainActor final class Failing: @MainActor FernletRepository {
        private let real: any FernletRepository
        var fails = false
        init(_ real: any FernletRepository) { self.real = real }
        func loadSnapshot(todayKey: String) -> FernletSnapshot { real.loadSnapshot(todayKey: todayKey) }
        func saveSnapshot(_ snapshot: SanitizedSnapshot) -> Bool { !fails && real.saveSnapshot(snapshot) }
        func updateDay(_ day: SanitizedDay, for dateKey: String, todayKey: String) -> Bool {
            !fails && real.updateDay(day, for: dateKey, todayKey: todayKey)
        }
        func storageDescription() -> String { real.storageDescription() }
        func loadAllDays() -> [String: FernletDay] { real.loadAllDays() }
        func loadTierTwoMemories() -> [TierTwoMemoryRecord] { real.loadTierTwoMemories() }
        func loadDay(for dateKey: String, todayKey: String) -> FernletDay { real.loadDay(for: dateKey, todayKey: todayKey) }
    }

    private let directory = uniqueAppGroupDirectory()
    private let health = Health()
    private var today: String { FernletDate.dayKey(for: Date()) }

    private func linked() -> (store: FernletStore, line: Line) {
        let store = makeTestStore(appGroupDirectory: directory), line = Line(folder: directory.appendingPathComponent("watch"))
        store.activateWidgetBridge()
        store.startWatchLink(over: line.phone, mindful: health)
        line.phone.onChange?()
        return (store, line)
    }

    /// The same over a store whose writes can be made to fail.
    private func linkedToFailing() throws -> (store: FernletStore, line: Line, disk: Failing) {
        var made: Failing?
        let store = makeTestStoreWithRepositories(appGroupDirectory: directory, wrapRepository: { real in
            let failing = Failing(real)
            made = failing
            return failing
        }).store
        let line = Line(folder: directory.appendingPathComponent("watch"))
        store.activateWidgetBridge()
        store.startWatchLink(over: line.phone, mindful: health)
        line.phone.onChange?()
        return (store, line, try #require(made))
    }

    private func shown(_ line: Line) -> WatchToday { line.everyday.today(at: Date()) }

    /// Lets what a finished breathing session set off run: a few turns, no clock.
    private func settle(until done: () -> Bool) async {
        for _ in 0..<200 where !done() { await Task.yield() }
    }

    // MARK: The list

    @Test func theListSaysWhatTheWidgetsShowAndGoesOnlyWhenItChanges() throws {
        let (store, line) = linked()
        let list = try #require(line.lists.last?.list)
        #expect(list == store.listForWatch())
        #expect(list.dayKey == today && list.bottles == 0 && list.target == 4 && list.state == store.liveCompanionState.rawValue)
        let count = line.lists.count, contexts = line.toWatch
        store.publishWidgetSnapshot()
        store.sendListToWatch()
        #expect(line.lists.count == count, "the same list went twice")
        store.setTodayBottleCount(2)
        store.flushPendingSnapshotSave()
        #expect(line.lists.count == count + 1 && shown(line).bottles == 2)
        // The context beside it went again as it was, so nothing else on the line changed.
        #expect(line.toWatch.last == contexts.last)
    }

    /// Nothing that is not on the approved list can be read in what is sent, whatever the day holds.
    @Test func whatWasNotApprovedIsNotInTheMessage() throws {
        let (store, line) = linked()
        store.addJournal(text: "a very private sentence about today", tag: .hard)
        store.flushPendingSnapshotSave()
        let sent = String(decoding: try JSONEncoder().encode(try #require(line.lists.last)), as: UTF8.self)
        for banned in ["private", "hard", "score", "heart", "protein", "carbs", "macro", "weight", "journal", "emotion", "stamp"] {
            #expect(!sent.lowercased().contains(banned), "the list says \(banned)")
        }
    }

    @Test func aDecoySendsTheWidgetsListAndNothingElse() throws {
        let (store, line) = linked()
        store.watchLink.nextMinutes = 40
        store.sendListToWatch()
        let before = try #require(line.lists.last?.list), context = line.toWatch.last
        store.duressSessionActive = true
        store.setTodayBottleCount(3)
        store.flushPendingSnapshotSave()
        let list = try #require(line.lists.last?.list), widget = try #require(store.publishedWidgetSnapshot())
        #expect(list.bottles == 3 && list.bottles == widget.bottleCount && list.state == widget.companionStateRaw)
        #expect(list.name == widget.companionName && list.look == widget.companionLook.map(WatchSproutLook.init) && list.dayKey == widget.dateKey)
        #expect(list.nextMinutes == before.nextMinutes && list.isRestDay == before.isRestDay)
        #expect(line.toWatch.last == context, "a new context went out in a decoy")
    }

    // MARK: Water

    @Test func aBottleCountsAtOnceAndOnce() throws {
        let (store, line) = linked()
        line.isCut = true
        #expect(line.everyday.tapWater(1) && line.everyday.tapWater(1) && line.everyday.tapWater(-1) && line.everyday.tapWater(1))
        #expect(shown(line).bottles == 2 && shown(line).isWaitingForPhone && store.day.bottleCount == 0)
        line.meet()
        #expect(store.day.bottleCount == 2 && shown(line).bottles == 2 && !shown(line).isWaitingForPhone)
        // The same messages again, oldest last, change nothing.
        line.toPhone.reversed().forEach { line.phone.onMessage?($0) }
        #expect(store.day.bottleCount == 2 && shown(line).bottles == 2)
        // Nor after the iPhone's app was opened again.
        #expect(WatchPhoneLink(directory: directory).open()?.got.count == 4)
        #expect(line.everyday.tapWater(-1) && line.everyday.tapWater(-1) && !line.everyday.tapWater(-1))
        #expect(store.day.bottleCount == 0 && shown(line).bottles == 0)
    }

    /// Whichever comes first, the list or the taps, the watch never shows a tap twice nor drops one.
    @Test(arguments: [true, false]) func theNumberNeverFlickers(watchFirst: Bool) {
        let (store, line) = linked()
        line.isCut = true
        #expect(line.everyday.tapWater(1))
        // Meanwhile two on the iPhone: its list, without the watch's tap, is on its way.
        store.setTodayBottleCount(2)
        store.flushPendingSnapshotSave()
        #expect(shown(line).bottles == 1)
        line.meet(watchFirst: watchFirst)
        #expect(store.day.bottleCount == 3 && shown(line).bottles == 3 && !shown(line).isWaitingForPhone)
    }

    /// A list that left before the tap arrived is shown with the tap on top, until one that counts it comes.
    @Test func aListFromBeforeTheTapKeepsIt() throws {
        let (_, line) = linked()
        line.isCut = true
        #expect(line.everyday.tapWater(1))
        var list = WatchListTests.list()
        list.dayKey = today
        list.bottles = 5
        let head = WatchMessageHead(kind: WatchLink.Kind.list, sender: GuidedWorkoutRunState.CarrierToken.phone,
                                    linkID: try #require(line.carrier.linkID), sentAt: Date())
        let written = WatchLink.read(try WatchLink.write(head, WatchListBody(list: list)))
        guard case .message(_, let opened) = written else {
            Issue.record("the list did not open")
            return
        }
        line.everyday.hear(head, opened)
        #expect(shown(line).bottles == 6 && shown(line).isWaitingForPhone)
    }

    @Test func aBottleIsFiledOnTheDayItWasTapped() {
        let (store, line) = linked()
        let yesterday = Date().addingTimeInterval(-86_400), key = FernletDate.dayKey(for: yesterday)
        line.isCut = true
        #expect(line.everyday.tapWater(1, at: yesterday) && line.everyday.tapWater(1, at: yesterday) && line.everyday.tapWater(1))
        #expect(shown(line).bottles == 1 && line.everyday.today(at: yesterday).bottles == 2)
        line.relaunchWatch()
        line.everyday.refresh()
        #expect(shown(line).isWaitingForPhone, "midnight threw a waiting bottle away")
        line.meet()
        #expect(store.loadDay(for: key).bottleCount == 2 && store.day.bottleCount == 1 && !shown(line).isWaitingForPhone)
    }

    /// The watch's midnight can come a moment before the iPhone's: the tap waits for it, and one of no day at all is let go.
    @Test func aBottleOfTomorrowWaitsAndNonsenseGoes() {
        let (store, line) = linked()
        #expect(line.everyday.tapWater(1, at: Date().addingTimeInterval(86_400)))
        #expect(line.everyday.shared.taps.count == 1 && store.day.bottleCount == 0)
        let odd = WatchWaterTap(id: UUID(), dayKey: "someday", change: 1, at: Date())
        let far = WatchWaterTap(id: UUID(), dayKey: "2999-01-01", change: 1, at: Date())
        store.takeLoggedFromWatch(WatchLoggedBody(water: [odd, far]))
        #expect(store.day.bottleCount == 0 && store.watchLink.desk?.has(odd.id) == true && store.watchLink.desk?.has(far.id) == true)
    }

    /// As a widget's tap in a decoy, which goes on the real day.
    @Test func aDecoyTakesABottle() {
        let (store, line) = linked()
        store.duressSessionActive = true
        #expect(line.everyday.tapWater(1))
        #expect(store.day.bottleCount == 1 && shown(line).bottles == 1 && !shown(line).isWaitingForPhone)
        store.duressSessionActive = false
        #expect(store.day.bottleCount == 1)
    }

    /// An App Intent's tap is kept whatever the line does, and handed over when there is one.
    @Test func anIntentsTapIsHandedOver() async {
        let (store, line) = linked()
        #expect(await line.everyday.tapWaterAndHandOver(1))
        #expect(store.day.bottleCount == 1)
        let alone = WatchEveryday(transport: Line.End(), container: directory.appendingPathComponent("a"), directory: directory.appendingPathComponent("b"))
        #expect(await alone.tapWaterAndHandOver(1))
        #expect(alone.today(at: Date()).bottles == 1)
    }

    /// Once handed over it is not sent again and again, with an answer or without one.
    @Test(arguments: [true, false]) func anIntentsTapIsSentOnce(answered: Bool) async {
        let (_, line) = linked()
        if !answered { line.isCut = true }
        #expect(await line.everyday.tapWaterAndHandOver(1))
        #expect(line.toPhone.count == 1)
    }

    /// A tap on the iPhone's own widget, not counted yet, does not go from sight because the watch spoke.
    @Test func aTapWaitingInTheWidgetStays() throws {
        let (store, line) = linked()
        #expect(store.pendingWidgetActionQueue.append(PendingWidgetAction(
            id: UUID(), dateKey: today, action: PendingWidgetAction.waterPlusOne, createdAt: Date())))
        #expect(line.everyday.tapWater(1))
        #expect(store.day.bottleCount == 2 && shown(line).bottles == 2 && !store.hasUndrainedWidgetActions)
        #expect(try #require(store.publishedWidgetSnapshot()).bottleCount == 2)
    }

    // MARK: A save that fails

    /// The watch keeps what the iPhone could not write, shows the right number meanwhile, and lets go once it is written.
    @Test(arguments: [true, false]) func whatIsNotSavedStaysOnTheWatch(watchSpeaksFirst: Bool) throws {
        let (store, line, disk) = try linkedToFailing()
        disk.fails = true
        #expect(line.everyday.tapWater(1) && line.everyday.feel(.good))
        // Nothing the iPhone does meanwhile, and no message come again, makes the watch delete them.
        store.sendListToWatch()
        store.publishWidgetSnapshot()
        line.phone.onChange?()
        line.toPhone.forEach { line.phone.onMessage?($0) }
        #expect(line.everyday.shared.taps.count == 1 && line.everyday.kept.feelings.count == 1)
        #expect(shown(line).bottles == 1 && shown(line).isWaitingForPhone)
        disk.fails = false
        if watchSpeaksFirst {
            line.everyday.refresh()
        } else {
            store.scheduleSnapshotSave()
            #expect(store.flushPendingSnapshotSave())
        }
        #expect(line.everyday.shared.taps.isEmpty && line.everyday.kept.feelings.isEmpty && shown(line).bottles == 1)
        let day = disk.loadDay(for: today, todayKey: today)
        #expect(day.bottleCount == 1 && day.journals.count == 1 && store.day.bottleCount == 1 && store.day.journals.count == 1)
    }

    /// The same for a bottle of a day gone by, which is written at once.
    @Test func aBottleOfYesterdayNotSavedComesAgain() throws {
        let (store, line, disk) = try linkedToFailing()
        let yesterday = Date().addingTimeInterval(-86_400), key = FernletDate.dayKey(for: yesterday)
        disk.fails = true
        #expect(line.everyday.tapWater(1, at: yesterday))
        #expect(line.everyday.shared.taps.count == 1 && store.loadDay(for: key).bottleCount == 0)
        disk.fails = false
        line.everyday.refresh()
        #expect(line.everyday.shared.taps.isEmpty && store.loadDay(for: key).bottleCount == 1)
        line.toPhone.forEach { line.phone.onMessage?($0) }
        #expect(store.loadDay(for: key).bottleCount == 1)
    }

    /// A long time apart: the answer names all of one message, however much was in it.
    @Test func everyIdOfALongMessageIsNamed() {
        let (store, line) = linked()
        line.isCut = true
        for tap in 0..<41 { #expect(line.everyday.tapWater(tap.isMultiple(of: 2) ? 1 : -1)) }
        #expect(line.everyday.feel(.good))
        line.meet()
        #expect(store.day.bottleCount == 1 && shown(line).bottles == 1 && !shown(line).isWaitingForPhone)
        #expect(line.toPhone.count == 42, "the watch had to send what was left over again")
    }

    // MARK: A feeling

    @Test func aFeelingIsFiledOnceAndLeavesTheWatch() throws {
        let (store, line) = linked()
        #expect(line.everyday.feel(.quiet))
        let entry = try #require(store.day.journals.last)
        #expect(entry.tag == .quiet && entry.isQuickMood && entry.text.isEmpty && store.previousJournals.first?.id == entry.id)
        #expect(line.everyday.kept.feelings.isEmpty)
        // A second one the same day changes the first, as on the iPhone.
        #expect(line.everyday.feel(.bright))
        #expect(store.day.journals.count == 1 && store.day.journals.last?.tag == .bright && store.previousJournals.first?.tag == .bright)
        line.toPhone.forEach { line.phone.onMessage?($0) }
        #expect(store.day.journals.count == 1 && store.day.journals.last?.tag == .bright)
        // Never in what the widgets can read.
        let file = try Data(contentsOf: line.folder.appendingPathComponent("shared/" + WatchSharedFile.name))
        #expect(!String(decoding: file, as: UTF8.self).contains("bright"))
    }

    @Test func aFeelingThatComesLateLeavesANewerOne() {
        let (store, line) = linked()
        let morning = Date().addingTimeInterval(-3_600)
        store.logQuickMood(.good)
        line.isCut = true
        #expect(line.everyday.feel(.hard, at: morning))
        // Changed again on the iPhone in place: its entry keeps the date it had.
        store.logQuickMood(.tired)
        line.meet()
        #expect(store.day.journals.map(\.tag) == [.tired] && line.everyday.kept.feelings.isEmpty)
    }

    @Test func aFeelingOfYesterdayGoesOnYesterday() {
        let (store, line) = linked()
        let yesterday = Date().addingTimeInterval(-86_400), key = FernletDate.dayKey(for: yesterday)
        line.isCut = true
        #expect(line.everyday.feel(.neutral, at: yesterday) && line.everyday.feel(.good))
        line.meet()
        #expect(store.loadDay(for: key).journals.map(\.tag) == [.neutral] && store.day.journals.map(\.tag) == [.good])
        #expect(store.previousJournals.map(\.tag) == [.good])
    }

    // MARK: Breathing

    @Test func aBreathingSessionIsSavedOnce() async throws {
        let (store, line) = linked()
        let end = Date()
        #expect(line.everyday.breathed(.relax, minutes: 3, endedAt: end))
        line.toPhone.forEach { line.phone.onMessage?($0) }
        await settle { line.everyday.kept.breaths.isEmpty }
        #expect(health.saved.count == 1 && line.everyday.kept.breaths.isEmpty)
        let saved = try #require(health.saved.first)
        // Ten whole breaths of 19 seconds, as the iPhone's own session is saved: not the three minutes chosen.
        #expect(saved.duration == 190 && abs(saved.end.timeIntervalSince(end)) < 1)
        line.toPhone.forEach { line.phone.onMessage?($0) }
        await settle { false }
        #expect(health.saved.count == 1)
        #expect(!line.everyday.breathed(.box, minutes: 0) && !line.everyday.breathed(.box, minutes: 4))
        _ = store
    }

    /// The person does not share Mindfulness: that settles it, and the watch lets it go. A save that failed does not.
    @Test func aClosedGateSettlesItAndAFailureTriesAgain() async {
        let (store, line) = linked()
        health.failure = HealthKitServiceError.sharingTurnedOff
        #expect(line.everyday.breathed(.box, minutes: 1))
        await settle { line.everyday.kept.breaths.isEmpty }
        #expect(line.everyday.kept.breaths.isEmpty && health.saved.isEmpty)
        health.failure = CocoaError(.fileWriteUnknown)
        line.isCut = true
        #expect(line.everyday.breathed(.box, minutes: 2))
        line.toPhone.last.map { line.phone.onMessage?($0) }
        await settle { store.watchLink.savingBreaths.isEmpty }
        #expect(line.everyday.kept.breaths.count == 1)
        health.failure = nil
        line.meet()
        await settle { line.everyday.kept.breaths.isEmpty }
        #expect(health.saved.count == 1 && line.everyday.kept.breaths.isEmpty)
    }

    /// A session cut off on its way to Apple Health, by Fernlet closing, is not said to be had. While Health keeps failing,
    /// the iPhone and the watch do not go on sending each other the same.
    @Test func aSessionNotSettledIsNotSaidToBeHad() async throws {
        let (store, line) = linked()
        for _ in 0..<40 { #expect(line.everyday.tapWater(1) && line.everyday.tapWater(-1)) }
        health.failure = CocoaError(.fileWriteUnknown)
        let lists = line.lists.count
        #expect(line.everyday.breathed(.box, minutes: 1))
        let breath = try #require(line.everyday.kept.breaths.first)
        #expect(WatchPhoneLink(directory: directory).open()?.has(breath.id) == false, "noted before Apple Health had it")
        await settle { store.watchLink.savingBreaths.isEmpty }
        await settle { false }
        #expect(line.lists.count == lists && line.everyday.kept.breaths.count == 1)
        health.failure = nil
        line.everyday.refresh()
        await settle { line.everyday.kept.breaths.isEmpty }
        #expect(health.saved.map(\.duration) == [64] && line.everyday.kept.breaths.isEmpty)
    }

    @Test func theWatchRemembersHowYouBreathe() {
        let (_, line) = linked()
        line.everyday.choseBreathing(.relax, minutes: 3)
        line.relaunchWatch()
        #expect(line.everyday.kept.pattern == .relax && line.everyday.kept.minutes == 3)
    }

    // MARK: A decoy

    /// A feeling and a breathing session wait on the watch while a decoy is open, with nothing said, and come by themselves
    /// once it ends, once.
    @Test func aDecoyLeavesFeelingsAndBreathingOnTheWatch() async {
        let (store, line) = linked()
        store.duressSessionActive = true
        await settle { false }
        let lists = line.lists.count
        #expect(line.everyday.feel(.hard) && line.everyday.breathed(.box, minutes: 1))
        #expect(line.everyday.kept.feelings.count == 1 && line.everyday.kept.breaths.count == 1)
        #expect(line.lists.count == lists, "the iPhone answered in a decoy")
        #expect(!shown(line).isWaitingForPhone, "the watch says something waits")
        #expect(store.day.journals.isEmpty && store.visibleJournals(of: store.day).isEmpty && health.saved.isEmpty)
        store.duressSessionActive = false
        await settle { line.everyday.kept.breaths.isEmpty && line.everyday.kept.feelings.isEmpty }
        #expect(line.everyday.kept.feelings.isEmpty && line.everyday.kept.breaths.isEmpty)
        #expect(store.day.journals.map(\.tag) == [.hard] && health.saved.count == 1)
    }

    // MARK: Delete Everything

    /// Fernlet erased on the iPhone: the watch hears of another pairing, and nothing of step 11 is left there, not in the
    /// widgets' file, the app's own, or on its way.
    @Test func deleteEverythingLeavesNothingOnTheWatch() throws {
        let (store, line) = linked()
        store.settings.companionName = "Moss"
        store.publishWidgetSnapshot()
        #expect(shown(line).name == "Moss")
        line.isCut = true
        line.everyday.choseBreathing(.relax, minutes: 3)
        #expect(line.everyday.tapWater(1) && line.everyday.feel(.good) && line.everyday.breathed(.relax, minutes: 3))
        #expect(!line.queued.isEmpty)
        #expect(store.watchLink.wipe())
        line.isCut = false
        line.bringPair()
        #expect(line.everyday.shared == WatchShared(linkID: line.carrier.linkID) && line.queued.isEmpty)
        #expect(line.everyday.kept.feelings.isEmpty && line.everyday.kept.breaths.isEmpty && line.everyday.kept.pattern == .box)
        let file = WatchSharedFile(directory: line.folder.appendingPathComponent("shared"))
        #expect(try #require(file.read()) == WatchShared(linkID: line.carrier.linkID))
        // One that was on its way belongs to the old pairing.
        line.toPhone.forEach { line.phone.onMessage?($0) }
        #expect(store.day.bottleCount == 0 && store.day.journals.isEmpty && store.watchLink.desk?.got.isEmpty == true)
    }

    /// A bottle tapped before the watch and the iPhone first spoke is kept for that iPhone.
    @Test func aBottleBeforeThePairingIsKept() {
        let line = Line(folder: directory.appendingPathComponent("watch"))
        #expect(line.everyday.tapWater(1) && line.toPhone.isEmpty)
        let store = makeTestStore(appGroupDirectory: directory)
        store.startWatchLink(over: line.phone)
        line.phone.onChange?()
        #expect(store.day.bottleCount == 1 && !shown(line).isWaitingForPhone)
    }
}

/// Where a feeling from the watch goes among a day's entries (pick H).
@MainActor
@Suite struct WatchFeelingRuleTests {
    private static let noon = WatchListTests.at(12)

    private func entry(_ hour: Int, _ tag: FeelingTag, written: Bool = false) -> JournalEntry {
        JournalEntry(text: written ? "words" : "", tag: tag, date: WatchListTests.at(hour), isQuickMood: !written)
    }

    private func place(_ entries: [JournalEntry], changedAt: Date? = nil) -> WatchFeelingRule.Place {
        let feeling = WatchFeeling(id: UUID(), dayKey: WatchListTests.day, tag: "good", at: Self.noon)
        return WatchFeelingRule.place(of: feeling, among: entries) { _ in changedAt }
    }

    @Test func aFeelingTakesItsPlaceInTheDay() {
        #expect(place([]) == .insert(0))
        #expect(place([entry(9, .tired)]) == .change(0))
        #expect(place([entry(9, .tired, written: true)]) == .insert(1))
        #expect(place([entry(9, .tired), entry(10, .hard, written: true)]) == .insert(2))
        // A newer one of any kind is never changed.
        #expect(place([entry(15, .hard)]) == .leave)
        #expect(place([entry(9, .tired), entry(15, .hard)]) == .leave)
        #expect(place([entry(15, .hard, written: true)]) == .insert(0))
        #expect(place([entry(9, .tired), entry(15, .hard, written: true)]) == .change(0))
    }

    @Test func aCheckInChangedSinceIsNewer() {
        #expect(place([entry(9, .tired)], changedAt: WatchListTests.at(14)) == .leave)
        #expect(place([entry(9, .tired)], changedAt: WatchListTests.at(11)) == .change(0))
    }

    /// Text that sealing took off an entry does not make it a check-in.
    @Test func anEntryWithoutItsWordsIsNoCheckIn() {
        #expect(place([JournalEntry(text: "", tag: .hard, date: WatchListTests.at(9))]) == .insert(1))
    }

    @Test func theSameFeelingTwiceIsOne() {
        let feeling = WatchFeeling(id: UUID(), dayKey: WatchListTests.day, tag: "good", at: Self.noon)
        let filed = JournalEntry(id: feeling.id, text: "", tag: .good, date: Self.noon, isQuickMood: true)
        #expect(WatchFeelingRule.place(of: feeling, among: [filed]) { _ in nil } == .leave)
    }
}
