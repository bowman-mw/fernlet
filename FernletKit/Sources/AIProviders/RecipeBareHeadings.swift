// RecipeBareHeadings.swift
// AIProviders
//
// A part's name on a line of its own with no colon ("Meatballs", "Gravy", "MARINADE", "For the Filling"),
// told from an ingredient with no amount ("Butter", "Crusty bread") by what confirms it (2026-12-02): the
// same line again under the steps, capitals or a missing bullet unlike the lines around it, or a word
// recipes head their parts with, straight before an amount. A confirmed name gains its colon, so every
// reader knows it.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeBareHeadings` pins them.

import Foundation
import FernletDomainModel

/// Marks the part names of a prepared text. See the file header.
nonisolated enum RecipeBareHeadings {
    /// Most words in a part's name with no colon.
    static let maxWords = 5
    /// Names recipes head a part with, and never an ingredient on their own.
    static let sectionWords: Set<String> = [
        "marinade", "sauce", "everything else", "dressing", "garnish", "garnishes", "topping", "toppings", "filling", "dough", "crust", "gravy", "glaze", "slaw", "batter", "frosting", "icing", "base",
        "to serve", "for serving", "to garnish", "to finish", "to assemble", "assembly", "to top", "brine", "rub", "spice rub", "spice mix", "spice blend", "dry rub", "crumb", "crumble", "streusel", "drizzle", "vinaigrette",
        "wet ingredients", "dry ingredients", "the sauce", "the marinade", "the dressing", "the filling", "the dough", "the chicken", "the base", "the topping", "optional toppings", "to decorate", "sides", "side",
        "marinade ingredients", "sauce ingredients", "salsa", "salad", "pickles", "soup", "broth", "syrup", "para servir", "para la salsa", "salsa verde", "relleno", "masa", "aderezo"
    ]
    /// Of those, the ones that are also a food bought ready: they head a part only after a blank line, or
    /// with another sign.
    static let alsoFoods: Set<String> = ["slaw", "gravy", "salsa", "salad", "pickles", "soup", "broth", "syrup", "dressing", "vinaigrette", "marinade ingredients", "dough", "glaze", "icing", "frosting", "base", "sides", "side", "salsa verde", "drizzle", "crust", "garnish", "sauce", "crumble", "batter"]
    /// Of those, the ones a list hardly names with no amount: beside another plain heading each heads a part.
    static let hardlyFoods: Set<String> = ["sauce", "glaze", "batter", "dough", "drizzle", "base", "sides", "side", "garnish"]
    /// The last words of a longer part name ("Walnut Sauce", "Carrot Pickles").
    static let sectionHeads: Set<String> = [
        "layer", "sauce", "marinade", "dressing", "gravy", "glaze", "slaw", "filling", "dough", "crust", "topping", "toppings", "salad", "pickles", "batter", "frosting", "vinaigrette", "salsa", "mash", "rub", "crumb", "cream", "syrup", "broth", "pesto", "puree",
        "meatballs", "patties", "croutons"
    ]
    /// Of those, the ones no food is bought by.
    static let plainHeads: Set<String> = ["topping", "toppings", "marinade", "layer"]
    /// The one of those that is never part of a food's name ("Curd layer").
    static let layer = "layer"
    /// The share of amount lines with a bullet for a line without one to stand out.
    static let bulletedShare = 0.6

    /// `lines` with each confirmed part name ending in a colon.
    static func marked(_ lines: [RecipeTextPreparation.Line], languages: InputLanguages) -> [RecipeTextPreparation.Line] {
        let kinds = lines.map { $0.isBlank ? RecipeLineKind.phrase : RecipeLineKind($0.text, languages: languages) }
        var signs = Signs(lines: lines, kinds: kinds)
        signs.hasPlainHeading = hasPlainHeading(lines, kinds: kinds)
        guard signs.hasAmounts else { return lines }
        var marked = lines
        let recipes = wholeRecipes(lines, kinds: kinds)
        let openers = paragraphOpeners(lines, kinds: kinds)
        for index in openers { marked[index].text += ":" }
        for index in lines.indices where isCandidate(lines[index], kind: kinds[index]) && !openers.contains(index) && !recipes.contains(index) && !isListItem(lines[index], signs: signs) {
            let next = lines.indices.first { $0 > index && !lines[$0].isBlank }
            if lines[index].section == .steps {
                // Under the steps: the name of a part the ingredients have.
                if signs.ingredientNames.contains(key(lines[index].text)), let next, kinds[next] != .amount || signs.isRepeated(lines[index].text) {
                    marked[index].text += ":"
                }
                continue
            }
            let headsBullets = next.map { isCapitals(lines[index].text) && !lines[index].isBulleted && lines[$0].isBulleted && signs.areBulleted && !signs.areCapitals } ?? false
            let isPlainCapitals = isCapitals(lines[index].text) && !signs.areCapitals && sectionWords.contains(key(lines[index].text)) && !alsoFoods.contains(key(lines[index].text)) && next != nil
            if headsBullets || isPlainCapitals, signs.reachedIngredients(at: index) { marked[index].text += ":"; continue }
            guard let next, kinds[next] == .amount || isListedFood(lines[next], kind: kinds[next], opener: lines[index]),
                  signs.reachedIngredients(at: index) || headsFirstPart(lines, at: index) || (signs.hasPlainHeading && index > 0 && isPartName(lines[index].text)) || isOpener(lines[index].text) || signs.isRepeated(lines[index].text) else { continue }
            let follows = lines[..<index].last.map(\.isBlank) ?? true
            if confirms(lines[index], follows: follows, nextIsAmount: kinds[next] == .amount, signs: signs) { marked[index].text += ":" }
        }
        return withoutLoneFoods(marked, was: lines, signs: signs, languages: languages)
    }

    /// Whether a line is an item of a bulleted list, as the lines around it are: an ingredient, whatever it says.
    private static func isListItem(_ line: RecipeTextPreparation.Line, signs: Signs) -> Bool {
        line.isBulleted && signs.areBulleted && !isOpener(line.text)
    }

    /// Fewest named parts for a name that may be a food to head one.
    static let fewestParts = 2

    /// `marked` with a name that may be a food an ingredient again when the text names no other part: one heading
    /// alone makes no parts, and the line would be lost.
    private static func withoutLoneFoods(
        _ marked: [RecipeTextPreparation.Line], was lines: [RecipeTextPreparation.Line], signs: Signs, languages: InputLanguages
    ) -> [RecipeTextPreparation.Line] {
        let heads = marked.indices.filter { index in
            guard marked[index].section != .steps, marked[index].text.hasSuffix(":") || marked[index].isDecorated, RecipeSectionHeadings.reading(of: marked[index].text) == nil,
                  let next = marked.indices.first(where: { $0 > index && !marked[$0].isBlank }) else { return false }
            return RecipeLineKind(marked[next].text, languages: languages) == .amount || RecipeLineText.has(countedSize, in: marked[next].text)
        }
        guard heads.count < fewestParts else { return marked }
        return marked.indices.map { index in
            let isNamed = marked[index].text != lines[index].text
            return isNamed && mayBeFood(lines[index].text, signs: signs) && !headsSecondList(index, in: lines, signs: signs) ? lines[index] : marked[index]
        }
    }

    /// Whether a name heads the second list of a text whose first has none: behind a blank line or in capitals, a word parts are
    /// named by.
    private static func headsSecondList(_ index: Int, in lines: [RecipeTextPreparation.Line], signs: Signs) -> Bool {
        guard isPartName(lines[index].text), !lines[index].isBulleted, signs.reachedIngredients(at: index) else { return false }
        return lines[..<index].last?.isBlank ?? false || (isCapitals(lines[index].text) && !signs.areCapitals)
    }

    /// Whether a name may be a food of the list, and no part: not "For the …" or "The sauce", not a name the steps repeat, not a
    /// word that only heads parts.
    private static func mayBeFood(_ text: String, signs: Signs) -> Bool {
        guard !isOpener(text), !signs.isRepeated(text), !RecipeLineNoise.bare(text).hasPrefix("the ") else { return false }
        let folded = key(text)
        guard folded.split(separator: " ").last.map({ !plainHeads.contains(String($0)) }) ?? true else { return false }
        return alsoFoods.contains(folded) || !(sectionWords.contains(folded) || signs.isFirst(text))
    }

    // MARK: - Paragraphs

    /// The lines that open a paragraph of the ingredients and name it: short, with no amount, a blank line
    /// before, and the list straight behind or after another blank line ("Sponge" / "" / "40 g rye"). Two
    /// paragraphs opened so confirm each other; one with a blank line on both sides stands out alone. Never in
    /// a text whose every line is a paragraph.
    static func paragraphOpeners(_ lines: [RecipeTextPreparation.Line], kinds: [RecipeLineKind]) -> Set<Int> {
        let isAmount = { (index: Int) -> Bool in lines.indices.contains(index) && !lines[index].isBlank && (kinds[index] == .amount || RecipeLineText.has(countedSize, in: lines[index].text) || isHedged(lines[index].text)) }
        guard lines.indices.contains(where: { isAmount($0) && isAmount($0 + 1) }), let title = lines.firstIndex(where: { !$0.isBlank }) else { return [] }
        let start = lines.indices.first { kinds[$0] == .ingredientsHeading || isAmount($0) } ?? lines.count
        var open: [Int] = []
        var alone: Set<Int> = []
        for index in lines.indices where index > title && lines[index].section != .steps && isCandidate(lines[index], kind: kinds[index]) && !isAmount(index) {
            guard lines[index - 1].isBlank, let next = lines.indices.first(where: { $0 > index && !lines[$0].isBlank }) else { continue }
            let isIsolated = next > index + 1
            let standsOut = !lines[index].isBulleted && lines[next].isBulleted && lines[next].section != .steps
            guard isAmount(next) || (isIsolated && standsOut), index > start || !isIsolated else { continue }
            open.append(index)
            if isIsolated, index > start { alone.insert(index) }
        }
        let recipes = wholeRecipes(lines, kinds: kinds)
        if !recipes.isEmpty { return Set(open).subtracting(recipes).filter { alone.contains($0) } }
        return open.count >= 2 ? Set(open) : alone.filter { isAmount($0 + 2) || isAmount($0 + 1) }
    }

    /// Whether a line opens with a hedged amount ("about 24 savoiardi biscuits").
    private static func isHedged(_ text: String) -> Bool {
        let bare = RecipeLineAmounts.withoutHedge(text)
        return bare != text && RecipeWebImporter.startsWithAmount(bare) && PastedRecipeReader.numberedStep(bare) == nil
    }

    /// A count in words before a size ("one 4 lb chicken"). FROZEN.
    static let countedSize = #"^\W*(?i:one|two|three|four|six)\s+\d[\d./ ]*(?:(?:-|–|to)\s*\d[\d./ ]*)?-?\s*(?i:lbs?|pounds?|oz|ounces?|kg|g|inch|cm)\b"#

    /// The names of a text's separate recipes ("BUFFALO DIP", its list and its method, then "SPINACH DIP", its
    /// list and its method): two names or more, each over ingredients and then steps of its own, and no word
    /// a part is named by. They are no part's headings, so the several-dishes reader finds them.
    static func wholeRecipes(_ lines: [RecipeTextPreparation.Line], kinds: [RecipeLineKind]) -> Set<Int> {
        guard !kinds.contains(.stepsHeading), !kinds.contains(.ingredientsHeading) else { return [] }
        var names: [Int] = []
        for index in lines.indices where isCandidate(lines[index], kind: kinds[index]) && kinds[index] == .phrase && !isOpener(lines[index].text) && !sectionWords.contains(key(lines[index].text)) {
            guard let next = lines.indices.first(where: { $0 > index && !lines[$0].isBlank }), kinds[next] == .amount else { continue }
            names.append(index)
        }
        guard names.count >= 2 else { return [] }
        let whole = names.indices.filter { position in
            let end = position + 1 < names.count ? names[position + 1] : lines.count
            let own = lines.indices.filter { $0 > names[position] && $0 < end && !lines[$0].isBlank }
            guard let last = own.last(where: { kinds[$0] == .amount }) else { return false }
            let method = own.contains { kinds[$0] == .step && ($0 > last || PastedRecipeReader.numberedStep(lines[$0].text) != nil) }
            return method && own.filter { kinds[$0] == .amount }.count >= 2
        }
        return whole.count >= 2 && whole.count == names.count ? Set(names) : []
    }

    /// Whether a name is a word parts are named by ("Sauce", "For the dough", "Quick pickles").
    static func isPartName(_ text: String) -> Bool {
        let folded = key(text)
        return isOpener(text) || sectionWords.contains(folded) || folded.split(separator: " ").last.map { sectionHeads.contains(String($0)) } ?? false
    }

    /// Whether some line heads a part by a word that is never a food ("Everything else" over an amount): then a
    /// list that lost its blank lines has headings, and a word that may be either is one too.
    private static func hasPlainHeading(_ lines: [RecipeTextPreparation.Line], kinds: [RecipeLineKind]) -> Bool {
        lines.indices.contains { index in
            guard lines[index].section == .ingredients, isCandidate(lines[index], kind: kinds[index]), let next = lines.indices.first(where: { $0 > index && !lines[$0].isBlank }) else { return false }
            let folded = key(lines[index].text)
            return kinds[next] == .amount && sectionWords.contains(folded) && !alsoFoods.contains(folded)
        }
    }

    /// `raw`, a caption's lines with its blank ones, with each paragraph's name ending in a colon: asked while
    /// the blank lines are still there.
    static func paragraphsMarked(_ raw: [String], languages: InputLanguages) -> [String] {
        var section = RecipeTextPreparation.Section.opening
        let lines = raw.map { line -> RecipeTextPreparation.Line in
            let plain = RecipeLineText.line(line)
            if let heading = RecipeSectionHeadings.reading(of: plain) { section = heading.kind == .ingredients ? .ingredients : .steps }
            let bare = RecipeLineText.withoutBullet(plain)
            let isItem = plain.first.map { RecipeLineText.bulletMarks.contains($0) } ?? false
            return RecipeTextPreparation.Line(
                text: bare, isBulleted: isItem, isDecorated: RecipePartsReader.decoratedHeading(plain) != nil, section: section)
        }
        let kinds = lines.map { $0.isBlank ? RecipeLineKind.phrase : RecipeLineKind($0.text, languages: languages) }
        let openers = paragraphOpeners(lines, kinds: kinds)
        // "For the curd —": its dash goes, as it does where nothing is marked.
        return raw.enumerated().map { openers.contains($0.offset) ? RecipeLineText.replacing(#"\s+[-–—]\s*$"#, in: $0.element.trimmingCharacters(in: .whitespaces), with: "") + ":" : $0.element }
    }

    /// Whether a part's name stands over the first list of a text with no ingredients heading ("MARINADE"
    /// under the title).
    private static func headsFirstPart(_ lines: [RecipeTextPreparation.Line], at index: Int) -> Bool {
        guard lines[..<index].contains(where: { !$0.isBlank }), lines[..<index].last?.isBlank ?? false else { return false }
        let folded = key(lines[index].text)
        return sectionWords.contains(folded) || folded.split(separator: " ").last.map { sectionHeads.contains(String($0)) } ?? false
    }

    /// Whether a line could be a part's name: a short phrase with letters only.
    private static func isCandidate(_ line: RecipeTextPreparation.Line, kind: RecipeLineKind) -> Bool {
        guard !line.isBlank, !line.isDecorated, kind == .phrase || kind == .step, let last = line.text.last, !".!?:,;".contains(last),
              !line.text.contains(where: { $0.isNumber || ",/&+".contains($0) }) || isOpener(line.text) || isJoined(line.text), !RecipeEyeAmount.opens(line.text) else { return false }
        return PastedRecipeReader.wordCount(line.text) <= (isOpener(line.text) ? RecipePartsReader.maxTitleWords : maxWords)
            && RecipeLineText.withoutEmoji(line.text).contains(where: \.isLetter)
    }

    /// Whether a name in capitals joins two ("BEANS & MEAT", "NOODLES + TOPPINGS").
    private static func isJoined(_ text: String) -> Bool {
        isCapitals(text) && !text.contains(where: { $0.isNumber || ",/".contains($0) }) && text.contains(where: { "&+".contains($0) }) && PastedRecipeReader.wordCount(text) >= 2
    }

    /// "For the Filling" over a first food with no amount ("For the salad" / "Mixed leaves").
    private static func isListedFood(_ line: RecipeTextPreparation.Line, kind: RecipeLineKind, opener: RecipeTextPreparation.Line) -> Bool {
        isOpener(opener.text) && kind == .phrase && !isOpener(line.text)
    }

    /// Whether a line opens as a part's name does ("For the Smoky Bean Dip").
    static func isOpener(_ text: String) -> Bool {
        RecipeLineText.has(#"^for\s+the\s+\p{L}|^para\s+(?:la|el|los|las)\s+\p{L}|^for\s+\p{L}+ing$"#, in: text)
    }

    /// What confirms a name.
    private static func confirms(_ line: RecipeTextPreparation.Line, follows blank: Bool, nextIsAmount: Bool, signs: Signs) -> Bool {
        let folded = key(line.text)
        if isOpener(line.text) || signs.isRepeated(line.text) { return true }
        guard nextIsAmount else { return false }
        // "SALT & PEPPER" among a list is two foods.
        if isJoined(line.text) { return blank && !signs.areCapitals }
        if isCapitals(line.text), !signs.areCapitals { return true }
        if !line.isBulleted, signs.areBulleted { return true }
        if RecipeLineNoise.bare(line.text).hasPrefix("the "), sectionWords.contains(folded) || sectionWords.contains("the " + folded) { return true }
        if sectionWords.contains(folded) { return blank || !alsoFoods.contains(folded) || signs.isFirst(line.text) || (signs.hasPlainHeading && hardlyFoods.contains(folded)) }
        guard let head = folded.split(separator: " ").last.map(String.init) else { return false }
        // Beside a plain heading in a list that lost its blank lines: only a word no food is bought by.
        return blank ? sectionHeads.contains(head) : (signs.hasPlainHeading && plainHeads.contains(head)) || head == Self.layer
    }

    /// Whether `text` is written in capitals.
    static func isCapitals(_ text: String) -> Bool {
        let letters = text.filter(\.isLetter)
        return letters.count >= 3 && letters.allSatisfy(\.isUppercase)
    }

    /// Whether a word is two letters or more, all capitals.
    static func isShouted(_ word: String) -> Bool {
        let letters = word.filter(\.isLetter)
        return letters.count >= 2 && letters.allSatisfy(\.isUppercase)
    }

    /// `text` as it is compared: folded, without "for the", marks or a colon.
    static func key(_ text: String) -> String {
        var folded = RecipeLineNoise.bare(text)
        folded = RecipeLineText.replacing(#"\s*\([^()]*\)"#, in: folded, with: "")
        if let opener = RecipePartsReader.headingOpeners.first(where: { folded.hasPrefix($0) }) { folded = String(folded.dropFirst(opener.count)) }
        return folded.trimmingCharacters(in: .whitespaces)
    }

    /// What the text as a whole says of its lines.
    private struct Signs {
        /// Whether any line states an amount.
        let hasAmounts: Bool
        /// The names the ingredients could have, keyed.
        let ingredientNames: Set<String>
        /// The short lines under the steps, keyed.
        private let stepNames: Set<String>
        /// Whether most ingredient lines are in capitals, and whether most have bullets.
        let areCapitals: Bool
        let areBulleted: Bool
        private let firstIngredient: Int
        private let firstKey: String
        /// Whether some line heads a part by a word that is never a food.
        var hasPlainHeading = false

        init(lines: [RecipeTextPreparation.Line], kinds: [RecipeLineKind]) {
            let amounts = lines.indices.filter { kinds[$0] == .amount && lines[$0].section != .steps }
            hasAmounts = !amounts.isEmpty
            let heading = lines.indices.first { kinds[$0] == .ingredientsHeading }
            firstIngredient = min(heading ?? Int.max, amounts.first ?? Int.max)
            let short = lines.indices.filter { !lines[$0].isBlank && PastedRecipeReader.wordCount(lines[$0].text) <= RecipePartsReader.maxTitleWords }
            let names = short.filter { lines[$0].section != .steps && kinds[$0] != .amount }
            ingredientNames = Set(names.map { RecipeBareHeadings.key(lines[$0].text) })
            stepNames = Set(short.filter { lines[$0].section == .steps && PastedRecipeReader.numberedStep(lines[$0].text) == nil }
                .map { RecipeBareHeadings.key(lines[$0].text) })
            areCapitals = amounts.filter { RecipeBareHeadings.isCapitals(lines[$0].text) }.count * 2 > amounts.count
            areBulleted = amounts.count >= 3 && Double(amounts.filter { lines[$0].isBulleted }.count) >= RecipeBareHeadings.bulletedShare * Double(amounts.count)
            // The first line of the list, when it states no amount.
            let opening = lines.indices.first { index in !lines[index].isBlank && (heading.map { index > $0 } ?? false) }
            let first = opening.flatMap { names.contains($0) ? $0 : nil }
            firstKey = first.map { RecipeBareHeadings.key(lines[$0].text) } ?? ""
        }

        /// Whether the ingredients have begun by `index`.
        func reachedIngredients(at index: Int) -> Bool { index > firstIngredient }
        /// Whether a name stands both among the ingredients and under the steps.
        func isRepeated(_ text: String) -> Bool {
            let key = RecipeBareHeadings.key(text)
            return !key.isEmpty && stepNames.contains(key) && ingredientNames.contains(key)
        }
        /// Whether `text` is the first short line after the ingredients heading: a list that opens on a name.
        func isFirst(_ text: String) -> Bool { !firstKey.isEmpty && RecipeBareHeadings.key(text) == firstKey }
    }
}
