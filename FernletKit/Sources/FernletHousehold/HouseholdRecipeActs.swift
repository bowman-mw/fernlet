// HouseholdRecipeActs.swift
// FernletHousehold
//
// What the person did to their recipes on this device and has not gone up yet (household step 2d; plan section
// 18, "What goes up, and when", rules 1 and 2).
//
// ONLY AN ACT PUBLISHES. Nothing here compares the person's book with the shelf to decide what to send: a copy
// can differ because it is old, because another device wrote it, or because an older Fernlet dropped a field,
// and sending it would put an iPad's old recipe over the phone's new one for seven people. So the editor's save
// paths write an act down, with its time and the row the person was looking at, and the acts go up, after the
// opening's refresh, in the order read, put, send. With no act written down, the row is taken as agreed.

import FernletDomainModel
import Foundation

/// New words for a recipe: a save in an editor, Makes, a re-import, a corrected food or a recipe inside it, or
/// a copy that arrived from the person's other device and that they chose to share.
public nonisolated struct HouseholdTextAct: Codable, Equatable, Sendable {
    /// When the person did it, on this device's clock.
    public var at: Date
    /// The digest of the row the person was looking at: `nil` when there was none.
    public var startedFrom: Data?
    /// The file the words are kept in until they go up (``HouseholdRecipeFiling``).
    public var words: String
    /// What the household held when the words were made: an act that finds the row moved on changes only what it changed
    /// itself. `nil` when there was no row to start from.
    var base: HouseholdRecipeParts?
    /// When each part was changed, for those the act changes.
    var times: [String: Date] = [:]
    /// What those parts say (``HouseholdPartEntry/token``).
    var said: [String] = []
    /// What the parts said in words noted here before these and never sent: the person's own sync may have taken them to
    /// another device, which has to know them as old.
    var between: [String] = []

    /// The most of those kept.
    static let maxBetween = 64

    /// The keys it is written with.
    enum CodingKeys: String, CodingKey { case at, startedFrom, words, base, times, said, between }

    /// Makes an act whose changes are still to be noted.
    init(at: Date, startedFrom: Data?, words: String, base: HouseholdRecipeParts?) {
        self.at = at
        self.startedFrom = startedFrom
        self.words = words
        self.base = base
    }

    /// Takes on the changes of `older`, which these words were made from and which went under: what it changed counts as changed
    /// here, when it was, and what it said of a part these words changed again is one of the texts between.
    mutating func alsoSays(_ older: HouseholdTextAct) {
        let own = changed
        for key in older.changed { base?[key] = older.base?[key] }
        if older.base == nil { base = nil }
        // Made from neither row as it stands: put together with whichever there is.
        startedFrom = nil
        times.merge(older.times) { now, _ in now }
        let mine = Set(said), theirs = older.said.filter { !mine.contains($0) }
        said += theirs.filter { token in HouseholdPartEntry(token: token).map { !own.contains($0.key) } ?? false }
        saysBetween(theirs.filter { token in HouseholdPartEntry(token: token).map { own.contains($0.key) } ?? false } + older.between)
    }

    /// Notes texts that were said here before these words, each once.
    mutating func saysBetween(_ tokens: [String]) {
        let known = Set(between)
        between = Array((between + tokens.filter { !known.contains($0) }).prefix(Self.maxBetween))
    }

    /// This act without its changes of `parts`.
    func without(_ parts: Set<HouseholdPartKey>) -> HouseholdTextAct {
        var left = self
        left.said.removeAll { token in HouseholdPartEntry(token: token).map { parts.contains($0.key) } ?? true }
        for key in parts { left.times[key.token] = nil }
        return left
    }

    /// The parts the act changes.
    var changed: Set<HouseholdPartKey> { Set(said.compactMap { HouseholdPartEntry(token: $0)?.key }) }

    /// When `key` was changed.
    func time(_ key: HouseholdPartKey) -> Date { times[key.token] ?? at }
}

/// A photo picked, replaced or deleted.
public nonisolated struct HouseholdPhotoAct: Codable, Equatable, Sendable {
    /// When the person did it.
    public var at: Date
    /// The digest of the row the person was looking at.
    public var startedFrom: Data?
    /// The file the photo is kept in until it goes up; `nil` for no photo.
    public var photo: String?
}

/// Put in the household, or taken out of it.
public nonisolated struct HouseholdSharingAct: Codable, Equatable, Sendable {
    /// When the person did it.
    public var at: Date
    /// The digest of the row the person was looking at.
    public var startedFrom: Data?
    /// `true` to share, `false` to stop, which removes it for everyone.
    public var shares: Bool
}

/// A version's link: the first recipe, and its text as the person last looked at it.
public nonisolated struct HouseholdVersionLink: Codable, Equatable, Sendable {
    /// Who put the first recipe in, as hex.
    var author: String
    /// The first recipe's item, as hex.
    var item: String
    /// The full digest of the first recipe when this version was made, or when the person last answered Keep mine
    /// or Use it here too; `nil` when the first recipe could not be read then.
    public var basedOn: HouseholdTextDigest?
    /// The first recipe's lines as they were then. They move with ``basedOn``, always together.
    public var kept: HouseholdKeptOriginal?

    /// Makes a link to `original`.
    public init(original: HouseholdRecipeKey, basedOn: HouseholdTextDigest?, kept: HouseholdKeptOriginal? = nil) {
        author = original.author.hex
        item = original.item.hex
        self.basedOn = basedOn
        self.kept = kept
    }

    /// The first recipe.
    public var original: HouseholdRecipeKey? {
        guard let author = HouseholdHex.bytes(author).flatMap({ HouseholdMemberID($0) }),
              let item = HouseholdHex.bytes(item).flatMap({ HouseholdItemID($0) }) else { return nil }
        return HouseholdRecipeKey(author: author, item: item)
    }
}

/// Everything waiting for one recipe. One of each kind: a later act of a kind takes the place of the earlier.
public nonisolated struct HouseholdWaitingActs: Codable, Equatable, Sendable {
    /// New words.
    public var text: HouseholdTextAct?
    /// A new photo, or none.
    public var photo: HouseholdPhotoAct?
    /// Shared, or taken out.
    public var sharing: HouseholdSharingAct?
    /// A version's link, or where it was last looked at.
    public var link: HouseholdVersionLink?
    /// Which recipe of this person's book it is, when that is not the item's own id.
    public var bookID: UUID?

    /// The keys it is written with.
    enum CodingKeys: String, CodingKey { case text, photo, sharing, link, bookID }

    /// No acts.
    public init() {}

    /// Whether nothing waits.
    public var isEmpty: Bool { text == nil && photo == nil && sharing == nil && link == nil && bookID == nil }

    /// These acts without those `done` carried: what the person did meanwhile stays.
    public func without(_ done: HouseholdWaitingActs) -> HouseholdWaitingActs {
        var left = self
        if left.text == done.text { left.text = nil }
        if left.photo == done.photo { left.photo = nil }
        if left.sharing == done.sharing { left.sharing = nil }
        if left.link == done.link { left.link = nil }
        if left.bookID == done.bookID { left.bookID = nil }
        return left
    }

    /// Takes `later` over these: a kind it has takes the place of the same here.
    mutating func take(_ later: HouseholdWaitingActs) {
        text = later.text ?? text
        photo = later.photo ?? photo
        sharing = later.sharing ?? sharing
        link = later.link ?? link
        bookID = later.bookID ?? bookID
    }

    /// Those of these acts that `row`, which was written without them, does not say: the words, those said before them too, that
    /// are neither its own nor among its earlier ones, the photo when it is older, the link when it is another.
    func notSaid(by row: HouseholdSharedRecipe) -> HouseholdWaitingActs {
        var left = HouseholdWaitingActs()
        if let text {
            let known = Set(row.body.earlier), said = (text.said + text.between).compactMap { HouseholdPartEntry(token: $0) }
            if !said.allSatisfy({ row.parts[$0.key]?.full == $0.digest.full || known.contains($0) }) { left.text = text }
        }
        if let photo, (row.body.photoAt ?? .distantPast) < HouseholdRecipeStep.floor(photo.at) { left.photo = photo }
        if let link, row.body.original != link.original || row.body.basedOn != link.basedOn { left.link = link }
        if let bookID, row.bookID != bookID { left.bookID = bookID }
        return left
    }

    // MARK: - Writing acts down

    /// The person changed the words: `parts` are what they say now, `before` what those waiting said, if any did. `base` is
    /// what the household holds as this device last read it, which the words were made from.
    mutating func noteText(words: String, parts: HouseholdRecipeParts, before: HouseholdRecipeParts?, at: Date, startedFrom: Data?,
                           base: HouseholdRecipeParts?) {
        var act = HouseholdTextAct(at: at, startedFrom: startedFrom, words: words, base: base)
        let held = text
        for entry in parts.differing(from: base ?? HouseholdRecipeParts()) {
            // A part this act left as the one before it did was changed when that one was.
            let isOlder = before?[entry.key]?.full == entry.digest.full
            act.times[entry.key.token] = isOlder ? held?.time(entry.key) ?? at : at
            act.said.append(entry.token)
        }
        act.between = Array(((before?.differing(from: parts) ?? []).map(\.token).sorted() + (held?.between ?? [])).prefix(HouseholdTextAct.maxBetween))
        text = act
    }

    /// The person picked, replaced or deleted the photo.
    mutating func notePhoto(_ photo: String?, at: Date, startedFrom: Data?) {
        self.photo = HouseholdPhotoAct(at: at, startedFrom: self.photo == nil ? startedFrom : self.photo?.startedFrom,
                                       photo: photo)
    }

    /// The person shared it or took it out. Taken out: words that were waiting go nowhere any more.
    mutating func noteSharing(_ shares: Bool, at: Date, startedFrom: Data?) {
        sharing = HouseholdSharingAct(at: at, startedFrom: startedFrom, shares: shares)
        if !shares { text = nil }
    }
}
