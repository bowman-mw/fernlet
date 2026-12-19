// SharedRecipeResume.swift
// Fernlet
//
// A share's review that was stopped partway and opened again (owner pick 2026-12-03): the share is
// kept, and the recipes saved before are not offered again. A share that holds several recipes (a
// list of recipes, or one dish in parts) saves them one at a time; if the app is closed after some are
// saved, the share is still in the inbox and its review reads it afresh. ``SharedRecipeResume`` is
// what the review sheet hands to the list of recipes (`RecipeDishesReviewFlow`) and to the parts flow
// (`RecipePartsReviewFlow`) so they can tell what was saved before and say what they save now:
//
// - it reads the share's note (`AppServices/SharedRecipeReviewNote`): the list recipes saved wholly or
//   partly, and the recipes saved from a dish read in parts;
// - it writes each save into that note AS IT HAPPENS, always after the recipe itself is on disk
//   (``flush`` first, then ``update``): a note that said "saved" for a recipe the app then lost would
//   leave that recipe out for good;
// - it scopes the recipes saved from a dish in parts to the list recipe they belong to
//   (``scoped(toDish:)``), so the sauce of the second recipe is never taken for the first one's.
//
// Names are compared trimmed and without regard to case (``nameKey(_:)``). Text pasted inside the app
// has no share and no resume: both flows take nil and behave as they always did.

import AppServices
import Foundation

/// What an interrupted review of the same share already saved, and where each new save is noted.
@MainActor
struct SharedRecipeResume {
    /// The share's note as it stands now.
    let note: () -> SharedRecipeReviewNote
    /// Changes the share's note.
    let update: ((inout SharedRecipeReviewNote) -> Void) -> Void
    /// Writes pending recipe saves to disk. Called BEFORE the note is changed to say a recipe is saved:
    /// a note must never say "saved" for a recipe that could still be lost if the app is closed.
    let flush: () -> Void
    /// The list recipe whose own recipes this resume reads and notes (`SharedRecipeDish.id`); nil for
    /// a share that is one dish.
    let dish: Int?

    /// - Parameter note: Reads the share's note as it stands.
    /// - Parameter update: Changes the share's note.
    /// - Parameter flush: Writes pending recipe saves to disk (``flush``).
    /// - Parameter dish: The list recipe the recipes saved from a dish in parts belong to; nil, the
    ///   default, for a share that is one dish.
    init(
        note: @escaping () -> SharedRecipeReviewNote,
        update: @escaping ((inout SharedRecipeReviewNote) -> Void) -> Void,
        flush: @escaping () -> Void, dish: Int? = nil
    ) {
        self.note = note
        self.update = update
        self.flush = flush
        self.dish = dish
    }

    /// The resume for a share in the inbox.
    static func inbox(_ inbox: SharedRecipeInbox, id: UUID, store: FernletStore) -> SharedRecipeResume {
        SharedRecipeResume(
            note: { inbox.reviewNote(for: id) },
            update: { change in _ = inbox.updateReviewNote(for: id, change) },
            flush: { _ = store.flushPendingSnapshotSave() })
    }

    /// The same share's resume for the own recipes of one recipe of its list: what the list of
    /// recipes hands to that recipe's parts flow.
    func scoped(toDish dish: Int) -> SharedRecipeResume {
        SharedRecipeResume(note: note, update: update, flush: flush, dish: dish)
    }

    // MARK: - What was saved before

    /// The recipes noted as saved from this resume's dish in parts: those of the list recipe
    /// ``dish``, or of a share that is one dish.
    var savedParts: [SharedRecipeReviewNote.SavedPart] {
        note().savedParts.filter { $0.dish == dish }
    }

    // MARK: - Noting a save

    /// Notes a list recipe as saved, wholly or partly: the pending saves are written to disk first,
    /// then the note is changed. An entry for the same place and name is replaced. A recipe saved
    /// wholly takes its own recipes out of the note: its row is locked, so they are never read again.
    func noteSavedDish(_ saved: SharedRecipeReviewNote.SavedDish) {
        let entry = SharedRecipeReviewNote.SavedDish(
            id: saved.id, name: Self.notedName(saved.name), isPartly: saved.isPartly)
        let key = Self.nameKey(entry.name)
        flush()
        update { note in
            note.savedDishes.removeAll { $0.id == entry.id && Self.nameKey($0.name) == key }
            note.savedDishes.append(entry)
            // The note keeps the first entries past its limit: the oldest make room for this one.
            let extra = note.savedDishes.count - SharedRecipeInbox.maxNotedRecipes
            if extra > 0 { note.savedDishes.removeFirst(extra) }
            if !entry.isPartly { note.savedParts.removeAll { $0.dish == entry.id } }
        }
    }

    /// Notes a recipe saved from this resume's dish in parts (a part saved as its own recipe, or the
    /// dish): the pending saves are written to disk first, then the note is changed. The entry is
    /// filed under ``dish``, whatever `saved.dish` says, and replaces one for the same planned recipe
    /// and name.
    func noteSavedPart(_ saved: SharedRecipeReviewNote.SavedPart) {
        let entry = SharedRecipeReviewNote.SavedPart(
            dish: dish, plannedID: saved.plannedID, recipeID: saved.recipeID, name: Self.notedName(saved.name))
        let key = Self.nameKey(entry.name)
        flush()
        update { note in
            note.savedParts.removeAll {
                $0.dish == entry.dish && $0.plannedID == entry.plannedID && Self.nameKey($0.name) == key
            }
            note.savedParts.append(entry)
            // The note keeps the first entries past its limit: the oldest make room for this one.
            let extra = note.savedParts.count - SharedRecipeInbox.maxNotedRecipes
            if extra > 0 { note.savedParts.removeFirst(extra) }
        }
    }

    /// Takes the recipes `recipeIDs` out of the note, for "Remove what's saved": they have left the
    /// recipe book. The removal is written to disk first, so the note never forgets a recipe that
    /// could still come back when the app is opened again.
    func forgetParts(savedAs recipeIDs: [UUID]) {
        guard !recipeIDs.isEmpty else { return }
        let removed = Set(recipeIDs)
        flush()
        update { note in
            note.savedParts.removeAll { removed.contains($0.recipeID) }
        }
    }

    // MARK: - Names

    /// A recipe's name as the note keeps it: trimmed, and no longer than a note holds
    /// (`AppServices/SharedRecipeInbox/maxNotedNameCharacters`).
    nonisolated static func notedName(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(SharedRecipeInbox.maxNotedNameCharacters))
    }

    /// What two names are compared by: trimmed, cut to the length a note holds, and in lower case, so
    /// a name as read and the same name as noted always compare equal.
    nonisolated static func nameKey(_ name: String) -> String {
        notedName(name).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
