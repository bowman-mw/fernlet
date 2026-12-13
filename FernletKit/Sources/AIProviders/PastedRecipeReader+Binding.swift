// PastedRecipeReader+Binding.swift
// AIProviders
//
// The binding half of the pasted-recipe reader (see `PastedRecipeReader.swift`): one ingredient line to
// one editor row, on the catalog's own data, with how sure the match is.

import Foundation
import FernletDomainModel
import FoodCatalog

extension PastedRecipeReader {
    // MARK: - Binding

    /// Binds every line in `draft` to an editor row. R2: at most `RecipeWebImporter.maxImportedIngredients` lines, each
    /// at most `RecipeFoodMatcher.maximumAttempts` rankings a wording.
    nonisolated public static func rows(for draft: PastedRecipeDraft, catalog: FoodCatalog) -> [PastedIngredientRow] {
        let makings = RecipeMadeFoods.makings(in: draft.steps)
        return draft.ingredients.prefix(RecipeWebImporter.maxImportedIngredients).map {
            RecipeMadeFoods.row(quotingWritten($0, bind($0, catalog: catalog)), of: $0, makings: makings, catalog: catalog)
        }
    }

    /// `row` quoting the line as written when it was translated first, and one to check when the
    /// translation failed a check.
    nonisolated static func quotingWritten(_ line: PastedIngredientLine, _ row: PastedIngredientRow) -> PastedIngredientRow {
        guard line.written != nil || line.isDoubted else { return row }
        let match = line.isDoubted && row.match == .confident ? .check : row.match
        return PastedIngredientRow(
            input: row.input, match: match, original: line.shown, isEstimatedAmount: row.isEstimatedAmount,
            isTranslated: line.written != nil)
    }

    /// One line's editor row.
    ///
    /// The amount is read by the importer's own line parser (``RecipeWebImporter/parseIngredientLine(_:languages:)``)
    /// so a count word, a bare count and a stated unit mean what they mean on a web import. The food
    /// is the row ``RecipeFoodMatcher`` says the words name; a line it finds none for stays unbound, with
    /// the amount and unit it states (``unboundInput(named:amount:)``), and so does a line with no amount.
    /// The amount is weighed by ``RecipeLineWeight``. Confident only when the food is the plain one the
    /// words name and the amount weighs on its own data as the line states it; a respelled or shortened
    /// wording, a typical size, or an amount nothing weighs is a row to check. A seasoning with no amount ("salt to taste") is
    /// bound to nothing and needs no look (the owner, 2026-12-03).
    nonisolated static func bind(_ line: PastedIngredientLine, catalog: FoodCatalog) -> PastedIngredientRow {
        bind(line, readAs: parsedLine(line), catalog: catalog)
    }

    /// ``bind(_:catalog:)`` of a line already read; nil when it states no amount.
    nonisolated static func bind(_ line: PastedIngredientLine, readAs stated: ParsedIngredientLine?, catalog: FoodCatalog) -> PastedIngredientRow {
        let food = String(line.food.trimmingCharacters(in: .whitespacesAndNewlines).prefix(RecipeWebImporter.maxImportedIngredientLineCharacters))
        let unbound = PastedIngredientRow(
            input: unboundInput(named: food.isEmpty ? line.original : food, amount: stated),
            match: .noMatch, original: line.original)
        var seasoning = RecipeFoodWording.seasoning(named: stated?.name ?? food, in: line.original)
            .flatMap { isOwn($0, line: line.original, catalog: catalog) ? nil : $0 }
        let wording = seasoning.flatMap { $0 == stated?.name ? nil : RecipeLinePieces.written(RecipeLinePieces.words(of: $0), in: line.original) ?? $0 }
        let unnamed = unboundInput(named: wording ?? unbound.input.name, amount: stated)
        var asked = stated
        if let little = seasoning, RecipeFoodWording.countsNothing(little, amount: RecipeFoodWording.amount(of: stated, line: line.original)) {
            // "Sweetener (honey or maple syrup)" is as much honey, to check; of a rub's sugar nothing says how much.
            guard let beside = RecipeLineBeside.food(beside: little, in: line.original, catalog: catalog) else {
                return PastedIngredientRow(input: unnamed, match: .confident, original: line.original)
            }
            guard beside.isInstead, let instead = stated?.naming(beside.words) else {
                return PastedIngredientRow(input: unnamed, match: .noMatch, original: line.original)
            }
            (asked, seasoning) = (instead, nil)
        }
        if stated == nil, isQuietSeasoning(food, line: line.original, catalog: catalog) { return PastedIngredientRow(input: unbound.input, match: .confident, original: line.original) }
        guard let asked, let plain = plainMatch(asked, line: line, catalog: catalog) else { return unbound }
        var parsed = plain.parsed, found = plain.found
        let isWhole = parsed.name == stated?.name || parsed.name == "whole " + (stated?.name ?? "")
        if let kind = ofItsKind(parsed, line: line.original, plain: found.match, catalog: catalog, match: { foodMatch(for: $0, line: line, catalog: catalog) }) {
            found = kind.found ?? (found.match, true)
            parsed = kind.parsed
        }
        // More of a seasoning than counts nothing is one to check, and is no row that does not say it ("curry leaves" are no curry).
        if let seasoning {
            guard isNamed(seasoning, by: found.match.item) else {
                return PastedIngredientRow(input: unnamed, match: .noMatch, original: line.original)
            }
            found.isToCheck = true
        }
        if let dry = dryPulse(parsed, line: line.original, found: found.match, catalog: catalog, match: { foodMatch(for: $0, line: line, catalog: catalog) }) {
            found = (dry.match, true)
            parsed = dry.parsed
        }
        if let canned = cannedRow(parsed, line: line, found: found.match, catalog: catalog) { found = (canned, true) }
        if case .byEye(let measure) = parsed.unitReading {
            return byEyeRow(measure, count: parsed.quantity, name: parsed.name, match: found.match.item, unbound: unbound)
        }
        let isRange = RecipeAmountRange.lowEnd(of: RecipeWebImporter.foldingVulgarFractions(line.original)) != nil
        let counted = parsed.counting(found.match.shape)
        var amount = found.match.isAnotherSize && parsed.unitReading != .stated
            ? sizedAmount(counted, line: line.original, on: found.match.item, catalog: catalog)
            : weighedAmount(counted, line: line.original, on: found.match.item, catalog: catalog)
        // "2 shallotts" weigh as the shallots they were found by.
        if let words = found.match.words, RecipeLineWeight.grams(amount, on: found.match.item) == nil, !found.match.isAnotherSize {
            amount = weighedAmount(counted.naming(words), line: line.original, on: found.match.item, catalog: catalog)
        }
        if let inched = RecipeBorrowedWeight.inched(counted, line: line.original, on: found.match.item, catalog: catalog) { amount = inched }
        if let row = weighedRow(of: found.match, amount: amount, parsed: counted, line: line.original, catalog: catalog) {
            found.match.item = row
        }
        if let other = givingWay(found.match, amount: amount, parsed: counted, line: line, catalog: catalog) {
            (found, amount) = ((other.match, true), other.amount)
        }
        amount = RecipeBorrowedWeight.asServed(amount, on: found.match.item)
        // A container read off the food's name ("ring of chorizo") may be another kind of it.
        let isSure = found.match.isSure && !found.isToCheck && !isRange && (amount.isStated || isSpoonOfASpice(amount, unit: counted.unit, of: found.match)) && isWhole
            && !RecipeLineDoubts.isDoubted(parsed, line: line.original, food: found.match.item, index: catalog.referenceIndex())
        return boundRow(found.match.item, amount: amount, match: isSure ? .confident : .check, original: line.original)
    }

    /// Whether a line with no amount is a seasoning that counts nothing ("salt to taste", the owner's answer of 2026-12-03): it
    /// needs no look. A food with no amount waits for one, and so does one the person has a food of their own for.
    private nonisolated static func isQuietSeasoning(_ food: String, line: String, catalog: FoodCatalog) -> Bool {
        RecipeSeasonings.isSeasoning(named: food) && !isOwn(food, line: line, catalog: catalog)
    }

    /// The row a line's food names before its kind, its tail or its amount is read, with the line so named.
    private nonisolated static func plainMatch(
        _ stated: ParsedIngredientLine, line: PastedIngredientLine, catalog: FoodCatalog
    ) -> (parsed: ParsedIngredientLine, found: (match: RecipeFoodMatch, isToCheck: Bool))? {
        let parsed = RecipeLineRereading.reread(stated.countedByContainer.withoutItsSeasoning, line: line.original)
        guard parsed.name.count >= FoodItemSearch.minimumQueryLength else { return nil }
        let find = { (read: ParsedIngredientLine) in foodMatch(for: read, line: line, catalog: catalog) }
        let named = sharingItsNoun(parsed, line: line.original, match: find) ?? parsed
        guard !RecipeLineRereading.isOnlyAKind(named.name) else { return nil }
        if let found = find(named) { return (named, found) }
        if onlyRow(named, line: line.original) != nil { return nil }
        // "Mochiko (glutinous rice flour)": the bracket's name, where the food's own names nothing.
        if let words = RecipeLineNames.inBrackets(named, line: line.original), let other = find(named.naming(words)), !other.match.isAdjusted {
            return (named.naming(words), (other.match, true))
        }
        return layeredMatch(for: named, line: line.original, catalog: catalog).map { (named, $0) }
    }

    /// `parsed` named with the noun it shares with a line's second choice, when its own words name no food surely: they are
    /// only a kind ("red or green grapes"), an animal ("pork or beef ribs"), or words nothing is plainly named by.
    nonisolated static func sharingItsNoun(
        _ parsed: ParsedIngredientLine, line: String, match: (ParsedIngredientLine) -> (match: RecipeFoodMatch, isToCheck: Bool)?
    ) -> ParsedIngredientLine? {
        let names = RecipeLineRereading.sharingItsNoun(parsed, line: line)
        guard let shared = names.first else { return nil }
        // "Mild or hot salsa" is salsa, where only a product says mild.
        if names.count > 1 { return names.first { match($0).map { $0.match.kind != .packaged } ?? false } ?? names.first { match($0) != nil } }
        let stems = RecipeFoodMatcher.contentWords(shared.name).map(FoodWordStem.of)
        guard let found = match(shared)?.match, !found.isAdjusted, FoodWordStem.stems(in: found.item.name).isSuperset(of: stems) else { return nil }
        if stems.dropLast().allSatisfy(RecipeFoodWords.animals.contains) { return shared }
        guard let alone = match(parsed)?.match else { return shared }
        return alone.isAdjusted || alone.kind == .packaged || !alone.isPlain ? shared : nil
    }

    /// What a line counts of a size its row is not of: an agreed weight of that size ("2 mini cucumbers"), else USDA's own of
    /// that size ("1 jumbo egg"), else unweighed.
    private nonisolated static func sizedAmount(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem, catalog: FoodCatalog) -> RecipeWeighedAmount {
        guard let agreed = RecipeAgreedWeight.amount(parsed, line: line, on: food), agreed.isExact else {
            return RecipeBorrowedWeight.sized(parsed, line: line, on: food, catalog: catalog) ?? RecipeLineWeight.unweighed(parsed, on: food)
        }
        return agreed.amount
    }

    /// Words that count a food by the can it comes in.
    nonisolated static let cans: Set<String> = ["can", "cans", "tin", "tins", "canned", "tinned"]

    /// The canned row of a vegetable or fruit whose can a line weighs ("1 (8 oz) can water chestnuts"), where it was matched raw.
    private nonisolated static func cannedRow(
        _ parsed: ParsedIngredientLine, line: PastedIngredientLine, found: RecipeFoodMatch, catalog: FoodCatalog
    ) -> RecipeFoodMatch? {
        let state = RecipeRowState(name: found.item.name, category: found.item.category)
        guard parsed.unitReading == .stated, found.kind != .own, state.family == .produce, state.isUncooked, !state.isCanned,
              !cans.isDisjoint(with: FoodWordStem.letters(of: line.original)) else { return nil }
        var asked = parsed
        asked.states.insert(.canned)
        guard let other = foodMatch(for: asked, line: line, catalog: catalog)?.match, other.kind != .packaged,
              RecipeRowState(name: other.item.name, category: other.item.category).isCanned else { return nil }
        return other
    }

    /// The plain food's row where a product or a narrower row cannot weigh the line and its name says no more than a size, a
    /// look or a style beside that food: "12 hard taco shells", "4 brioche hamburger buns", "2 cups baby carrots". Nil otherwise.
    private nonisolated static func givingWay(
        _ match: RecipeFoodMatch, amount: RecipeWeighedAmount, parsed: ParsedIngredientLine, line: PastedIngredientLine, catalog: FoodCatalog
    ) -> (match: RecipeFoodMatch, amount: RecipeWeighedAmount)? {
        guard match.kind == .packaged || match.kind == .reference, !match.isAnotherSize, !parsed.isByEye, RecipeLineWeight.grams(amount, on: match.item) == nil,
              RecipeUnit.normalized(parsed.unit)?.dimension != .mass else { return nil }
        let words = RecipeFoodMatcher.contentWords(parsed.name), index = catalog.referenceIndex()
        for kept in RecipeFoodAttempt.shortenings(of: words, dropping: RecipeFoodWords.givesWay, knows: index.knows) {
            let named = parsed.naming(kept)
            guard let other = foodMatch(for: named, line: line, catalog: catalog)?.match, other.kind != .packaged, !other.isAdjusted, other.item.id != match.item.id,
                  RecipeReferenceRanking.isAlikeInEnergy(other.item, match.item) else { continue }
            let weighed = weighedAmount(named, line: line.original, on: other.item, catalog: catalog)
            if RecipeLineWeight.grams(weighed, on: other.item) != nil { return (other, weighed) }
        }
        // "6 hoagie rolls" are the survey's, where only a product of that name leads; "4 brioche buns" their label's bun.
        let bread = RecipeLineWeight.breads(parsed, on: match.item).map { (match, $0) }
        guard match.kind == .packaged, let layered = layeredMatch(for: parsed, line: line.original, catalog: catalog)?.match,
              RecipeReferenceRanking.isAlikeInEnergy(layered.item, match.item) else { return bread }
        let weighed = weighedAmount(parsed, line: line.original, on: layered.item, catalog: catalog)
        return RecipeLineWeight.grams(weighed, on: layered.item) == nil ? bread : (layered, weighed)
    }

    /// Whether a row's name says every word of `name`.
    nonisolated static func isNamed(_ name: String, by food: FoodItem) -> Bool {
        FoodWordStem.stems(in: food.name).isSuperset(of: RecipeFoodMatcher.contentWords(name).map(FoodWordStem.of))
    }

    /// Whether an amount is a spoon of a spice of the owner's third list, whose row states two ("leaves", "ground"): the one a
    /// recipe means was the owner's call, so there is nothing to check.
    private nonisolated static func isSpoonOfASpice(_ amount: RecipeWeighedAmount, unit: String, of match: RecipeFoodMatch) -> Bool {
        match.kind == .picked && !amount.isAgreed && !amount.isEstimate && RecipeApprovedFoods.spiceRows.contains(match.item.id)
            && [RecipeUnit.teaspoon, .tablespoon].contains(RecipeUnit.normalized(unit)) && RecipeLineWeight.grams(amount, on: match.item) != nil
    }

    /// Whether a food of the person's own answers `name` ("Truvia" with their label's numbers).
    private nonisolated static func isOwn(_ name: String, line: String, catalog: FoodCatalog) -> Bool {
        let parsed = ParsedIngredientLine(quantity: 1, unit: RecipeUnit.each.rawValue, name: name, unitReading: .bareCount)
        return RecipeFoodMatcher.ownAnswer(foodRequest(for: parsed, name: name, line: line), catalog: catalog) != nil
    }

    /// The row an agreed weight is of, when it is the food the line names better than the one bound: "4 anchovy
    /// fillets" are 4 g each of the canned fish, "2 dried ancho chiles" of the dried pepper. Never in place of the
    /// person's own food or the owner's pick, nor cooked for raw.
    private nonisolated static func weighedRow(
        of match: RecipeFoodMatch, amount: RecipeWeighedAmount, parsed: ParsedIngredientLine, line: String, catalog: FoodCatalog
    ) -> FoodItem? {
        guard amount.isAgreed, match.kind != .own, match.kind != .picked || match.isAdjusted || match.statePenalty > 0,
              let agreed = RecipeAgreedWeight.amount(parsed, line: line, on: match.item), let id = agreed.rowID, id != match.item.id,
              let row = catalog.item(id: id) else { return nil }
        let stems = FoodWordStem.stems(in: row.name)
        let says = RecipeFoodMatcher.contentWords(parsed.name).allSatisfy { stems.contains(FoodWordStem.of($0)) }
        let states = [row, match.item].map { RecipeRowState(name: $0.name, category: $0.category) }
        // "Cooked whole wheat pasta" stays the cooked whole-wheat row its words name, weighed as the owner's cooked pasta.
        if !says, states[0].isCooked, states[1].isCooked, isNamed(parsed.name, by: match.item) { return nil }
        return (agreed.isExact || says) && states[0].isCooked == states[1].isCooked ? row : nil
    }

    /// The editor row of `food` holding `amount`.
    private nonisolated static func boundRow(
        _ food: FoodItem, amount: RecipeWeighedAmount, match: PastedIngredientMatch, original: String
    ) -> PastedIngredientRow {
        let grams = food.exactMacros
        return PastedIngredientRow(
            input: ManualRecipeIngredientInput(
                name: food.name, selectedFoodItemId: food.id, quantity: amount.quantity, unit: amount.unit,
                protein: grams.protein, carbs: grams.carbs, fat: grams.fat, portion: amount.portion),
            match: match, original: original, isEstimatedAmount: amount.isEstimate || amount.isAgreed)
    }

    /// The row the line's food names, and whether it is one to check whatever it matched: the line leaves
    /// the food to the cook ("your pasta of choice"), or only the model's word for the food is one the
    /// catalog has. The line's own words come first even when they were respelled or shortened, because
    /// the model's are often wider ("chicken" for "chicken breats").
    private nonisolated static func foodMatch(
        for parsed: ParsedIngredientLine, line: PastedIngredientLine, catalog: FoodCatalog
    ) -> (match: RecipeFoodMatch, isToCheck: Bool)? {
        let choice = RecipeFoodWording.openChoice(parsed.name)
        // A name no row says any word of ("rotel"), before its spelling is corrected.
        let index = catalog.referenceIndex()
        if RecipeFoodWording.entry(for: parsed.name) == nil, RecipeFoodMatcher.contentWords(parsed.name).allSatisfy({ !index.knows($0) }),
           let found = agreedRow(for: parsed, line: line.original, catalog: catalog) { return (found, true) }
        let read = RecipeFoodMatcher.match(foodRequest(for: parsed, name: choice ?? parsed.name, line: line.original), catalog: catalog)
        if let only = onlyRow(parsed, line: line.original) { return read.flatMap { $0.item.id == only || $0.kind == .own ? ($0, true) : nil } }
        if let read { return (read, choice != nil) }
        // A food the owner's weights name, and no row by those words.
        if let found = agreedFood(for: parsed, line: line.original, catalog: catalog),
           !RecipeRowRefusals.refuses(found.item, request: foodRequest(for: parsed, name: parsed.name, line: line.original)) { return (found, true) }
        if let cooked = cookedClass(parsed, line: line, catalog: catalog) { return (cooked, true) }
        guard let suggested = line.suggestedFood, suggested.count >= FoodItemSearch.minimumQueryLength else { return nil }
        return RecipeFoodMatcher.match(foodRequest(for: parsed, name: suggested, line: line.original), catalog: catalog).map { ($0, true) }
    }

    /// Last words of foods whose plain cooked row stands in for a kind of them that none cooks: "cooked chickpea pasta", "cooked
    /// red lentils" where only a dry or a thin row says red. FROZEN ENGLISH MATCHING INPUTS.
    nonisolated static let cookedClasses: Set<String> = ["pasta", "noodle", "rice", "lentil", "bean"]

    /// The plain cooked pasta or noodles for a kind of them a line says is cooked and no cooked row is.
    private nonisolated static func cookedClass(_ parsed: ParsedIngredientLine, line: PastedIngredientLine, catalog: FoodCatalog) -> RecipeFoodMatch? {
        let words = RecipeFoodMatcher.contentWords(parsed.name)
        guard words.count > 1, let last = words.last, cookedClasses.contains(FoodWordStem.of(last)), parsed.states.contains(.cooked) else { return nil }
        let plain = parsed.naming([last])
        guard let found = RecipeFoodMatcher.match(foodRequest(for: plain, name: last, line: line.original), catalog: catalog),
              RecipeRowState(name: found.item.name, category: found.item.category).isCooked else { return nil }
        return found
    }

    /// The layers' row of a line nothing else answers, one to check.
    private nonisolated static func layeredMatch(
        for parsed: ParsedIngredientLine, line: String, catalog: FoodCatalog
    ) -> (match: RecipeFoodMatch, isToCheck: Bool)? {
        let name = RecipeFoodWording.openChoice(parsed.name) ?? parsed.name
        return RecipeFoodMatcher.layered(foodRequest(for: parsed, name: name, line: line), catalog: catalog).map { ($0, true) }
    }

    /// The dry row of beans or peas that a line soaks, says are dry or weighs by the half pound or more (`RecipeDryPulses`), with
    /// the line so read; nil when the line says otherwise or no dry row is the food.
    nonisolated static func dryPulse(
        _ parsed: ParsedIngredientLine, line: String, found: RecipeFoodMatch, catalog: FoodCatalog, match: (ParsedIngredientLine) -> (match: RecipeFoodMatch, isToCheck: Bool)?
    ) -> (match: RecipeFoodMatch, parsed: ParsedIngredientLine)? {
        guard let read = RecipeDryPulses.dried(parsed, line: line, on: found) else { return nil }
        if let dry = match(read)?.match, !dry.isAdjusted, RecipeDryPulses.isDry(dry.item) { return (dry, read) }
        return RecipeDryPulses.row(named: read, catalog: catalog).map { (RecipeFoodMatch(item: $0, kind: .reference, isPlain: false), read) }
    }

    /// The row of the kind a line writes after its food ("greek yogurt, nonfat"), matched as if it were written before
    /// it, with the line so named; no row when none says the kind. Nil when the line writes no kind.
    nonisolated static func ofItsKind(
        _ parsed: ParsedIngredientLine, line: String, plain: RecipeFoodMatch, catalog: FoodCatalog, match: (ParsedIngredientLine) -> (match: RecipeFoodMatch, isToCheck: Bool)?
    ) -> (found: (match: RecipeFoodMatch, isToCheck: Bool)?, parsed: ParsedIngredientLine)? {
        let kinds = RecipeLineKinds.said(in: line, name: parsed.name)
        guard !kinds.isEmpty else { return ofItsTail(parsed, line: line, plain: plain, catalog: catalog, match: match) }
        // "Sugar (sugar free)" is no kind of sugar that a row would say.
        let own = Set(FoodWordStem.letters(of: parsed.name).map(FoodWordStem.of))
        if kinds.contains(where: { !own.isDisjoint(with: FoodWordStem.stems(in: $0)) }) { return (nil, parsed) }
        for wording in RecipeLineKinds.wordings(of: kinds) {
            let named = parsed.naming(wording + [parsed.name])
            guard let found = match(named), kinds.allSatisfy({ saysKind($0, match: found.match, name: named.name) }) else { continue }
            return (found, named)
        }
        return (nil, parsed)
    }

    /// ``ofItsKind(_:line:plain:catalog:match:)`` of a tail the closed list does not hold ("cheese, cottage", "eggs (whites only)"):
    /// the row of the tail and the name, else no row when the tail's words name a food. Nil when they are a note.
    private nonisolated static func ofItsTail(
        _ parsed: ParsedIngredientLine, line: String, plain: RecipeFoodMatch, catalog: FoodCatalog, match: (ParsedIngredientLine) -> (match: RecipeFoodMatch, isToCheck: Bool)?
    ) -> (found: (match: RecipeFoodMatch, isToCheck: Bool)?, parsed: ParsedIngredientLine)? {
        let index = catalog.referenceIndex()
        for tail in RecipeLineTails.unread(in: line, name: parsed.name, row: plain.item) {
            let isKnown = tail.allSatisfy { index.knows($0) || catalog.documentCount(of: $0) > 0 } || RecipeFoodWording.entry(for: (tail + [parsed.name]).joined(separator: " ")) != nil
            guard isKnown || RecipeFoodWording.countsNothing(tail.joined(separator: " ")) else { continue }
            if let found = wordedTail(tail, parsed, match: match) {
                // "Pasta (penne)" is the pasta it was.
                if found.found?.match.item.id == plain.item.id, plain.isSure { continue }
                // "Sausage, ground" is no product of it; "ginger (ground)" is the spice.
                if RecipeLineTails.isOnlyAForm(tail), found.found?.match.kind == .packaged { continue }
                return found
            }
            if RecipeLineTails.isOnlyAForm(tail) { continue }
            if RecipeLineTails.namesAFood(tail, name: parsed.name, catalog: catalog, match: { match(parsed.naming($0))?.match }) { return (nil, parsed) }
        }
        return nil
    }

    /// The row that says a tail and the food it stands behind: the tail before the name, behind it where the owner words the
    /// food so ("egg whites"), or the tail alone where the name is a whole class of foods ("nuts (pecans)").
    private nonisolated static func wordedTail(
        _ tail: [String], _ parsed: ParsedIngredientLine, match: (ParsedIngredientLine) -> (match: RecipeFoodMatch, isToCheck: Bool)?
    ) -> (found: (match: RecipeFoodMatch, isToCheck: Bool)?, parsed: ParsedIngredientLine)? {
        let head = RecipeFoodMatcher.contentWords(parsed.name).last.map(FoodWordStem.of) ?? ""
        let saysHead = { (item: FoodItem) in FoodWordStem.stems(in: item.name).contains { $0.hasSuffix(head) } }
        // "Nonfat Greek yogurt (Fage)" is nonfat, whatever the brand alone is.
        let said = Set(RecipeFoodMatcher.contentWords(parsed.name))
        let saysItsFat = RecipeFoodWords.freeKinds.contains { said.isSuperset(of: $0) } || RecipeFoodWords.leanKinds.contains { said.isSuperset(of: $0) }
        // The owner's own words for it: "egg whites", "panko".
        for words in [[parsed.name] + tail] + (saysItsFat ? [] : [tail]) {
            guard case .row? = RecipeFoodWording.entry(for: words.joined(separator: " "))?.target, let found = match(parsed.naming(words)), !found.match.isAdjusted,
                  words.count > tail.count || saysHead(found.match.item) else { continue }
            return (found, parsed.naming(words))
        }
        // A whole class of foods is the tail alone ("nuts (pecans)"), before a row of another sort that says both.
        if RecipeFoodWords.classWords.contains(head), let found = match(parsed.naming(tail)), found.match.isSure,
           saysHead(found.match.item) { return (found, parsed.naming(tail)) }
        let before = parsed.naming(tail + [parsed.name])
        guard let found = match(before), !found.match.isAdjusted, tail.allSatisfy({ saysKind($0, match: found.match, name: before.name) }) else { return nil }
        return (found, before)
    }

    /// Whether a match is the kind a line says: its row's name says it, or the owner picked the row for the wording.
    private nonisolated static func saysKind(_ kind: String, match: RecipeFoodMatch, name: String) -> Bool {
        if match.kind == .own || RecipeLineKinds.says(kind, name: match.item.name) { return true }
        guard match.kind == .picked, !match.isAdjusted, case .row(let id)? = RecipeFoodWording.entry(for: name)?.target else { return false }
        return id == match.item.id
    }

    /// The row of a food only the owner's weights name: the row a weight is of, else the plain food of its kind.
    private nonisolated static func agreedFood(for parsed: ParsedIngredientLine, line: String, catalog: FoodCatalog) -> RecipeFoodMatch? {
        if let found = agreedRow(for: parsed, line: line, catalog: catalog) { return found }
        guard let kind = RecipeAgreedWeight.kind(named: parsed.name, index: catalog.referenceIndex()),
              var plain = RecipeFoodMatcher.match(foodRequest(for: parsed, name: kind, line: line), catalog: catalog), plain.isPlain else { return nil }
        plain.isAdjusted = true
        return plain
    }

    /// The row of a food the owner's weights name, in the state the line says.
    private nonisolated static func agreedRow(for parsed: ParsedIngredientLine, line: String, catalog: FoodCatalog) -> RecipeFoodMatch? {
        let states = foodRequest(for: parsed, name: parsed.name, line: line).states
        guard let id = RecipeAgreedWeight.rowID(named: parsed.name, index: catalog.referenceIndex()), let row = catalog.item(id: id),
              RecipeRowState(name: row.name, category: row.category).penalty(for: states) < RecipeRowState.conflict else { return nil }
        return RecipeFoodMatch(item: row, kind: .reference, isAdjusted: true, isPlain: false)
    }

    /// What `parsed` says of a food named `name`.
    nonisolated static func foodRequest(for parsed: ParsedIngredientLine, name: String, line: String) -> RecipeFoodRequest {
        var states = parsed.states
        // A can holds the canned food; a cube of broth is dry.
        if case .countNoun(let noun) = parsed.unitReading, noun == .can { states.insert(.canned) }
        let words = Set(RecipeFoodMatcher.contentWords(name).map(FoodWordStem.of))
        if !words.isDisjoint(with: RecipeFoodWords.broths), words.contains("cube") || parsed.unit == RecipeCountNoun.cube.rawValue { states.insert(.dry) }
        let lineWords = Set(FoodWordStem.letters(of: line))
        return RecipeFoodRequest(
            name: name, states: states, lean: RecipeLeanRatio.stated(in: line),
            impliesFresh: parsed.unit == RecipeUnit.cup.rawValue || !lineWords.isDisjoint(with: RecipeFoodWords.freshSigns),
            isSpoonful: parsed.unit == RecipeUnit.teaspoon.rawValue || parsed.isPinched,
            isBySpoon: [RecipeUnit.teaspoon.rawValue, RecipeUnit.tablespoon.rawValue].contains(parsed.unit) || parsed.isPinched,
            isTube: parsed.unit == RecipeCountNoun.tube.rawValue, isPacked: isPacked(parsed),
            isWeighed: RecipeUnit.normalized(parsed.unit)?.dimension == .mass, amount: RecipeFoodWording.amount(of: parsed, line: line),
            isBottle: parsed.unitReading == .bottle, saysStateFirst: saysStateFirst(states, name: name, in: line),
            isDryBroth: parsed.unit == RecipeCountNoun.cube.rawValue,
            isPlantBased: RecipeFoodWords.saysPlantBased(lineWords), animal: RecipeFoodWords.animal(ofCutIn: lineWords),
            isWholeBird: lineWords.contains("whole") && !lineWords.isDisjoint(with: RecipeFoodWords.birds),
            saysSkin: lineWords.isSuperset(of: ["skin", "on"]) || lineWords.isSuperset(of: ["bone", "in"]) || lineWords.isSuperset(of: ["meat", "skin"]),
            lineWords: lineWords, isCookedLater: LanguagePack.folded(line).range(of: cookedLater, options: .regularExpression) != nil, phrases: counted(parsed, name: name) + namedPhrases(parsed, name: name, in: line),
            isSkinless: !lineWords.isDisjoint(with: RecipeFoodWords.skinlessWords),
            weighs: { food, shape in RecipeLineWeight.weighing(of: parsed.counting(shape), line: line, on: food) },
            countedGrams: parsed.unitReading == .bareCount || parsed.unitReading == .countWord
                ? { food in RecipeLineWeight.amount(parsed, line: line, on: food).flatMap { RecipeLineWeight.grams($0, on: food) } } : nil,
            // Prunes and raisins are dried fruit by their name.
            isDriedByName: RecipeFoodMatcher.contentWords(name).last.map { RecipeRowRefusals.driedByName.contains(FoodWordStem.of($0)) } ?? false)
    }

    /// Whether a line weighs its food or counts it by what it is sold in.
    private nonisolated static func isPacked(_ parsed: ParsedIngredientLine) -> Bool {
        if case .countNoun(let noun) = parsed.unitReading { return noun.isContainer }
        return parsed.unitReading == .bottle || RecipeUnit.normalized(parsed.unit)?.dimension == .mass
    }

    /// Whether a line says its food's state otherwise than after it: "dried mint", or a can's food; not "linguine,
    /// cooked al dente", which is cooked by the recipe.
    private nonisolated static func saysStateFirst(_ states: Set<RecipeFoodState>, name: String, in line: String) -> Bool {
        let words = FoodWordStem.letters(of: line)
        guard let first = LanguagePack.folded(name).split(whereSeparator: { !$0.isLetter }).first.map(String.init),
              let start = words.firstIndex(of: first) else { return false }
        // A can drained after its name is a can's food all the same.
        let said = states.subtracting([.drained, .melted]).map(\.rawValue)
        return !words[start...].contains(where: said.contains) || words[..<start].contains(where: said.contains)
    }

    /// The food's name with what it is counted by: "12 lasagne sheets" are the owner's "lasagne sheet".
    private nonisolated static func counted(_ parsed: ParsedIngredientLine, name: String) -> [String] {
        guard case .countNoun(let noun) = parsed.unitReading else { return [] }
        return [name + " " + noun.rawValue]
    }

    /// Most words before a food's name that are read with it.
    nonisolated static let maxLeadingWords = 3

    /// ``phrases(around:in:)`` of a line, without the crispy garlic that counted cloves are not.
    private nonisolated static func namedPhrases(_ parsed: ParsedIngredientLine, name: String, in line: String) -> [String] {
        let all = phrases(around: name, in: line)
        return RecipeLineNames.countsCloves(line) ? all.filter { RecipeApprovedFoods.onlyRow(of: $0) == nil } : all
    }

    /// The one row a line's food is only ever, by its name or the words straight before it ("2 tbsp fried garlic"); nil for any
    /// other food.
    private nonisolated static func onlyRow(_ parsed: ParsedIngredientLine, line: String) -> UUID? {
        (namedPhrases(parsed, name: parsed.name, in: line) + [parsed.name]).lazy.compactMap(RecipeApprovedFoods.onlyRow).first
    }

    /// How a line says its food is cooked by the recipe. FROZEN ENGLISH MATCHING INPUTS.
    nonisolated static let cookedLater = #"\bcooked\s+(?:al\s+dente|according|per|as|until|and|then|in|to|for|following|separately|just)\b"#

    /// Whether a word is a unit of weight or volume.
    private nonisolated static func isAMeasure(_ word: String) -> Bool {
        guard let unit = RecipeUnit.normalized(word) else { return false }
        return unit.dimension == .mass || unit.isVolume
    }

    /// `name` with the words the line writes straight before it, the longest first: "shredded chicken" of
    /// "2 cups shredded chicken", whose food reads as chicken.
    private nonisolated static func phrases(around name: String, in line: String) -> [String] {
        let words = LanguagePack.folded(line).split { !$0.isLetter && !$0.isNumber && $0 != "%" }.map(String.init)
        let named = LanguagePack.folded(name).split { !$0.isLetter && !$0.isNumber && $0 != "%" }.map(String.init)
        guard !named.isEmpty, named.count <= words.count,
              let start = (0...(words.count - named.count)).first(where: { Array(words[$0..<($0 + named.count)]) == named }) else { return [] }
        return (1...maxLeadingWords).reversed().compactMap { count in
            // "250 grams flour" is no gram flour: a unit before the food is its amount's.
            guard start >= count, !words[(start - count)..<start].contains(where: isAMeasure) else { return nil }
            return words[(start - count)..<(start + named.count)].joined(separator: " ")
        }
    }

    /// What the line's amount weighs on `food`: its first amount, else the second one it states, which
    /// also answers when the first is a weight the second contradicts by more than
    /// ``alternateTolerance``; else the amount as it stands.
    nonisolated static func weighedAmount(
        _ parsed: ParsedIngredientLine, line: String, on food: FoodItem, catalog: FoodCatalog
    ) -> RecipeWeighedAmount {
        let parsed = RecipeFractionPack.read(parsed, line: line, on: food)
        let stated = statedAmount(parsed, line: line, on: food)
        // A powder's tablespoon is not a sixteenth of its cup: both are another powder's, or left to the scoop.
        let isDoubted = RecipeLineWeight.isScooped(food) && RecipeUnit.normalized(stated.unit)?.isVolume == true
        if isDoubted || RecipeLineWeight.grams(stated, on: food) == nil,
           let borrowed = RecipeBorrowedWeight.amount(parsed, line: line, on: food, catalog: catalog) { return borrowed }
        let drained = RecipeDrainedCan.drained(stated, parsed: parsed, line: line, on: food)
        return RecipeFriedFat.eaten(RecipeEdibleShare.eaten(drained, parsed: parsed, line: line, on: food), parsed: parsed, line: line, on: food)
    }

    /// ``weighedAmount(_:line:on:catalog:)`` as the line states it, before a can is drained.
    private nonisolated static func statedAmount(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> RecipeWeighedAmount {
        let first = RecipeLineWeight.amount(parsed, line: line, on: food)
        guard let alternate = parsed.alternate else { return first ?? RecipeLineWeight.unweighed(parsed, on: food) }
        let second = RecipeLineWeight.amount(
            ParsedIngredientLine(quantity: alternate.quantity, unit: alternate.unit, name: parsed.name, unitReading: .stated),
            line: line, on: food)
        guard let first else { return second ?? RecipeLineWeight.unweighed(parsed, on: food) }
        // A size written on the line comes before an agreed one ("1 can (15 oz) beans").
        if first.isAgreed, let second { return second }
        guard let second, let one = RecipeLineWeight.grams(first, on: food), let other = RecipeLineWeight.grams(second, on: food),
              RecipeUnit.normalized(alternate.unit)?.dimension == .mass,
              abs(one - other) > alternateTolerance * max(one, other) else { return first }
        return RecipeWeighedAmount(quantity: second.quantity, unit: second.unit, portion: second.portion, isStated: false)
    }

    /// How far a line's two amounts may differ, as a share of the larger, before its stated weight is
    /// taken over its count or its cup.
    nonisolated static let alternateTolerance = 1.0 / 3

    /// The editor row for a line nothing matched: unbound, its food typed into the search, and the
    /// amount and unit the line states when it states them ("1 cup dragonfruit sauce" stays 1 cup), so
    /// "Make a recipe for it" opens with that amount as the new recipe's Makes and a food picked later
    /// keeps it. A line with no amount, or one out of range, keeps the editor's own default (1 serving).
    nonisolated static func unboundInput(named name: String, amount: ParsedIngredientLine?) -> ManualRecipeIngredientInput {
        if let amount, case .byEye = amount.unitReading { return ManualRecipeIngredientInput(name: amount.name) }
        guard let amount, amount.quantity.isFinite, amount.quantity > 0,
              amount.quantity <= SharedRecipeLimits.maxQuantity else {
            return ManualRecipeIngredientInput(name: name)
        }
        return ManualRecipeIngredientInput(name: name, quantity: amount.quantity, unit: amount.unit)
    }

    /// `line` as the importer's parser reads it: the line as written when it states the amount the line
    /// carries, else the amount, unit and food recomposed, else the written line. Nil when none states an
    /// amount. The written line is read first because only it says the food's state, its second amount
    /// and what a bare count counts ("2 eggs" travels as 2 servings).
    nonisolated static func parsedLine(_ line: PastedIngredientLine) -> ParsedIngredientLine? {
        let written = RecipeWebImporter.parseIngredientLine(line.original)
        if let written, line.quantity == nil || agrees(written, with: line) { return written }
        if let quantity = line.quantity, quantity.isFinite, quantity > 0 {
            let amount = quantity == quantity.rounded() && quantity < 1e15 ? String(Int(quantity)) : String(quantity)
            let composed = [amount, line.unit ?? "", line.food].filter { !$0.isEmpty }.joined(separator: " ")
            if let parsed = RecipeWebImporter.parseIngredientLine(composed) { return parsed }
        }
        if let written { return written }
        return SubjectiveMeasure.reading(of: line.original)
            .flatMap { RecipeWebImporter.byEyeLine($0, languages: .current) }
    }

    /// Whether the written line reads as the amount and food `line` carries. A line split off a longer one
    /// ("1 tsp each salt and pepper") carries a food the written line does not read as.
    private nonisolated static func agrees(_ written: ParsedIngredientLine, with line: PastedIngredientLine) -> Bool {
        guard written.quantity == line.quantity, written.unit == line.unit else { return false }
        return LanguagePack.folded(written.name) == LanguagePack.folded(line.food)
    }

    /// The row of a measure by eye ("a drizzle of oil"): the food bound, its amount the agreed estimate
    /// and marked as one, always a row to check. A spoon the food cannot weigh keeps the estimate in
    /// spoons; a measure with no estimate for this food ("a bunch of cilantro" on a row with no bunch)
    /// leaves the line unbound, with no amount, as "salt to taste" is.
    nonisolated static func byEyeRow(
        _ measure: SubjectiveMeasure, count: Double, name: String = "", match: FoodItem, unbound: PastedIngredientRow
    ) -> PastedIngredientRow {
        func row(quantity: Double, unit: RecipeUnit, portion: RecipePortionOption?) -> PastedIngredientRow {
            let grams = match.exactMacros
            return PastedIngredientRow(
                input: ManualRecipeIngredientInput(
                    name: match.name, selectedFoodItemId: match.id, quantity: quantity, unit: unit.rawValue,
                    protein: grams.protein, carbs: grams.carbs, fat: grams.fat, portion: portion),
                match: .check, original: unbound.original, isEstimatedAmount: true)
        }
        let grams = RecipeAgreedWeight.grams(of: measure, name: name, on: match)
        let agreed = grams.flatMap { grams -> RecipePortionOption? in
            guard RecipeAgreedWeight.isAgreed(label: measure.rawValue, grams: grams, for: match) else { return nil }
            return RecipePortionOption(source: .agreedSize, label: measure.rawValue, gramsPerOne: grams, dimension: .count)
        }
        // An agreed weight a saved line is not known again by is held as grams.
        let weighed = agreed == nil ? grams.map { row(quantity: count * $0, unit: .gram, portion: nil) } : nil
        switch measure.weight {
        case .volume(let each, let unit):
            // A knob of ginger is agreed; a knob of butter is a spoon.
            if let agreed { return row(quantity: count, unit: .each, portion: agreed) }
            return weighed ?? spoonRow(quantity: each * count, unit: unit, match: match, row: row)
        case .cupOfGreens:
            // A handful of nuts or berries is the owner's weight (2026-12-04); of greens, a cup.
            if let agreed { return row(quantity: count, unit: .each, portion: agreed) }
            if let weighed { return weighed }
            guard greensCategories.contains(match.category) else { return unbound }
            return spoonRow(quantity: count, unit: .cup, match: match, row: row)
        case .ownPortion:
            let own = FoodPortionReader.one(of: [measure.rawValue, measure.rawValue + "s"], size: nil, in: match.portions)
            guard own == nil, let weighed else { return row(quantity: count, unit: .each, portion: own?.option ?? agreed) }
            return weighed
        }
    }

    /// The categories whose handful is a cup: vegetables and fresh herbs. FROZEN, compared exactly.
    nonisolated static let greensCategories: Set<String> = [
        "Pre-Packaged Fruit & Vegetables", "Spices and Herbs", "Vegetables and Vegetable Products"
    ]

    /// `quantity` `unit` of `match`: on its own data, else as an assumed or typical size, else as it is.
    private nonisolated static func spoonRow(
        quantity: Double, unit: RecipeUnit, match: FoodItem,
        row: (Double, RecipeUnit, RecipePortionOption?) -> PastedIngredientRow
    ) -> PastedIngredientRow {
        if RecipeIngredient(foodItemId: match.id, quantity: quantity, unit: unit.rawValue).servingConversion(using: match) != nil {
            return row(quantity, unit, nil)
        }
        switch RecipeAssumedAmount.reading(quantity: quantity, unit: unit, line: match.name, food: match) {
        case .portion(let option, let amount)?: return row(amount, unit, option)
        case .grams(let grams)?: return row(grams, .gram, nil)
        case .unit?, .servings?, nil: break
        }
        if let grams = TypicalPortionTable.grams(quantity: quantity, unit: unit, for: match) { return row(grams, .gram, nil) }
        return row(quantity, unit, nil)
    }

    /// Words a catalog name may add to the pasted food and still name the same food: how it is cooked,
    /// cut, kept or salted, a plain/regular marker, and the USDA class a name opens with ("Cheese,
    /// parmesan"). Anything else — a variety (spinach, whole-wheat), an add-in, a brand — is a
    /// different food the person should look at.
    nonisolated static let preparationWords: Set<String> = [
        "cooked", "uncooked", "raw", "dry", "dried", "boiled", "drained", "steamed", "baked", "roasted",
        "grilled", "fried", "broiled", "braised", "stewed", "poached", "sauteed", "toasted", "fresh",
        "frozen", "canned", "chopped", "minced", "sliced", "diced", "grated", "shredded", "ground",
        "crushed", "peeled", "whole", "plain", "regular", "original", "natural", "salted", "unsalted",
        "sweetened", "unsweetened", "enriched", "unenriched", "prepared", "unprepared", "boneless",
        "skinless", "skin", "meat", "only", "mature", "ripe", "with", "without", "added", "salt", "no",
        "and", "or", "of", "all", "purpose",
        "cheese", "chicken", "beef", "pork", "turkey", "lamb", "veal", "duck", "fish", "egg", "eggs",
        "spices", "nuts", "seeds", "beverages", "cereals", "peppers", "onions", "mushrooms", "squash",
        "lettuce", "cabbage"
    ]

    /// Longest catalog name read, in characters (R2: the word walk is bounded by it).
    nonisolated static let maxNameCharacters = 200

    /// True when every word of `name` is a word of `query` (any plural or singular form) or a
    /// ``preparationWords`` word.
    nonisolated static func nameAddsOnlyPreparation(_ name: String, query: String) -> Bool {
        func words(_ text: String) -> [String] {
            String(text.lowercased().prefix(maxNameCharacters))
                .split { !$0.isLetter }
                .map(String.init)
        }
        var queryForms: Set<String> = []
        for word in words(query) {
            queryForms.formUnion(FoodIngredientIdentity.forms(of: word))
        }
        // Both sides singularized: "tomato" names "Tomatoes, raw", "chicken breasts" names "Chicken breast".
        return words(name).allSatisfy {
            preparationWords.contains($0) || !FoodIngredientIdentity.forms(of: $0).isDisjoint(with: queryForms)
        }
    }
}

nonisolated extension ParsedIngredientLine {
    /// The line measures by eye.
    var isByEye: Bool {
        if case .byEye = unitReading { return true }
        return false
    }

    /// The line measures by the pinch or dash.
    var isPinched: Bool {
        if case .byEye(let measure) = unitReading { return measure == .pinch || measure == .dash }
        return false
    }

    /// The line without the seasoning its food comes with: "beef with seasoning" is beef.
    var withoutItsSeasoning: ParsedIngredientLine {
        RecipeCountsNothing.food(besideSeasoningIn: name).map { naming([$0]) } ?? self
    }

    /// The line counting by what its name opens with and is sold in ("1 punnet cherry tomatoes", "2 pouches
    /// microwave rice"), and without it when it states a weight ("8 oz wheel brie").
    var countedByContainer: ParsedIngredientLine {
        let words = name.split(separator: " ").map(String.init)
        if unitReading == .stated, RecipeUnit.normalized(unit)?.dimension == .mass, words.count > 1,
           let first = words.first, RecipeFoodWords.weighedContainers.contains(LanguagePack.folded(first)) {
            return naming(words.dropFirst().drop { LanguagePack.folded($0) == "of" }.map { $0 })
        }
        if let contained = soldIn(words) { return contained }
        guard words.count > 1, let first = words.first, let noun = RecipeFoodWords.containerWords[FoodWordStem.of(LanguagePack.folded(first))],
              !RecipeCountNoun.ownNames.contains(LanguagePack.folded(words[1])) else { return self }
        let rest = words.dropFirst().drop { LanguagePack.folded($0) == "of" }.joined(separator: " ")
        // A rack of lamb is a cut.
        guard !rest.isEmpty, !(LanguagePack.folded(first) == "rack" && RecipeFoodWords.animals.contains(LanguagePack.folded(rest))) else { return self }
        let isBare = unitReading == .bareCount || unitReading == .countWord
        var line = ParsedIngredientLine(
            quantity: quantity, unit: isBare ? FoodWordStem.of(LanguagePack.folded(first)) : unit, name: rest, unitReading: isBare ? .countNoun(noun) : unitReading)
        line.alternate = alternate
        line.states = states
        return line
    }

    /// The line with the pouch or punnet its food's name opens or ends with counted ("1 spinach pouch" as "1 pouch
    /// spinach"), by the line reader's own table.
    private func soldIn(_ words: [String]) -> ParsedIngredientLine? {
        guard unitReading == .bareCount || unitReading == .countWord, words.count > 1 else { return nil }
        for (position, rest) in [(0, words.dropFirst()), (words.count - 1, words.dropLast())] {
            guard let noun = RecipeCountNoun.otherWords[LanguagePack.folded(words[position])], noun.isContainer else { continue }
            let name = rest.drop { LanguagePack.folded($0) == "of" }.joined(separator: " ")
            var line = ParsedIngredientLine(quantity: quantity, unit: noun.rawValue, name: name, unitReading: .countNoun(noun))
            line.alternate = alternate
            line.states = states
            return line
        }
        return nil
    }

    /// The line with its food named by other words, when a match was found by them.
    func naming(_ words: [String]?) -> ParsedIngredientLine {
        guard let words, !words.isEmpty else { return self }
        var line = ParsedIngredientLine(quantity: quantity, unit: unit, name: words.joined(separator: " "), unitReading: unitReading)
        line.alternate = alternate
        line.states = states
        return line
    }

    /// The line counting the food by `noun` when its count is bare: "3 celery stalks" counts stalks.
    func counting(_ noun: RecipeCountNoun?) -> ParsedIngredientLine {
        guard let noun, unitReading == .bareCount || unitReading == .countWord else { return self }
        var line = ParsedIngredientLine(quantity: quantity, unit: noun.rawValue, name: name, unitReading: .countNoun(noun))
        line.alternate = alternate
        line.states = states
        return line
    }
}
