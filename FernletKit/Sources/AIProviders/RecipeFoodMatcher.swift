// RecipeFoodMatcher.swift
// AIProviders
//
// Which catalog row a recipe line's food words name (2026-12-02). Until then a line took the first row
// of a search whatever it was: "1 head garlic" bound Boar's Head ham, "cold butter" lobster tails,
// "tomatos" tomatoseed oil, "minced beef" stew meat. A row is bound here only when it IS the food:
//
// 1. the person's own answer for the words, their own food, or the owner's hand-picked plain food;
// 2. a generic reference row whose name says every word whole and whose head noun is the food's
//    (`FoodIngredientIdentity`), never a dish, a baby food or a stand-in, in the state the line says;
// 3. a packaged product whose name says nothing but the words;
// 4. the same again with the words respelled (`RecipeFoodSpelling`) or with words that do not name the
//    food left out. Such a match is one to check, and the head noun is never left out.
//
// When nothing qualifies the line stays unbound: no food is better than a wrong one.
//
// Import only. The typed food search and the recipe editor's typeahead keep their own order
// (`FoodItemSearch`), which this only asks for tie-breaks.

import Foundation
import FernletDomainModel
import FoodCatalog

/// A catalog row a recipe line's words name, and how surely.
nonisolated struct RecipeFoodMatch: Equatable {
    /// How the row was found.
    enum Kind: Equatable {
        /// The person's own answer for the words, or their own food.
        case own
        /// The owner's hand-picked plain food for the words.
        case picked
        /// A generic reference row that is the food.
        case reference
        /// A packaged product named by the words.
        case packaged
    }

    /// The row.
    var item: FoodItem
    /// How it was found.
    let kind: Kind
    /// Words were respelled or left out to find it.
    var isAdjusted = false
    /// The words are another wording of the food's, or leave a choice ("butter or oil"), so it is one to check.
    var isLoose = false
    /// The name says nothing the line does not, in the state the line says, or every other row the
    /// words could mean has the same nutrition.
    let isPlain: Bool
    /// The shape left out of the words ("stalk" of "stalk celery"), which a bare count counts.
    var shape: RecipeCountNoun?
    /// A size word was left out of the words ("baby potatoes"), so one of the row is not one of the line's.
    var isAnotherSize = false
    /// How far the row is from the state the line says (`RecipeRowState.penalty(for:)`).
    var statePenalty = 0
    /// The words it was found by, when they are not the line's own ("shallots" of "shallotts").
    var words: [String]?

    /// Whether the food itself needs no second look (its amount still may).
    var isSure: Bool {
        guard !isAdjusted, !isLoose else { return false }
        return kind == .packaged ? false : isPlain
    }
}

/// What a line says of the food it names, and what the food must weigh.
nonisolated struct RecipeFoodRequest {
    /// The food's words as the line reads them.
    let name: String
    /// What the line says of the food's state.
    var states: Set<RecipeFoodState> = []
    /// The lean of ground meat the line states ("80/20").
    var lean: RecipeLeanRatio?
    /// The catalog order that settles what the matcher's own rules leave open. The reviewed imports take
    /// the recipe order; the web estimate, which nobody reviews, keeps the standard one it always had.
    var order = FoodSearchRanking.ingredientIdentity
    /// The line measures or cuts the food as only a fresh herb is ("1/4 cup chopped parsley").
    var impliesFresh = false
    /// The line measures the food by the teaspoon or pinch, as spices are.
    var isSpoonful = false
    /// The line measures the food by the spoon or pinch.
    var isBySpoon = false
    /// The line counts the food by the tube.
    var isTube = false
    /// The line weighs the food or counts it by what it is sold in.
    var isPacked = false
    /// The line weighs the food.
    var isWeighed = false
    /// How much of a seasoning the line says, as far as counting nothing goes.
    var amount = RecipeCountsNothing.Amount.unstated
    /// The line counts the food by the bottle.
    var isBottle = false
    /// The line writes the food's state before it ("dried mint", not "200 g linguine, cooked al dente").
    var saysStateFirst = false
    /// The line counts stock by the cube.
    var isDryBroth = false
    /// The line says the food is made of plants: never meat.
    var isPlantBased = false
    /// The animal a bare cut is of ("sirloin" is beef), when the line names none.
    var animal: String?
    /// The line names a whole bird.
    var isWholeBird = false
    /// The line says the meat comes with its skin or bone.
    var saysSkin = false
    /// The line's words.
    var lineWords: Set<String> = []
    /// The line goes on to cook the food ("200 g linguine, cooked al dente").
    var isCookedLater = false
    /// The food's name with the line's words straight before it, the longest first.
    var phrases: [String] = []
    /// The line says the bird comes without its skin or bone.
    var isSkinless = false
    /// The name says what the food is kept in or comes with ("tomatoes in oil").
    var saysTail: Bool { FoodItemSearch.normalized(name).split(separator: " ").contains { RecipeFoodWords.tailOpeners.contains(String($0)) } }
    /// Nothing else named the food, so the layers' other rows may (`RecipeLayerRule`).
    var opensLayers = false
    /// How well a row weighs the line's amount. The noun is the shape the words counted the food by, when
    /// one was left out of them.
    var weighs: (FoodItem, RecipeCountNoun?) -> RecipeWeighing = { _, _ in .stated }
    /// What a line that counts the food weighs on a row, in grams; nil for any other line.
    var countedGrams: ((FoodItem) -> Double?)?
    /// The line's food is a dried fruit by its name ("prunes", "raisins"), which no can's or wet row is.
    var isDriedByName = false
}

/// Finds the row a recipe line's food words name. Stateless; every loop is bounded by the words of one
/// line and ``maximumRanked`` rows.
nonisolated enum RecipeFoodMatcher {
    /// Most words of a food read.
    static let maximumWords = 8
    /// Most words of a name looked at.
    static let maximumTokens = 40
    /// Most reference rows ranked for one set of words.
    static let maximumRanked = 600
    /// Most rows fetched in full.
    static let maximumFetched = 32
    /// Most shortened wordings of one set of words.
    static let maximumShortenings = 48
    /// Most rankings of reference rows for one line (R2).
    static let maximumAttempts = 200
    /// Most packaged products read for one set of words, from each file.
    static let maximumPackaged = 400

    /// The row `request` names, or nil when none is the food.
    static func match(_ request: RecipeFoodRequest, catalog: FoodCatalog) -> RecipeFoodMatch? {
        if let own = ownAnswer(request, catalog: catalog) { return own }
        guard !RecipeFoodWording.countsNothing(request.name, amount: request.amount) else { return nil }
        let english = FoodQueryTranslation.english(for: request.name)
        if let found = englishMatch(english, request: request, catalog: catalog) { return found }
        return english == request.name ? nil : englishMatch(request.name, request: request, catalog: catalog)
    }

    /// The layers' row a line names when nothing else does (the owner's decision of 2026-12-03, `RecipeLayerRule`): by its
    /// words as they stand, without the shape they count or the words that say how it looks. Always one to check.
    static func layered(_ request: RecipeFoodRequest, catalog: FoodCatalog) -> RecipeFoodMatch? {
        guard RecipeLayerRule.setting == .othersLast, !RecipeFoodWording.countsNothing(request.name, amount: request.amount) else { return nil }
        var last = request
        last.opensLayers = true
        let english = FoodQueryTranslation.english(for: request.name)
        last.states.formUnion(RecipeRowState.stateWords(in: english).compactMap { RecipeFoodState(rawValue: $0) })
        let words = contentWords(english), index = catalog.referenceIndex()
        // A word no row says names no row.
        guard !words.isEmpty, words.allSatisfy(index.knows), !words.allSatisfy(RecipeFoodWords.nameless.contains) else { return nil }
        let attempt = RecipeFoodAttempt(request: last, catalog: catalog, index: index)
        guard var found = attempt.reference(words) ?? attempt.withoutShape(words)
            ?? attempt.shortened(words, dropping: RecipeFoodWords.descriptors) else { return nil }
        found.isAdjusted = true
        return found
    }

    /// The person's own answer for the words, else a food of their own that is exactly what the words name: before
    /// the owner's picks, and before a word that counts nothing. One whose name adds something answers after the picks.
    /// To check when the line says a state, lean or animal the row is not of.
    static func ownAnswer(_ request: RecipeFoodRequest, catalog: FoodCatalog) -> RecipeFoodMatch? {
        if let own = catalog.rememberedRecipeFood(for: request.name) {
            return RecipeFoodMatch(item: own, kind: .own, isPlain: !isContradicted(own, by: request))
        }
        guard !catalog.ownFoods().isEmpty else { return nil }
        let attempt = RecipeFoodAttempt(request: request, catalog: catalog, index: catalog.referenceIndex())
        guard let found = attempt.ownFood(contentWords(request.name)), found.isPlain else { return nil }
        return isContradicted(found.item, by: request) ? RecipeFoodMatch(item: found.item, kind: .own, isPlain: false) : found
    }

    /// Whether a line says a state, lean or animal `item` is not of.
    private static func isContradicted(_ item: FoodItem, by request: RecipeFoodRequest) -> Bool {
        let state = RecipeRowState(name: item.name, category: item.category)
        if !request.states.isEmpty, state.penalty(for: request.states) > 0 { return true }
        if let lean = request.lean, lean.distance(fromName: item.name) != 0 { return true }
        guard state.family == .meat || state.family == .curedMeat else { return false }
        let says = request.animal.map { animal in FoodWordStem.stems(in: item.name).contains(animal) }
        return request.isPlantBased || says == false
    }

    /// ``match(_:catalog:)`` for one English wording: as it stands, its first alternative ("butter or
    /// oil"), and then respelled or shortened.
    private static func englishMatch(_ name: String, request asked: RecipeFoodRequest, catalog: FoodCatalog) -> RecipeFoodMatch? {
        var request = asked
        request.states.formUnion(RecipeRowState.stateWords(in: name).compactMap { RecipeFoodState(rawValue: $0) })
        let attempt = RecipeFoodAttempt(request: request, catalog: catalog, index: catalog.referenceIndex())
        if let dry = attempt.dryBroth(name) { return dry }
        if let picked = (request.phrases + [name]).lazy.compactMap({ attempt.worded($0) }).first { return picked }
        let plain = RecipeFoodWording.plainQuery(for: name)
        var words = contentWords(plain ?? name)
        if request.lean != nil { words = RecipeLeanRatio.dropping(from: words) }
        guard !words.isEmpty else { return nil }
        for alternative in alternatives(of: name) {
            guard var found = attempt.asWritten(contentWords(alternative)) ?? attempt.adjusted(contentWords(alternative)) else { continue }
            found.isLoose = true
            return found
        }
        if plain != nil, var found = attempt.asWritten(words) {
            // A variety read as the one row USDA keeps ("smoked paprika") is one to check.
            found.isLoose = words != contentWords(name)
            return found
        }
        guard !words.allSatisfy(RecipeFoodWords.nameless.contains) else { return nil }
        if let found = attempt.groundCut(words) ?? attempt.countedShape(words) ?? attempt.cutByItsShape(words) { return found }
        if words.contains(where: { attempt.index.documentCount(of: $0) == 1 }), let found = attempt.respelledMatch(words) { return found }
        return attempt.asWritten(words).map { attempt.plainer(attempt.weighed($0, words), words) } ?? attempt.adjusted(words)
    }

    /// The words of `text` that name something: normalized, without joiners, a lone digit kept only
    /// where the search keeps it ("2% milk"), and the words that trail the food put before it ("chicken
    /// breast boneless skinless"), so the last word is the food's head noun.
    static func contentWords(_ text: String) -> [String] {
        let tokens = FoodItemSearch.searchTokens(in: RecipeFoodWords.withLetterNames(text), stripsStopwords: false)
        if let fixed = RecipeFoodWords.fixedNames.first(where: { $0 == tokens }) { return fixed }
        // What the food is kept in or comes with ("tomatoes in oil") is said before it, so it is not the head.
        let tail = tokens.firstIndex { RecipeFoodWords.tailOpeners.contains($0) } ?? tokens.endIndex
        let said = tail > 0 ? tokens[tail...] + tokens[..<tail] : tokens[...]
        // "Cheese cheese cheese" says one word; "mahi mahi" is a name.
        var seen: [String: Int] = [:]
        let words = said.prefix(maximumTokens).filter { word in
            guard !RecipeFoodWords.joiners.contains(word) else { return false }
            seen[word, default: 0] += 1
            return seen[word, default: 0] <= 2
        }.prefix(maximumWords)
        // Bacon fat and duck fat are fats, not fat bacon.
        if words.count > 1, words.last == "fat", words.dropLast().last.map({ $0 == "bacon" || RecipeFoodWords.animals.contains($0) }) == true { return Array(words) }
        let trailing = words.reversed().prefix {
            RecipeFoodWords.descriptors.contains($0) || RecipeFoodWords.changingDescriptors.contains($0)
        }.count
        guard trailing > 0, trailing < words.count else { return Array(words) }
        return Array(words.suffix(trailing)) + Array(words.dropLast(trailing))
    }

    /// The foods of "A or B", first as written and then with B's last word ("flank or skirt steak").
    static func alternatives(of name: String) -> [String] {
        let folded = LanguagePack.folded(name)
        guard let joint = folded.range(of: " or ") else { return [] }
        let first = String(folded[..<joint.lowerBound]).trimmingCharacters(in: .whitespaces)
        guard !first.isEmpty else { return [] }
        let last = folded[joint.upperBound...].split(separator: " ").last.map(String.init) ?? ""
        // "butter or oil" is butter; "flank or skirt steak" is flank steak.
        return folded[joint.upperBound...].contains(" ") && !last.isEmpty && !first.hasSuffix(last) ? [first + " " + last, first] : [first]
    }
}

/// What one line's search has already worked out. Used by one ``RecipeFoodAttempt``, on one thread.
nonisolated final class RecipeFoodMemo {
    /// The corrections of a wording.
    var corrections: [[String]: [[String]]] = [:]
    /// Whether some name says a word.
    var said: [String: Bool] = [:]
    /// How many times reference rows were ranked.
    var rankings = 0
}

/// One line's search through the catalog, for one ``RecipeFoodRequest``.
nonisolated struct RecipeFoodAttempt {
    /// What the line names.
    let request: RecipeFoodRequest
    /// The catalog searched.
    let catalog: FoodCatalog
    /// Its reference rows.
    let index: FoodReferenceIndex
    /// What was already asked for this line.
    let memo = RecipeFoodMemo()

    /// `found`, or when nothing weighs the line on it, the same food under a shorter wording that does:
    /// "full fat cottage cheese" has no cup, "cottage cheese" of the same nutrition has.
    func weighed(_ found: RecipeFoodMatch, _ words: [String]) -> RecipeFoodMatch {
        guard found.kind == .reference, request.weighs(found.item, found.shape) == .unweighed,
              let other = shortened(words, dropping: nil), !other.isAnotherSize, request.weighs(other.item, other.shape) > .typical,
              RecipeReferenceRanking.isSameNutrition(found.item, other.item) else { return found }
        return marked(other)
    }

    /// The row `words` name with nothing respelled or left out.
    func asWritten(_ words: [String]) -> RecipeFoodMatch? {
        guard !words.isEmpty else { return nil }
        return worded(words.joined(separator: " ")) ?? searched(words)
    }

    /// The row `words` name as searched for, beside the owner's wordings.
    func searched(_ words: [String]) -> RecipeFoodMatch? {
        plainPick(words) ?? ownFood(words) ?? reference(words)
    }

    /// The row the owner picked for exactly `name` (`RecipeFoodWording`), tried with a state the line says
    /// first ("cooked rice"). A state the row is not in wins over it.
    func worded(_ name: String) -> RecipeFoodMatch? {
        let states = request.states.map(\.rawValue).sorted()
        for said in states.map({ $0 + " " + name }) + [name] {
            let saysState = said.split(separator: " ").contains { states.contains(String($0)) }
            let found = RecipeFoodWording.entries(for: said).lazy.compactMap { answer($0, name: name, saysState: saysState) }.first
            if let found { return found }
        }
        return nil
    }

    /// States that say nothing of which row a food is.
    private static let passingStates: Set<RecipeFoodState> = [.drained, .melted]

    /// `entry`'s row, unless the line says it is not meant. `saysState`: the entry's words say the state too.
    private func answer(_ entry: RecipeFoodWording.Entry, name: String, saysState: Bool) -> RecipeFoodMatch? {
        guard case .row(let id) = entry.target, isMeant(entry.use), let item = catalog.item(id: id) else { return nil }
        let isRefused = !entry.words.contains("free") && RecipeRowRefusals.refuses(item, request: request)
        if request.saysSkin, item.name.localizedCaseInsensitiveContains("skinless") { return nil }
        if request.isBottle, FoodPortionReader.bottleGrams(in: item.portions) == nil,
           let other = searched(RecipeFoodMatcher.contentWords(name)) { return other }
        guard isAnimalAllowed(item) else { return nil }
        // "Lean ground pork" is the row the owner picked for it, however lean a label's "lean" is.
        let saysLean = request.lean?.isLabel == true && entry.words.split(separator: " ").contains("lean")
        if let lean = request.lean, !saysLean, lean.distance(fromName: item.name) != 0 { return groundMeat(like: item) }
        let isSaid = saysState || request.states.isSubset(of: Self.passingStates)
        let stated = isSaid ? 0 : RecipeRowState(name: item.name, category: item.category).penalty(for: request.states)
        let penalty = isRefused ? max(stated, RecipeRowState.conflict) : stated
        if penalty > 0 {
            // By the line's words, else by the pick's own name ("Spearmint, dried" for dried mint).
            let own = item.name.split(separator: ",").first.map { RecipeFoodMatcher.contentWords(String($0)) } ?? []
            for wording in [RecipeFoodMatcher.contentWords(name)] + (request.saysStateFirst ? [own] : []) {
                if let found = agreeing(with: item, wording: wording, below: penalty) { return found }
            }
            guard penalty < RecipeRowState.conflict else { return nil }
        }
        let isDoubted = entry.isToCheck || (entry.use == .checkByTeaspoon && request.isSpoonful)
        return RecipeFoodMatch(item: item, kind: .picked, isLoose: isDoubted, isPlain: penalty == 0, statePenalty: penalty)
    }

    /// The row of a pick's own variety in a state nearer the line's, by `wording`: "cooked whole wheat pasta" is the cooked
    /// whole-wheat row, before the plain cooked pasta of the pick's own name.
    private func agreeing(with pick: FoodItem, wording: [String], below penalty: Int) -> RecipeFoodMatch? {
        if let found = searched(wording), found.statePenalty < penalty, RecipeReferenceRanking.isSameVariety(found.item, of: pick, words: wording) {
            return found
        }
        return wording.count > 1 ? ofTheVariety(pick, wording: wording, below: penalty) : nil
    }

    /// The best ranked row of `wording` that is the pick's own variety in a nearer state, past rows of other kinds ("Pasta,
    /// whole grain, 51% whole wheat", where the owner's whole-wheat pasta has its own cooked row).
    private func ofTheVariety(_ pick: FoodItem, wording: [String], below penalty: Int) -> RecipeFoodMatch? {
        // A lean ratio the line states is the ground meat's own reading.
        guard request.lean == nil else { return nil }
        memo.rankings += 1
        guard memo.rankings <= RecipeFoodMatcher.maximumAttempts else { return nil }
        let ranked = RecipeReferenceRanking(words: wording, request: request, catalog: catalog, index: index).rankedRows().prefix(RecipeFoodMatcher.maximumFetched)
        let stems = Set(wording.map(FoodWordStem.of))
        for row in ranked where stems.isSubset(of: row.row.stems) && row.state.penalty(for: request.states) < penalty {
            guard let item = catalog.item(id: row.row.reference.id), RecipeReferenceRanking.isSameVariety(item, of: pick, words: wording),
                  !RecipeRowRefusals.refuses(item, request: request) else { continue }
            return RecipeFoodMatch(item: item, kind: .reference, isPlain: false, statePenalty: row.state.penalty(for: request.states))
        }
        return nil
    }

    /// Whether a row may answer a line that names a plant food or a whole bird: no meat for the first, the bird
    /// with its skin for the second.
    private func isAnimalAllowed(_ item: FoodItem) -> Bool {
        let family = RecipeRowState(name: item.name, category: item.category).family
        guard family == .meat || family == .curedMeat else { return true }
        return !request.isPlantBased && !(request.isWholeBird && item.name.contains("meat only"))
    }

    /// The ground meat of the lean the line says, of the animal `item` is: "beef mince (5% fat)".
    private func groundMeat(like item: FoodItem) -> RecipeFoodMatch? {
        let segments = item.name.split(separator: ",").prefix(2).map { FoodItemSearch.normalized(String($0)) }
        guard segments.count == 2, segments[1] == "ground" else { return nil }
        return reference(["ground", segments[0]])
    }

    private func isMeant(_ use: RecipeFoodWording.Use) -> Bool {
        switch use {
        case .always, .checkByTeaspoon: true
        case .spoonOnly: request.isBySpoon
        case .notBySpoon: !request.isBySpoon
        case .spoonOrTube: request.isBySpoon || request.isTube
        case .loose: !request.isPacked
        case .drySpoon: request.isBySpoon && !request.impliesFresh
        case .spoonOrWeight: request.isBySpoon || request.isWeighed
        case .notByTeaspoon: !request.isSpoonful || request.impliesFresh
        }
    }

    /// The row `words` name once respelled, as a packaged product, or with words left out.
    func adjusted(_ words: [String]) -> RecipeFoodMatch? {
        guard !words.isEmpty else { return nil }
        for joined in RecipeFoodSpelling.joinings(of: words, in: index) {
            // One word read as two is a food's whose name says them side by side ("saltfish" is no canned fish with salt).
            guard var found = asWritten(joined) ?? shortened(joined, dropping: RecipeFoodWords.descriptors).map(marked), joined.count < words.count || found.isPlain || Self.says(joined, readFor: words, in: found.item.name) else { continue }
            found.words = joined
            return found
        }
        if let found = chocolate(words) ?? powdered(words) { return found }
        let respelled = corrections(of: words)
        if let found = firstMatch(of: respelled, { asWritten($0) ?? wordedOrVariety($0) }) { return marked(found) }
        if let found = firstMatch(of: respelled, { spice($0) ?? withoutShape($0) }) { return marked(found) }
        if let found = spice(words) { return marked(found) }
        if let found = withoutShape(words) { return found }
        if let found = leaner(words) { return marked(found) }
        if respelled.isEmpty, let found = shortened(words, dropping: RecipeFoodWords.descriptors) { return marked(found) }
        for whole in Self.wholeMilkWords(words) {
            if let found = asWritten(whole) { return marked(found) }
        }
        if let found = pickedByFewerWords(words) ?? asPrepared(words) ?? undescribed(words) { return marked(found) }
        if let found = plantMilk(words) ?? productOfItsName(words) { return marked(found) }
        if respelled.isEmpty, let found = packaged(words, inAnyAisle: false) { return found }
        if let found = firstMatch(of: respelled + [words], { shortened($0, dropping: nil) }) { return marked(found) }
        let spaced = RecipeFoodSpelling.splits(of: words, in: index)
        if let found = firstMatch(of: respelled + [words] + spaced, { packaged($0, inAnyAisle: true) }) { return respelled.isEmpty ? found : marked(found) }
        return relaxed(words)
    }

    /// Whether a name says side by side the two words that `split` has for one of `words` ("Tomatoes, sun-dried").
    private static func says(_ split: [String], readFor words: [String], in name: String) -> Bool {
        guard let position = words.indices.first(where: { words[$0] != split[$0] }), position + 1 < split.count else { return false }
        let pair = split[position...(position + 1)].map(FoodWordStem.of)
        let named = FoodWordStem.words(in: name).map(FoodWordStem.of)
        return named.indices.dropLast().contains { Array(named[$0...($0 + 1)]) == pair }
    }

    /// `words` with "full fat" ("full cream" of milk) as USDA says it of milk, yogurt and cheese: whole, the
    /// plain one first.
    static func wholeMilkWords(_ words: [String]) -> [[String]] {
        guard let full = words.firstIndex(of: "full"), full + 1 < words.count,
              words[full + 1] == "fat" || (words[full + 1] == "cream" && words.last == "milk") else { return [] }
        let whole = Array(words[..<full]) + ["whole"] + Array(words[(full + 2)...])
        return [["plain"] + whole, whole]
    }

    /// ``RecipeFoodSpelling``'s corrections of `words`, worked out once a line.
    private func corrections(of words: [String]) -> [[String]] {
        if let known = memo.corrections[words] { return known }
        let found = RecipeFoodSpelling.corrections(of: words, in: index, catalog: catalog)
        memo.corrections[words] = found
        return found
    }

    /// Whether some product or reference name says `word` in either number, asked once a line.
    private func isSaid(_ word: String) -> Bool {
        if let known = memo.said[word] { return known }
        let said = index.knows(word) || catalog.documentCount(of: word) > 0 || catalog.documentCount(of: FoodWordStem.of(word)) > 0
            || catalog.documentCount(of: word + "s") > 0
        memo.said[word] = said
        return said
    }

    /// The row `words` name once their misspelt words are corrected, and nothing else is changed.
    func respelledMatch(_ words: [String]) -> RecipeFoodMatch? {
        firstMatch(of: corrections(of: words), { asWritten($0) }).map(marked)
    }

    /// The best of what `find` answers for `wordings`: the first that weighs the line, else the first.
    func firstMatch(of wordings: [[String]], _ find: ([String]) -> RecipeFoodMatch?) -> RecipeFoodMatch? {
        var fallback: RecipeFoodMatch?
        for words in wordings.prefix(RecipeFoodSpelling.maximumWordings) {
            guard var found = find(words) else { continue }
            found.words = found.words ?? words
            if request.weighs(found.item, found.shape) > .typical { return found }
            fallback = fallback ?? found
        }
        return fallback
    }

    /// `match` marked as respelled or shortened.
    func marked(_ match: RecipeFoodMatch) -> RecipeFoodMatch {
        var match = match
        match.isAdjusted = true
        return match
    }

    // MARK: - Picked and own foods

    /// The owner's plain food for exactly `words`, or for their last word when its name says the others too
    /// ("whole milk" is the plain milk's own name); unless the line says a state it is not in.
    func plainPick(_ words: [String]) -> RecipeFoodMatch? {
        let id = FoodPlainness.recipeDefaultID(for: words) ?? FoodPlainness.reachedByID(for: words, recipeOrder: true)?.id
        if let id, let picked = picked(id, words: []) { return inItsState(picked, words) }
        // The web estimate keeps the rows it always bound for longer wordings.
        guard id == nil, request.order != .standard, words.count >= 2, let head = words.last, let own = FoodPlainness.recipeDefaultID(for: [head]) else { return nil }
        return picked(own, words: words).map { inItsState($0, words) }
    }

    /// States a hand-picked food is another food in: "frozen yogurt", "canned milk", "dried mozzarella".
    private static let changingStates: Set<RecipeFoodState> = [.frozen, .canned, .dried, .dry, .cooked]

    /// `picked`, or the row of the food in the state the line says, or `picked` to check when no row is.
    private func inItsState(_ picked: RecipeFoodMatch, _ words: [String]) -> RecipeFoodMatch {
        let states = request.states.intersection(Self.changingStates)
        guard !states.isEmpty, picked.statePenalty > 0 else { return picked }
        let name = words.joined(separator: " ")
        let sayings = states.map(\.rawValue).sorted().filter { !words.contains($0) }.flatMap(Self.sayings)
        for said in sayings {
            if let entry = RecipeFoodWording.entry(for: said + " " + name), let found = answer(entry, name: name, saysState: true) { return found }
        }
        for said in sayings {
            if let found = reference([said] + words), found.statePenalty < picked.statePenalty, Self.isFiledAlike(found.item, picked.item) { return found }
        }
        return RecipeFoodMatch(item: picked.item, kind: .picked, isPlain: false, statePenalty: picked.statePenalty)
    }

    /// Whether two rows open with one food ("Milk, canned" and "Milk, whole", no "Nuts, coconut milk").
    private static func isFiledAlike(_ first: FoodItem, _ second: FoodItem) -> Bool {
        let heads = [first, second].map { item in
            item.name.split(separator: ",").first.flatMap { FoodWordStem.words(in: String($0)).last }.map(FoodWordStem.of)
        }
        return heads[0] == heads[1]
    }

    /// The words a state is said by in a food's name.
    private static func sayings(of state: String) -> [String] {
        state == RecipeFoodState.dried.rawValue ? ["dried", "dry", "powdered"] : [state]
    }

    /// The hand-picked food `id`, when its name says every one of `words` and it is in the state the line says.
    private func picked(_ id: UUID, words: [String]) -> RecipeFoodMatch? {
        guard let item = catalog.item(id: id), !RecipeRowRefusals.refuses(item, request: request) else { return nil }
        let said = FoodWordStem.stems(in: item.name)
        guard words.allSatisfy({ said.contains(FoodWordStem.of($0)) }),
              isAnimalAllowed(item), !(request.saysSkin && item.name.localizedCaseInsensitiveContains("skinless")) else { return nil }
        let penalty = RecipeRowState(name: item.name, category: item.category).penalty(for: request.states)
        guard penalty < RecipeRowState.conflict else { return nil }
        return RecipeFoodMatch(item: item, kind: .picked, isPlain: true, statePenalty: penalty)
    }

    /// The person's own food that is the food the words name.
    func ownFood(_ words: [String]) -> RecipeFoodMatch? {
        // One saved without nutrition by an import that found nothing is no answer.
        let own = catalog.ownFoods().filter { !$0.isCustomIngredientWithoutNutrition }
        guard !own.isEmpty, let head = FoodIngredientIdentity.QueryHead(searchTokens: words, normalizedQuery: words.joined(separator: " ")) else { return nil }
        let query = words.joined(separator: " ")
        let found = FoodItemSearch.results(for: query, in: own, limit: 1, stripsStopwords: false, ranking: .ingredientIdentity).first
        guard let found, head.isNamed(by: found), FoodItemSearch.nameStatesQueryAsWords(found.name, query: query, stripsStopwords: false)
        else { return nil }
        return RecipeFoodMatch(item: found, kind: .own, isPlain: PastedRecipeReader.nameAddsOnlyPreparation(found.name, query: query))
    }

    // MARK: - Reference rows

    /// The reference row that is the food `words` name, or nil.
    func reference(_ words: [String], byMaker: Bool = true, shape: RecipeCountNoun? = nil) -> RecipeFoodMatch? {
        memo.rankings += 1
        guard memo.rankings <= RecipeFoodMatcher.maximumAttempts else { return nil }
        return RecipeReferenceRanking(words: words, request: request, catalog: catalog, index: index, allowsMaker: byMaker, shape: shape).best()
    }

    /// A spice named by its form ("cumin powder", "ground coriander", "saffron threads").
    func spice(_ words: [String]) -> RecipeFoodMatch? {
        let forms = words.filter { RecipeFoodWords.spiceForms.contains(FoodWordStem.of($0)) }
        guard !forms.isEmpty, forms.count < words.count else { return nil }
        // Granulated garlic is garlic powder.
        if forms.contains("granulated"), let powder = reference(words.filter { $0 != "granulated" } + ["powder"]) { return powder }
        let rest = words.filter { !RecipeFoodWords.spiceForms.contains(FoodWordStem.of($0)) }
        guard let found = RecipeReferenceRanking(words: rest, request: request, catalog: catalog, index: index, spicesOnly: true).best() else { return nil }
        return found
    }

    // MARK: - Words left out

    /// The food `words` name without the shape it is cut as: "salmon fillets" is salmon. The same food, so
    /// not a shortened wording; a bare count counts the shape ("1 head garlic" is no clove).
    func withoutShape(_ words: [String]) -> RecipeFoodMatch? {
        let saysFish = !RecipeFoodWords.sea.isDisjoint(with: words)
        let isShape = words.indices.map { index in
            let stem = FoodWordStem.of(words[index])
            // A cube steak is a cut of its own.
            if index + 1 < words.count, RecipeFoodWords.cutKinds.contains(FoodWordStem.of(words[index + 1])), !saysFish { return false }
            return RecipeFoodWords.shapes.contains(stem) || (saysFish && stem == "steak")
        }
        let kept = zip(words, isShape).filter { !$0.1 }.map(\.0)
        guard !kept.isEmpty, kept.count < words.count,
              !kept.allSatisfy({ RecipeFoodWords.nameless.contains($0) || RecipeFoodWords.plantWords.contains($0) }) else { return nil }
        let dropped = zip(words, isShape).filter { $0.1 }.map { FoodWordStem.of($0.0) }
        // "Round dumpling wrappers" are no dumplings.
        if dropped.contains("wrapper"), kept.last.map({ RecipeFoodWords.dishNouns.contains(FoodWordStem.of($0)) }) == true { return nil }
        let noun = dropped.first.flatMap(RecipeFoodWords.noun)
        // "Tuna steaks" are no canned tuna, "soy chunks" no soy sauce.
        var found = dropped.contains("steak") ? nil : worded(kept.joined(separator: " ")) ?? plainPick(kept)
        if let picked = found, Self.isOnlyInTheName(kept, of: picked.item) { return nil }
        if found != nil { found?.shape = noun }
        found = found ?? RecipeReferenceRanking(words: kept, request: request, catalog: catalog, index: index, shape: noun).best()
        guard let found, !Self.isDish(found.item, named: kept) else { return nil }
        if !RecipeFoodWords.cutShapes.isDisjoint(with: dropped), isNeverCut(kept) { return marked(found) }
        guard dropped.contains(where: { Self.isDoubtful($0, of: found.item) }) else { return found }
        // A product of that name, unless the line counts the shape ("1 stick mozzarella").
        return (request.countedGrams == nil ? packaged(words, inAnyAisle: false) : nil) ?? marked(found)
    }

    /// Whether a pick's one word only tells its row's food from others of its kind: the soy of "Soy sauce".
    private static func isOnlyInTheName(_ words: [String], of item: FoodItem) -> Bool {
        let said = FoodWordStem.words(in: item.name).map(FoodWordStem.of)
        return words.count == 1 && said.count > 1 && said[0] == FoodWordStem.of(words[0]) && RecipeFoodWords.carriers.contains(said[1])
    }

    /// Whether a food is no thing that is cut, so a shape makes another of it ("mustard strips", "peanut butter chunks"), or a
    /// pick of the owner's that is meant only of some amounts of it ("pepper strips").
    private func isNeverCut(_ words: [String]) -> Bool {
        guard let last = words.last.map(FoodWordStem.of) else { return false }
        if RecipeFoodWords.neverCut.contains(last) || (last == "butter" && words.count > 1) { return true }
        return words.count == 1 && (RecipeFoodWording.entry(for: words[0]).map { $0.use != .always } ?? false)
    }

    /// Whether a row is filed as a dish ("Lasagna with chicken" is no sheet of it).
    private static func isDish(_ item: FoodItem, named words: [String]) -> Bool {
        guard let last = words.last, RecipeFoodWords.dishNouns.contains(FoodWordStem.of(last)) else { return false }
        let category = FoodItemSearch.normalized(item.category)
        return RecipeFoodWords.dishCategories.contains(where: category.contains)
    }

    /// Whether the shape left out may make another food of `item`: none its portions or name say, nor one its kind has.
    private static func isDoubtful(_ shape: String, of item: FoodItem) -> Bool {
        guard RecipeFoodWords.doubtfulShapes.contains(shape) else { return false }
        let said = item.portions.prefix(FoodPortionReader.maxPortionsRead).reduce(into: FoodWordStem.stems(in: item.name)) {
            $0.formUnion(FoodWordStem.stems(in: $1.unit + " " + ($1.description ?? "")))
        }
        if said.contains(shape), shape != "stick", shape != "ball" { return false }
        let state = RecipeRowState(name: item.name, category: item.category)
        switch shape {
        case "leaf": return !(state.family == .spice && (state.isFresh || state.isDried))
        case "head": return state.family != .produce
        // A stick of cinnamon.
        case "stick": return state.family != .produce && state.family != .spice
        case "pod": return state.family != .produce && state.family != .legume
        // A halibut steak is the fish raw.
        case "steak": return !state.isUncooked
        default: return true
        }
    }

    /// Ground beef named by its cut alone ("ground round"): of the lean the line says, else the owner's, to check.
    func groundCut(_ words: [String]) -> RecipeFoodMatch? {
        let stems = words.map(FoodWordStem.of)
        guard stems.contains(where: RecipeLeanRatio.groundWords.contains), stems.contains(where: RecipeFoodWords.groundCuts.contains),
              RecipeFoodWords.animals.subtracting(["beef"]).isDisjoint(with: stems) else { return nil }
        // A product of exactly that name, else the owner's.
        if request.lean == nil, let product = packaged(words, inAnyAisle: false) { return product }
        return worded("ground beef").map(marked)
    }

    /// A cut whose shape the line writes before it ("cube steak"), which the reader left out of its name.
    func cutByItsShape(_ words: [String]) -> RecipeFoodMatch? {
        guard words.count == 1, RecipeFoodWords.cutKinds.contains(FoodWordStem.of(words[0])) else { return nil }
        for phrase in request.phrases.map(RecipeFoodMatcher.contentWords) where phrase.count == 2 {
            guard let shape = phrase.first, RecipeFoodWords.shapes.contains(FoodWordStem.of(shape)) else { continue }
            let prepared = FoodWordStem.of(shape) + "d"
            for said in [phrase, [prepared] + phrase.dropFirst()] {
                if let found = reference(said, byMaker: false) ?? packaged(said, inAnyAisle: false) { return marked(found) }
            }
        }
        return nil
    }

    /// The food of a bare count of its leaves or stalks written before it ("4 leaves of lettuce"), never a variety
    /// named by them ("Lettuce, red leaf").
    func countedShape(_ words: [String]) -> RecipeFoodMatch? {
        guard request.countedGrams != nil, words.count > 1, let first = words.first.map(FoodWordStem.of),
              RecipeFoodWords.countedShapes.contains(first) else { return nil }
        return withoutShape(words)
    }

    /// The reference row `words` name once words that are no part of the food are left out: first the
    /// fewest, and among equally few a ``RecipeFoodWords/descriptors`` word before an unknown one. Never
    /// the head noun, and never a known word that could be what the food is ("peanut" of peanut butter).
    /// `allowed` limits what may be left out; nil allows every descriptor and any unknown word.
    func shortened(_ words: [String], dropping allowed: Set<String>?) -> RecipeFoodMatch? {
        var fallback: RecipeFoodMatch?
        for kept in Self.shortenings(of: words, dropping: allowed, knows: index.knows) where !kept.allSatisfy(RecipeFoodWords.nameless.contains) {
            let noun = words.first { !kept.contains($0) && RecipeFoodWords.shapes.contains(FoodWordStem.of($0)) }
                .flatMap { RecipeFoodWords.noun(of: FoodWordStem.of($0)) }
            guard var found = wordedOrVariety(kept) ?? plainPick(kept) ?? reference(kept, byMaker: false, shape: noun),
                  !contradicts(found.item, dropped: words.filter { !kept.contains($0) }),
                  noun == nil && !words.contains(where: { RecipeFoodWords.cutShapes.contains(FoodWordStem.of($0)) }) || !Self.isOnlyInTheName(kept, of: found.item) else { continue }
            found.shape = found.shape ?? noun
            found.isAnotherSize = Self.isAnotherSize(words, kept: kept)
            // "finely chopped onion" is the raw onion, not the frozen chopped one.
            if found.statePenalty == 0 { return found }
            fallback = fallback ?? found
        }
        return fallback
    }

    /// Whether a row's name says the opposite of a word left out ("dark beer" is no light beer).
    func contradicts(_ item: FoodItem, dropped: [String]) -> Bool {
        let said = Set(FoodWordStem.words(in: item.name))
        if Self.dropsAChocolate(dropped, item: item) { return true }
        // "Fat free mozzarella" is no whole milk one.
        if dropped.contains("fat") || dropped.contains(where: RecipeFoodWords.leanLabels.contains), !said.isDisjoint(with: ["whole", "full"]),
           dropped.contains("free") || dropped.contains(where: RecipeFoodWords.leanLabels.contains) { return true }
        return dropped.contains { !said.isDisjoint(with: RecipeFoodWords.opposites[$0] ?? []) }
    }

    /// The row the wording tables name for exactly these words ("sharp cheddar" of "block sharp cheddar").
    private func wordedOrVariety(_ words: [String]) -> RecipeFoodMatch? {
        let name = words.joined(separator: " ")
        return worded(name) ?? RecipeFoodWording.plainQuery(for: name).flatMap { reference(RecipeFoodMatcher.contentWords($0)) }
    }

    /// The wordings ``shortened(_:dropping:)`` tries, in order.
    static func shortenings(of words: [String], dropping allowed: Set<String>?, knows: (String) -> Bool) -> [[String]] {
        guard words.count >= 2 else { return [] }
        let isDescriptor = words.indices.map { position in
            let word = words[position]
            // Bone broth is no plain broth.
            if word == "bone", position + 1 < words.count, RecipeFoodWords.broths.contains(FoodWordStem.of(words[position + 1])) { return false }
            guard let allowed else {
                return RecipeFoodWords.descriptors.contains(word) || RecipeFoodWords.changingDescriptors.contains(word)
                    || RecipeFoodWords.shapes.contains(FoodWordStem.of(word))
            }
            return allowed.contains(word)
        }
        // A descriptor or shape at the end is no food: the head is the word before it.
        let head = words.indices.last { !isDescriptor[$0] } ?? words.count - 1
        let droppable = words.indices.filter {
            $0 != head && (isDescriptor[$0] || (allowed == nil && !knows(words[$0]) && !RecipeFoodSpelling.ownWords.contains(words[$0])))
        }
        guard !droppable.isEmpty, droppable.count <= RecipeFoodMatcher.maximumWords else { return [] }
        var wordings: [(cost: Int, words: [String])] = []
        for mask in 1..<(1 << droppable.count) {
            let dropped = droppable.indices.filter { mask & (1 << $0) != 0 }.map { droppable[$0] }
            let kept = words.indices.filter { !dropped.contains($0) }.map { words[$0] }
            let dropsUnknown = dropped.contains { !isDescriptor[$0] }
            let splitsPair = dropped.contains { position in
                let next = position + 1, previous = position - 1
                if next < words.count, RecipeFoodWords.pairEnds.contains(words[next]), !dropped.contains(next) { return true }
                return previous >= 0 && RecipeFoodWords.pairEnds.contains(words[position]) && isDescriptor[previous] && !dropped.contains(previous)
            }
            if splitsPair { continue }
            if dropsUnknown, kept.count == 1, RecipeFoodWords.carriers.contains(FoodWordStem.of(words[head])) { continue }
            let cost = dropped.reduce(0) { $0 + (isDescriptor[$1] ? 10 : 11) }
            wordings.append((cost, kept))
        }
        return wordings.sorted { $0.cost < $1.cost }.prefix(RecipeFoodMatcher.maximumShortenings).map(\.words)
    }

    // MARK: - Packaged products

    /// The packaged product named by `words` and nothing else, the most ordinary one. `inAnyAisle`
    /// false leaves out the aisles whose products are named by a flavour (drinks, sweets, snacks).
    func packaged(_ words: [String], inAnyAisle: Bool) -> RecipeFoodMatch? {
        // "Sweetener" is no one product.
        if words.count == 1, RecipeFoodWords.classWords.contains(FoodWordStem.of(words[0])) { return nil }
        // A word nothing says, as a whole line in another language, is asked for once.
        guard words.allSatisfy(isSaid) else { return nil }
        return RecipePackagedRanking(words: words, request: request, catalog: catalog, index: index).best(inAnyAisle: inAnyAisle)
    }
}
