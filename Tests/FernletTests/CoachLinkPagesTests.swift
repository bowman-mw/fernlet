import FernletCoachLink
import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet

/// What the coach link pages decide for themselves: which page a link opens, what waits behind it, what a swipe
/// or a lock leaves alone, and the words where a stranger's name must not pass for a coach's.
@MainActor
@Suite("Coach link pages")
struct CoachLinkPagesTests {
    private typealias Bench = CoachLinkTestBench

    private static let oneDay = [[Bench.session("Lower", [Bench.row])]]

    private func presenter(waiting url: URL? = nil) -> CoachLinkPresenter {
        let request = CoachLinkRequest()
        if let url { _ = request.request(from: url) }
        return CoachLinkPresenter(request: request)
    }

    private func refusal(_ presenter: CoachLinkPresenter) -> CoachLinkRefusal? {
        if case .refusal(let refusal) = presenter.sheet?.content { refusal } else { nil }
    }

    private func decision(_ presenter: CoachLinkPresenter) -> CoachLinkDecision? {
        switch presenter.sheet?.content {
        case .decide(let decision), .reviewPlan(let decision): decision
        default: nil
        }
    }

    private func isReview(_ presenter: CoachLinkPresenter) -> Bool {
        if case .reviewPlan = presenter.sheet?.content { true } else { false }
    }

    // MARK: Arrival

    @Test("With the switch off a link gets the plain page, and nothing waits on Move")
    func offRefuses() throws {
        let bench = Bench()
        let url = try Bench.url(Bench.plan(Self.oneDay))
        #expect(try bench.decide(url, Bench.sam).decideLater())
        try CoachLinksFeature.$testOverride.withValue(false) {
            let presenter = presenter(waiting: url)
            presenter.openWaiting(store: bench.store, isDecoy: false, gate: .present, isNewRequest: true)
            #expect(refusal(presenter) == .off)
            #expect(bench.store.coachLinkInbox.waitingPlans(isDecoy: false).isEmpty)
            let kept = try bench.store.coachLinkInbox.contents().waiting.count
            #expect(kept == 1, "off hides it and keeps it")
        }
        #expect(!CoachLinksFeature.isOnInShippingBuilds)
    }

    @Test("A decoy gets the same page and shows nothing that waits")
    func decoyRefuses() throws {
        let bench = Bench()
        let url = try Bench.url(Bench.plan(Self.oneDay))
        #expect(try bench.decide(url, Bench.sam).decideLater())
        CoachLinksFeature.$testOverride.withValue(true) {
            let presenter = presenter(waiting: url)
            presenter.openWaiting(store: bench.store, isDecoy: true, gate: .present)
            #expect(refusal(presenter) == .off)
            #expect(bench.store.coachLinkInbox.waitingPlans(isDecoy: true).isEmpty)
            #expect(bench.store.coachLinkInbox.waitingPlans(isDecoy: false).count == 1)
        }
    }

    @Test("A link waits while something else is up, then opens once")
    func waitsItsTurn() throws {
        let bench = Bench()
        CoachLinksFeature.$testOverride.withValue(true) {
            let presenter = presenter(waiting: URL(string: "fernlet://plan/#v1.nothing"))
            presenter.openWaiting(store: bench.store, isDecoy: false, gate: .hold, isNewRequest: true)
            #expect(!presenter.isUp)
            #expect(!presenter.isWaitingForCover)
            presenter.openWaiting(store: bench.store, isDecoy: false, gate: .waitForCover)
            #expect(presenter.isWaitingForCover)
            presenter.openWaiting(store: bench.store, isDecoy: false, gate: .present)
            #expect(refusal(presenter) == .broken)
            #expect(presenter.isUp)
            #expect(!presenter.isWaitingForCover)
            presenter.sheet = nil
            presenter.openWaiting(store: bench.store, isDecoy: false, gate: .present)
            #expect(!presenter.isUp)
            presenter.openWaiting(store: bench.store, isDecoy: false, gate: .waitForCover)
            #expect(!presenter.isWaitingForCover, "nothing waits any more")
        }
    }

    @Test("A stranger's plan is asked about first; the coach's own goes to its questions")
    func planPages() throws {
        let bench = Bench()
        let url = try Bench.url(Bench.plan(Self.oneDay))
        let link = try CoachLinkReader.read(url)
        for standing in [Bench.stranger, .someoneElse(coachName: "Sam")] {
            let presenter = presenter()
            presenter.show(.plan(link, standing, url: url), url: url, store: bench.store)
            #expect(isReview(presenter))
        }
        let own = presenter()
        own.show(.plan(link, Bench.sam, url: url), url: url, store: bench.store)
        #expect(decision(own) != nil)
        #expect(!isReview(own))
    }

    @Test("An older app says recipe for a recipe link", arguments: [
        ("https://fernlet.com/recipe/#v2.x", true), ("fernlet://recipe/#v2.x", true),
        ("https://fernlet.com/plan/#v2.x", false), ("fernlet://plan#v2.x", false),
    ])
    func updateWords(address: String, isRecipe: Bool) throws {
        let presenter = presenter()
        presenter.show(.needsUpdate, url: try #require(URL(string: address)), store: Bench().store)
        #expect(refusal(presenter) == .needsUpdate(isRecipe: isRecipe))
    }

    // MARK: Closing

    @Test("The saved page follows the sheet, and what waits behind both keeps waiting between them")
    func pageFollowsSheet() throws {
        let bench = Bench()
        let decision = try bench.decide(try Bench.url(Bench.plan(Self.oneDay)), Bench.sam)
        let presenter = presenter()
        presenter.show(.decide(decision))
        presenter.show(.savedPlan(try #require(decision.save())))
        #expect(presenter.sheet == nil)
        #expect(presenter.page == nil)
        #expect(presenter.isUp)
        #expect(presenter.sheetClosed())
        #expect(presenter.page != nil)
        presenter.page = nil
        #expect(!presenter.isUp)
        #expect(!presenter.sheetClosed())
    }

    @Test("A swipe saves nothing, and keeps the answers of a plan that was already waiting")
    func swipe() throws {
        let bench = Bench()
        bench.planSwim(on: 0)
        let url = try Bench.url(Bench.plan(Self.oneDay))
        try CoachLinksFeature.$testOverride.withValue(true) {
            let presenter = presenter()
            presenter.show(.decide(try bench.decide(url)))
            presenter.sheetSwiped(store: bench.store)
            #expect(presenter.sheet == nil)
            #expect(try bench.store.coachLinkInbox.contents().waiting.isEmpty)
            #expect(bench.rows(0).count == 1)

            #expect(try bench.decide(url).decideLater())
            let waiting = try #require(bench.store.coachLinkInbox.waitingPlans(isDecoy: false).first)
            #expect(waiting.unansweredCount == 1)
            presenter.open(waiting, store: bench.store, isDecoy: false)
            let opened = try #require(decision(presenter))
            #expect(!isReview(presenter), "from the card it goes straight to the questions")
            opened.answerAllDays(.keepBoth)
            presenter.sheetSwiped(store: bench.store)
            #expect(bench.store.coachLinkInbox.waitingPlans(isDecoy: false).first?.unansweredCount == 0)
            #expect(bench.rows(0).count == 1)
        }
    }

    @Test("A lock takes the pages away and saves nothing")
    func lockDismisses() throws {
        let bench = Bench()
        let decision = try bench.decide(try Bench.url(Bench.plan(Self.oneDay)), Bench.sam)
        let presenter = presenter()
        presenter.show(.decide(decision))
        presenter.dismissAll()
        #expect(!presenter.isUp)
        #expect(bench.rows(0).isEmpty)
        presenter.show(.decide(decision))
        presenter.show(.savedPlan(try #require(decision.save())))
        presenter.dismissAll()
        #expect(!presenter.sheetClosed(), "the page that was to follow is gone too")
        #expect(!presenter.isUp)
        #expect(bench.rows(0).count == 1, "what was saved stays")
    }

    // MARK: Words

    @Test("Only a coach something vouches for is named")
    func namesNoStranger() {
        #expect(Bench.stranger.coachName == nil)
        #expect(Bench.sam.coachName == "Sam")
        #expect(!CoachLinkCopy.source(Bench.stranger).contains("Sam"))
        for text in [CoachLinkCopy.swap(coach: nil), CoachLinkCopy.useTheirs(coach: nil), CoachLinkCopy.useBackup("Plank", coach: nil),
                     CoachLinkCopy.theirs("Upper", coach: nil), CoachLinkCopy.note(coach: nil)] {
            #expect(!text.isEmpty && !text.contains("Sam"))
        }
        #expect(CoachLinkCopy.claimedName("Riley").contains("“Coach Riley”"))
        #expect(CoachLinkCopy.claimedName("Coach Riley").contains("“Coach Riley”"))
        #expect(!CoachLinkCopy.claimedName(nil).contains("“"))
    }

    @Test("A plan's size is a weekly count only when every week can hold it")
    func planSize() {
        let lift = [Bench.session("Lower", [Bench.row])]
        let walk = [CoachSession(title: "Walk", kind: "cardio", activity: "walking", durationMinutes: 30)]
        #expect(CoachLinkCopy.summary(of: Bench.plan([lift, [], lift, [], lift, [], walk])) == "7 days, 3 a week and a walk")
        #expect(CoachLinkCopy.summary(of: Bench.plan([lift, [], lift, [], lift, [], []])) == "7 days, 3 a week")
        #expect(CoachLinkCopy.summary(of: Bench.plan([lift, [], lift])) == "3 days, 2 workouts")
    }

    @Test("The trail is the first seven days, numbered by the plan or by the calendar")
    func trail() {
        let lift = [Bench.session("Lower", [Bench.row])]
        let plan = Bench.plan(Array(repeating: lift, count: 9))
        #expect(CoachLinkTrail.days(of: plan).map(\.number) == ["1", "2", "3", "4", "5", "6", "7"])
        #expect(CoachLinkTrail.days(of: plan, startingOn: "2026-12-28").map(\.number) == ["28", "29", "30", "31", "1", "2", "3"])
        #expect(CoachLinkTrail.days(of: Bench.plan([lift, [], lift])).map(\.kind) == [.lift, .rest, .lift])
    }

    @Test("Several choices on one day read as sentences")
    func choices() {
        let swim = PlannedWorkout(name: "Swim", split: .cardio, source: .user, mode: .activity, activityType: .swimmingPool,
                                  exercises: "Swim", notes: "", duration: 30)
        let backup = CoachLinkChoice(id: "a", dayKey: "2026-12-21", kind: .usedBackup(backup: "Cable pull-through", insteadOf: "Romanian deadlift"))
        let out = CoachLinkChoice(id: "b", dayKey: "2026-12-23", kind: .leftOut("Bench press"))
        let both = CoachLinkChoice(id: "c", dayKey: "2026-12-23", kind: .keptBoth([swim]))
        #expect(CoachLinkCopy.chosen([backup], coach: "Sam") == "Cable pull-through, not Romanian deadlift")
        #expect(CoachLinkCopy.chosen([out, both], coach: "Sam") == "No Bench press. Your Swim stays too.")
    }

    // MARK: Wiring

    @Test("The root sends coach links first and holds the other sheets back")
    func wiring() throws {
        let app = try RepoRoot.source("App/Fernlet/FernletApp.swift")
        let link = try #require(app.range(of: "CoachLinkRequest.shared.request(from: url) { return }"))
        let widget = try #require(app.range(of: "FernletWidgetLinkRouter.open(url)"))
        #expect(link.lowerBound < widget.lowerBound)
        #expect(app.contains("onContinueUserActivity(NSUserActivityTypeBrowsingWeb)"))
        let root = try RepoRoot.source("App/Fernlet/ContentView.swift")
        #expect(root.components(separatedBy: "coachLinks.isUp").count - 1 == 4)
        #expect(root.components(separatedBy: "coachLinks.dismissAll()").count - 1 == 2)
    }
}
