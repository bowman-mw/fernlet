import Foundation
import os

/// What the app remembers about one waiting share between runs: whether its review was ever shown,
/// how many readings of it were started and never finished, and which of its recipes are already
/// saved (owner picks 2026-12-03).
///
/// Kept beside the share's record in the App-Group inbox as `<id>.review`, written only by the app
/// (the share extension neither reads nor writes it), and gone with the record: ``SharedRecipeInbox/remove(_:)``
/// deletes it, ``SharedRecipeInbox/purgeExpired(now:)`` treats it as the record's own file, and
/// ``SharedRecipeInbox/clear()`` (Delete Everything) removes the whole directory.
///
/// Three rules read it:
///
/// - A share whose review was shown once (``openedAt``) never opens by itself again. Left open when
///   the app was closed, it waits behind the Food page's one "shared recipes waiting" row.
/// - A share whose reading was started ``SharedRecipeInbox/maxUnfinishedReadings`` times without
///   finishing (the app crashed, hung or was closed each time) is not read again: its review opens
///   on the page that asks for the recipe's text or a screenshot.
/// - A share of several recipes stopped partway does not offer the saved ones again
///   (``savedDishes``, ``savedParts``).
public struct SharedRecipeReviewNote: Codable, Equatable, Sendable {
    /// One recipe of a share's list of recipes that is saved, wholly or partly.
    public struct SavedDish: Codable, Equatable, Sendable {
        /// The recipe's place in the list as it was read (`SharedRecipeDish.id`).
        public var id: Int
        /// The recipe's name as it was read, so a later reading that lists the recipes differently
        /// is not matched by place alone.
        public var name: String
        /// Whether only some of the recipe's own recipes were saved ("Partly saved").
        public var isPartly: Bool

        public init(id: Int, name: String, isPartly: Bool = false) {
            self.id = id
            self.name = name
            self.isPartly = isPartly
        }
    }

    /// One recipe saved from a dish read in parts: a part saved as its own recipe, or the dish.
    public struct SavedPart: Codable, Equatable, Sendable {
        /// The list recipe the part belongs to (``SavedDish/id``); nil for a share that is one dish.
        public var dish: Int?
        /// The planned recipe's id (`PlannedRecipe.id`): the part's id, or the plan's dish id.
        public var plannedID: Int
        /// The saved recipe's id, to find it again in the recipe book.
        public var recipeID: UUID
        /// The planned recipe's name as it was read.
        public var name: String

        public init(dish: Int? = nil, plannedID: Int, recipeID: UUID, name: String) {
            self.dish = dish
            self.plannedID = plannedID
            self.recipeID = recipeID
            self.name = name
        }
    }

    /// When the share's review was first shown; nil for a share never shown.
    public var openedAt: Date?
    /// Readings started and not finished. Reset to 0 each time a reading comes back.
    public var unfinishedReadings: Int
    /// The list recipes saved so far, at most ``SharedRecipeInbox/maxNotedRecipes``.
    public var savedDishes: [SavedDish]
    /// The recipes saved so far from dishes read in parts, at most ``SharedRecipeInbox/maxNotedRecipes``.
    public var savedParts: [SavedPart]

    public init(
        openedAt: Date? = nil, unfinishedReadings: Int = 0, savedDishes: [SavedDish] = [], savedParts: [SavedPart] = []
    ) {
        self.openedAt = openedAt
        self.unfinishedReadings = unfinishedReadings
        self.savedDishes = savedDishes
        self.savedParts = savedParts
    }

    /// Whether the share's review was ever shown.
    public var wasOpened: Bool { openedAt != nil }

    /// Whether the share is no longer read: its reading was started too often without finishing.
    public var readingGaveOut: Bool { unfinishedReadings >= SharedRecipeInbox.maxUnfinishedReadings }

    /// Whether anything of the share is saved already.
    public var isAnythingSaved: Bool { !savedDishes.isEmpty || !savedParts.isEmpty }
}

extension SharedRecipeInbox {
    /// How many unfinished readings end the reading of a share: the third opening asks for its text.
    public static let maxUnfinishedReadings = 2
    /// Most saved recipes one note lists, of each kind (R2): more than any share's list and parts hold.
    public static let maxNotedRecipes = 64
    /// Longest recipe name kept in a note.
    public static let maxNotedNameCharacters = 300
    /// Largest note file read, in bytes.
    public static let maxNoteFileBytes = 64 * 1024

    private static let noteLogger = Logger(subsystem: "com.fernlet", category: "sharedRecipeInbox")

    /// The note's file name for `id`.
    static func noteFileName(_ id: UUID) -> String { id.uuidString + ".review" }

    private func noteURL(_ id: UUID) -> URL { directory.appendingPathComponent(Self.noteFileName(id)) }

    /// The note kept for share `id`, bounded; an empty note when there is none, or it is too large
    /// or unreadable.
    public func reviewNote(for id: UUID) -> SharedRecipeReviewNote {
        let url = noteURL(id)
        guard let size = (try? fileManager.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue,
              size > 0, size <= Self.maxNoteFileBytes, let data = try? Data(contentsOf: url) else {
            return SharedRecipeReviewNote()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let note = try? decoder.decode(SharedRecipeReviewNote.self, from: data) else {
            Self.noteLogger.error("unreadable shared recipe review note")
            return SharedRecipeReviewNote()
        }
        return Self.bounded(note)
    }

    /// Every waiting record's note, by record id. A record with no note has an empty one.
    public func reviewNotes(for records: [SharedRecipeInboxRecord]) -> [UUID: SharedRecipeReviewNote] {
        var notes: [UUID: SharedRecipeReviewNote] = [:]
        for record in records.prefix(Self.maxRecords) {
            notes[record.id] = reviewNote(for: record.id)
        }
        return notes
    }

    /// Writes `note` for share `id`. Nothing is written, and false returned, when the share's record
    /// is no longer in the inbox: a note never outlives, or comes back after, its record.
    @discardableResult
    public func setReviewNote(_ note: SharedRecipeReviewNote, for id: UUID) -> Bool {
        guard fileManager.fileExists(atPath: directory.appendingPathComponent(Self.recordFileName(id)).path) else {
            return false
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        do {
            let data = try encoder.encode(Self.bounded(note))
            try data.write(to: noteURL(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            Self.noteLogger.error("shared recipe review note not written: \(String(describing: type(of: error)), privacy: .public)")
            return false
        }
    }

    /// Reads share `id`'s note, applies `change`, and writes it back when it changed. Returns the note
    /// as it now stands. Nothing is written for a share that has left the inbox.
    @discardableResult
    public func updateReviewNote(
        for id: UUID, _ change: (inout SharedRecipeReviewNote) -> Void
    ) -> SharedRecipeReviewNote {
        let before = reviewNote(for: id)
        var note = before
        change(&note)
        note = Self.bounded(note)
        if note != before { setReviewNote(note, for: id) }
        return note
    }

    /// `note` with its lists and names cut to their limits and its count never negative.
    static func bounded(_ note: SharedRecipeReviewNote) -> SharedRecipeReviewNote {
        var bounded = note
        bounded.unfinishedReadings = min(max(note.unfinishedReadings, 0), maxUnfinishedReadings)
        bounded.savedDishes = note.savedDishes.prefix(maxNotedRecipes).map { dish in
            var kept = dish
            kept.name = String(dish.name.prefix(maxNotedNameCharacters))
            return kept
        }
        bounded.savedParts = note.savedParts.prefix(maxNotedRecipes).map { part in
            var kept = part
            kept.name = String(part.name.prefix(maxNotedNameCharacters))
            return kept
        }
        return bounded
    }
}
