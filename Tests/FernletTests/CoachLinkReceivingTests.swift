import FernletCoachLink
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import Fernlet

/// What opening a coach link comes to: saved, refused, already here, waiting, or off.
@MainActor
@Suite(.serialized) struct CoachLinkReceivingTests {
    private typealias Bench = CoachLinkTestBench

    private static func twoDays(_ id: UUID = UUID()) -> CoachPlan {
        Bench.plan(id: id, [[Bench.session("Upper", [Bench.bench, Bench.row])], [], [Bench.session("Core", [Bench.plank])]])
    }

    @Test("A link the Coach app makes becomes a plan here")
    func savesAPlan() throws {
        let bench = Bench()
        let saved = try #require(bench.open(try Bench.url(Self.twoDays()), Bench.sam).savedPlan)
        #expect(saved.workoutCount == 2)
        #expect(saved.days.map(\.dayKey) == [bench.day(0), bench.day(2)])
        #expect(saved.receipt.dayKeys == [bench.day(0), bench.day(2)])
        #expect(saved.receipt.title == "Winter strength")
        #expect(saved.note == "Keep moving.")
        #expect(saved.link.newVideoCount == 2)
        #expect(bench.rows(0).first?.exerciseLines.map { $0.hasPrefix("Bench press - 3 x 8") } == [true, false])
        #expect(bench.rows(0).first?.coach?.id == Bench.coachID)
        #expect(bench.rows(0).first?.source == .coach)
    }

    @Test("The same link again changes nothing, in either form and after a relaunch")
    func sameLinkTwice() throws {
        let bench = Bench()
        let url = try Bench.url(Self.twoDays())
        let saved = try #require(bench.open(url, Bench.sam).savedPlan)
        let before = bench.rows(0)
        bench.relaunch()
        let own = try #require(URL(string: url.absoluteString.replacingOccurrences(of: "https://fernlet.com/", with: "fernlet://")))
        for again in [url, own] {
            let receipt = try #require(bench.open(again, Bench.sam).receipt)
            #expect(receipt == saved.receipt)
            #expect(receipt.startDayKey == bench.day(0))
        }
        // However old the link has become.
        #expect(bench.open(url, now: Date().addingTimeInterval(400 * 86_400)).receipt != nil)
        #expect(bench.rows(0) == before)
    }

    /// Another text for the same link: the last byte's spare bits, which nothing reads, are set differently.
    private static func secondText(of url: URL) throws -> URL {
        let text = url.absoluteString
        let link = try CoachLinkReader.read(url, now: .distantPast)
        let place = text.index(text.endIndex, offsetBy: -2)
        for other in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-" where other != text[place] {
            guard let changed = URL(string: text.replacingCharacters(in: place...place, with: String(other))) else { continue }
            do {
                if try CoachLinkReader.read(changed, now: .distantPast) == link { return changed }
            } catch {
                continue // Not a spare bit.
            }
        }
        return try #require(nil, "no second text for the sample link")
    }

    @Test("One link in two texts is still one link, saved or waiting, however old")
    func twoTexts() throws {
        let url = try #require(URL(string: CoachLinkFixtures.plan))
        let second = try Self.secondText(of: url)
        #expect(CoachLinkReader.digest(url) != CoachLinkReader.digest(second))
        let made = CoachLinkSamples.made
        let late = made.addingTimeInterval(400 * 86_400)

        let waiting = Bench()
        let first = CoachLinkDecision(link: try CoachLinkReader.read(url, now: made), standing: Bench.stranger, url: url, store: waiting.store)
        #expect(first.decideLater())
        #expect(waiting.open(second, now: late).isPlan)
        let again = CoachLinkDecision(link: try CoachLinkReader.read(second, now: made), standing: Bench.stranger, url: second, store: waiting.store)
        #expect(again.decideLater())
        #expect(try waiting.store.coachLinkInbox.contents().waiting.count == 1)
        #expect(first.dontKeep())
        #expect(try waiting.store.coachLinkInbox.contents().waiting.isEmpty)

        let recipe = Bench()
        let recipeURL = try Bench.recipeURL()
        let link = try CoachLinkReader.read(recipeURL)
        let saved = CoachLinkReceipt(digest: "another text", linkID: link.id, kind: .plan, contentID: UUID(), title: "", coachName: "", savedAt: Date())
        try recipe.store.coachLinkInbox.update { $0.receipts = [saved] }
        #expect(recipe.open(recipeURL, Bench.sam, now: late).receipt == saved)
        #expect(recipe.store.recipes.isEmpty)
    }

    @Test("The shipping switch is off, and off refuses without keeping anything")
    func off() throws {
        #expect(!CoachLinksFeature.isOnInShippingBuilds)
        let bench = Bench()
        let url = try Bench.url(Self.twoDays())
        CoachLinksFeature.$testOverride.withValue(false) {
            #expect(CoachLinkReceiver.open(url, store: bench.store, isDecoy: false, standing: Bench.sam).id == "off")
            #expect(CoachLinkReceiver.turnOnAndOpen(url, coachID: Bench.coachID, store: bench.store, isDecoy: false).id == "off")
            // Not even a damaged one is told apart: it isn't read.
            #expect(URL(string: "https://fernlet.com/plan/#v1.x").map { CoachLinkReceiver.open($0, store: bench.store, isDecoy: false).id } == "off")
        }
        #expect(!FileManager.default.fileExists(atPath: bench.inboxURL.path))
        #expect(bench.rows(0).isEmpty)
    }

    @Test("A decoy is the same as off, and shows nothing that waits")
    func decoy() throws {
        let bench = Bench()
        let url = try Bench.url(Self.twoDays())
        #expect(bench.open(url, Bench.sam, isDecoy: true).id == "off")
        #expect(!FileManager.default.fileExists(atPath: bench.inboxURL.path))
        #expect(try bench.decide(url).decideLater())
        CoachLinksFeature.$testOverride.withValue(true) {
            #expect(bench.store.coachLinkInbox.waitingPlans(isDecoy: true).isEmpty)
            #expect(bench.store.coachLinkInbox.waitingPlans(isDecoy: false).count == 1)
        }
        CoachLinksFeature.$testOverride.withValue(false) {
            #expect(bench.store.coachLinkInbox.waitingPlans(isDecoy: false).isEmpty)
        }
    }

    @Test("A coach switched off stays off under a new name, and turning them on opens the link")
    func receivingOff() throws {
        let bench = Bench()
        let choices = CoachLinkReceivingChoices(inbox: bench.store.coachLinkInbox)
        try choices.setReceiving(false, from: Bench.coachID)
        let url = try Bench.url(Self.twoDays(), name: "Samira Coaching")
        guard case .receivingOff(let coachID, let name, let kept) = bench.open(url, Bench.sam) else {
            Issue.record("a switched-off coach's link was opened")
            return
        }
        #expect(coachID == Bench.coachID)
        #expect(name == "Samira Coaching")
        #expect(kept == url)
        #expect(bench.rows(0).isEmpty)
        #expect(bench.open(try Bench.url(Self.twoDays(), coachID: UUID())).isPlan, "somebody else's links are not affected")
        let opened = CoachLinksFeature.$testOverride.withValue(true) {
            CoachLinkReceiver.turnOnAndOpen(url, coachID: coachID, store: bench.store, isDecoy: false, standing: Bench.sam)
        }
        #expect(opened.savedPlan != nil)
        #expect(try choices.isReceiving(from: Bench.coachID))
    }

    @Test("A link tapped while the app is closed is held, and opened once")
    func heldUntilReady() throws {
        let request = CoachLinkRequest()
        let url = try Bench.url(Self.twoDays())
        #expect(!request.request(from: try #require(URL(string: "https://fernlet.com/privacy/"))))
        #expect(request.consume() == nil)
        #expect(request.request(from: url))
        #expect(request.consume() == url)
        #expect(request.consume() == nil)
        #expect(request.request(from: url))
        request.clearPendingRequest()
        #expect(request.consume() == nil)
    }

    @Test("A cut, newer or old link is refused and keeps nothing")
    func refused() throws {
        let bench = Bench()
        let text = try Bench.url(Self.twoDays()).absoluteString
        let cut = try #require(URL(string: String(text.dropLast(20))))
        let newer = try #require(URL(string: text.replacingOccurrences(of: "#v1.", with: "#v2.")))
        let old = try Bench.url(Self.twoDays(), made: Date().addingTimeInterval(-91 * 86_400))
        #expect(bench.open(cut, Bench.sam).id == "broken")
        #expect(bench.open(newer, Bench.sam).id == "needsUpdate")
        guard case .expired(.plan) = bench.open(old, Bench.sam) else {
            Issue.record("an old link opened")
            return
        }
        #expect(bench.rows(0).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: bench.inboxURL.path))
    }

    @Test("A link nobody signed is a stranger's, and a stranger's plan never saves by itself")
    func alwaysAStranger() throws {
        let bench = Bench()
        let url = try Bench.url(Self.twoDays())
        #expect(CoachLinkStanding.stranger(of: try CoachLinkReader.read(url)) == .stranger(claimedName: "Sam"))
        guard case .plan(let link, let standing, _) = bench.open(url) else {
            Issue.record("a stranger's plan did not ask")
            return
        }
        #expect(standing == .stranger(claimedName: "Sam"))
        #expect(bench.rows(0).isEmpty)
        #expect(bench.open(url, .someoneElse(coachName: "Sam")).isPlan)
        // Kept anyway: the coach the link names is not written on the workout as if it were proven.
        #expect(CoachLinkDecision(link: link, standing: standing, url: url, store: bench.store).save() != nil)
        #expect(bench.rows(0).first?.coach?.id == nil)
    }

    @Test("Deciding later survives a relaunch with its answers, and keeps one copy")
    func decideLater() throws {
        let bench = Bench()
        bench.store.settings.workoutProfile.avoidedMovements = [.push]
        bench.planSwim(on: 0)
        let made = Date().addingTimeInterval(-89 * 86_400)
        let url = try Bench.url(Self.twoDays(), made: made)
        #expect(bench.open(url, Bench.sam).isPlan, "there are questions")
        let first = try bench.decide(url, Bench.sam)
        first.answer(try #require(first.exerciseQuestions.first), .leaveOut)
        #expect(first.decideLater())
        #expect(first.decideLater())
        bench.relaunch()
        let kept = try bench.store.coachLinkInbox.contents()
        #expect(kept.waiting.count == 1)
        #expect(kept.waiting.first?.unansweredCount == 1)
        #expect(kept.waiting.first?.coachName == "Sam")
        #expect(bench.rows(0).map(\.name) == ["Swim"])
        // It expired in the message, not here.
        #expect(bench.open(url, Bench.sam, now: Date().addingTimeInterval(30 * 86_400)).isPlan)
        let again = try bench.decide(url, Bench.sam)
        #expect(again.unansweredCount == 1)
        again.answer(try #require(again.dayQuestions.first), .keepBoth)
        #expect(again.save() != nil)
        #expect(try bench.store.coachLinkInbox.contents().waiting.isEmpty)
        #expect(bench.rows(0).map(\.name) == ["Swim", "Upper"])
    }

    @Test("Not keeping a waiting plan takes it off the list")
    func dontKeep() throws {
        let bench = Bench()
        let decision = try bench.decide(try Bench.url(Self.twoDays()))
        #expect(decision.decideLater())
        #expect(decision.dontKeep())
        #expect(try bench.store.coachLinkInbox.contents().waiting.isEmpty)
    }

    @Test("The inbox stays bounded, oldest out first")
    func bounded() throws {
        let bench = Bench()
        let url = try Bench.url(Self.twoDays())
        try bench.store.coachLinkInbox.update { kept in
            kept.waiting = (0..<30).map {
                CoachLinkWaiting(digest: "\($0)", url: url, keptAt: Date(), title: "", coachName: "", startDayKey: "", unansweredCount: 0)
            }
            kept.receipts = (0..<250).map {
                CoachLinkReceipt(digest: "\($0)", kind: .plan, contentID: UUID(), title: "", coachName: "", savedAt: Date())
            }
        }
        let kept = try bench.store.coachLinkInbox.contents()
        #expect(kept.waiting.map(\.digest) == (0..<20).map(String.init))
        #expect(kept.receipts.count == 200)
    }

    @Test("Deleting everything clears the inbox")
    func deleteEverything() async throws {
        let bench = Bench()
        let url = try Bench.url(Self.twoDays())
        #expect(bench.open(url, Bench.sam).savedPlan != nil)
        #expect(try bench.decide(try Bench.url(Self.twoDays())).decideLater())
        try CoachLinkReceivingChoices(inbox: bench.store.coachLinkInbox).setReceiving(false, from: UUID())
        #expect(FileManager.default.fileExists(atPath: bench.inboxURL.path))
        _ = await bench.store.deleteAllData(includingHealthKitSamples: false)
        #expect(!FileManager.default.fileExists(atPath: bench.inboxURL.path))
        #expect(try bench.store.coachLinkInbox.contents() == CoachLinkInboxContents())
    }

    @Test("A receipt that can't be written puts the plan back, and says so")
    func inboxFailure() throws {
        let bench = Bench()
        let swim = bench.planSwim(on: 0)
        let url = try Bench.url(Self.twoDays())
        // A file where the inbox's folder should be: reading finds nothing kept, writing fails.
        let blocked = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("x".utf8).write(to: blocked)
        bench.store.coachLinkInbox = CoachLinkInbox(fileURL: blocked.appendingPathComponent("Inbox.json"))
        let decision = try bench.decide(url)
        decision.answer(try #require(decision.dayQuestions.first), .swap)
        #expect(decision.save() == nil)
        #expect(decision.saveProblem == .notSaved)
        #expect(bench.rows(0) == [swim])
        #expect(bench.rows(2).isEmpty)
        #expect(!decision.decideLater())
        // Once it can be written, the same decision saves.
        bench.relaunch()
        #expect(decision.save() != nil)
        #expect(bench.rows(0).map(\.name) == ["Upper"])
    }

    @Test("An inbox that can't be read refuses the link instead of saving it twice")
    func unreadableInbox() throws {
        let bench = Bench()
        try FileManager.default.createDirectory(at: bench.inboxURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: bench.inboxURL)
        #expect(bench.open(try Bench.url(Self.twoDays()), Bench.sam).id == "notSaved")
        #expect(bench.open(try Bench.recipeURL(), Bench.sam).id == "notSaved")
        #expect(bench.rows(0).isEmpty)
        #expect(bench.store.recipes.isEmpty)
    }

    @Test("A recipe is saved once, undone, and saved again")
    func recipe() throws {
        let bench = Bench()
        let url = try Bench.recipeURL()
        guard case .recipe(let link, let standing, let kept) = bench.open(url) else {
            Issue.record("a stranger's recipe did not ask")
            return
        }
        #expect(bench.store.recipes.isEmpty)
        let saved = try #require(CoachLinkSaver.saveRecipe(link, url: kept, standing: standing, into: bench.store))
        #expect(bench.store.recipes.map(\.name) == ["Lentil soup"])
        bench.relaunch()
        #expect(bench.open(url).receipt?.contentID == saved.recipe.id)
        #expect(bench.store.recipes.count == 1)
        #expect(CoachLinkSaver.undo(saved, in: bench.store))
        #expect(bench.store.recipes.isEmpty)
        guard case .savedRecipe(let again) = bench.open(url, Bench.sam) else {
            Issue.record("the coach's own recipe did not save by itself")
            return
        }
        #expect(bench.store.recipes.map(\.id) == [again.recipe.id])
        // Deleted by the person, the link brings it back.
        bench.store.deleteRecipe(again.recipe)
        guard case .recipe = bench.open(url) else {
            Issue.record("a deleted recipe can't be saved again")
            return
        }
    }
}
