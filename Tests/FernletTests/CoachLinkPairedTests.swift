import CryptoKit
import FernletCoachLink
import FernletCoachPairing
import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet

/// A paired coach's links on the phone: whose each one is, and the link that brings the coach's new key for check-ins.
///
/// The links in ``CoachAppLinks`` were made by the Coach app's own code.
@MainActor
@Suite("A paired coach's links", .serialized)
struct CoachLinkPairedTests {
    private typealias Bench = CoachLinkTestBench
    private typealias Sent = CoachAppLinks

    /// A phone paired with Sam, who has handed something over.
    @MainActor private struct Phone {
        let bench = Bench(), coaches = CoachBookBench(), record: CoachRecord
        var store: FernletStore { bench.store }
        var book: CoachBook { coaches.book }

        /// - Parameters:
        ///   - address: What Sam calls this person; nil on a phone that hasn't heard yet.
        ///   - hasMet: Whether Sam has ever handed anything over, so that their id is known.
        init(key: Curve25519.Signing.PrivateKey? = nil, address: UUID? = Sent.alex, name: String = "Sam", hasMet: Bool = true) throws {
            record = try coaches.book.pair(CoachBookBench.coach(name, key: try key ?? Sent.key()), key: .init())
            bench.store.coachBook = coaches.book
            if hasMet { try coaches.book.keep(Phone.standing(edition: 1), for: record.id) }
            if let address { try coaches.book.keepAddress(address, for: record.id) }
        }

        static func standing(edition: UInt32, key: ReceivingKey? = nil) throws -> CoachStanding {
            try #require(CoachStanding(coach: Sent.coach, edition: edition, receivingKey: try (key ?? CoachLinkPairedTests.receivingKey()).bytes, removedDevices: []))
        }

        func on<T>(_ isOn: Bool = true, _ body: () throws -> T) rethrows -> T {
            try CoachLinksFeature.$testOverride.withValue(true) { try CoachMeetingFeature.$testOverride.withValue(isOn, operation: body) }
        }

        func open(_ address: String, meetingsOn: Bool = true) throws -> CoachLinkArrival {
            let url = try #require(URL(string: address))
            return on(meetingsOn) { CoachLinkReceiver.open(url, store: store, isDecoy: false, now: Sent.made) }
        }

        /// The page or the sheet that a tapped key link comes to.
        func tap(_ url: URL, isDecoy: Bool = false) -> CoachLinkPresenter {
            let request = CoachLinkRequest(), presenter = CoachLinkPresenter(request: request)
            #expect(request.request(from: url))
            on { presenter.openWaiting(store: store, isDecoy: isDecoy, gate: .present) }
            return presenter
        }

        /// What the next check-in is locked to.
        func currentKey() throws -> ReceivingKey? { AcceptedKey.current(for: try book.known(record.id), try book.acceptedKey(for: record.id)) }
    }

    private nonisolated static func receivingKey() throws -> ReceivingKey { ReceivingPrivateKey(try .generate()).publicHalf }

    private static func keyLink(_ standing: CoachStanding, by key: Curve25519.Signing.PrivateKey) throws -> URL {
        try #require(CoachKeyLink.url(for: try NewKeyNotice(of: standing, signedBy: CoachLastingKey(key))))
    }

    private func page(_ presenter: CoachLinkPresenter) -> CoachLinkNewKey? {
        if case .newKey(let key) = presenter.page { key } else { nil }
    }

    private func refusal(_ presenter: CoachLinkPresenter) -> CoachLinkRefusal? {
        if case .refusal(let refusal) = presenter.sheet?.content { refusal } else { nil }
    }

    // MARK: Whose a plan or a recipe is

    @Test("Made for this person by their coach, a plan and a recipe save by themselves, under the name saved here")
    func mine() throws {
        let phone = try Phone(name: "Samira")
        let saved = try #require(try phone.open(Sent.plan).savedPlan)
        #expect(saved.standing == .yourCoach(name: "Samira") && saved.receipt.isFromPairedCoach == true && saved.receipt.coachID == Sent.coach)
        #expect(phone.store.loadDays().values.flatMap(\.plannedWorkouts).allSatisfy { $0.coach?.id == Sent.coach })
        guard case .savedRecipe(let soup) = try phone.open(Sent.recipe) else {
            Issue.record("the recipe did not save")
            return
        }
        #expect(soup.standing == .yourCoach(name: "Samira") && phone.store.recipes.map(\.name) == ["Lentil soup"])
        // The same link again changes nothing, and the page may now say whose it is.
        let again = try phone.open(Sent.plan)
        #expect(again.receipt == saved.receipt)
        let url = try #require(URL(string: Sent.plan))
        guard case .sheet(.alreadyHave(_, "Samira"?)) = phone.on(true, { CoachLinkPresenter.destination(of: again, url: url, store: phone.store) }) else {
            Issue.record("the page doesn't name the coach")
            return
        }
    }

    @Test("Made for another trainee, it is asked about and saves nothing")
    func someoneElses() throws {
        let phone = try Phone(address: UUID())
        guard case .plan(_, .someoneElse("Sam"), _) = try phone.open(Sent.plan), case .recipe(_, .someoneElse("Sam"), _) = try phone.open(Sent.recipe) else {
            Issue.record("it was not taken as somebody else's")
            return
        }
        #expect(phone.store.recipes.isEmpty && phone.bench.rows(0).isEmpty)
        #expect(CoachLinkReviewCopy.title(.someoneElse(coachName: "Sam")) == "Meant for someone else")
    }

    @Test("Signed with a key the coach had before, or by nobody this phone knows, it is a stranger's")
    func strangers() throws {
        let another = try Phone(key: Curve25519.Signing.PrivateKey()), unmet = try Phone(hasMet: false), paired = try Phone()
        for arrival in [try another.open(Sent.plan), try unmet.open(Sent.plan), try paired.open(Sent.unaddressed), try paired.open(Sent.plan, meetingsOn: false)] {
            guard case .plan(let link, .stranger(nil), _) = arrival else {
                Issue.record("it was not a stranger's: \(arrival.id)")
                return
            }
            #expect(link.coach?.name == "")
        }
        // The coach paired again with a new key: the link signed with the old one is nobody's from then on.
        let phone = try Phone(), next = Curve25519.Signing.PrivateKey()
        #expect(try phone.open(Sent.recipe).id.hasPrefix("savedRecipe"))
        let held = CoachHeldPairing(record: CoachRecord(id: UUID(), coachKey: next.publicKey.rawRepresentation, name: "Sam", pairedAt: Date(), phoneMark: ""), key: .init())
        try phone.book.replace(with: held, standing: Phone.standing(edition: 1))
        guard case .plan(_, .stranger, _) = try phone.open(Sent.plan) else {
            Issue.record("the old key still counted")
            return
        }
    }

    @Test("A phone that hasn't heard what the coach calls it says so, and asks")
    func cannotTell() throws {
        let phone = try Phone(address: nil)
        guard case .plan(let link, .cannotTellWhose("Sam"), let url) = try phone.open(Sent.plan) else {
            Issue.record("it was taken for somebody's")
            return
        }
        let presenter = CoachLinkPresenter(request: CoachLinkRequest())
        presenter.show(.plan(link, .cannotTellWhose(coachName: "Sam"), url: url), url: url, store: phone.store)
        guard case .reviewPlan = presenter.sheet?.content else {
            Issue.record("it didn't ask first")
            return
        }
        // The next hand-over says it, and then the same link is this person's.
        try phone.book.keepAddress(Sent.alex, for: phone.record.id)
        #expect(try phone.open(Sent.plan).savedPlan != nil)
    }

    @Test("Switched off, a coach's links stay out under the name saved here; coaches that can't be read stop a link")
    func offAndUnreadable() throws {
        let phone = try Phone()
        phone.store.coachLinkInbox = phone.coaches.inbox
        try phone.book.setReceiving(false, from: phone.record.id)
        guard case .receivingOff(Sent.coach, "Sam", _) = try phone.open(Sent.plan) else {
            Issue.record("it came in")
            return
        }
        try phone.book.setReceiving(true, from: phone.record.id)
        try Data("not json".utf8).write(to: phone.coaches.fileURL)
        #expect(try phone.open(Sent.plan).id == "notSaved")
    }

    @Test("Handed over and addressed to what the coach calls this person, it is theirs")
    func inPerson() throws {
        let phone = try Phone()
        let link = CoachLink(coach: CoachLinkCoach(id: Sent.coach, name: ""), addressee: Sent.alex, content: .plan(Bench.plan([[Bench.session("Upper", [Bench.row])]])))
        let arrival = phone.on {
            CoachLinkReceiver.take((try? CoachLinkDocuments.data(for: link)) ?? Data(), kind: .plan, id: link.id, from: CoachLinkGiver(id: Sent.coach, name: "Sam"),
                                   store: phone.store, isDecoy: false)
        }
        #expect(arrival.savedPlan != nil)
    }

    // MARK: The coach's new key

    @Test("The key from the coach's own link counts once its number is typed, and a wrong number changes nothing")
    func newKey() throws {
        let phone = try Phone(), before = try #require(try phone.currentKey()), url = try #require(URL(string: Sent.keyLink))
        let sent = try CoachKeyLink.read(url).receivingKey, key = try #require(page(phone.tap(url)))
        #expect(key.step == .ask && key.replacesKey && key.coachName == "Sam" && sent != before)
        #expect(try phone.currentKey() == before, "the link alone changes nothing")
        let wrong = Sent.keyNumber == "000000" ? "000001" : "000000"
        #expect(phone.on { key.check(wrong, in: phone.store) } == nil && key.step == .wrong)
        #expect(try phone.currentKey() == before)
        key.askAgain()
        #expect(phone.on { key.check(Sent.keyNumber, in: phone.store) } == nil && key.step == .matches)
        #expect(try phone.currentKey() == sent)
        phone.coaches.relaunch()
        #expect(try phone.currentKey() == sent, "it is in the file")
        // Again: it is here already, and nobody types anything.
        phone.store.coachBook = phone.book
        #expect(page(phone.tap(url))?.step == .matches)
    }

    @Test("A key link from anybody else, or with an older key, changes nothing")
    func notTheirs() throws {
        let theirs = try #require(URL(string: Sent.keyLink))
        for phone in [try Phone(key: Curve25519.Signing.PrivateKey()), try Phone(hasMet: false)] {
            let before = try phone.currentKey()
            #expect(refusal(phone.tap(theirs)) == .off)
            #expect(try phone.currentKey() == before && phone.book.acceptedKey(for: phone.record.id) == nil)
        }
        let phone = try Phone(), before = try phone.currentKey()
        let forged = try Self.keyLink(Phone.standing(edition: 9), by: Curve25519.Signing.PrivateKey()), old = try Self.keyLink(Phone.standing(edition: 0), by: Sent.key())
        #expect(refusal(phone.tap(forged)) == .off, "signed by somebody else in the coach's name")
        #expect(refusal(phone.tap(old)) == .off, "older than what the coach said in person")
        #expect(try phone.currentKey() == before && phone.book.acceptedKey(for: phone.record.id) == nil)
    }

    @Test("The same key with a higher edition is kept without a question")
    func sameKey() throws {
        let phone = try Phone(), key = try #require(try phone.currentKey())
        let again = try Self.keyLink(Phone.standing(edition: 5, key: key), by: Sent.key())
        #expect(page(phone.tap(again))?.step == .matches)
        #expect(try phone.book.acceptedKey(for: phone.record.id)?.edition == 5 && phone.currentKey() == key)
    }

    @Test("Off, in a decoy, cut or newer, a key link gets its plain page; a coach removed meanwhile gets nothing")
    func refusals() throws {
        let phone = try Phone(), url = try #require(URL(string: Sent.keyLink))
        #expect(refusal(phone.tap(url, isDecoy: true)) == .off)
        CoachLinksFeature.$testOverride.withValue(false) {
            #expect({ if case .sheet(.refusal(.off)) = CoachLinkReceiver.openKey(url, store: phone.store, isDecoy: false) { true } else { false } }())
        }
        let cut = try #require(URL(string: String(Sent.keyLink.dropLast(9)))), newer = try #require(URL(string: Sent.keyLink.replacingOccurrences(of: "#v1.", with: "#v2.")))
        #expect(refusal(phone.tap(cut)) == .broken && refusal(phone.tap(newer)) == .keyNeedsUpdate)
        let key = try #require(page(phone.tap(url)))
        try phone.book.remove(phone.record.id)
        #expect(phone.on { key.check(Sent.keyNumber, in: phone.store) } == .off && key.step == .ask)
    }

    @Test("A key that couldn't be written says so, and the old one still counts")
    func notWritten() throws {
        let phone = try Phone(), before = try phone.currentKey(), url = try #require(URL(string: Sent.keyLink)), key = try #require(page(phone.tap(url)))
        try phone.coaches.block("Coaches.json")
        #expect(phone.on { key.check(Sent.keyNumber, in: phone.store) } == .notSaved && key.step == .ask)
        try phone.coaches.block("Coaches.json", false)
        #expect(try phone.currentKey() == before)
    }

    @Test("The boxes take six digits, whichever way they are written")
    func digits() {
        #expect(CoachLinkNumberField.digits(in: "482 917") == "482917" && CoachLinkNumberField.digits(in: "4829170") == "482917")
        #expect(CoachLinkNumberField.digits(in: "٤٨٢a½") == "482" && CoachLinkNumberField.digits(in: "").isEmpty)
    }
}
