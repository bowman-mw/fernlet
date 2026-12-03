// RecipePartsReading.swift
// AIProviders
//
// A recipe in several pictures (owner picks 2026-11-30, build spec lane 2): what a set of pictures, or
// a caption with part headings, reads as BEFORE anything is saved, as plain value types the parts
// screen edits. A reading is a list of parts in picture order (a buttermilk sauce, a herb oil, the
// plate itself), the proposed links between an ingredient line and the part it uses ("90 ml dill
// oil" uses "Herb oil"), and the pictures that held no recipe text.
//
// Every edit the parts screen offers is a mutating function here: rename a part, join it with the part
// above, leave it out, switch it between the dish and its own recipe, turn a proposed link off or
// point it at another part. None of them can leave the reading in a state ``RecipeLinkPlan`` cannot
// turn into recipes: the plan reads whatever is there and ignores what makes no sense (a link to a
// part that was left out, a loop, a chain deeper than recipes may nest).
//
// This file adds no display text. A part with no title has `title == nil`; the app names it.

import Foundation
import FernletDomainModel

/// One ingredient line of a part. Its `id` is unique in the reading and stays with the line when parts
/// are joined, so a link never has to be re-counted.
public nonisolated struct RecipePartLine: Identifiable, Equatable, Sendable {
    /// Unique in the reading.
    public let id: Int
    /// The line as read: the text, and the amount, unit and food found in it.
    public var line: PastedIngredientLine

    public init(id: Int, line: PastedIngredientLine) {
        self.id = id
        self.line = line
    }
}

/// One part of a recipe spread over several pictures or headed groups: what one picture (plus any
/// steps-only pictures after it) or one "For the sauce:" group holds.
public nonisolated struct RecipePart: Identifiable, Equatable, Sendable {
    /// What a part becomes when the recipes are made.
    public enum Role: Equatable, Sendable {
        /// Part of the dish: its ingredients and steps are merged into the one dish recipe.
        case dish
        /// Its own saved recipe, which the dish (or another part) uses as an ingredient.
        case ownRecipe
    }

    /// Unique in the reading; stable across edits (joining removes the lower part's id).
    public let id: Int
    /// The part's name as its picture or heading gives it; nil when none was read (the app shows its
    /// own stand-in). The parts screen edits it through ``RecipePartsReading/renamePart(_:to:)``.
    public var title: String?
    /// The part's ingredient lines, in order. Empty for a part that holds only steps.
    public var lines: [RecipePartLine]
    /// The part's steps, in order.
    public var steps: [String]
    /// Prose read before the part's ingredients (a description); joins the recipe's notes.
    public var notes: String
    /// The pictures the part was read from (indexes into the shared pictures), in order: its own and
    /// any steps-only picture that joined it. Empty for a part read from text.
    public var pictureIndexes: [Int]
    /// The servings the part's own text states ("Serves 6"); nil when it states none.
    public var servings: Int?
    /// The amount the part's own text says it makes ("Makes about 1 litre"): a mass or a volume.
    public var statedMakes: RecipeYield?
    /// The role the PERSON chose on the parts screen; nil while the part follows its links (a part some
    /// line uses is its own recipe, everything else is the dish). Read the role that applies through
    /// ``RecipePartsReading/role(of:)``.
    public var chosenRole: Role?
    /// Whether the person left the part out: it is kept in the reading so it can be put back, and the
    /// plan skips it.
    public var isLeftOut: Bool
    /// Who read the part's text.
    public var reader: PastedRecipeDraft.Reader
    /// Whether the part's text was longer than the reader takes and was cut.
    public var wasShortened: Bool
    /// Why the on-device model did not read the part's text, when it was read line by line and the
    /// reader says (owner pick 2026-12-02): the recipe the part becomes says it in its review.
    public var helperMiss: PastedRecipeDraft.HelperMiss?

    public init(
        id: Int, title: String?, lines: [RecipePartLine], steps: [String] = [], notes: String = "",
        pictureIndexes: [Int] = [], servings: Int? = nil, statedMakes: RecipeYield? = nil,
        chosenRole: Role? = nil, isLeftOut: Bool = false,
        reader: PastedRecipeDraft.Reader = .lineByLine, wasShortened: Bool = false,
        helperMiss: PastedRecipeDraft.HelperMiss? = nil
    ) {
        self.id = id
        self.title = title
        self.lines = lines
        self.steps = steps
        self.notes = notes
        self.pictureIndexes = pictureIndexes
        self.servings = servings
        self.statedMakes = statedMakes
        self.chosenRole = chosenRole
        self.isLeftOut = isLeftOut
        self.reader = reader
        self.wasShortened = wasShortened
        self.helperMiss = helperMiss
    }
}

/// A proposed link: one ingredient line uses another part ("90 ml dill oil" uses "Herb oil").
public nonisolated struct RecipePartLink: Identifiable, Equatable, Sendable {
    /// The line that uses the part (``RecipePartLine/id``). A line carries at most one link.
    public var lineID: Int
    /// The part the line uses (``RecipePart/id``).
    public var partID: Int
    /// Whether the match is plain (the line says the part's own name, or the person made the link).
    /// An unsure link is still proposed and still on: the person confirms it on the parts screen.
    public var isSure: Bool
    /// Whether the link is on. The person turns a wrong one off; it stays listed so it can come back.
    public var isOn: Bool

    public var id: Int { lineID }

    public init(lineID: Int, partID: Int, isSure: Bool, isOn: Bool = true) {
        self.lineID = lineID
        self.partID = partID
        self.isSure = isSure
        self.isOn = isOn
    }
}

/// What several pictures, or a text with part headings, read as. See the file header.
public nonisolated struct RecipePartsReading: Equatable, Sendable {
    /// The parts, in picture (or text) order.
    public var parts: [RecipePart]
    /// The proposed links, at most one per line.
    public var links: [RecipePartLink]
    /// Pictures that held no recipe text (indexes into the shared pictures): the candidates for the
    /// dish's photo.
    public var textlessPictures: [Int]
    /// The recipe's name as a caption's opening lines give it; nil for pictures, where the dish is
    /// named after its first part (``dishName``).
    public var dishTitle: String?
    /// The servings a caption's opening lines state; nil when they state none.
    public var dishServings: Int?
    /// Steps a text gives for the whole dish, after its steps heading: they end the dish's steps.
    public var dishSteps: [String]
    /// A caption's description, for the dish's notes.
    public var dishNotes: String
    /// What became of a recipe in another language: translated, or why not. Nil for one read as written.
    public var translation: RecipeTranslationNote?

    public init(
        parts: [RecipePart] = [], links: [RecipePartLink] = [], textlessPictures: [Int] = [],
        dishTitle: String? = nil, dishServings: Int? = nil, dishSteps: [String] = [], dishNotes: String = ""
    ) {
        self.parts = parts
        self.links = links
        self.textlessPictures = textlessPictures
        self.dishTitle = dishTitle
        self.dishServings = dishServings
        self.dishSteps = dishSteps
        self.dishNotes = dishNotes
    }

    // MARK: - Reading it

    /// The part with `partID`, or nil.
    public func part(_ partID: Int) -> RecipePart? {
        parts.first { $0.id == partID }
    }

    /// The part that holds the line `lineID`, or nil.
    public func part(holdingLine lineID: Int) -> RecipePart? {
        parts.first { part in part.lines.contains { $0.id == lineID } }
    }

    /// The link the line `lineID` carries, on or off, or nil.
    public func link(forLine lineID: Int) -> RecipePartLink? {
        links.first { $0.lineID == lineID }
    }

    /// The role that applies to a part: the person's choice when they made one, else its own recipe
    /// when a line of another part that is not left out uses it, else the dish. A part with no
    /// ingredient lines is always the dish (a recipe needs an ingredient).
    public func role(of partID: Int) -> RecipePart.Role {
        guard let part = part(partID), !part.lines.isEmpty else { return .dish }
        if let chosen = part.chosenRole { return chosen }
        let ownLines = Set(part.lines.map(\.id))
        let isUsed = links.contains { link in
            guard link.isOn, link.partID == partID, !ownLines.contains(link.lineID),
                  let holder = self.part(holdingLine: link.lineID) else { return false }
            return !holder.isLeftOut
        }
        return isUsed ? .ownRecipe : .dish
    }

    /// The parts a line may be pointed at: every other part that is not left out and has ingredients.
    public func linkChoices(forLine lineID: Int) -> [RecipePart] {
        guard let holder = part(holdingLine: lineID) else { return [] }
        return parts.filter { $0.id != holder.id && !$0.isLeftOut && !$0.lines.isEmpty }
    }

    /// Whether `partID` has a part above it to join.
    public func canJoinWithPartAbove(_ partID: Int) -> Bool {
        guard let index = parts.firstIndex(where: { $0.id == partID }) else { return false }
        return index > 0
    }

    /// The dish's name: a caption's own, else the title of the first dish part that has one. Nil when
    /// neither exists (the app shows its own stand-in).
    public var dishName: String? {
        if let dishTitle, !dishTitle.isEmpty { return dishTitle }
        return parts.first { !$0.isLeftOut && $0.title != nil && role(of: $0.id) == .dish }?.title
    }

    /// The dish's servings: a caption's own, else the first dish part that states them, else 1.
    public var servings: Int {
        if let dishServings { return dishServings }
        return parts.first { !$0.isLeftOut && $0.servings != nil && role(of: $0.id) == .dish }?.servings ?? 1
    }

    /// The recipes this reading makes, as it stands now. Always valid, whatever was edited.
    public func plan() -> RecipeLinkPlan {
        RecipeLinkPlan(reading: self)
    }

    // MARK: - The parts screen's edits

    /// Renames a part. An empty name clears the title (the app shows its stand-in again).
    public mutating func renamePart(_ partID: Int, to title: String) {
        guard let index = parts.firstIndex(where: { $0.id == partID }) else { return }
        let trimmed = String(title.trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(RecipeWebImporter.maxImportedNameCharacters))
        parts[index].title = trimmed.isEmpty ? nil : trimmed
    }

    /// Joins a part with the one above it: the upper part keeps its id, title and role and gains the
    /// lower part's lines, steps and pictures. A link to the lower part now points at the joined part,
    /// and a link from one of its lines to the other half is dropped (a part cannot use itself).
    /// Nothing happens for the first part.
    public mutating func joinWithPartAbove(_ partID: Int) {
        guard let index = parts.firstIndex(where: { $0.id == partID }), index > 0 else { return }
        let lower = parts[index]
        var upper = parts[index - 1]
        upper.title = upper.title ?? lower.title
        upper.lines = Array((upper.lines + lower.lines).prefix(RecipeWebImporter.maxImportedIngredients))
        upper.steps = Array((upper.steps + lower.steps).prefix(RecipeWebImporter.maxImportedSteps))
        upper.notes = [upper.notes, lower.notes].filter { !$0.isEmpty }.joined(separator: "\n")
        upper.pictureIndexes += lower.pictureIndexes
        upper.servings = upper.servings ?? lower.servings
        upper.statedMakes = upper.statedMakes ?? lower.statedMakes
        upper.isLeftOut = upper.isLeftOut && lower.isLeftOut
        upper.wasShortened = upper.wasShortened || lower.wasShortened
        if lower.reader == .model { upper.reader = .model }
        parts[index - 1] = upper
        parts.remove(at: index)

        let joinedLines = Set(upper.lines.map(\.id))
        let keptLines = Set(parts.flatMap { $0.lines.map(\.id) })
        links = links.compactMap { link in
            var moved = link
            if moved.partID == lower.id { moved.partID = upper.id }
            guard keptLines.contains(moved.lineID) else { return nil }
            return moved.partID == upper.id && joinedLines.contains(moved.lineID) ? nil : moved
        }
    }

    /// Leaves a part out of the recipes, or puts it back.
    public mutating func setLeftOut(_ isLeftOut: Bool, part partID: Int) {
        guard let index = parts.firstIndex(where: { $0.id == partID }) else { return }
        parts[index].isLeftOut = isLeftOut
    }

    /// Switches a part between the dish and its own recipe: the person's choice, which holds whatever
    /// its links say. A part made its own recipe that no line uses is used whole by the dish.
    public mutating func setRole(_ role: RecipePart.Role, part partID: Int) {
        guard let index = parts.firstIndex(where: { $0.id == partID }) else { return }
        parts[index].chosenRole = role
    }

    /// Turns a line's proposed link on or off. Nothing happens for a line with no link.
    public mutating func setLink(on isOn: Bool, line lineID: Int) {
        guard let index = links.firstIndex(where: { $0.lineID == lineID }) else { return }
        links[index].isOn = isOn
    }

    /// Points a line at another part, or at none (`partID` nil: "Not linked"). A link the person makes
    /// is sure and on, and the part it points at becomes its own recipe unless they chose that role
    /// themselves afterwards. Nothing happens for a part the line may not use (``linkChoices(forLine:)``).
    public mutating func pointLink(line lineID: Int, at partID: Int?) {
        guard let partID else {
            setLink(on: false, line: lineID)
            return
        }
        guard linkChoices(forLine: lineID).contains(where: { $0.id == partID }),
              let target = parts.firstIndex(where: { $0.id == partID }) else { return }
        if parts[target].chosenRole == .dish { parts[target].chosenRole = nil }
        let link = RecipePartLink(lineID: lineID, partID: partID, isSure: true, isOn: true)
        if let existing = links.firstIndex(where: { $0.lineID == lineID }) {
            links[existing] = link
        } else {
            links.append(link)
        }
    }
}
