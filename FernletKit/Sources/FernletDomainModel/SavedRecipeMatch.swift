// SavedRecipeMatch.swift
// Food search review 2026-11-29, F15: which saved recipe a typed meal text names. Pure value logic.
import Foundation

/// Reads the person's saved recipes out of a typed meal text, by FULL name only.
///
/// Until 2026-11-30 a recipe was looked up one split part at a time, and a part matched when its
/// words were a subset of the recipe's name. With "Chicken and waffles" saved, "chicken and waffles"
/// logged two servings (one for "chicken", one for "waffles"), "chicken and rice" logged the recipe
/// plus rice, and "chicken" alone logged the whole recipe. The owner's rules of 2026-11-30:
///
/// - **The whole text first.** Everything typed is checked against the recipe names before it is
///   split. A match is one serving, or the count typed in front ("2 chicken and waffles").
/// - **A part needs the full name.** A split part, or a run of neighbouring parts, reads a recipe
///   only when it is that recipe's full name ("chili and a salad" with "Chili" saved, "chicken and
///   waffles and a coffee"). One word out of a longer name ("chicken") reads none.
/// - **A tie is said.** A name typed exactly wins outright. When several recipes fit equally, the
///   most recently edited one is taken and ``Pick/isTied`` is set, so the caller opens the review
///   sheet and names it.
///
/// **The same name** means the same words in any order, with joiners, articles and "of" set aside
/// (`ignoredWords` and the active language packs' joiners) and a regular plural or singular
/// counting as the word (`FoodItemSearch.matchVariants(for:)`): "chicken waffles", "waffles with
/// chicken" and "chicken and waffle" all name "Chicken and waffles"; "spicy chicken and waffles"
/// does not.
///
/// **A measured amount is not a serving.** "1 cup chili" and "200 g chili" read no recipe, because
/// a recipe is logged by the serving; they go on to the catalog as before. "2 servings of chili" and
/// "a bowl of chili" read the recipe (`servingWords`).
public nonisolated enum SavedRecipeMatch {
    /// One saved recipe read out of a typed text.
    public struct Pick: Equatable {
        /// The recipe the text names.
        public let recipe: RecipeDefinition
        /// The servings typed in front of the name; 1 when none was.
        public let servings: Double
        /// Whether another saved recipe fits the same words equally well, so this one was taken as
        /// the most recently edited and not because the text chose it.
        public let isTied: Bool

        /// The same recipe at `servings`: the amount chosen under Log meal's "Your recipe" row in place of
        /// the typed count.
        public func at(servings: Double) -> Pick {
            Pick(recipe: recipe, servings: servings, isTied: isTied)
        }
    }

    /// What a typed text holds: the recipes it names in full, and the rest of it.
    public struct Reading: Equatable {
        /// The recipes read, in typed order.
        public let picks: [Pick]
        /// The typed items no recipe was read from, joined with "and" for the resolver; nil when the
        /// recipes account for the whole text.
        public let remainder: String?
    }

    /// R2: the most words one name is compared on; a longer text names no recipe.
    static let maximumWords = 24
    /// R2: the most split items a text is read for recipes in.
    static let maximumItems = 8
    /// The most servings a typed count may ask for; a larger number is not read as a count.
    static let maximumServings = 20.0
    /// A name shorter than this many letters is never matched (the rule `MealBuilder` always had).
    static let minimumNameLength = 3

    /// Words that are not part of a recipe's name when two names are compared. FROZEN English
    /// matching input (`LocalizationBoundaryTests.frozenSavedRecipeWords`); the active language packs
    /// add their joiners ("y", "con"). "n" is "and" as in "chicken n waffles"; "'n'" and "n'" fold to
    /// it, because ``folded(_:)`` closes up apostrophes first (owner, 2026-11-30).
    static let ignoredWords: Set<String> = ["and", "n", "with", "or", "plus", "a", "an", "the", "some", "of"]

    /// Words that mean one serving of a saved recipe after an article or a count: "a bowl of chili",
    /// "2 servings of chili". Every other unit word is a measured amount, which reads no recipe.
    /// FROZEN English matching input (`LocalizationBoundaryTests.frozenSavedRecipeWords`).
    static let servingWords: Set<String> = [
        "serving", "servings", "portion", "portions", "helping", "helpings", "bowl", "bowls", "plate", "plates"
    ]

    /// The saved recipe `text` names in full, with the servings typed in front of it. Nil when it
    /// names none, or carries a measured amount.
    public static func pick(for text: String, in recipes: [RecipeDefinition]) -> Pick? {
        pick(for: text, in: Book(recipes))
    }

    /// The saved recipes `description` names: all of it first, then each run of split items, longest
    /// first. Nil when it names none.
    /// R2: bounded by `maximumItems` squared × the recipe book.
    public static func reading(of description: String, in recipes: [RecipeDefinition]) -> Reading? {
        let book = Book(recipes)
        guard !book.entries.isEmpty else { return nil }
        if let whole = pick(for: description, in: book) { return Reading(picks: [whole], remainder: nil) }
        let items = MealItemSplitter.items(from: MealItemSplitter.unmarked(description))
        guard items.count > 1, items.count <= maximumItems else { return nil }
        var picks: [Pick] = []
        var rest: [String] = []
        var index = 0
        while index < items.count {
            var taken = 0
            for length in stride(from: items.count - index, through: 1, by: -1) {
                let run = items[index..<(index + length)].joined(separator: " and ")
                guard let found = pick(for: run, in: book) else { continue }
                picks.append(found)
                taken = length
                break
            }
            if taken == 0 {
                rest.append(items[index])
                taken = 1
            }
            index += taken
        }
        guard !picks.isEmpty else { return nil }
        return Reading(picks: picks, remainder: rest.isEmpty ? nil : rest.joined(separator: " and "))
    }

    // MARK: - Internals

    /// The recipe book as compared: each recipe with its folded name and the words that name it.
    struct Book {
        /// One recipe with its name as compared.
        struct Entry {
            let recipe: RecipeDefinition
            let foldedName: String
            /// The words that name the dish, in the order the name gives them.
            let words: [String]
        }
        let entries: [Entry]

        init(_ recipes: [RecipeDefinition]) {
            entries = recipes.compactMap { recipe in
                let foldedName = SavedRecipeMatch.folded(recipe.name)
                let words = SavedRecipeMatch.nameWords(in: foldedName)
                guard foldedName.count >= SavedRecipeMatch.minimumNameLength, !words.isEmpty else { return nil }
                return Entry(recipe: recipe, foldedName: foldedName, words: words)
            }
        }
    }

    static func pick(for text: String, in book: Book) -> Pick? {
        let typed = MealItemSplitter.unmarked(text).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !typed.isEmpty, typed.count <= maximumWords, !book.entries.isEmpty else { return nil }
        // As typed, every word is the name: "7 layer dip" is the dip, not seven of a "layer dip".
        if let pick = best(named: typed.joined(separator: " "), servings: 1, in: book) { return pick }
        guard let amount = leadingAmount(in: typed) else { return nil }
        return best(named: amount.name, servings: amount.servings, in: book)
    }

    /// The servings typed in front of a name and the name after them: "2 chili", "a bowl of chili",
    /// "2 servings of chili". Nil when nothing is in front, or the amount is measured ("1 cup chili").
    static func leadingAmount(in typed: [String]) -> (servings: Double, name: String)? {
        var rest = typed[...]
        var servings = 1.0
        var readAmount = false
        if let first = rest.first, MealAmountText.leadingArticles.contains(first.lowercased()) {
            rest = rest.dropFirst()
            readAmount = true
        }
        if let first = rest.first,
           let count = Double(first.trimmingCharacters(in: CharacterSet(charactersIn: ",;:()"))) {
            guard count.isFinite, count > 0, count <= maximumServings else { return nil }
            servings = count
            rest = rest.dropFirst()
            readAmount = true
        }
        guard readAmount else { return nil }
        if let unitWord = rest.first.map(FoodItemSearch.normalized) {
            if servingWords.contains(unitWord) {
                rest = rest.dropFirst()
                if rest.first?.lowercased() == "of" { rest = rest.dropFirst() }
            } else if RecipeUnit.normalized(unitWord) != nil {
                return nil
            }
        }
        guard !rest.isEmpty else { return nil }
        return (servings, rest.joined(separator: " "))
    }

    /// The recipe whose name is `name`. The closest fit wins outright: the name as typed, then the
    /// same words in the same order ("chicken & waffles", "chicken waffle"), then the same words in
    /// any order. Several recipes at the winning closeness give the most recently edited, marked tied.
    static func best(named name: String, servings: Double, in book: Book) -> Pick? {
        let foldedName = folded(name)
        guard foldedName.count >= minimumNameLength else { return nil }
        let words = nameWords(in: foldedName)
        guard !words.isEmpty else { return nil }
        let fits: [(Book.Entry) -> Bool] = [
            { $0.foldedName == foldedName },
            { sameWords($0.words, words, inOrder: true) },
            { sameWords($0.words, words, inOrder: false) }
        ]
        // R2: three closeness levels.
        for fit in fits {
            let fitting = book.entries.filter(fit)
            guard let newest = fitting.max(by: { $0.recipe.updatedAt < $1.recipe.updatedAt }) else { continue }
            return Pick(recipe: newest.recipe, servings: servings, isTied: fitting.count > 1)
        }
        return nil
    }

    /// `text` as names are compared: an apostrophe closed up ("grandma's" is "grandmas"), then
    /// `FoodItemSearch.normalized`.
    static func folded(_ text: String) -> String {
        FoodItemSearch.normalized(
            text.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
        ).trimmingCharacters(in: .whitespaces)
    }

    /// The words of a folded name that name the dish: everything but ``ignoredWords`` and the active
    /// language packs' joiners.
    static func nameWords(in foldedName: String) -> [String] {
        var ignored = ignoredWords
        // R2: bounded by the active packs.
        for pack in InputLanguages.current.packs {
            ignored.formUnion(pack.mealJoiners.map(LanguagePack.folded))
            ignored.formUnion(pack.mealCompanions.map(LanguagePack.folded))
        }
        return foldedName.split(separator: " ").map(String.init).filter { !ignored.contains($0) }
    }

    /// Whether two names hold the same words, a regular plural or singular counting as the word;
    /// `inOrder` asks for the same order too.
    /// R2: bounded by ``maximumWords`` squared.
    static func sameWords(_ first: [String], _ second: [String], inOrder: Bool) -> Bool {
        guard first.count == second.count else { return false }
        if first == second { return true }
        let firstForms = first.map { Set(FoodItemSearch.matchVariants(for: $0)) }
        let secondForms = second.map { Set(FoodItemSearch.matchVariants(for: $0)) }
        if inOrder { return zip(firstForms, secondForms).allSatisfy { !$0.isDisjoint(with: $1) } }
        return firstForms.allSatisfy { forms in secondForms.contains { !$0.isDisjoint(with: forms) } }
            && secondForms.allSatisfy { forms in firstForms.contains { !$0.isDisjoint(with: forms) } }
    }
}
