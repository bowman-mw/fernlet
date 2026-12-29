#if DEBUG
import CryptoKit
import FernletCoachLink
import FernletCoachPairing
import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// DEBUG-only: one page of meeting a coach, or of a saved coach (`FERNLET_UI_TEST_COACH_MEET=<scene>`), on a store in
/// memory. The coach's side runs the real rules, so a tap goes on as it would. `FERNLET_UI_TEST_COACH_MEET_END=1` starts
/// it scrolled to its end, for a picture of what the largest text pushes down.
struct CoachMeetTestScene: View {
    let scene: String
    private let startsAtEnd = ProcessInfo.processInfo.environment["FERNLET_UI_TEST_COACH_MEET_END"] == "1"
    @State private var stage: CoachMeetStage?

    var body: some View {
        ZStack {
            WorldPageBackground().ignoresSafeArea()
            if CoachCheckInStage.scenes.contains(scene) {
                CoachCheckInTestScene(scene: scene)
            } else if let stage {
                if CoachMeetStage.savedScenes.contains(scene) { saved(stage) } else { meeting(stage) }
            }
        }
        .defaultScrollAnchor(startsAtEnd ? .bottom : nil)
        .worldDesignLanguage()
        .task {
            guard stage == nil else { return }
            let made = CoachMeetStage(scene)
            await made?.keepFiles()
            stage = made
            await made?.goOn()
        }
    }

    private func meeting(_ stage: CoachMeetStage) -> some View {
        CoachMeetView(store: stage.store, make: { _ in stage.begin() }, readiness: { nil }, onClose: {})
    }

    private func saved(_ stage: CoachMeetStage) -> some View {
        WorldPanelFrame(panel: .settings, onClose: {}) {
            CoachMeetSavedScene(stage: stage, isPage: !scene.hasPrefix("settings"))
        }
        .overlay {
            if scene == "remove" {
                Color.clear.sheet(isPresented: .constant(true)) {
                    CoachRemoveSheet(name: "Sam", remove: { throw CoachBookProblem.notWritten }, onClose: {}).fernletSheet().worldDesignLanguage()
                }
            }
        }
    }
}

/// Settings with the coaches' rows, and their pages above it.
private struct CoachMeetSavedScene: View {
    let stage: CoachMeetStage
    @State private var path: NavigationPath
    @State private var isConnecting = false
    @State private var copyToShow: CoachCopyPlace?
    private var store: FernletStore { stage.store }

    init(stage: CoachMeetStage, isPage: Bool) {
        self.stage = stage
        _copyToShow = State(initialValue: stage.copyToShow)
        _path = State(initialValue: isPage ? NavigationPath([SettingsRoute.coaches]) : NavigationPath())
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                SettingsHubGroup("Friends") { CoachSettingsRows(store: store, isTiles: true, path: $path, isConnecting: $isConnecting) }.padding(18)
            }
            .fernletPageBackground()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SettingsRoute.self) { _ in CoachesPage(store: store, copyToShow: $copyToShow) }
        }
        .modifier(CoachConnectCover(isOpen: $isConnecting, store: store, make: { _ in stage.begin() }, onSeeCoaches: { path.append(SettingsRoute.coaches) }, onSeeCopy: { copy in
            copyToShow = copy
            path.append(SettingsRoute.coaches)
        }))
    }
}

/// The store, the coach's device and the radio of a scene, brought to where the scene is.
@MainActor final class CoachMeetStage {
    /// The scenes of a meeting, each with the page it is on.
    nonisolated static let pages: [(name: String, page: String)] = [
        ("nobody", "nobody"), ("list", "list"), ("listSaved", "list"), ("listLongName", "list"), ("dialling", "list"),
        ("waiting", "waitingForCoach"), ("scan", "scan"), ("checking", "scan"), ("cameraOff", "cameraOff"),
        ("expired", "codeExpired"), ("compare", "compare"), ("compareWaiting", "compare"), ("compareLongName", "compare"),
        ("declined", "declined"), ("mismatch", "mismatch"), ("stopped", "pairingStopped"), ("stoppedMayComeBack", "pairingStopped"),
        ("notSaved", "notSaved"), ("coachesFull", "coachesFull"), ("paired", "paired"), ("working", "working"), ("arrived", "arrived"), ("arrivedChange", "arrived"), ("arrivedChoose", "arrived"),
        ("arrivedOff", "arrived"), ("cutOff", "cutOff"), ("cutOffMayComeBack", "cutOff"), ("oldSelf", "oldSelf"), ("oldSelfVersion", "oldSelf"),
        ("oldCoach", "oldCoach"), ("unreached", "unreached"), ("removedDevice", "removedDevice"), ("notExpected", "notExpected"),
        ("workingVideos", "working"), ("workingCopy", "working"), ("arrivedVideos", "arrived"), ("arrivedCopy", "arrived"), ("cutOffVideos", "cutOff"),
        ("noRoom", "noRoom"),
        ("same", "sameCoach"), ("sameLongName", "sameCoach"), ("sameYes", "pairedAgain"), ("sameNo", "notSame"),
    ]
    /// The scenes of the saved coaches' pages.
    nonisolated static let savedScenes = ["settings", "settingsFull", "coach", "coachLongName", "coaches", "newPhone", "newPhoneAsk", "remove", "settingsCopy", "coachFiles", "copies", "copyOne", "copy"]
    /// Of those, the ones with a coach's videos and copies on the phone, and how many copies.
    private static let withKeptFiles = ["coachFiles": 2, "copies": 2, "copyOne": 1, "copy": 2]
    /// These stand still: what is on the line is what they show.
    private static let still = ["dialling", "checking", "working", "workingVideos", "workingCopy", "cutOffVideos"]
    /// Files come over in these, which takes until ``bringFiles()`` has returned.
    private static let withFiles = ["workingVideos", "workingCopy", "arrivedVideos", "arrivedCopy", "cutOffVideos", "noRoom", "settingsCopy"]
    private static let mostSteps = 60, mostFileSteps = 4_000
    /// The coach was paired with before, and has another key now.
    private static let withNewKey = ["same", "sameLongName", "sameYes", "sameNo"]

    let scene: String
    let store = CoachLinkSceneStore.make()
    private(set) var coach: CoachDeviceDouble
    private(set) var radio: CoachMeetingDouble
    private let keys = Keys()
    private weak var meeting: CoachMeeting?
    /// The exercises with a video of the coach's, and the videos.
    private let videoIDs = ["Goblet squat": UUID(), "Glute bridge": UUID()]
    private let clipIDs = [UUID(), UUID(), UUID()]

    init?(_ scene: String) {
        guard Self.pages.contains(where: { $0.name == scene }) || Self.savedScenes.contains(scene) else { return nil }
        let long = "Maximiliana-Alexandrina Featherstonehaugh-Cholmondeley"
        let name = scene.hasSuffix("LongName") ? long : "Sam"
        guard let standing = CoachStanding(coach: CoachLinkSceneStore.coachID, edition: 1, receivingKey: nil, removedDevices: []),
              let coach = CoachDeviceDouble(name: name, standing: standing) else { return nil }
        (self.scene, self.coach, radio) = (scene, coach, CoachMeetingDouble(coach: coach))
        store.ageAssurance.clear()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("coach-meet-scene-\(UUID().uuidString)", isDirectory: true)
        store.coachBook = CoachBook(fileURL: folder.appendingPathComponent("Coaches.json"), keys: keys, inbox: store.coachLinkInbox,
                                    phoneMark: { [keys] in keys.phone })
        let free: Int64? = scene == "noRoom" ? 0 : nil
        store.coachFiles = CoachFiles(vault: CoachFileVault(folder: folder.appendingPathComponent("Files", isDirectory: true), key: .inMemory(), freeBytes: { free }))
        if Self.savedScenes.contains(scene) { stageSaved() }
    }

    /// Lets the radio go on by itself, for somebody who taps through a scene.
    func goOn() async {
        // The view makes the meeting as it appears, which may be later than this.
        for _ in 0..<(scene == "settingsCopy" ? 6_000 : 100) where Self.withFiles.contains(scene) && meeting == nil {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
        }
        await bringFiles()
        guard !Self.still.contains(scene) else { return }
        for _ in 0..<36_000 {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            radio.deliver()
        }
    }

    // MARK: A meeting

    /// A meeting on the scene's page, for ``CoachMeetView``.
    func begin() -> CoachMeeting? {
        prepare()
        guard let meeting = open() else { return nil }
        self.meeting = meeting
        switch scene {
        case "nobody", "list", "listSaved", "listLongName": break
        case "settings", "settingsFull": break
        case "dialling", "coachesFull": choose(meeting)
        case "waiting", "declined", "scan", "checking", "cameraOff", "expired", "compare", "compareWaiting", "compareLongName", "mismatch",
             "stopped", "stoppedMayComeBack", "paired", "notSaved", "oldCoach": pair(meeting)
        case _ where Self.withNewKey.contains(scene): pairAnew(meeting)
        default: meet(meeting)
        }
        return meeting
    }

    /// What was before the scene: a coach who is saved, and what the coach's device has.
    private func prepare() {
        let saved = ["listSaved", "dialling", "arrivedChange", "unreached", "removedDevice", "notExpected", "oldSelfVersion"] + Self.withNewKey
        if saved.contains(scene) { pairBefore(handingOver: scene == "arrivedChange" ? [.plan(changed(isLater: false))] : []) }
        if scene == "coachesFull" { pairWithAsManyAsFit() }
        switch scene {
        case "nobody": return
        case "list", "listLongName", "listSaved": radio.neighbours = [CoachListing(id: "dana", name: "Dana", number: "1067")]
        case "removedDevice":
            if let standing = CoachStanding(coach: CoachLinkSceneStore.coachID, edition: 2, receivingKey: nil, removedDevices: [coach.device]) { coach.standing = standing }
        case "notExpected":
            if let other = CoachDeviceDouble(key: coach.key, standing: coach.standing) { replace(with: other) }
        case _ where Self.withNewKey.contains(scene):
            if let other = CoachDeviceDouble(name: coach.name.text, standing: coach.standing) { replace(with: other) }
            return coach.waitForNewPhone()
        case "arrivedChange": changeMine()
        case "arrivedChoose": CoachLinkSceneStore.planOwn("Swim", .swimmingPool, on: 6, store)
        case "arrivedOff": switchOff()
        default: break
        }
        if saved.contains(scene) || scene == "settingsCopy" { coach.waitForKnownPhone() } else { coach.waitForNewPhone() }
    }

    private func pair(_ meeting: CoachMeeting) {
        if scene == "oldCoach" { coach.speaksVersion = 9 }
        choose(meeting)
        radio.deliver()
        if scene == "waiting" { return }
        if scene == "declined" { coach.decline() } else { coach.accept() }
        radio.deliver()
        switch scene {
        case "declined", "scan", "oldCoach": return
        case "cameraOff": return meeting.cameraRefused()
        case "expired": coach.letTimePass(.seconds(301))
        case "stopped", "stoppedMayComeBack": radio.drop()
        default: meeting.scanned(coach.codeText?.text ?? "")
        }
        if scene == "stopped" { radio.neverComesBack() }
        if scene == "checking" { return }
        radio.deliver()
        if scene == "mismatch" { coach.theyAreDifferent() }
        if ["compareWaiting", "paired", "notSaved"].contains(scene) { match(meeting) }
        if scene == "notSaved" { keys.isFull = true }
        if scene == "paired" || scene == "notSaved" { coach.theyMatch() }
        radio.deliver()
    }

    /// The row has a saved coach's name, so the first tap tries the old key, and "Pair again" pairs.
    private func pairAnew(_ meeting: CoachMeeting) {
        choose(meeting)
        radio.deliver()
        meeting.pairAgain()
        radio.deliver()
        coach.waitForNewPhone()
        choose(meeting)
        radio.deliver()
        coach.accept()
        radio.deliver()
        meeting.scanned(coach.codeText?.text ?? "")
        radio.deliver()
        coach.theyMatch()
        match(meeting)
        radio.deliver()
        guard case .sameCoach(let question) = meeting.page, ["sameYes", "sameNo"].contains(scene) else { return }
        meeting.answer(question, isSame: scene == "sameYes")
        radio.deliver()
    }

    /// Everything that comes over, straight after a pairing or from a saved coach.
    private func meet(_ meeting: CoachMeeting) {
        if scene == "unreached" { radio.answer = .isNotThere }
        if scene == "oldSelfVersion" { coach.speaksVersion = 9 }
        for item in things() { coach.give(item) }
        giveFiles()
        choose(meeting)
        guard coach.stage != nil else { return radio.deliver() }
        radio.deliver()
        coach.accept()
        radio.deliver()
        meeting.scanned(coach.codeText?.text ?? "")
        radio.deliver()
        coach.theyMatch()
        match(meeting)
        if Self.withFiles.contains(scene) { return }
        guard ["working", "cutOff", "cutOffMayComeBack"].contains(scene) else { return radio.deliver() }
        for _ in 0..<Self.mostSteps where meeting.items.isEmpty { radio.deliver(atMost: 1) }
        if scene == "working" { return }
        radio.drop()
        if scene == "cutOff" { radio.neverComesBack() }
    }

    private func things() -> [HandOverItem] {
        var plan = CoachLinkSceneStore.easy(store)
        if Self.withFiles.contains(scene) { plan = withVideos(plan) }
        let contents: [CoachLinkContent] = switch scene {
        case "arrivedChange": [.plan(changed(isLater: true)), CoachLinkSceneStore.recipeLink.content]
        case "arrivedChoose": [.plan(CoachLinkSceneStore.winter(store)), CoachLinkSceneStore.recipeLink.content]
        case "unreached", "removedDevice", "notExpected", "oldSelfVersion": []
        default: [.plan(plan), CoachLinkSceneStore.recipeLink.content]
        }
        var items = contents.compactMap { item($0) }
        if ["arrivedCopy", "workingCopy", "settingsCopy"].contains(scene), let copy = sessionCopy() { items.append(copy) }
        guard scene == "oldSelf", let first = items.first else { return items }
        let newer = String(decoding: first.document, as: UTF8.self).replacingOccurrences(of: "\"version\":1", with: "\"version\":99")
        return [HandOverItem(id: first.id, kind: .plan, document: Data(newer.utf8))].compactMap(\.self) + items.dropFirst()
    }

    // MARK: Files

    /// Lets everything come over that the scene shows, a message at a time, as the disk takes its time.
    func bringFiles() async {
        guard Self.withFiles.contains(scene), let meeting else { return }
        for _ in 0..<Self.mostFileSteps where !isThere(meeting) {
            radio.deliver(atMost: 1)
            await meeting.files.settle()
        }
        guard scene == "cutOffVideos" else { return }
        radio.drop()
        radio.neverComesBack()
    }

    private func isThere(_ meeting: CoachMeeting) -> Bool {
        let here = meeting.things.videos.reduce(0) { $0 + $1.here }
        return switch scene {
        case "workingVideos": here >= 14_000_000
        case "cutOffVideos": here >= 16_000_000
        case "workingCopy": meeting.things.files.contains { !$0.isVideo && $0.here > 0 }
        default: meeting.isEverythingHere
        }
    }

    /// Two videos of the exercises in the plan, 21 MB together, or the clips of the copy.
    private func giveFiles() {
        guard Self.withFiles.contains(scene) else { return }
        if let squat = videoIDs["Goblet squat"], let bridge = videoIDs["Glute bridge"] {
            let sizes = scene.hasSuffix("Copy") ? (2_000, 3_000) : (11_000_000, 10_000_000)
            coach.give(Self.movie(sizes.0), as: .coachVideo, id: squat)
            coach.give(Self.movie(sizes.1), as: .coachVideo, id: bridge)
        }
        for (place, clip) in clipIDs.enumerated() where scene.hasSuffix("Copy") { coach.give(Self.movie(4_000_000 + place), as: .clip, id: clip) }
    }

    /// So many bytes that begin as a movie does. No player opens it.
    private static func movie(_ count: Int) -> Data { Data([0, 0, 0, 24]) + Data("ftyp".utf8) + Data(repeating: UInt8(truncatingIfNeeded: count), count: count - 8) }

    private func withVideos(_ plan: CoachPlan) -> CoachPlan {
        var plan = plan
        for day in plan.days.indices {
            for session in plan.days[day].sessions.indices {
                for place in plan.days[day].sessions[session].exercises.indices {
                    let name = plan.days[day].sessions[session].exercises[place].name
                    plan.days[day].sessions[session].exercises[place].coachVideoID = videoIDs[name]
                }
            }
        }
        return plan
    }

    /// Three clips, what to work on, and five measurements.
    private func sessionCopy() -> HandOverItem? {
        guard let day = CalendarDay(year: 2026, month: 12, day: 11) else { return nil }
        let sides = CopyDocument.Clip.Angle.allCases
        let clips = clipIDs.enumerated().map { CopyDocument.Clip(id: $1, day: day, angle: sides[$0 % 2], milliseconds: 9_000) }
        let amounts: [(Measured.What, Int, Amount.Unit)] = [(.bodyWeight, 167_000, .pound), (.waist, 33_500, .inch), (.upperArm, 12_500, .inch), (.plank, 70_000, .second), (.pushUps, 22_000, .count)]
        let measured = amounts.compactMap { what, count, unit in Amount(thousandths: count, unit: unit).flatMap { Measured(what, $0, on: day) } }
        let copy = CopyDocument(id: UUID(), made: 1_796_990_400, exercises: [.init(name: "Goblet squat", workOn: "Push your left knee out on the way up.", clips: Array(clips.prefix(2))),
                                                                              .init(name: "Dumbbell row", workOn: "Keep your hips still at the top.", clips: Array(clips.suffix(1)))], measurements: measured)
        do { return try copy.item() } catch { return nil }
    }

    // MARK: Files that are here already

    /// The keychain can't be read, as on a locked phone.
    func lockKeys(_ isLocked: Bool = true) { keys.isLocked = isLocked }

    /// The copy a scene opens on.
    private(set) var copyToShow: CoachCopyPlace?

    /// Puts videos that play and copies on the phone, as earlier meetings would have.
    func keepFiles() async {
        guard let copies = Self.withKeptFiles[scene] else { return }
        let files = store.coachFiles, coachID = CoachLinkSceneStore.coachID
        do {
            let movie = try await CoachTestMovie.data()
            for id in videoIDs.values { try CoachTestMovie.keep(movie, as: .coachVideo, id: id, from: coachID, in: files.vault) }
            for id in clipIDs { try CoachTestMovie.keep(movie, as: .clip, id: id, from: coachID, in: files.vault) }
            guard let newest = sessionCopy(), let day = CalendarDay(year: 2026, month: 11, day: 27), let clip = clipIDs.last else { return }
            _ = try files.keepCopy(newest, from: coachID)
            let earlier = CopyDocument(id: UUID(), made: 1_795_780_800, exercises: [.init(name: "Glute bridge", workOn: "Push through your heels.",
                                                                                          clips: [.init(id: clip, day: day, angle: .side, milliseconds: 9_000)])])
            if copies > 1 { _ = try files.keepCopy(try earlier.item(), from: coachID) }
            files.refresh()
            if scene == "copy" { copyToShow = CoachCopyPlace(coachID: coachID, id: newest.id) }
        } catch {
            return
        }
    }

    private func item(_ content: CoachLinkContent) -> HandOverItem? {
        let link = CoachLink(coach: CoachLinkCoach(id: coach.standing.coach, name: coach.name.text), content: content)
        do {
            return HandOverItem(id: link.id, kind: link.kind == .plan ? .plan : .recipe, document: try CoachLinkDocuments.data(for: link))
        } catch {
            return nil
        }
    }

    // MARK: Before the scene

    /// Twenty coaches, and then the scene's own.
    private func pairWithAsManyAsFit() {
        let new = coach
        for place in 1...CoachBook.maxCoaches {
            guard let standing = CoachStanding(coach: UUID(), edition: 1, receivingKey: nil, removedDevices: []),
                  let other = CoachDeviceDouble(name: "Dana \(place)", standing: standing) else { return }
            replace(with: other)
            pairBefore()
        }
        replace(with: new)
    }

    /// Pairs all the way, once, and closes that meeting again.
    private func pairBefore(handingOver contents: [CoachLinkContent] = []) {
        coach.waitForNewPhone()
        for content in contents { if let item = item(content) { coach.give(item) } }
        guard let meeting = open() else { return }
        choose(meeting)
        radio.deliver()
        coach.accept()
        radio.deliver()
        meeting.scanned(coach.codeText?.text ?? "")
        radio.deliver()
        coach.theyMatch()
        match(meeting)
        radio.deliver()
        coach.finish()
        radio.deliver()
        meeting.stop()
        radio.deliver()
        let phones = coach.phones
        if let same = CoachDeviceDouble(name: coach.name.text, key: coach.key, standing: coach.standing) {
            phones.forEach(same.know)
            replace(with: same)
        }
    }

    private func replace(with other: CoachDeviceDouble) {
        coach = other
        radio = CoachMeetingDouble(coach: other)
    }

    private func open() -> CoachMeeting? { CoachMeeting.make(store: store, radio: { radio }) }

    private func choose(_ meeting: CoachMeeting) {
        if let row = meeting.rows.first { meeting.choose(row.id) }
    }

    private func match(_ meeting: CoachMeeting) {
        if case .compare(let code, _) = meeting.page { meeting.theyMatch(code) }
    }

    /// The plan with a day 8, and the same after the coach changed that day.
    private func changed(isLater: Bool) -> CoachPlan {
        var plan = CoachLinkSceneStore.easy(store)
        plan.days[0].dayIndex = 8
        if isLater { plan.days[0].sessions[0].exercises[0] = CoachExercise(name: "Leg press", sets: 3, reps: "8-10", restSeconds: 90) }
        return plan
    }

    /// The person changes day 8 too.
    private func changeMine() {
        let day = CoachLinkSceneStore.dayKey(11, store)
        guard var mine = store.loadDay(for: day).plannedWorkouts.first else { return }
        mine.exercises = mine.exercises.replacingOccurrences(of: "Glute bridge - 3 x 15", with: "Glute bridge - 2 x 10")
        store.planWorkout(mine, date: day)
    }

    /// "Receive plans and recipes" is off for this coach.
    private func switchOff() {
        do {
            try CoachLinkReceivingChoices(inbox: store.coachLinkInbox).setReceiving(false, from: coach.standing.coach)
        } catch {
            return
        }
    }

    // MARK: Saved coaches

    private func stageSaved() {
        store.coachBook.refresh()
        if scene == "settingsFull" { return pairWithAsManyAsFit() }
        guard scene != "newPhoneAsk" else {
            pairBefore(handingOver: [.plan(CoachLinkSceneStore.easy(store)), CoachLinkSceneStore.recipeLink.content])
            keys.kept = [:]
            return
        }
        pairBefore(handingOver: [.plan(CoachLinkSceneStore.easy(store)), CoachLinkSceneStore.recipeLink.content])
        if scene == "newPhone" { keys.phone = "the next phone" }
        guard scene == "coaches", let standing = CoachStanding(coach: UUID(), edition: 1, receivingKey: nil, removedDevices: []),
              let dana = CoachDeviceDouble(name: "Dana", number: "1067", standing: standing) else { return }
        replace(with: dana)
        var plan = CoachLinkSceneStore.easy(store)
        plan.planID = UUID()
        plan.title = "Easy return"
        plan.startPolicy = .fixedDate(dayKey: CoachLinkSceneStore.dayKey(20, store))
        pairBefore(handingOver: [.plan(plan)])
    }

    /// The keys of a scene, gone with it, and the phone they are on.
    private final class Keys: CoachKeys {
        var kept: [UUID: Curve25519.Signing.PrivateKey] = [:]
        var phone = "this phone"
        var isFull = false
        var isLocked = false

        func read(_ id: UUID) -> CoachKeyReading { isLocked ? .unreadable : kept[id].map { .found($0) } ?? .absent }
        func save(_ key: Curve25519.Signing.PrivateKey, for id: UUID) throws {
            if isFull { throw CoachBookProblem.keychain }
            kept[id] = key
        }
        func delete(_ id: UUID) { kept[id] = nil }
        func deleteAll() { kept = [:] }
    }
}
#endif
