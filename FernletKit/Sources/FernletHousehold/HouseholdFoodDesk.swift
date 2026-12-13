// HouseholdFoodDesk.swift
// FernletHousehold
//
// One device's products and foods and its household, put together (household step 2e): a small sibling of the recipe desk. The
// store's save paths write acts down here (`HouseholdFoodDesk+Acts.swift`); after each refresh the desk carries them out,
// looks at what arrived, and works out what to ask. Screens read ``listing(names:wait:)``, scans and searches ``index``.
//
// IN THIS ORDER, after every opening (plan section 18, rule 1): read, put, send. No act goes up before a refresh has finished
// since Fernlet came to the front. The desk never writes the person's foods: what belongs there comes back as a value, for the
// store to write in an act of the person's.

import FernletDomainModel
import FernletFoundation
import Foundation

/// The household's products and foods at work on one device.
@MainActor
public final class HouseholdFoodDesk {
    /// The household's foods as last read.
    public private(set) var shelf: HouseholdFoodShelf
    /// What this device remembers.
    public internal(set) var ledger: HouseholdFoodLedger
    /// What to ask the person now. Worked out after a refresh only.
    public private(set) var questions: [HouseholdFoodQuestion] = []
    /// What became of each food's last acts, by item, while there is something to say of it: a newer Fernlet's row, or a food
    /// that can't be shared.
    public internal(set) var outcomes: [HouseholdItemID: HouseholdFoodOutcome] = [:]
    /// What stands in for a name somebody else wrote that holds a word Fernlet doesn't show, as the app says it. Set before the
    /// first reading.
    public var hiddenName = ""
    /// Called after the shelf, the ledger or the questions changed: hand ``index`` to the food catalog and draw again.
    public var onChanged: (@MainActor () -> Void)?
    /// Called after acts were carried out: the refresher sends them with the person's edits.
    public var onCarriedOut: (@MainActor () -> Void)?

    let session: HouseholdSession
    weak var book: (any HouseholdFoodBookReading)?
    let filing: any HouseholdFoodFiling
    let drawer: HouseholdDrawerSession?
    let now: @MainActor () -> Date
    /// What each own shared food said when the store last took the household's words before a save: a save that changed nothing
    /// is no act. Used once.
    var saidBeforeSave: [UUID: HouseholdPartDigest] = [:]
    private var answered: Set<HouseholdItemID> = []
    private var saved: HouseholdFoodLedger?
    /// Whether a refresh has finished since Fernlet came to the front.
    private var hasRefreshed = false
    /// The replica the desk opened with, until its rows were read.
    private var unread: HouseholdReplica?
    private var workTask: Task<Void, Never>?
    private var workIsWanted = false
    private var refreshIsNoted = false

    /// Makes a desk over an open household. `replica` is the session's, so that an act made at once is written down against
    /// the row the person sees. `drawer` keeps what the person answered for every device of theirs.
    public init(session: HouseholdSession, replica: HouseholdReplica, book: any HouseholdFoodBookReading, filing: any HouseholdFoodFiling,
                drawer: HouseholdDrawerSession? = nil, now: @escaping @MainActor () -> Date = { Date() }) {
        self.session = session
        self.book = book
        self.filing = filing
        self.drawer = drawer
        self.now = now
        ledger = .of(replica.household, filing: filing)
        // No food is read on the main actor: the rows are read off it at once, and until then nothing shows or scans.
        shelf = HouseholdFoodShelf(standingOf: replica, now: now())
        unread = replica
        work()
    }

    isolated deinit {
        workTask?.cancel()
    }

    /// How much was looked at, for the test that holds it down.
    let effort = HouseholdFoodEffort()

    /// The person's own foods and the household's together, as they stand now. Making one goes through all of them: whatever
    /// asks about many foods makes it once.
    var reader: HouseholdFoodReader { HouseholdFoodReader(shelf: shelf, ledger: ledger, own: book?.ownFoods ?? [], effort: effort) }

    /// What a scan and a search by name find: for `FoodCatalog.setHouseholdFoods(_:ownAsShown:)`, after every ``onChanged``
    /// and after the person's own foods changed. Its `foods` are also what the catalog is to find by id
    /// (`FoodCatalog.setSuppliedItems(_:)`, before those of the household's recipes).
    public var index: HouseholdFoodIndex { HouseholdFoodIndex(reader) }

    /// The household's food a search row, a scan, a meal or a line means by `id`, with whose it is; `nil` for one that is in no
    /// household.
    public func food(withID id: UUID) -> HouseholdSharedFood? {
        let item = reader.item(ofBook: id)
        if let own = shelf.own[item], own.isLive, let food = own.food, shelf.isOn { return food }
        return shelf.food(withID: id)
    }

    /// Reads the person's own rows now, when an act of theirs comes before the shelf was read: the act has to start from what
    /// the household holds. Their own only, and only then.
    func readOwnIfNeeded() {
        guard let replica = unread else { return }
        unread = nil
        shelf.readOwn(replica)
        noteAgreed()
    }

    // MARK: - When

    /// Fernlet came to the front: nothing goes up until a refresh has finished in this opening.
    public func cameToFront() { hasRefreshed = false }

    /// A refresh of the household finished, and reached this person's own shelf. Acts go up now, and the person's foods are
    /// looked at.
    ///
    /// Call it once the recipe desk has settled after the same refresh: that one reads the person's drawer, which the answers
    /// of both lie in, and only one reading of it runs at a time.
    public func refreshFinished() {
        hasRefreshed = true
        refreshIsNoted = true
        work()
    }

    /// The household changed on this device (an edit, a part switched, a leaving, a block): the shelf is read again.
    public func householdChanged() { work() }

    /// Waits until nothing is under way. For whoever has to go on only after the acts went (leaving), and tests.
    public func settled() async {
        // R2: bounded; each turn ends one run of the work.
        for _ in 0 ..< 64 {
            guard let workTask else { return }
            await workTask.value
        }
    }

    /// Stops what is under way: the household closes here.
    public func stop() {
        workTask?.cancel()
        workTask = nil
        onChanged = nil
        onCarriedOut = nil
    }

    /// One run of the work at a time; what is asked for during it is answered by one more.
    private func work() {
        workIsWanted = true
        guard workTask == nil else { return }
        workTask = Task { [weak self] in
            // R2: bounded: each turn needs a new request, and a run that brings more than this many is resumed by the next
            // refresh or edit.
            for _ in 0 ..< 32 {
                guard let self, self.workIsWanted, !Task.isCancelled else { break }
                self.workIsWanted = false
                await self.workOnce()
            }
            self?.workTask = nil
        }
    }

    private func workOnce() async {
        let looks = refreshIsNoted
        refreshIsNoted = false
        await readShelf()
        if hasRefreshed { await carryOutWaiting() }
        await readAnswers()
        guard !Task.isCancelled, book != nil else { return }
        if looks {
            ledger.look(reader, now: now())
            await tidyAnswers()
        }
        if let lookedAt = ledger.lookedAt { questions = ledger.questions(reader, answered: answered, at: lookedAt) }
        save()
        onChanged?()
    }

    private func readShelf() async {
        let replica = await session.replica, previous = shelf, at = now(), hiddenName = hiddenName
        var read = await Task.detached(priority: .utility) {
            HouseholdFoodShelf(replica, previous: previous, now: at, hiddenName: hiddenName)
        }.value
        ledger.noteAuthors(of: &read)
        let before = shelf.own
        shelf = read
        unread = nil
        // What the two of the person's devices wrote at once, one over the other, is done again.
        if ledger.settleCarried(on: shelf) { workIsWanted = true }
        bringBackWhatWentUnder(before)
        noteAgreed()
    }

    /// Of two rows of one food that both of the person's devices wrote without hearing of each other, only one stands on the
    /// shelf. What the other said and this one does not know is an act again, with the time it had.
    private func bringBackWhatWentUnder(_ before: [HouseholdItemID: HouseholdOwnFoodRow]) {
        // R2: bounded by this person's own rows.
        for (item, row) in shelf.own where row.isLive && ledger.carried[item.hex] == nil {
            guard let now = row.food, !now.isFromANewerFernlet else { continue }
            let last = before[item].flatMap { $0.isLive ? $0.food : nil }
            for under in [row.under, last].compactMap({ $0 }) where under.rowDigest != now.rowDigest {
                if ledger.noteAgain(under, over: now) { workIsWanted = true }
            }
        }
    }

    /// Notes what the person's own and the household both say now: from it is told later which of the two moved. Not a row of
    /// this device's that is not on the shelf yet: it may never get there.
    private func noteAgreed() {
        guard unread == nil, shelf.isIn else { return }
        let reader = reader
        // R2: bounded by this person's own rows.
        for shared in shelf.ownLive where shelf.own[shared.key.item]?.isOnTheShelf == true {
            guard let food = reader.own[shared.bookID], HouseholdRecipeParts.food(food).full == shared.digest.full else { continue }
            ledger.noteAgreed(shared.digest, item: shared.key.item)
        }
    }

    // MARK: - Carrying acts out

    /// Carries out every waiting act, each once, as it is when its turn comes. What the person does during its own turn waits
    /// for the next run.
    private func carryOutWaiting() async {
        var wrote = false
        // R2: bounded by the rows one shelf holds.
        for hex in ledger.waiting.keys.sorted() {
            guard !Task.isCancelled, let acts = ledger.waiting[hex], let item = HouseholdHex.bytes(hex).flatMap({ HouseholdItemID($0) }) else { continue }
            let carried = await session.carryOutFood(acts, item: item, now: now()), outcome = carried.outcome
            // Taken out on the person's other device: a version's answer given here meanwhile is kept for when it is shared again.
            if outcome == .gaveWay, let link = acts.link { ledger.setLink(link, ofBook: acts.bookID ?? shelf.own[item]?.food?.bookID ?? item.uuid) }
            ledger.settle(item, done: acts, outcome: outcome)
            if let row = carried.rowDigest { ledger.noteCarried(acts, row: row, item: item) }
            switch outcome {
            case .done, .overtaken, .gaveWay, .waits: outcomes[item] = nil
            case .needsUpdate, .tooLarge, .lost: outcomes[item] = outcome
            }
            if outcome != .waits, outcome != .needsUpdate { wrote = true }
        }
        guard wrote else { return }
        await readShelf()
        // A version's link is kept here only while it is out of the household.
        let reader = reader
        for food in shelf.ownLive where food.body.original != nil && reader.isIn(food.key.item) { ledger.setLink(nil, ofBook: food.bookID) }
        onCarriedOut?()
    }

    // MARK: - Answers

    private func readAnswers() async {
        guard let drawer else { return }
        answered = Set(await drawer.visible(.answer).filter { HouseholdFoodAnswer.read($0.body) != nil }.map(\.item))
    }

    /// Writes down what the person answered, for every device of theirs. Without a drawer it holds on this one.
    func answer(_ question: HouseholdFoodQuestion, _ answer: HouseholdFoodAnswer) async {
        answered.insert(question.id)
        questions.removeAll { $0.id == question.id }
        do {
            try await drawer?.put(.answer, item: question.id, body: answer.body(for: question.item), now: now())
            _ = await drawer?.send(now: now())
        } catch {
            FernletAuditLog.log("household.foods.answerNotKept", context: ["errorType": "\(type(of: error))"])
        }
        onChanged?()
    }

    /// The answers of a food that is no longer shared go: the drawer holds a bounded number of rows.
    private func tidyAnswers() async {
        guard let drawer, shelf.isIn, shelf.isOn, shelf.isSettled else { return }
        for row in await drawer.visible(.answer) {
            // One whose row can't be read here is still shared.
            guard let answer = HouseholdFoodAnswer.read(row.body), shelf.own[answer.item]?.isLive != true else { continue }
            do { try await drawer.remove(.answer, item: row.item, now: now()) } catch { break }
        }
    }

    // MARK: - Writing down

    private func save() {
        guard ledger != saved else { return }
        guard filing.saveFoodLedger(ledger) else {
            FernletAuditLog.log("household.foods.ledgerNotSaved")
            return
        }
        saved = ledger
    }

    /// Notes an act that was just written into the ledger: it goes up at once when a refresh has finished in this opening, else
    /// after the next.
    func noted() {
        save()
        work()
    }
}
