// RecipeReferenceRanking.swift
// AIProviders
//
// Which of the reference rows that name a food a recipe line means (2026-12-02): the row in the state the
// line says, the plainest one for meat, eggs, vegetables and fruit, else the one the catalog's recipe order
// puts first; and, when USDA keeps the same food twice, the row that can weigh the line's amount.

import Foundation
import FernletDomainModel
import FoodCatalog

/// The reference rows that are the food some words name, in the order a recipe line means them.
nonisolated struct RecipeReferenceRanking {
    /// The food's words.
    let words: [String]
    /// What the line says of the food.
    let request: RecipeFoodRequest
    /// The catalog the rows are fetched from.
    let catalog: FoodCatalog
    /// Its reference names.
    let index: FoodReferenceIndex
    /// Only rows filed as herbs and spices count.
    var spicesOnly = false
    /// A food may be named by its maker alone ("velveeta"); not once words were left out of it.
    var allowsMaker = true
    /// The shape left out of the words ("stalk" of "stalk celery"), which the line counts.
    var shape: RecipeCountNoun?

    /// What one set of rows is ranked by.
    private struct RankingContext {
        let stems: Set<String>
        let plantParts: Set<String>
        /// A row's first words are the food's and no more ("Sweet potato, cooked").
        let isNamedWhole: Bool
        let keepsItDry: Bool
        let order: [UUID: Int]
        let isByPlainness: Bool
        let hasUsualState: Bool
        let prefersSpice: Bool
    }

    /// One row and its sort keys, lowest first.
    struct Ranked {
        let row: FoodReferenceRow
        let state: RecipeRowState
        let extras: Int
        let keys: [Int]
        let isByPlainness: Bool
    }

    /// The states the line says of a row; a cup or a cut of a herb says the fresh one.
    private func states(for state: RecipeRowState) -> Set<RecipeFoodState> {
        guard state.family == .spice, request.impliesFresh, request.states.isDisjoint(with: [.dried, .dry]) else { return request.states }
        return request.states.union([.fresh])
    }

    /// The words name a whole class of foods ("cheese"), or a sauce or pudding by its colour alone ("brown sauce").
    private var namesAClass: Bool {
        guard let last = words.last.map(FoodWordStem.of) else { return false }
        return (words.count == 1 && RecipeFoodWords.classWords.contains(last))
            || (RecipeFoodWords.colouredClasses.contains(last) && words.dropLast().allSatisfy(RecipeFoodWords.colours.contains))
    }

    private var saysFresh: Bool { request.impliesFresh || request.states.contains(.fresh) }

    private func penalty(of state: RecipeRowState) -> Int { state.penalty(for: states(for: state)) }

    /// The row the words mean, or nil when no reference row is the food.
    func best() -> RecipeFoodMatch? {
        let ranked = rankedRows()
        let shortlist = Array(ranked.prefix(RecipeFoodMatcher.maximumFetched))
        let fetched = Dictionary(
            catalog.items(ids: shortlist.map(\.row.reference.id)).map { ($0.id, $0) }, uniquingKeysWith: { kept, _ in kept })
        let rows = shortlist.compactMap { ranked in fetched[ranked.row.reference.id].map { (ranked: ranked, item: $0) } }
            .filter { !RecipeRowRefusals.refuses($0.item, request: request) }
        guard let first = rows.first else { return nil }
        let leader = withoutAddedFat(first, among: rows)
        let twin = weighingTwin(of: leader, among: rows)
        if let found = usuallySized(twin?.fetched ?? leader, among: rows) {
            let usual = regularTwin(of: found, among: rows) ?? found
            return RecipeFoodMatch(item: usual.item, kind: .reference, isPlain: false, shape: shape, statePenalty: penalty(of: usual.ranked.state))
        }
        let picked = twin?.fetched ?? weighingBase(of: leader, among: rows) ?? leader
        let chosen = regularTwin(of: picked, among: rows) ?? picked
        // A twin is the same food as the leader, so it is as plain as the leader's name is.
        let judged = twin?.isSameFood == true ? leader : chosen
        return RecipeFoodMatch(
            item: chosen.item, kind: .reference, isPlain: isPlain(chosen, judged: judged, among: rows, ranked: ranked), shape: shape,
            statePenalty: penalty(of: chosen.ranked.state))
    }

    /// Whether `chosen` is the plain food the words name, with nothing assumed of it: its name (or the one
    /// it is `judged` by) says nothing the line does not, or every row the words could mean has its nutrition.
    private func isPlain(_ chosen: Fetched, judged: Fetched, among rows: [Fetched], ranked: [Ranked]) -> Bool {
        let state = chosen.ranked.state
        guard !namesAClass, !state.isAssumed(for: request.states),
              penalty(of: state) < (request.states.isEmpty ? RecipeRowState.conflict : 1),
              // A regional row is another country's food; a maker's row is one brand of it.
              chosen.ranked.keys.dropFirst().first == 0,
              !isNamedByItsMaker(chosen.ranked.row, stems: Set(words.map(FoodWordStem.of))), !isSeedOfAHerb(chosen.ranked.row),
              !isOneOfItsParts(chosen.ranked.row), !namesADish(beside: chosen.ranked.row),
              !RecipeLayerRule.isToCheck(chosen.ranked.row, as: RecipeLayerRule.readings(of: words, states: request.states)) else { return false }
        // "Lean" is a label's claim, and a lean no row has is another's.
        if let lean = request.lean, lean.isLabel || lean.distance(fromName: chosen.item.name) != 0 { return false }
        // USDA's survey names a meat as it is eaten.
        if state.family == .meat, !state.isUncooked, request.states.isEmpty { return false }
        let others = rows.filter { $0.item.id != chosen.item.id && penalty(of: $0.ranked.state) == penalty(of: state) }
        // A herb kept both fresh and dried, and a word that names a spice and a vegetable, could be either.
        if state.family == .spice, states(for: state).isDisjoint(with: [.fresh, .dried, .dry]),
           others.contains(where: { $0.ranked.state.family != .spice || $0.ranked.state.isFresh != state.isFresh }) { return false }
        // A row that states a number the line does not ("70% lean") is one variety among several.
        let saysNumber = request.lean == nil && judged.ranked.row.words.contains { $0.allSatisfy(\.isNumber) && !words.contains($0) }
        if min(judged.ranked.extras, chosen.ranked.extras) == 0, !saysNumber { return true }
        // Agreement is of every row the words could mean, so all of them must have been fetched.
        let isWhole = ranked.filter { penalty(of: $0.state) == penalty(of: state) }.count <= RecipeFoodMatcher.maximumFetched
        return isWhole && judged.ranked.extras <= 1 && !others.isEmpty
            && others.allSatisfy { Self.isSameNutrition($0.item, chosen.item) }
    }

    /// Whether a row is the seed of a plant whose leaf is a herb too, and the line says neither: "1 tbsp
    /// dill" is as likely the leaf.
    private func isSeedOfAHerb(_ row: FoodReferenceRow) -> Bool {
        let stems = words.map(FoodWordStem.of)
        guard row.stems.contains("seed"), !stems.contains("seed"), row.words.first == "spices" else { return false }
        return index.rows(sayingAll: stems).contains { !$0.stems.isDisjoint(with: RecipeFoodWords.leafSigns) }
    }

    /// Whether a row is a leaf, root or grain of a plant kept as another too, and the line says neither.
    private func isOneOfItsParts(_ row: FoodReferenceRow) -> Bool {
        let stems = words.map(FoodWordStem.of)
        // By the spoon a root kept as flour too ("arrowroot") is the flour.
        if request.isBySpoon, row.stems.isDisjoint(with: RecipeFoodWords.milledParts),
           index.rows(sayingAll: stems + ["flour"]).contains(where: { Array($0.words.prefix(stems.count + 1)).map(FoodWordStem.of) == stems + ["flour"] }) {
            return true
        }
        let parts = row.stems.intersection(RecipeFoodWords.plantParts)
        guard !parts.isEmpty, parts.isDisjoint(with: stems) else { return false }
        let all = Self.plantParts(of: index.rows(sayingAll: stems), beyond: Set(stems))
        return !all.isDisjoint(with: RecipeFoodWords.milledParts)
    }

    /// Whether the words are a dish's own name ("egg roll"), which `row` only says apart ("Rolls, dinner, egg").
    private func namesADish(beside row: FoodReferenceRow) -> Bool {
        let stems = words.map(FoodWordStem.of)
        guard stems.count > 1, Array(row.words.prefix(stems.count)).map(FoodWordStem.of) != stems else { return false }
        return index.rows(sayingAll: stems).contains { other in
            guard Array(other.words.prefix(stems.count)).map(FoodWordStem.of) == stems else { return false }
            let category = FoodItemSearch.normalized(other.reference.category)
            return RecipeFoodWords.dishCategories.contains(where: category.contains)
        }
    }

    // MARK: - Which rows are the food

    /// The rows that are the food the words name, best first.
    func rankedRows() -> [Ranked] {
        let stems = words.map(FoodWordStem.of)
        let candidates = index.rows(sayingAll: stems)
        guard !candidates.isEmpty,
              let head = FoodIngredientIdentity.QueryHead(searchTokens: words, normalizedQuery: words.joined(separator: " ")) else { return [] }
        let readings = RecipeLayerRule.readings(of: words, states: request.states)
        let admits = { (row: FoodReferenceRow) in RecipeLayerRule.admits(row, as: readings, isLast: request.opensLayers) }
        var rows = candidates.filter { isAllowed($0) && isTheFood($0, head: head) && admits($0) }
        let isByKind = rows.isEmpty
        if isByKind, !spicesOnly {
            rows = candidates.filter { isAllowed($0) && isNamedByItsKind($0, stems: Set(stems)) && admits($0) }
            if rows.isEmpty, allowsMaker {
                rows = candidates.filter { isAllowed($0, byMaker: true) && isNamedByItsMaker($0, stems: Set(stems)) && admits($0) }
            }
        }
        // "Cheese" alone is no one cheese: only a row that adds nothing ("Soup, NFS") answers.
        if namesAClass, !(stems.last == "bean" && !request.states.isDisjoint(with: [.dried, .dry])) {
            rows = rows.filter { extras(of: $0, beyond: Set(stems)) == 0 && Self.segments(of: $0.reference.name).first?.contains(stems[stems.count - 1]) == true }
        }
        guard !rows.isEmpty else { return [] }
        let order = catalogOrder(of: Array(rows.prefix(RecipeFoodMatcher.maximumRanked)))
        let rowStates = rows.prefix(RecipeFoodMatcher.maximumRanked).map { RecipeRowState(name: $0.reference.name, category: $0.reference.category) }
        // Meat, eggs, vegetables, fruit and soups lead with the plainest name; the rest keep the catalog's order.
        let isByPlainness = isByKind || rowStates.filter(\.isByPlainness).count * 2 >= rowStates.count
        // With no raw row among them (tomato sauce is always canned) no state is another than the usual one.
        let hasUsualState = !request.states.isEmpty || rowStates.contains { $0.isSoldRaw && $0.penalty(for: []) == 0 }
        let context = RankingContext(
            stems: Set(stems), plantParts: Self.plantParts(of: candidates, beyond: Set(stems)),
            isNamedWhole: rows.prefix(RecipeFoodMatcher.maximumRanked).contains { Self.segments(of: $0.reference.name).first == stems },
            keepsItDry: zip(rows, rowStates).contains { $1.isUncooked && FoodItemSearch.normalized($0.reference.category).hasPrefix("cereal grain") },
            order: order, isByPlainness: isByPlainness, hasUsualState: hasUsualState,
            prefersSpice: request.isSpoonful && rowStates.contains { $0.family == .spice })
        return zip(rows, rowStates).map { rank($0, state: $1, in: context) }
            .sorted { $0.keys.lexicographicallyPrecedes($1.keys) }
    }

    /// Whether a row may be an ingredient at all: no dish, baby food, stand-in or maker's product the line
    /// does not name.
    private func isAllowed(_ row: FoodReferenceRow, byMaker: Bool = false) -> Bool {
        let said = Set(words.map(FoodWordStem.of))
        if spicesOnly, row.words.first != "spices" { return false }
        // "Ginger root, pickled, canned, with artificial sweetener" is no imitation of it.
        guard Self.ownStems(of: row).intersection(RecipeFoodWords.analogs).isSubset(of: said) else { return false }
        if let group = row.words.first.map(FoodWordStem.of), let members = RecipeFoodWords.namingGroups[group],
           !said.contains(group), said.isDisjoint(with: members) { return false }
        if !isAnimalAllowed(row, said: said) || isNegated(row, said: said) || isAnotherPart(row, said: said) { return false }
        // "Chocolate malt powder, prepared with 1% milk" is no milk powder: the words must name the row itself.
        guard request.saysTail || said.isSubset(of: Self.ownStems(of: row)) else { return false }
        let category = FoodItemSearch.normalized(row.reference.category)
        if isHalfTranslated(row, said: said, category: category) { return false }
        if RecipeFoodWords.infantCategories.contains(where: category.contains) { return false }
        if RecipeFoodWords.candyCategories.contains(where: category.contains), !said.contains("candy") { return false }
        if RecipeFoodWords.alcoholCategories.contains(where: category.contains), extras(of: row, beyond: said) > 0 { return false }
        guard byMaker || Self.makerWords(in: row.reference.name).allSatisfy({ said.contains(FoodWordStem.of($0)) }) else { return false }
        guard RecipeFoodWords.dishCategories.contains(where: category.contains) else { return true }
        // A teaspoon of chili is a spice.
        if request.isBySpoon { return false }
        let opening = Array(row.words.prefix(words.count)).map(FoodWordStem.of)
        return words.last.map { RecipeFoodWords.dishNouns.contains(FoodWordStem.of($0)) } == true
            || (words.count > 1 && opening == words.map(FoodWordStem.of))
            || (extras(of: row, beyond: said) == 0 && row.stems.intersection(RecipeFoodWords.cooked).isSubset(of: said))
    }

    /// Whether the words are some of a regional row's English and some of the own name it keeps in brackets
    /// ("Sweetened cocoa drink powder, Spain (cacao soluble)" is no cacao powder).
    private func isHalfTranslated(_ row: FoodReferenceRow, said: Set<String>, category: String) -> Bool {
        guard RecipeFoodWords.regionalCategories.contains(where: category.hasPrefix),
              let note = row.reference.name.range(of: #"\([^)]*\)"#, options: .regularExpression) else { return false }
        let stems = { (text: String) in FoodWordStem.stems(in: text) }
        let own = stems(String(row.reference.name[note])), english = stems(row.reference.name.replacingCharacters(in: note, with: " "))
        return !said.isSubset(of: own) && !said.isSubset(of: english)
    }

    /// Words that leave the word behind them out. FROZEN ENGLISH MATCHING INPUTS.
    static let negations: Set<String> = ["without", "no", "not"]

    /// Whether a row says a word of the line only to leave it out ("Fish, salmon, canned, without salt" is no saltfish).
    private func isNegated(_ row: FoodReferenceRow, said: Set<String>) -> Bool {
        // "No salt added" is what the line says too.
        guard words.allSatisfy({ !Self.negations.contains($0) }) else { return false }
        for (position, word) in row.words.enumerated() where Self.negations.contains(word) {
            let next = position + 1
            guard next < row.words.count, said.contains(FoodWordStem.of(row.words[next])) else { continue }
            if row.words.filter({ $0 == row.words[next] }).count == 1 { return true }
        }
        return false
    }

    /// Whether a row is a part of the animal the line does not name (the liver of "king salmon"), or the food on a bun.
    private func isAnotherPart(_ row: FoodReferenceRow, said: Set<String>) -> Bool {
        if row.stems.contains("bun"), row.words.contains("on"), said.isDisjoint(with: ["bun", "roll"]) { return true }
        let parts = row.stems.intersection(RecipeFoodWords.animalParts)
        guard !parts.isEmpty, !parts.isSubset(of: said) else { return false }
        let family = RecipeRowState.family(ofCategory: row.reference.category, stems: row.stems)
        return family == .meat || family == .curedMeat
    }

    /// Whether a meat row is of the animal the line means: no meat for "Beyond beef", beef for "sirloin".
    private func isAnimalAllowed(_ row: FoodReferenceRow, said: Set<String>) -> Bool {
        guard request.isPlantBased || request.animal != nil else { return true }
        // "Chicken, meatless" is made of plants and says so.
        if request.isPlantBased, RecipeFoodWords.saysPlantBased(Set(row.words)) { return true }
        // A burger is filed among the dishes whatever it is made of.
        if request.isPlantBased, !row.stems.isDisjoint(with: RecipeFoodWords.animals) { return false }
        let family = RecipeRowState.family(ofCategory: row.reference.category, stems: row.stems)
        guard family == .meat || family == .curedMeat else { return true }
        if request.isPlantBased { return false }
        return request.animal == nil || row.words.first == request.animal
    }

    /// The stems a name says before what it is prepared or served with.
    private static func ownStems(of row: FoodReferenceRow) -> Set<String> {
        guard let tail = row.words.firstIndex(of: "with"), tail > 0, !RecipeFoodWords.keptTails.contains(row.words[tail...].dropFirst().first ?? ""),
              // "Tortellini, pasta with cheese filling" is cheese tortellini.
              row.words.dropFirst(tail + 2).first != RecipeFoodWords.fillingTail
        else { return row.stems }
        return Set(row.words[..<tail].map(FoodWordStem.of))
    }

    /// Whether the row's head noun is the food's (`FoodIngredientIdentity`). A broth is filed as a soup.
    private func isTheFood(_ row: FoodReferenceRow, head: FoodIngredientIdentity.QueryHead) -> Bool {
        let name = row.reference.name
        let heads = FoodIngredientIdentity.heads(ofName: name, referenceNaming: true, modifierForms: head.modifierForms)
        let stems = Set(heads.map(FoodWordStem.of))
        let wanted = Set(head.forms.map(FoodWordStem.of))
        if !stems.isDisjoint(with: wanted) { return true }
        let segments = Self.segments(of: name)
        // "Lemon grass (citronella), raw" is lemon grass.
        if name.contains("("), RecipeFoodMatcher.contentWords(String(name.prefix { $0 != "(" && $0 != "," })).map(FoodWordStem.of) == words.map(FoodWordStem.of) {
            return true
        }
        if isNamedInBrackets(name) { return true }
        // "Peas and carrots, frozen" is peas and carrots.
        if words.count > 1, FoodWordStem.words(in: String(name.prefix { $0 != "," })).filter({ !RecipeFoodWords.joiners.contains($0) }).map(FoodWordStem.of) == words.map(FoodWordStem.of) { return true }
        if !wanted.isDisjoint(with: RecipeFoodWords.broths), segments.first == ["soup"], let second = segments.dropFirst().first {
            return second.contains { wanted.contains($0) }
        }
        // "Coriander (cilantro) leaves" is fresh coriander, "Dill weed" dill.
        if segments.prefix(2).contains(where: { segment in
            segment.last.map { $0 == "weed" || $0 == "grain" || ($0 == "leaf" && saysFresh) } == true && !wanted.isDisjoint(with: segment.dropLast())
        }) { return true }
        // "Ginger root, pickled" is pickled ginger: the root is all that is kept of it.
        if let first = segments.first, first.count == 2, first[1] == "root", wanted.contains(first[0]), isOnlyARoot(first[0]) { return true }
        // "Nuts, pistachio nuts" is pistachios, "Nuts, pine nuts" pine nuts.
        if let group = segments.first, segments.count > 1, group.count == 1, segments[1].last == group[0],
           Set(segments[1].dropLast()) == Set(words.map(FoodWordStem.of)) { return true }
        return isFishSoldAsFillets(row, segments: segments) || isACutOfMeat(row, segments: segments)
    }

    /// Whether a regional row is the fish the words name, sold as fillets: "Hake fillets, frozen, raw" is hake,
    /// but neither dried hake nor battered hake.
    private func isFishSoldAsFillets(_ row: FoodReferenceRow, segments: [[String]]) -> Bool {
        guard request.states.isDisjoint(with: [.dried, .dry]), request.lineWords.isDisjoint(with: RecipeFoodWords.coated.union(["fried"])) else { return false }
        guard row.reference.source == .aesan || row.reference.source == .taiwanFDA, let first = segments.first else { return false }
        return first == words.map(FoodWordStem.of) + ["fillet"]
    }

    /// Whether no row is of another part of a plant than its root.
    private func isOnlyARoot(_ plant: String) -> Bool {
        index.rows(sayingAll: [plant]).filter { $0.words.first.map(FoodWordStem.of) == plant }.allSatisfy { $0.stems.intersection(RecipeFoodWords.plantParts).isSubset(of: ["root"]) }
    }

    /// Whether a note in brackets gives the words as another name of the row: "Fish, flatfish (flounder and sole species)".
    private func isNamedInBrackets(_ name: String) -> Bool {
        guard let note = name.range(of: #"\([^)]*\)"#, options: .regularExpression), !name[note].lowercased().contains("include") else { return false }
        let text = name[note].lowercased()
        // "(corn and limas)" is what is in it, not another name.
        guard text.contains("species") || (!text.contains(" and ") && !text.contains(" or ") && !text.contains(",")) else { return false }
        let names = text.replacingOccurrences(of: " and ", with: ",")
        let stems = words.map(FoodWordStem.of)
        return names.split { ",;/()".contains($0) }.prefix(RecipeFoodMatcher.maximumWords).contains { piece in
            FoodWordStem.words(in: String(piece)).map(FoodWordStem.of).filter { $0 != "species" } == stems
        }
    }

    /// Whether a meat row names the cut in one of its segments: "short ribs" in "Beef, chuck, short ribs,
    /// boneless", "pork tenderloin" in "Pork, fresh, loin, tenderloin". USDA writes a cut several
    /// segments in.
    private func isACutOfMeat(_ row: FoodReferenceRow, segments: [[String]]) -> Bool {
        guard RecipeRowState.family(ofCategory: row.reference.category, stems: row.stems) == .meat, let group = segments.first,
              RecipeFoodWords.groupSegments.contains(group.joined(separator: " ")) else { return false }
        let cut = Set(words.map(FoodWordStem.of)).subtracting(group)
        guard !cut.isSubset(of: RecipeFoodWords.notCuts) else { return false }
        return segments.dropFirst().contains { segment in
            guard cut.isSubset(of: segment), let last = segment.lastIndex(where: cut.contains) else { return false }
            return segment[(last + 1)...].allSatisfy { RecipeFoodWords.cutFollowers.contains($0) || group.contains($0) && cut.count > 1 }
        } || isACutBesideItsName(cut, segments: segments)
    }

    /// Whether a cut's kind and its own name are two segments: "denver steak" in "Beef, chuck, under blade center steak,
    /// boneless, Denver Cut".
    private func isACutBesideItsName(_ cut: Set<String>, segments: [[String]]) -> Bool {
        guard cut.count == 2, let kind = words.last.map(FoodWordStem.of), let own = cut.first(where: { $0 != kind }),
              RecipeFoodWords.cutKinds.contains(kind) else { return false }
        return segments.dropFirst().contains { $0.last == kind } && segments.dropFirst().contains { $0.first == own && $0.count <= 2 }
    }

    /// Whether a segment of the name is exactly the food's words after a segment that only says its
    /// kind: "worcestershire" in "Sauce, worcestershire", "chorizo" in "Sausage, pork, chorizo".
    private func isNamedByItsKind(_ row: FoodReferenceRow, stems: Set<String>) -> Bool {
        let segments = Self.segments(of: row.reference.name), ready = row.stems.intersection(RecipeFoodWords.madeReady)
        guard let kind = segments.first, RecipeFoodWords.kindSegments.contains(kind.joined(separator: " ")),
              kind.joined(separator: " ") != "soup", kind != ["bread"] || isOnlyABread(stems) else { return false }
        return segments.dropFirst().contains { segment in
            !segment.isEmpty && Set(segment).subtracting(kind).subtracting(RecipeFoodWords.plainWords) == stems.subtracting(ready)
                || Set(segment).subtracting(["dressing"]) == stems
        } || isNamedByItsSegments(segments.dropFirst(), stems: stems)
    }

    /// Whether the words are the segment that is the food and other whole segments: "Snacks, popcorn, unpopped kernels" is
    /// unpopped popcorn kernels.
    private func isNamedByItsSegments(_ segments: ArraySlice<[String]>, stems: Set<String>) -> Bool {
        guard let food = segments.first, !food.isEmpty, Set(food).isSubset(of: stems) else { return false }
        return segments.filter { Set($0).isSubset(of: stems) }.reduce(into: Set<String>()) { $0.formUnion($1) } == stems
    }

    /// Whether the words name nothing but a bread: no other row opens with them ("stuffing", never "banana" or "wheat").
    private func isOnlyABread(_ stems: Set<String>) -> Bool {
        let named = stems.subtracting(RecipeFoodWords.madeReady)
        return !named.isEmpty && !index.rows(sayingAll: Array(named)).contains { row in
            row.words.first != "bread" && Set(row.words.prefix(named.count).map(FoodWordStem.of)) == named
        }
    }

    /// Whether the words are a maker's own in the name: "velveeta" in "KRAFT VELVEETA Pasteurized Process
    /// Cheese Spread". The only reference name of a food known by its brand; "RICE KRISPIES TREATS" are no krispies.
    private func isNamedByItsMaker(_ row: FoodReferenceRow, stems: Set<String>) -> Bool {
        let maker = Self.makerWords(in: row.reference.name).map(FoodWordStem.of)
        // "The COCA-COLA company, Minute Maid, Lemonade" is no cola.
        return stems.isSubset(of: maker) && maker.last.map(stems.contains) == true && !row.words.contains("company")
    }

    /// A name's first segments, each its words' stems.
    private static func segments(of name: String) -> [[String]] {
        name.split(separator: ",", maxSplits: 8, omittingEmptySubsequences: true).map { segment in
            FoodWordStem.words(in: String(segment)).map(FoodWordStem.of)
        }
    }

    /// The maker's names a reference name carries, which USDA writes in capitals ("PREGO", "REESE'S").
    static func makerWords(in name: String) -> [String] { FoodReferenceIndex.makerWords(in: name) }

    // MARK: - Their order

    private func rank(
        _ row: FoodReferenceRow, state: RecipeRowState, in context: RankingContext
    ) -> Ranked {
        let extras = extras(of: row, beyond: context.stems)
        let category = FoodItemSearch.normalized(row.reference.category)
        let keys = [
            request.lean?.distance(fromName: row.reference.name) ?? 0,
            RecipeFoodWords.regionalCategories.contains(where: category.hasPrefix) ? 1 : 0,
            (context.hasUsualState || !state.isSoldRaw ? penalty(of: state) : state.isDried || (state.isCooked && !state.isUncooked) ? RecipeRowState.conflict : 0) + (context.prefersSpice && state.family != .spice ? 1 : 0)
                + (row.stems.intersection(RecipeFoodWords.flavours).isSubset(of: context.stems) ? 0 : 1)
                // A cup of "millet" is dry, when USDA keeps it dry too.
                + (context.keepsItDry && !state.isUncooked && !request.states.contains(.cooked) ? 1 : 0)
                // The juice of a counted fruit is its own.
                + (request.countedGrams != nil && words.last == "juice" && !state.isUncooked ? 1 : 0)
                // A teaspoon of "thyme" is the dried herb.
                + (request.isSpoonful && !saysFresh && state.family == .spice && state.isFresh ? 1 : 0),
            // "Atlantic and Pacific" is no narrower than "Greenland".
            context.isByPlainness ? extras - row.stems.intersection(RecipeFoodWords.oceans).subtracting(context.stems).count
                + unusualKind(row, stems: context.stems) + trimPenalty(row, stems: context.stems) + plantPartPenalty(row, in: context) + otherFoodPenalty(row, in: context)
                : unusualKind(row, stems: context.stems),
            context.order[row.reference.id] ?? RecipeFoodMatcher.maximumRanked
        ]
        return Ranked(row: row, state: state, extras: extras, keys: keys, isByPlainness: context.isByPlainness)
    }

    /// A cut's lean alone, its fat alone or its skin alone is not the cut as it is bought, nor is a peeled
    /// fruit the fruit.
    private func trimPenalty(_ row: FoodReferenceRow, stems: Set<String>) -> Int {
        let name = row.words.joined(separator: " ")
        if let bird = row.words.first, RecipeFoodWords.birds.contains(bird), stems.isDisjoint(with: ["skin", "skinless"]) {
            if request.saysSkin, name.contains("skinless") { return 3 }
            let isSkinOn = request.isWholeBird || request.saysSkin || !stems.isDisjoint(with: RecipeFoodWords.skinOnCuts)
            if name.contains(isSkinOn ? "meat only" : "meat and skin") { return 1 }
        }
        // A cup of corn is loose kernels.
        if !stems.contains("cob"), name.contains("on cob") || name.contains("on the cob") { return 2 }
        if !stems.contains("peeled"), RecipeFoodWords.skinlessPhrases.contains(where: name.contains) { return 1 }
        if name.contains("skin only"), !stems.contains("skin") { return 3 }
        if row.stems.contains("skin"), !stems.contains("skin"), !RecipeFoodWords.skinPhrases.contains(where: name.contains) { return 3 }
        guard name.contains("lean only") || (name.contains("separable fat") && !row.stems.contains("lean")) else { return 0 }
        return stems.contains("lean") || stems.contains("fat") ? 0 : 2
    }

    /// Kinds a food's rows name that a line does not mean unless it says them, by the food: rice is white.
    static let unusualKinds: [String: Set<String>] = ["rice": ["brown", "black", "red"], "chocolate": ["liquid"], "frosting": ["mix"]]

    private func unusualKind(_ row: FoodReferenceRow, stems: Set<String>) -> Int {
        Self.unusualKinds.filter { stems.contains($0.key) }.contains { !row.stems.intersection($0.value).isSubset(of: stems) } ? 1 : 0
    }

    /// How a name says a food has less fat or fewer calories than the regular one. FROZEN ENGLISH MATCHING INPUTS.
    static let leanerKinds: [[String]] = [
        ["fat", "free"], ["nonfat"], ["non", "fat"], ["reduced", "fat"], ["low", "fat"], ["lowfat"], ["reduced", "calorie"], ["low", "calorie"]
    ]
    /// What a line says of a food's fat or calories, beside ``RecipeFoodWords/fatWords``. FROZEN ENGLISH MATCHING INPUTS.
    static let leanSayings: Set<String> = ["nonfat", "lowfat", "calorie", "lean", "diet", "non", "skim", "skimmed"]

    /// Whether a name says a food has less fat or fewer calories than its regular kind, for a line that says nothing of either.
    private func isLeaner(_ name: [String]) -> Bool {
        let said = Set(RecipeFoodWords.fatWords.union(Self.leanSayings).map(FoodWordStem.of))
        guard (words + Array(request.lineWords)).allSatisfy({ !said.contains(FoodWordStem.of($0)) }) else { return false }
        let stems = name.map(FoodWordStem.of)
        return Self.leanerKinds.map { $0.map(FoodWordStem.of) }.contains { kind in stems.indices.contains { Array(stems[$0..<min($0 + kind.count, stems.count)]) == kind } }
    }

    /// A name's comma parts, each as its stems without a bracket's note.
    private static func parts(of name: String) -> [Set<String>] {
        name.split(separator: ",").map { FoodWordStem.stems(in: String($0.prefix { $0 != "(" })) }.filter { !$0.isEmpty }
    }

    /// The regular row of a food whose leaner kind was chosen, for a line that says nothing of fat or calories: "Salad dressing,
    /// italian dressing, commercial, regular" before its fat-free row, "Refried beans, canned, traditional style". It says every
    /// part the leaner one does but its leanness, and adds no more than plain words.
    private func regularTwin(of chosen: Fetched, among rows: [Fetched]) -> Fetched? {
        guard isLeaner(chosen.ranked.row.words) else { return nil }
        let plain = RecipeFoodWords.plainWords.union(RecipePackagedRanking.variantWords).union(["commercially", "prepared", "nf"])
        let lean = Self.leanerKinds.map { Set($0.map(FoodWordStem.of)) }
        let kept = Self.parts(of: chosen.item.name).filter { part in !lean.contains { $0.isSubset(of: part) } && !part.isSubset(of: plain) }
        return rows.first { other in
            guard other.item.id != chosen.item.id, other.ranked.state == chosen.ranked.state, !isLeaner(other.ranked.row.words) else { return false }
            let parts = Self.parts(of: other.item.name)
            return kept.allSatisfy(parts.contains) && parts.filter { !kept.contains($0) }.allSatisfy { $0.isSubset(of: plain) }
        }
    }

    /// The parts of a plant the rows of one word name, when they name several ("Amaranth leaves", "Amaranth grain").
    private static func plantParts(of rows: [FoodReferenceRow], beyond stems: Set<String>) -> Set<String> {
        let parts = rows.prefix(RecipeFoodMatcher.maximumRanked).reduce(into: Set<String>()) {
            $0.formUnion($1.stems.intersection(RecipeFoodWords.plantParts))
        }
        return parts.isDisjoint(with: stems) && parts.count > 1 ? parts : []
    }

    /// A leaf or root is not what a recipe means by a plant whose grain or flour is kept too, nor a leaf or flower what
    /// it means by one a row names whole ("Sweet potato leaves").
    private func plantPartPenalty(_ row: FoodReferenceRow, in context: RankingContext) -> Int {
        let said = row.stems.subtracting(context.stems)
        if context.isNamedWhole, !said.isDisjoint(with: RecipeFoodWords.plantParts.subtracting(RecipeFoodWords.milledParts)) { return 2 }
        guard !context.plantParts.isDisjoint(with: RecipeFoodWords.milledParts) else { return 0 }
        return row.stems.isDisjoint(with: RecipeFoodWords.freshParts) ? 0 : 2
    }

    /// A row whose name opens with a word before the food's is another food, where a row opens with the food's own words:
    /// "Jerusalem-artichokes" are no "Artichokes, (globe or french)".
    private func otherFoodPenalty(_ row: FoodReferenceRow, in context: RankingContext) -> Int {
        guard context.isNamedWhole, let first = row.words.first.map(FoodWordStem.of), !context.stems.contains(first),
              let opening = Self.segments(of: row.reference.name).first, context.stems.isSubset(of: opening) else { return 0 }
        return RecipeFoodWords.descriptors.contains(first) ? 0 : 2
    }

    /// How many words of a name say something the food's words do not.
    private func extras(of row: FoodReferenceRow, beyond stems: Set<String>) -> Int {
        extraWords(of: row, beyond: stems).count
    }

    private func extraWords(of row: FoodReferenceRow) -> Set<String> {
        extraWords(of: row, beyond: Set(words.map(FoodWordStem.of)))
    }

    /// The words of a name that say something the food's words do not, beside its group, its state and
    /// the words that keep it plain.
    private func extraWords(of row: FoodReferenceRow, beyond stems: Set<String>) -> Set<String> {
        let group = Self.segments(of: row.reference.name).first ?? []
        let grouped = RecipeFoodWords.groupSegments.contains(group.joined(separator: " ")) ? Set(group) : []
        let isSpice = RecipeFoodWords.spiceCategories.contains(FoodItemSearch.normalized(row.reference.category))
        // "Pork, cured, bacon" is bacon, but "Pork, cured, salt pork" is no plain pork.
        let saysGroupOnly = stems.isSubset(of: grouped)
        return row.ownStems.filter { word in
            !stems.contains(word) && !grouped.contains(word)
                && (!RecipeFoodWords.plainWords.contains(word) || (saysGroupOnly && word == "cured"))
                && !RecipeFoodWords.uncooked.contains(word) && !RecipeFoodWords.kept.contains(word) && !word.allSatisfy(\.isNumber)
                && (!RecipeFoodWords.cooked.contains(word) || RecipeFoodWords.richlyCooked.contains(word))
                && !(word == "ground" && isSpice) && !(word == "round" && row.stems.contains("year"))
        }
    }

    /// A row as a food with its name and file only.
    static func stub(of row: FoodReferenceRow) -> FoodItem {
        FoodItem(
            id: row.reference.id, name: row.reference.name, servingSize: 100, servingUnit: RecipeUnit.gram.rawValue, macros: .zero,
            micronutrients: Micronutrients(), category: row.reference.category, source: row.reference.source,
            dataType: row.reference.dataType, tags: [])
    }

    /// The place of each row in the catalog's own recipe order (`FoodSearchRanking.ingredientIdentity`).
    private func catalogOrder(of rows: [FoodReferenceRow]) -> [UUID: Int] {
        let stubs = rows.map(Self.stub)
        let ordered = FoodItemSearch.results(
            for: words.joined(separator: " "), in: stubs, limit: stubs.count, stripsStopwords: false, ranking: request.order)
        return Dictionary(ordered.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { kept, _ in kept })
    }

    // MARK: - The same food twice

    private typealias Fetched = (ranked: Ranked, item: FoodItem)

    /// Grams of fat in 100 g from which a survey's cooked vegetable has been cooked in some.
    static let addedFat = 1.5

    /// Words of vegetables that are made with milk or fat.
    static let madeWithFat: Set<String> = ["mashed", "scalloped", "gratin", "creamed", "candied", "fried"]

    /// The plain cooked vegetable where the survey's, cooked in fat as it is eaten, leads: USDA's "Squash, winter, spaghetti,
    /// cooked" for "Spaghetti squash, cooked".
    private func withoutAddedFat(_ leader: Fetched, among rows: [Fetched]) -> Fetched {
        guard leader.ranked.state.isCooked, leader.ranked.state.family == .produce, Self.madeWithFat.isDisjoint(with: leader.ranked.row.stems), FoodItemSearch.normalized(leader.item.category).hasPrefix("survey"),
              let fat = Self.macros(per100: leader.item)?.fat else { return leader }
        return rows.first {
            $0.ranked.state.isCooked && !$0.ranked.state.isUncooked && $0.ranked.state.family == .produce && $0.ranked.keys.prefix(2) == leader.ranked.keys.prefix(2)
                && penalty(of: $0.ranked.state) <= penalty(of: leader.ranked.state) && (Self.macros(per100: $0.item).map { fat - $0.fat >= Self.addedFat } ?? false)
                && extraWords(of: $0.ranked.row).isDisjoint(with: RecipeFoodWords.richlyCooked)
        } ?? leader
    }

    /// Another row that weighs the line's amount when `leader` cannot: a row that is the same food (the
    /// same name or the same nutrition, and no other variety), else, among equally plain vegetables,
    /// meats and fruit, any row that weighs it: "1 red pepper" is the vegetable, not the spice that
    /// cannot be counted.
    private func weighingTwin(of leader: Fetched, among rows: [Fetched]) -> (fetched: Fetched, isSameFood: Bool)? {
        let weighed = weight(of: leader)
        guard weighed < .stated else { return nil }
        // Canada's cups are another size, so they answer only where USDA has no typical size either.
        let alike = rows.dropFirst().filter {
            $0.ranked.keys.prefix(3) == leader.ranked.keys.prefix(3) && weight(of: $0) > max(weighed, .typical)
                && (weighed == .unweighed || $0.item.source != .canadianNutrientFile) && !(request.isSkinless && saysSkin($0.ranked.row))
                && Self.isSamePart($0.ranked.row, as: leader.ranked.row)
        }
        let said = extraWords(of: leader.ranked.row).union(RecipeFoodWords.twinWords)
        let twins = alike.filter {
            $0.ranked.state.isSameState(as: leader.ranked.state) && extraWords(of: $0.ranked.row).isSubset(of: said)
                && (weighed == .assumed ? isSameRow($0, leader) : isSameName($0, leader) || Self.isSameNutrition($0.item, leader.item))
        }
        // The one that says most nearly what the leader says.
        if let twin = twins.min(by: { difference($0, leader) < difference($1, leader) }) { return (twin, true) }
        guard weighed == .unweighed, leader.ranked.isByPlainness else { return nil }
        return alike.first { $0.ranked.keys.prefix(4) == leader.ranked.keys.prefix(4) }.map { ($0, false) }
    }

    /// The food's base row that weighs the line where a layer's bare one leads and cannot: "Pear nectar, canned" for pear nectar.
    private func weighingBase(of leader: Fetched, among rows: [Fetched]) -> Fetched? {
        guard RecipeLayerRule.isLayer(leader.ranked.row.reference), weight(of: leader) == .unweighed else { return nil }
        return rows.dropFirst().first {
            !RecipeLayerRule.isLayer($0.ranked.row.reference) && weight(of: $0) > .typical && !$0.ranked.state.isCooked && !$0.ranked.state.isDried
                && $0.ranked.state.isFrozen == leader.ranked.state.isFrozen
                && $0.ranked.keys.prefix(2) == leader.ranked.keys.prefix(2) && Self.isSameNutrition($0.item, leader.item)
        }
    }

    /// Whether two rows are the same part of a plant ("Sweet potato leaves" are not the potato).
    private static func isSamePart(_ row: FoodReferenceRow, as other: FoodReferenceRow) -> Bool {
        row.stems.intersection(RecipeFoodWords.plantParts) == other.stems.intersection(RecipeFoodWords.plantParts)
    }

    /// Whether a row is a cut with its skin on.
    private func saysSkin(_ row: FoodReferenceRow) -> Bool {
        let name = row.words.joined(separator: " ")
        return name.contains("meat and skin") || name.contains("with skin")
    }

    private func weight(of fetched: Fetched) -> RecipeWeighing { request.weighs(fetched.item, shape) }

    /// How many other rows must weigh one alike to outvote a row, and how far apart alike may be.
    static let sizeVotes = (rows: 4, tolerance: 0.2, outlier: 2.0)

    /// Another row of the food when `chosen` weighs one of it at less than half or more than twice what the others
    /// agree on: FNDDS's 3 g rice cake beside USDA's ten rows of 9 g.
    private func usuallySized(_ chosen: Fetched, among rows: [Fetched]) -> Fetched? {
        guard let grams = request.countedGrams, let own = grams(chosen.item), own > 0 else { return nil }
        let stems = Set(words.map(FoodWordStem.of))
        let readings = RecipeLayerRule.readings(of: words, states: request.states)
        let kindRows = index.rows(sayingAll: words.map(FoodWordStem.of))
            .filter { isAllowed($0) && isNamedByItsKind($0, stems: stems) && RecipeLayerRule.admits($0, as: readings, isLast: request.opensLayers) }
            .prefix(RecipeFoodMatcher.maximumFetched)
        let kinds = catalog.items(ids: kindRows.map(\.reference.id))
        let byKind: [Fetched] = kindRows.compactMap { row in
            kinds.first { $0.id == row.reference.id }.map { item in
                let state = RecipeRowState(name: item.name, category: item.category)
                return (Ranked(row: row, state: state, extras: extras(of: row, beyond: stems), keys: [], isByPlainness: false), item)
            }
        }
        let others = (rows + byKind).filter { $0.item.id != chosen.item.id }
            .compactMap { row in grams(row.item).map { (row: row, grams: $0) } }
        let sorted = others.map(\.grams).sorted()
        guard sorted.count >= Self.sizeVotes.rows else { return nil }
        let middle = sorted[sorted.count / 2]
        let alike = others.filter { abs($0.grams - middle) <= middle * Self.sizeVotes.tolerance }
        guard alike.count * 4 >= others.count * 3, own > middle * Self.sizeVotes.outlier || own * Self.sizeVotes.outlier < middle else { return nil }
        return alike.min { $0.row.ranked.extras < $1.row.ranked.extras }?.row
    }

    /// How many words one of two names says and the other does not.
    private func difference(_ first: Fetched, _ second: Fetched) -> Int {
        first.ranked.row.stems.symmetricDifference(second.ranked.row.stems).count
    }

    /// Whether two names say the same beside the words that keep a row plain.
    private func isSameName(_ first: Fetched, _ second: Fetched) -> Bool {
        first.ranked.row.stems.subtracting(RecipeFoodWords.plainWords) == second.ranked.row.stems.subtracting(RecipeFoodWords.plainWords)
    }

    /// Whether two USDA rows carry one name: its Foundation and its SR Legacy row of a food.
    private func isSameRow(_ first: Fetched, _ second: Fetched) -> Bool {
        first.item.dataType != .supplementalReference && second.item.dataType != .supplementalReference
            && FoodItemSearch.normalized(first.item.name) == FoodItemSearch.normalized(second.item.name)
    }

    /// Whether `item`, a row in the state a line says, is the same variety as `pick`: its name says nothing else
    /// than the line, the pick and its state ("Nuts, coconut cream, canned, sweetened" is another coconut cream).
    static func isSameVariety(_ item: FoodItem, of pick: FoodItem, words: [String]) -> Bool {
        let stems = { (name: String) in FoodWordStem.stems(in: name) }
        let known = stems(pick.name).union(words.map(FoodWordStem.of)).union(RecipeFoodWords.plainWords).union(RecipeFoodWords.twinWords)
            .union(RecipeFoodWords.kept).union(RecipeFoodWords.cooked).union(RecipeFoodWords.uncooked).union(RecipeFoodWords.canned)
            .union(RecipeFoodWords.groupSegments).union(["broth", "liquid", "solid", "drained", "water", "juice", "pack"])
        return stems(item.name).allSatisfy { known.contains($0) || $0.allSatisfy(\.isNumber) }
    }

    /// How far two rows' energy may differ and still be one food, as a share of the larger.
    static let energyTolerance = 0.12
    /// How far two rows' grams of a nutrient per 100 g may differ and still be one food.
    static let gramTolerance = 3.0

    /// Whether two rows' nutrition per 100 g is one food's: USDA keeps many foods twice, a newer thin row
    /// beside the one that states its cups.
    static func isSameNutrition(_ first: FoodItem, _ second: FoodItem) -> Bool {
        guard let a = per100Grams(first), let b = per100Grams(second) else { return false }
        let energies = (a.calories, b.calories)
        guard abs(energies.0 - energies.1) <= max(energyTolerance * max(energies.0, energies.1), 12) else { return false }
        return abs(a.protein - b.protein) <= gramTolerance && abs(a.fat - b.fat) <= gramTolerance
            && abs(a.carbs - b.carbs) <= gramTolerance * 1.5
    }

    /// Whether two foods' energy is about the same.
    static func isAlikeInEnergy(_ first: FoodItem, _ second: FoodItem) -> Bool {
        guard let one = kilocalories(per100: first), let other = kilocalories(per100: second) else { return false }
        return abs(one - other) <= max(RecipeFoodAttempt.alikeEnergy * max(one, other), RecipeFoodAttempt.leastEnergy)
    }

    /// A row's kilocalories per 100 g, when it is served by weight.
    static func kilocalories(per100 item: FoodItem) -> Double? {
        per100Grams(item)?.calories
    }

    /// A row's macros in 100 g, also of one served by the cup.
    static func macros(per100 item: FoodItem) -> PreciseMacros? {
        let hundred = RecipeIngredient(foodItemId: item.id, quantity: 100, unit: RecipeUnit.gram.rawValue)
        return hundred.servingConversion(using: item).map { item.scaledPreciseMacros(by: $0.servingScale) }
    }

    /// A row's grams per 100 g, when it is served by weight.
    static func per100Grams(_ item: FoodItem) -> PreciseMacros? {
        guard RecipeUnit.normalized(item.servingUnit) == .gram, item.servingSize > 0 else { return nil }
        return item.scaledPreciseMacros(by: 100 / item.servingSize)
    }
}
