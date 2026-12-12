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
    /// Whether the words came from another device by the person's own sync, and the person said to share them.
    /// What an older Fernlet drops is then taken from the row (rule 4).
    public var isAnArrivedCopy = false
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

    // MARK: - Writing acts down

    /// The person changed the words. The row noted is the one the first of several saves started from: the
    /// later ones started from this device's own words.
    mutating func noteText(words: String, at: Date, startedFrom: Data?, isAnArrivedCopy: Bool = false) {
        text = HouseholdTextAct(at: at, startedFrom: text == nil ? startedFrom : text?.startedFrom, words: words,
                                isAnArrivedCopy: isAnArrivedCopy)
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
