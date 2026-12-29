import CryptoKit
import FernletCoachLink
import FernletCoachPairing
import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet

/// A plan or a recipe handed over in person, saved the way a text link is.
@MainActor
@Suite(.serialized) struct CoachHandedOverTests {
    private typealias Bench = CoachLinkTestBench

    private nonisolated static let sam = CoachLinkGiver(id: Bench.coachID, name: "Sam")

    private static func link(_ content: CoachLinkContent, addressee: UUID? = nil, name: String = "Not Sam") -> CoachLink {
        CoachLink(coach: CoachLinkCoach(id: Bench.coachID, name: name), addressee: addressee, content: content)
    }

    private static func plan(_ id: UUID = UUID()) -> CoachLink {
        link(.plan(Bench.plan(id: id, [[Bench.session("Upper", [Bench.bench, Bench.row])]])))
    }

    private static func recipe(addressee: UUID? = nil) -> CoachLink {
        link(.recipe(SharedRecipePayload(name: "Lentil soup", servings: 4, notes: "", ingredients: [
            SharedRecipeIngredient(name: "Red lentils", quantity: 1, unit: "cup", protein: 46, carbs: 115, fat: 2),
        ])), addressee: addressee)
    }

    private func take(_ link: CoachLink, in bench: Bench, from coach: CoachLinkGiver = sam, isDecoy: Bool = false) throws -> CoachLinkArrival {
        let document = try CoachLinkDocuments.data(for: link)
        return CoachMeetingFeature.$testOverride.withValue(true) {
            CoachLinkReceiver.take(document, kind: link.kind, id: link.id, from: coach, store: bench.store, isDecoy: isDecoy)
        }
    }

    private func waiting(_ bench: Bench) throws -> [CoachLinkWaiting] { try bench.store.coachLinkInbox.contents().waiting }

    // MARK: Saved

    @Test("A plan with nothing to ask is saved under the name this phone has for the coach")
    func savesAPlan() throws {
        let bench = Bench(), link = Self.plan(), arrival = try take(link, in: bench), saved = try #require(arrival.savedPlan)
        #expect(arrival.handOverReply == .saved && saved.standing == .yourCoach(name: "Sam"))
        #expect(saved.receipt.coachID == Bench.coachID && saved.receipt.coachName == "Sam" && saved.receipt.linkID == link.id)
        let row = try #require(bench.rows(0).first)
        #expect(row.coach?.id == Bench.coachID && row.source == .coach)
        #expect(row.notes.contains("Sam") && !String(describing: bench.rows(0)).contains("Not Sam"))
        #expect(!String(describing: saved.link).contains("Not Sam"))
        #expect(try waiting(bench).isEmpty)
        // Again, and after a relaunch: nothing changes.
        bench.relaunch()
        let again = try take(link, in: bench)
        #expect(again.receipt == saved.receipt && again.handOverReply == .alreadyHad && bench.rows(0).count == 1)
    }

    @Test("A recipe is saved, and again once it was deleted")
    func savesARecipe() throws {
        let bench = Bench(), link = Self.recipe()
        #expect(try take(link, in: bench).handOverReply == .saved)
        #expect(bench.store.recipes.map(\.name) == ["Lentil soup"])
        #expect(try take(link, in: bench).handOverReply == .alreadyHad)
        bench.store.deleteRecipe(try #require(bench.store.recipes.first))
        #expect(try take(link, in: bench).handOverReply == .saved)
    }

    @Test("A text link of the same thing, before or after, is known")
    func sameThingAsALink() throws {
        let bench = Bench(), link = Self.plan()
        #expect(bench.open(try CoachLinkWriter.url(for: link), Bench.sam).savedPlan != nil)
        #expect(try take(link, in: bench).handOverReply == .alreadyHad)
        let other = Bench(), url = try CoachLinkWriter.url(for: link)
        #expect(try take(link, in: other).savedPlan != nil)
        #expect(other.open(url).receipt != nil)
    }

    // MARK: Not taken

    @Test("Switched off, nothing comes in, whether that was before or after the coach's id was known")
    func receivingOff() throws {
        let bench = Bench(), book = CoachBookBench()
        bench.store.coachLinkInbox = book.inbox
        let record = try book.pair("Sam")
        try book.book.setReceiving(false, from: record.id)
        try book.book.keep(try #require(CoachStanding(coach: Bench.coachID, edition: 1, receivingKey: nil, removedDevices: [])), for: record.id)
        let link = Self.plan()
        guard case .receivingOff(Bench.coachID, "Sam", _) = try take(link, in: bench) else {
            Issue.record("switched off before the id was known, it came in")
            return
        }
        try book.book.setReceiving(true, from: record.id)
        #expect(try take(link, in: bench).handOverReply == .saved)
        try book.book.setReceiving(false, from: record.id)
        #expect(try take(Self.recipe(), in: bench).handOverReply == .receivingOff)
        #expect(bench.store.recipes.isEmpty)
    }

    @Test("A document from another coach, of another kind, under another id or cut short is refused")
    func refused() throws {
        let bench = Bench(), link = Self.plan(), document = try CoachLinkDocuments.data(for: link)
        #expect(try take(link, in: bench, from: CoachLinkGiver(id: UUID(), name: "Sam")).handOverReply == .cannotRead)
        CoachMeetingFeature.$testOverride.withValue(true) {
            let tries: [(Data, CoachLinkKind, UUID)] = [(document, .recipe, link.id), (document, .plan, UUID()), (document.dropLast(), .plan, link.id)]
            for (data, kind, id) in tries {
                let arrival = CoachLinkReceiver.take(data, kind: kind, id: id, from: Self.sam, store: bench.store, isDecoy: false)
                #expect(arrival.id == "broken" && arrival.handOverReply == .cannotRead)
            }
            let newer = String(decoding: document, as: UTF8.self).replacingOccurrences(of: "\"version\":1", with: "\"version\":99")
            let arrival = CoachLinkReceiver.take(Data(newer.utf8), kind: .plan, id: link.id, from: Self.sam, store: bench.store, isDecoy: false)
            #expect(arrival.handOverReply == .needsUpdate)
        }
        #expect(try bench.rows(0).isEmpty && waiting(bench).isEmpty)
    }

    @Test("Off, and in a decoy, nothing is read or kept")
    func offAndDecoy() throws {
        let bench = Bench(), link = Self.plan(), document = try CoachLinkDocuments.data(for: link)
        #expect(try take(link, in: bench, isDecoy: true).id == "off")
        for isOn in [true, false] {
            // Links being on doesn't let a hand-over in.
            CoachLinksFeature.$testOverride.withValue(isOn) {
                CoachMeetingFeature.$testOverride.withValue(false) {
                    #expect(CoachLinkReceiver.take(document, kind: .plan, id: link.id, from: Self.sam, store: bench.store, isDecoy: false).id == "off")
                }
            }
        }
        #expect(!FileManager.default.fileExists(atPath: bench.inboxURL.path) && bench.rows(0).isEmpty)
        #expect(!CoachMeetingFeature.isOnInShippingBuilds)
    }

    @Test("A phone that can't write says so and keeps nothing, with or without questions")
    func cannotWrite() throws {
        let bench = Bench(), blocked = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("x".utf8).write(to: blocked)
        bench.store.coachLinkInbox = CoachLinkInbox(fileURL: blocked.appendingPathComponent("Inbox.json"))
        #expect(try take(Self.plan(), in: bench).handOverReply == .couldNotSave)
        #expect(try take(Self.recipe(), in: bench).handOverReply == .couldNotSave)
        #expect(bench.rows(0).isEmpty && bench.store.recipes.isEmpty)
        bench.planSwim(on: 0)
        #expect(try take(Self.plan(), in: bench).handOverReply == .couldNotSave)
        #expect(bench.rows(0).count == 1)
    }

    // MARK: Waiting

    @Test("A plan with questions waits at once, and is finished after a relaunch")
    func waitsAndIsFinished() throws {
        let bench = Bench(), link = Self.plan()
        bench.planSwim(on: 0)
        #expect(try take(link, in: bench).handOverReply == .waiting)
        bench.relaunch()
        let entry = try #require(try waiting(bench).first)
        #expect(try entry.document == CoachLinkDocuments.data(for: link))
        #expect(entry.coachID == Bench.coachID && entry.coachName == "Sam" && entry.unansweredCount == 1)
        try CoachMeetingFeature.$testOverride.withValue(true) {
            let presenter = CoachLinkPresenter(request: CoachLinkRequest())
            presenter.open(entry, store: bench.store, isDecoy: false)
            guard case .decide(let decision) = presenter.sheet?.content else {
                Issue.record("the waiting plan did not open at its questions")
                return
            }
            decision.answerAllDays(.keepBoth)
            presenter.sheetSwiped(store: bench.store)
            #expect(try waiting(bench).first?.unansweredCount == 0 && waiting(bench).first?.document == entry.document)
            // Handed over again, or opened, with every answer given: it still asks before it saves.
            #expect(try take(link, in: bench).handOverReply == .waiting)
            #expect(CoachLinkReceiver.open(try #require(try waiting(bench).first), store: bench.store, isDecoy: false).isPlan)
            #expect(bench.rows(0).count == 1)
            presenter.open(try #require(try waiting(bench).first), store: bench.store, isDecoy: false)
            guard case .decide(let again) = presenter.sheet?.content else { return }
            #expect(again.save() != nil)
        }
        #expect(try bench.rows(0).count == 2 && waiting(bench).isEmpty)
        #expect(try take(link, in: bench).handOverReply == .alreadyHad)
    }

    @Test("Each switch shows its own waiting plans, and a decoy none")
    func whoIsShown() throws {
        let bench = Bench()
        bench.planSwim(on: 0)
        #expect(try bench.decide(try Bench.url(Bench.plan([[Bench.session("Lower", [Bench.row])]]))).decideLater())
        #expect(try take(Self.plan(), in: bench).handOverReply == .waiting)
        for (links, meetings) in [(true, true), (true, false), (false, true), (false, false)] {
            CoachLinksFeature.$testOverride.withValue(links) {
                CoachMeetingFeature.$testOverride.withValue(meetings) {
                    bench.relaunch()
                    bench.store.coachLinkInbox.refresh()
                    let shown = bench.store.coachLinkInbox.waitingPlans(isDecoy: false)
                    #expect(shown.map { $0.document != nil } == (meetings ? [true] : []) + (links ? [false] : []))
                    #expect(bench.store.coachLinkInbox.waitingPlans(isDecoy: true).isEmpty)
                }
            }
        }
        let entry = try #require(try waiting(bench).first)
        CoachMeetingFeature.$testOverride.withValue(true) {
            #expect(CoachLinkReceiver.open(entry, store: bench.store, isDecoy: true).id == "off")
        }
        CoachMeetingFeature.$testOverride.withValue(false) {
            #expect(CoachLinkReceiver.open(entry, store: bench.store, isDecoy: false).id == "off")
        }
    }

    @Test("Something addressed is asked about first, as somebody else's")
    func addressee() throws {
        let bench = Bench(), content = Self.plan().content
        #expect(try take(Self.link(content, addressee: UUID()), in: bench).handOverReply == .waiting)
        let presenter = CoachLinkPresenter(request: CoachLinkRequest()), entry = try #require(try waiting(bench).first)
        CoachMeetingFeature.$testOverride.withValue(true) { presenter.open(entry, store: bench.store, isDecoy: false) }
        guard case .reviewPlan(let decision) = presenter.sheet?.content else {
            Issue.record("it was not asked about")
            return
        }
        #expect(decision.standing == .someoneElse(coachName: "Sam"))
        #expect(decision.dontKeep())
        #expect(try waiting(bench).isEmpty)
        guard case .recipe(_, .someoneElse("Sam"), _) = try take(Self.recipe(addressee: UUID()), in: bench) else {
            Issue.record("an addressed recipe was not asked about")
            return
        }
        #expect(bench.rows(0).isEmpty && bench.store.recipes.isEmpty)
    }

    @Test("The waiting plan is drawn with the coach's name as it is now")
    func renamedCoach() throws {
        let bench = Bench(), book = CoachBookBench(), record = try book.pair("Samira")
        bench.store.coachBook = book.book
        try book.book.keep(try #require(CoachStanding(coach: Bench.coachID, edition: 1, receivingKey: nil, removedDevices: [])), for: record.id)
        bench.planSwim(on: 0)
        #expect(try take(Self.plan(), in: bench).handOverReply == .waiting)
        let entry = try #require(try waiting(bench).first)
        guard case .plan(_, .yourCoach("Samira"), _) = CoachMeetingFeature.$testOverride.withValue(true, operation: {
            CoachLinkReceiver.open(entry, store: bench.store, isDecoy: false)
        }) else {
            Issue.record("it has another name")
            return
        }
    }

    @Test("A full list and another coach's plan are left alone; a plan that can't be saved doesn't wait")
    func leavesOthersAlone() throws {
        let bench = Bench(), link = Self.plan()
        bench.planSwim(on: 0)
        #expect(try take(link, in: bench).handOverReply == .waiting)
        let riley = CoachLinkGiver(id: UUID(), name: "Riley")
        let same = CoachLink(id: link.id, coach: CoachLinkCoach(id: riley.id, name: "Riley"), content: link.content)
        #expect(try take(same, in: bench, from: riley).handOverReply == .cannotRead)
        #expect(try waiting(bench).map(\.coachID) == [Bench.coachID])
        try bench.store.coachLinkInbox.update { kept in
            while kept.waiting.count < CoachLinkInbox.maxWaiting {
                var other = kept.waiting[0]
                (other.digest, other.linkID) = (UUID().uuidString, UUID())
                kept.waiting.append(other)
            }
        }
        let full = try waiting(bench)
        #expect(try take(Self.plan(), in: bench).handOverReply == .couldNotSave)
        #expect(try take(link, in: bench).handOverReply == .waiting)
        #expect(try waiting(bench) == full)
        try bench.store.coachLinkInbox.reset()
        var plan = Bench.plan([[Bench.session("Upper", [Bench.bench])]])
        plan.edits = [CoachPlanEdit(targetID: UUID(), action: .delete)]
        #expect(try take(Self.link(.plan(plan)), in: bench).handOverReply == .waiting)
        #expect(try waiting(bench).isEmpty)
    }

    @Test("An inbox file from before hand-overs still reads")
    func oldFile() throws {
        let entry = CoachLinkWaiting(digest: "a", url: try Bench.url(Bench.plan([[Bench.session("Lower", [Bench.row])]])), keptAt: Date(timeIntervalSince1970: 0),
                                     title: "Plan", coachName: "Sam", startDayKey: "2026-12-26", unansweredCount: 1)
        let text = String(decoding: try JSONEncoder().encode(entry), as: UTF8.self)
        #expect(!text.contains("document") && !text.contains("coachID"))
        #expect(try JSONDecoder().decode(CoachLinkWaiting.self, from: Data(text.utf8)) == entry)
    }
}
