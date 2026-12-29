import CryptoKit
import FernletCoachLink
import FernletCoachPairing
import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet

/// Switches meeting a coach on for a suite's tests, and for nobody else.
struct CoachMeetingOn: SuiteTrait, TestTrait, TestScoping {
    let isRecursive = true

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @concurrent @Sendable () async throws -> Void) async throws {
        try await CoachMeetingFeature.$testOverride.withValue(true) { try await function() }
    }
}

extension Trait where Self == CoachMeetingOn {
    static var coachMeetingOn: Self { Self() }
}

/// A phone with a store, files and keys of its own, and a real coach's side at the other end of a radio in memory. Nothing waits: messages
/// arrive when the test delivers them, and the clock stands until the test moves it.
@MainActor
final class CoachMeetingRig {
    let links: CoachLinkTestBench, bench: CoachBookBench, background = RecordingBackgroundTasks()
    let files: CoachFileBench
    let coach: CoachDeviceDouble, radio: CoachMeetingDouble
    var clock = ContinuousClock.now
    var store: FernletStore { links.store }
    var book: CoachBook { bench.book }
    private var made: CoachMeeting?

    init(coach: CoachDeviceDouble? = nil, over earlier: CoachMeetingRig? = nil) throws {
        (links, bench, files) = (earlier?.links ?? CoachLinkTestBench(), earlier?.bench ?? CoachBookBench(), earlier?.files ?? CoachFileBench())
        self.coach = try coach ?? #require(CoachDeviceDouble())
        // The coach's clock stands too, or on a slow machine their device gives up in the middle of a test.
        self.coach.clock = { [start = ContinuousClock.now] in start }
        radio = CoachMeetingDouble(coach: self.coach)
        store.coachLinkInbox = bench.inbox
        store.coachBook = bench.book
        store.coachFiles = CoachFiles(vault: files.vault())
    }

    /// The meeting, begun at the first use.
    var meeting: CoachMeeting {
        get throws {
            if let made { return made }
            let meeting = try #require(start())
            made = meeting
            return meeting
        }
    }

    var page: CoachMeetingPage { get throws { try meeting.page } }

    func start() -> CoachMeeting? {
        CoachMeeting.make(store: store, radio: { radio }, now: { [unowned self] in clock }, tickEvery: nil, background: background)
    }

    func pass(_ seconds: Int) throws {
        clock += .seconds(seconds)
        try meeting.tick()
    }

    // MARK: Pairing

    /// Taps the only row, or the one with this name.
    func choose(_ name: String? = nil) throws {
        let row = try #require(try meeting.rows.first { name == nil || $0.name == name })
        try meeting.choose(row.id)
    }

    /// The coach waits for somebody new, says yes, and the phone reaches the camera.
    func reachScan() throws {
        coach.waitForNewPhone()
        try choose()
        radio.deliver()
        coach.accept()
        radio.deliver()
        try #require(try page == .scan(isChecking: false))
    }

    func scan() throws {
        try meeting.scanned(try #require(coach.codeText).text)
        radio.deliver()
    }

    /// To the page with the code, which it gives back.
    @discardableResult func reachCompare() throws -> SafetyCode {
        try reachScan()
        try scan()
        return try shownCode()
    }

    func shownCode() throws -> SafetyCode {
        guard case .compare(let code, _) = try page else { throw Unexpected() }
        return code
    }

    /// A pairing all the way, and whatever the coach hands over straight after it.
    func pair() throws {
        let code = try reachCompare()
        coach.theyMatch()
        try meeting.theyMatch(code)
        radio.deliver()
    }

    // MARK: A saved coach

    /// The coach was paired with before.
    @discardableResult func save(_ name: String = "Sam", coachKey: Curve25519.Signing.PrivateKey? = nil) throws -> CoachRecord {
        let key = Curve25519.Signing.PrivateKey()
        if coachKey == nil { coach.know(key.publicKey.rawRepresentation) }
        return try book.pair(CoachBookBench.coach(name, key: coachKey ?? coach.key), key: key)
    }

    /// Connects to the saved coach.
    func meet() throws {
        coach.waitForKnownPhone()
        try choose()
        radio.deliver()
    }

    // MARK: What is handed over

    func plan(_ title: String = "Upper") throws -> HandOverItem { try item(.plan(CoachLinkTestBench.plan([[CoachLinkTestBench.session(title, [CoachLinkTestBench.bench])]]))) }

    func recipe(addressee: UUID? = nil) throws -> HandOverItem {
        try item(.recipe(SharedRecipePayload(name: "Lentil soup", servings: 4, notes: "", ingredients: [
            SharedRecipeIngredient(name: "Red lentils", quantity: 1, unit: "cup", protein: 46, carbs: 115, fat: 2),
        ])), addressee: addressee)
    }

    /// A plan of the coach's with a video for each exercise.
    func plan(videos: [String: UUID]) throws -> HandOverItem {
        let exercises = videos.sorted { $0.key < $1.key }.map { name, video in
            var exercise = CoachExercise(name: name, sets: 3, reps: "8")
            exercise.coachVideoID = video
            return exercise
        }
        return try item(.plan(CoachLinkTestBench.plan([[CoachLinkTestBench.session("Lower", exercises)]])))
    }

    /// So many bytes that begin as a movie does.
    static func movie(_ count: Int, _ seed: UInt8 = 1) -> Data { Data([0, 0, 0, 24]) + Data("ftyp".utf8) + CoachFileBench.bytes(count - 8, seed) }

    /// Lets everything come over, with the time the disk takes.
    func bring() async throws { try await bring { false } }

    /// The same a message at a time, until `isThere`.
    func bring(until isThere: () throws -> Bool) async throws {
        for _ in 0..<2_000 where try !isThere() {
            let before = radio.saidByCoach.count + radio.saidByPhone.count
            radio.deliver(atMost: 1)
            await (try meeting).files.settle()
            if radio.isQuiet, before == radio.saidByCoach.count + radio.saidByPhone.count { return }
        }
    }

    /// Fernlet closed and opened again: another store's front, vault and meeting over the same folders, and the coach's device waits again.
    func relaunch() throws -> CoachMeetingRig {
        bench.relaunch()
        let next = try CoachMeetingRig(coach: coach, over: self)
        coach.waitForKnownPhone()
        return next
    }

    /// Written by another app version.
    func newerPlan() throws -> HandOverItem {
        let plan = try plan(), text = String(decoding: plan.document, as: UTF8.self).replacingOccurrences(of: "\"version\":1", with: "\"version\":99")
        return try #require(HandOverItem(id: plan.id, kind: .plan, document: Data(text.utf8)))
    }

    private func item(_ content: CoachLinkContent, addressee: UUID? = nil) throws -> HandOverItem {
        let link = CoachLink(coach: CoachLinkCoach(id: coach.standing.coach, name: "Sam"), addressee: addressee, content: content)
        return try #require(HandOverItem(id: link.id, kind: link.kind == .plan ? .plan : .recipe, document: CoachLinkDocuments.data(for: link)))
    }

    /// Everything about the coaches that is on the phone.
    func saved() throws -> [String] {
        let kept = try book.records()
        return try kept.map { String(decoding: try JSONEncoder().encode($0.phoneMark), as: UTF8.self) + $0.id.uuidString + $0.coachKey.base64EncodedString() + ($0.coachID?.uuidString ?? "") }
            + bench.keys.kept.map { $0.key.uuidString + $0.value.rawRepresentation.base64EncodedString() }.sorted()
    }

    /// The questions about `id`, as the sheet opens them.
    func decision(on id: UUID) throws -> CoachLinkDecision {
        let presenter = CoachLinkPresenter(request: CoachLinkRequest())
        let question = try #require(try meeting.items.first { $0.id == id }?.question)
        guard case .plan(_, _, let url) = question else { throw Unexpected() }
        presenter.show(question, url: url, store: store)
        guard case .decide(let decision) = presenter.sheet?.content else { throw Unexpected() }
        return decision
    }
}
