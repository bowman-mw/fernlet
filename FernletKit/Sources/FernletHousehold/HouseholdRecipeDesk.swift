// HouseholdRecipeDesk.swift
// FernletHousehold
//
// One device's recipes and its household, put together (household step 2d). The store's editor paths write acts down
// here; after each refresh the desk carries them out, looks at what arrived, and works out what to ask. Screens
// read ``shelf``, ``resolver`` and ``questions``.
//
// IN THIS ORDER, after every opening (plan section 18, rule 1): read, put, send. No act goes up before a refresh has
// finished since Fernlet came to the front; what the refresher sends afterwards is the person's edit. The desk
// never writes the person's book: what belongs there comes back as a value (`HouseholdRecipeDesk+Book.swift`), for
// the store to write in an act of the person's.

import FernletDomainModel
import FernletFoundation
import Foundation

/// The household's recipes at work on one device.
@MainActor
public final class HouseholdRecipeDesk {
    /// The household's recipes as last read.
    public internal(set) var shelf: HouseholdRecipeShelf
    /// What this device remembers.
    public internal(set) var ledger: HouseholdRecipeLedger
    /// What to ask the person now. Worked out after a refresh only.
    public private(set) var questions: [HouseholdRecipeQuestion] = []
    /// What became of each recipe's last acts, by item, while there is something to say of it: an edit a newer
    /// Fernlet's row does not let through, or a recipe too large to share.
    public private(set) var outcomes: [HouseholdItemID: HouseholdActOutcome] = [:]
    /// Whether a new recipe made on this device starts in the household: what the household's setting says, and
    /// only once it has arrived (rule 9). The app keeps it current.
    public var newRecipesStartShared = false
    /// What stands in for a name somebody else wrote that holds a word Fernlet doesn't show, as the app says it. Set before the
    /// first reading.
    public var hiddenName = ""
    /// The foods the app's catalog was last given of the household's recipes.
    private var supplied: [FoodItem] = []
    /// Called after the shelf, the ledger or the questions changed.
    public var onChanged: (@MainActor () -> Void)?
    /// Called after acts were carried out: the refresher sends them with the person's edits.
    public var onCarriedOut: (@MainActor () -> Void)?

    let session: HouseholdSession
    weak var book: (any HouseholdRecipeBookReading)?
    let filing: any HouseholdRecipeFiling
    let drawer: HouseholdDrawerSession?
    let now: @MainActor () -> Date
    /// Reads a web recipe's lines into amounts and foods, when the app can: a page's lines are compared, and taken into
    /// a version, as amounts. `nil` leaves them words.
    public var readPage: (@MainActor (HouseholdRecipeContent) -> HouseholdRecipeContent)?
    /// Everyone's name as they last wrote it, for everyone who was ever in: read off the replica with ``readNames``.
    public private(set) var memberNames: [HouseholdMemberID: String] = [:]
    /// Reads the members' names off a replica (the app's own rows).
    public var readNames: (@Sendable (HouseholdReplica) -> [HouseholdMemberID: String])?
    /// Reads off a replica whether new recipes start shared; `nil` leaves ``newRecipesStartShared`` as it is set.
    private let startsShared: (@Sendable (HouseholdReplica) -> Bool)?
    private var answers: [HouseholdItemID: HouseholdRecipeAnswer] = [:]
    /// What the book said of each watched recipe when the store last took the household's words before a save: from it is told
    /// what that save changed. Used once.
    var partsBeforeSave: [UUID: HouseholdRecipeParts] = [:]
    /// The ledger as it was last written down.
    private var saved: HouseholdRecipeLedger?
    /// Whether a refresh has finished since Fernlet came to the front.
    private var hasRefreshed = false
    /// The replica the desk opened with, until its rows were read.
    private var unread: HouseholdReplica?
    /// The words of waiting acts that were read, by name; those of acts that went are dropped with their files.
    private var wordsRead: [String: HouseholdRecipeContent] = [:]
    /// What the person's own shared recipes look like, worked out once each.
    let shown = HouseholdShownCache()
    private var workTask: Task<Void, Never>?
    private var workIsWanted = false
    private var refreshIsNoted = false

    /// Makes a desk over an open household. `replica` is the session's, so that an act made at once is written
    /// down against the row the person sees.
    public init(session: HouseholdSession, replica: HouseholdReplica, book: any HouseholdRecipeBookReading,
                filing: any HouseholdRecipeFiling, drawer: HouseholdDrawerSession? = nil,
                startsShared: (@Sendable (HouseholdReplica) -> Bool)? = nil, now: @escaping @MainActor () -> Date = { Date() }) {
        self.session = session
        self.book = book
        self.filing = filing
        self.drawer = drawer
        self.now = now
        self.startsShared = startsShared
        newRecipesStartShared = startsShared?(replica) ?? false
        ledger = .of(replica.household, filing: filing)
        // Headers only: no recipe's words are read on the main actor. The rows are read off it at once (`work`), and until
        // then nothing shows, nothing is asked and nothing is taken for missing.
        shelf = HouseholdRecipeShelf(headersOf: replica, now: now())
        unread = replica
        // What was to be asked when Fernlet was last open is still to be asked: offline, too.
        work()
    }

    isolated deinit {
        workTask?.cancel()
    }

    /// Resolves ids over what is held now; `nil` once the book is gone.
    public var resolver: HouseholdRecipeResolver? {
        book.map { HouseholdRecipeResolver(shelf: shelf, ledger: ledger, book: $0, words: { [weak self] in self?.words(named: $0) }, cache: shown) }
    }

    /// The words of a waiting act, read once: a name is never used for other words.
    func words(named name: String) -> HouseholdRecipeContent? {
        if let kept = wordsRead[name] { return kept }
        guard let read = filing.part(named: name).flatMap(HouseholdActWords.read) else { return nil }
        wordsRead[name] = read
        return read
    }

    /// The app's catalog was given `foods` of the household's recipes. A recipe of the person's own that uses one of them was worked
    /// out with the numbers it had before: that is forgotten.
    public func foodsWereSupplied(_ foods: [FoodItem]) {
        guard foods != supplied else { return }
        supplied = foods
        shown.forget()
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
    public func cameToFront() {
        hasRefreshed = false
    }

    /// A refresh of the household finished, and reached this person's own shelf. Acts go up now, and the book is
    /// looked at.
    public func refreshFinished() {
        hasRefreshed = true
        refreshIsNoted = true
        work()
    }

    /// The household changed on this device (an edit, a part switched, a leaving): the shelf is read again.
    public func householdChanged() {
        work()
    }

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
            // R2: bounded: each turn needs a new request, and a run that brings more than this many is resumed by
            // the next refresh or edit.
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
        if looks {
            // An import of the saved web recipes alone does not reload the app.
            book?.readSavedRecipesAgain()
            _ = await drawer?.refresh(now: now())
        }
        await readShelf()
        if hasRefreshed { await carryOutWaiting() }
        await readAnswers()
        guard !Task.isCancelled, let book, let resolver else { return }
        if looks {
            // Only a line this device can read says that the book holds the recipe.
            ledger.look(at: shelf, now: now()) { id in resolver.shown(ofBook: id)?.kept }
            noteAgreed()
            await tidyAnswers()
        }
        if shelf.isRead, let lookedAt = ledger.lookedAt {
            questions = ledger.questions(shelf: shelf, deleted: book.deletedIDs, answers: answers, at: lookedAt)
        }
        save()
        onChanged?()
    }

    private func readShelf() async {
        let replica = await session.replica
        if let startsShared { newRecipesStartShared = startsShared(replica) }
        if let readNames { memberNames = readNames(replica) }
        var read = await reading(replica)
        ledger.noteAuthors(of: &read)
        // A line of one's own may point at a food only somebody else's recipe brings.
        if read.recipes.filter({ !$0.value.isMine }).mapValues(\.rowDigest) != shelf.recipes.filter({ !$0.value.isMine }).mapValues(\.rowDigest) { shown.forget() }
        let before = shelf.own
        shelf = read
        unread = nil
        // What the two of the person's devices wrote at once, one over the other, is done again.
        if ledger.settleCarried(on: shelf) { workIsWanted = true }
        await bringBackWhatWentUnder(before)
        noteAgreed()
    }

    /// Of two rows of one recipe that both of the person's devices wrote without hearing of each other, only one stands on the
    /// shelf. What the other said and this one does not know is an act again, with the time it had.
    private func bringBackWhatWentUnder(_ before: [HouseholdItemID: HouseholdOwnRecipeRow]) async {
        // R2: bounded by this person's own rows.
        for (item, row) in shelf.own where row.isLive && ledger.carried[item.hex] == nil {
            guard let now = row.recipe, !now.isFromANewerFernlet else { continue }
            let last = before[item].flatMap { $0.isLive ? $0.recipe : nil }
            for under in [row.under, last].compactMap({ $0 }) where under.rowDigest != now.rowDigest {
                if noteAgain(under, over: now) { workIsWanted = true }
                guard let at = under.body.photoAt, at > (now.body.photoAt ?? .distantPast), ledger.waiting(for: item)?.photo == nil else { continue }
                var bytes: Data?
                if let digest = under.photoDigest { bytes = await session.photo(digest: digest) }
                guard under.photoDigest == nil || bytes != nil else { continue }
                notePhoto(bytes, item: item, at: at)
                workIsWanted = true
            }
        }
    }

    /// Notes what the book and the household both say, for each of the person's recipes that is in it: from it is told later
    /// which of the two moved. Not a row of this device's that is not on the shelf yet: it may never get there, and what was
    /// typed into it would then count as an old text.
    func noteAgreed() {
        guard shelf.isRead || unread == nil, shelf.isIn, let resolver else { return }
        // R2: bounded by this person's own rows.
        for shared in shelf.ownLive where shelf.own[shared.key.item]?.isOnTheShelf == true {
            guard let recipe = book?.ownRecipe(shared.bookID), let held = resolver.bookSide(recipe) else { continue }
            ledger.noteAgreed(held.parts, shared.parts, item: shared.key.item)
        }
    }

    /// Reads a shelf out of `replica`, off the main actor; a row that did not change is not read again.
    func reading(_ replica: HouseholdReplica, evenIfOff: Bool = false) async -> HouseholdRecipeShelf {
        let previous = shelf, at = now(), hiddenName = hiddenName
        return await Task.detached(priority: .utility) {
            HouseholdRecipeShelf(replica, previous: previous, now: at, evenIfOff: evenIfOff, hiddenName: hiddenName)
        }.value
    }

    // MARK: - Carrying acts out

    /// Carries out every waiting act, each once, as it is when its turn comes: the person may have changed it, or taken it
    /// back, while the ones before it were signed. What they do during its own turn waits for the next run.
    private func carryOutWaiting() async {
        var wrote = false
        // R2: bounded by the rows one shelf holds.
        for hex in ledger.waiting.keys.sorted() {
            guard !Task.isCancelled, let acts = ledger.waiting[hex], let item = HouseholdHex.bytes(hex).flatMap({ HouseholdItemID($0) }) else { continue }
            let carried = await session.carryOut(acts, parts: parts(of: acts), item: item, now: now())
            let outcome = carried.outcome
            // Taken out on the person's other device: a version's answer given here meanwhile is kept for when it is shared again.
            if outcome == .gaveWay, let link = acts.link { ledger.setLink(link, ofBook: acts.bookID ?? shelf.own[item]?.recipe?.bookID ?? item.uuid) }
            ledger.settle(item, done: acts, outcome: outcome)
            if let row = carried.rowDigest { ledger.noteCarried(acts, row: row, item: item) }
            switch outcome {
            case .done, .overtaken, .unsure, .gaveWay, .waits: outcomes[item] = nil
            case .needsUpdate, .tooLarge, .lost: outcomes[item] = outcome
            }
            if outcome != .waits, outcome != .needsUpdate { wrote = true }
        }
        guard wrote else { return }
        await readShelf()
        forgetLinksOnTheShelf()
        onCarriedOut?()
    }

    private func parts(of acts: HouseholdWaitingActs) -> HouseholdActParts {
        HouseholdActParts(content: acts.text.flatMap { filing.part(named: $0.words) }.flatMap(HouseholdActWords.read),
                          photo: acts.photo?.photo.flatMap { filing.part(named: $0) })
    }

    /// A version's link is kept here only while it is out of the household.
    private func forgetLinksOnTheShelf() {
        for recipe in shelf.ownLive where recipe.body.original != nil && isShared(recipe.bookID) { ledger.setLink(nil, ofBook: recipe.bookID) }
    }

    // MARK: - Answers

    private func readAnswers() async {
        guard let drawer else { return }
        var read: [HouseholdItemID: HouseholdRecipeAnswer] = [:]
        for row in await drawer.visible(.answer) {
            if let answer = HouseholdRecipeAnswer.read(row.body) { read[row.item] = answer.answer }
        }
        answers = read
    }

    /// Writes down what the person answered, for every device of theirs. Without a drawer it holds on this one.
    func answer(_ question: HouseholdRecipeQuestion, _ answer: HouseholdRecipeAnswer) async {
        answers[question.id] = answer
        questions.removeAll { $0.id == question.id }
        do {
            try await drawer?.put(.answer, item: question.id, body: answer.body(for: question.item), now: now())
            _ = await drawer?.send(now: now())
        } catch {
            FernletAuditLog.log("household.recipes.answerNotKept", context: ["errorType": "\(type(of: error))"])
        }
        onChanged?()
    }

    /// The answers of a recipe that is no longer shared go: the drawer holds a bounded number of rows.
    private func tidyAnswers() async {
        guard let drawer, shelf.isIn, shelf.isOn, shelf.isSettled else { return }
        let live = Set(shelf.ownLive.map(\.key.item))
        for row in await drawer.visible(.answer) {
            guard let answer = HouseholdRecipeAnswer.read(row.body), !live.contains(answer.item) else { continue }
            do { try await drawer.remove(.answer, item: row.item, now: now()) } catch { break }
        }
    }

    // MARK: - Writing down

    /// Writes the ledger, and removes what no act needs any more.
    func save() {
        guard ledger != saved else { return }
        guard filing.saveLedger(ledger) else {
            FernletAuditLog.log("household.recipes.ledgerNotSaved")
            return
        }
        saved = ledger
        let inUse = ledger.filesInUse
        filing.removeParts(except: inUse)
        wordsRead = wordsRead.filter { inUse.contains($0.key) }
    }

    /// Notes an act that was just written into the ledger: it goes up at once when a refresh has finished in this
    /// opening, else after the next.
    func noted() {
        save()
        work()
    }
}

/// The words of a waiting act, as they are kept on this device.
nonisolated enum HouseholdActWords {
    /// The stored form.
    private struct Stored: Codable {
        let recipe: RecipeDefinition
        let foods: [FoodItem]
        let blocks: [RecipeDefinition]
    }

    /// The bytes kept for `content`, or `nil` when it will not encode (a number that is not one).
    static func bytes(_ content: HouseholdRecipeContent) -> Data? {
        do {
            return try HouseholdRecipeCoding.encoder().encode(Stored(recipe: content.recipe, foods: content.foods,
                                                                     blocks: content.blocks))
        } catch {
            FernletAuditLog.log("household.recipes.wordsNotEncoded", context: ["errorType": "\(type(of: error))"])
            return nil
        }
    }

    /// Reads them back.
    static func read(_ bytes: Data) -> HouseholdRecipeContent? {
        guard let stored = try? HouseholdRecipeCoding.decoder().decode(Stored.self, from: bytes) else { return nil }
        return HouseholdRecipeContent(recipe: stored.recipe, foods: stored.foods, blocks: stored.blocks)
    }
}
