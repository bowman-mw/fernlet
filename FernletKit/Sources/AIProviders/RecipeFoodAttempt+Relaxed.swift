// RecipeFoodAttempt+Relaxed.swift
// AIProviders
//
// The last readings of a recipe line's food words (2026-12-03), after its own words, its spelling and its shape:
// an owner's word inside a longer name, a dry stock cube, a brand named beside its food, a colour or an origin
// left out, and at last a known word that is rare beside a near one ("white whine"). All are to check.

import Foundation
import FernletDomainModel
import FoodCatalog

nonisolated extension RecipeFoodAttempt {
    /// The owner's row for some of the words, the rest of which say how the food looks, is sold or where it is
    /// from: "whole black peppercorns" is the picked peppercorn.
    func pickedByFewerWords(_ words: [String]) -> RecipeFoodMatch? {
        for kept in Self.shortenings(of: words, dropping: RecipeFoodWords.besideAPick, knows: index.knows) where !dropsItsColour(words, kept: kept) {
            guard var found = worded(kept.joined(separator: " ")) ?? plainPick(kept), !saysAnotherColour(found.item, dropped: words.filter { !kept.contains($0) }) else { continue }
            found.isAnotherSize = Self.isAnotherSize(words, kept: kept)
            found.words = kept
            return found
        }
        return pastaByItsShape(words) ?? besideItsClass(words)
    }

    /// The owner's row for a food written with its class behind it: "daikon radish", whose row says radish; "savoiardi
    /// biscuits", whose own word names nothing else.
    private func besideItsClass(_ words: [String]) -> RecipeFoodMatch? {
        guard words.count > 1, let last = words.last.map(FoodWordStem.of) else { return nil }
        let kept = Array(words.dropLast())
        guard var found = worded(kept.joined(separator: " ")) else { return nil }
        let isUnknown = kept.allSatisfy { !index.knows($0) } && (RecipeFoodWords.classWords.contains(last) || last == "biscuit" || last == "flour")
        guard FoodWordStem.stems(in: found.item.name).contains(last) || isUnknown else { return nil }
        found.words = kept
        return found
    }

    /// The product of a name no row says, written with its class behind it, when nothing else names it ("egusi seeds" is milled
    /// egusi). Never a shape or a describing word ("sheet cake").
    private func productBesideItsClass(_ words: [String]) -> RecipeFoodMatch? {
        guard words.count > 1, let last = words.last.map(FoodWordStem.of), RecipeFoodWords.classWords.contains(last) else { return nil }
        let kept = Array(words.dropLast())
        guard kept.allSatisfy({ !index.knows($0) && !RecipeFoodWords.shapes.contains(FoodWordStem.of($0)) && !RecipeFoodWords.descriptors.contains($0) }),
              var found = packaged(kept, inAnyAisle: true) else { return nil }
        found.words = kept
        return found
    }

    /// How a food is kept, which a product's name leaves out. FROZEN ENGLISH MATCHING INPUTS.
    static let keptWords: Set<String> = ["refrigerated", "frozen", "chilled"]

    /// The product of a name a word of which no row says, without how it is kept: "refrigerated crescent rolls" are the
    /// crescent rolls, never refrigerated rolls of another kind.
    func productOfItsName(_ words: [String]) -> RecipeFoodMatch? {
        let unknown = words.filter { !index.knows($0) && !RecipeFoodSpelling.ownWords.contains($0) }
        let plain = words.filter { !RecipeFoodWords.descriptors.contains($0) && !Self.keptWords.contains($0) }
        guard !unknown.isEmpty, plain.count < words.count, plain.count > unknown.count, unknown.allSatisfy(plain.contains),
              var found = packaged(plain, inAnyAisle: true) else { return nil }
        found.words = plain
        return found
    }

    /// A cut of meat no row names, as the meat ("veal cutlets"), never its ground meat.
    func cutOfItsAnimal(_ words: [String]) -> RecipeFoodMatch? {
        guard words.count == 2, let last = words.last.map(FoodWordStem.of), Self.namelessCuts.contains(last), RecipeFoodWords.animals.contains(words[0]),
              var found = asWritten([words[0]]), !FoodWordStem.stems(in: found.item.name).contains("ground") else { return nil }
        found.words = [words[0]]
        return found
    }

    /// Cuts a line counts a meat's or fish's product by. FROZEN ENGLISH MATCHING INPUTS.
    static let countedCuts: Set<String> = ["fillet", "filet"]

    /// Cuts no row names by themselves. FROZEN ENGLISH MATCHING INPUTS.
    static let namelessCuts: Set<String> = ["cutlet", "escalope", "scallopini", "scaloppine"]

    /// A protein powder without its flavour, which no row says with the rest.
    func flavourless(_ words: [String]) -> RecipeFoodMatch? {
        guard words.count > 2, words.suffix(2) == ["protein", "powder"] else { return nil }
        let kept = words.filter { !RecipeFoodWords.powderFlavours.contains($0) }
        guard kept.count < words.count, var found = asWritten(kept) ?? packaged(kept, inAnyAisle: true) else { return nil }
        found.words = kept
        return found
    }

    /// The product of a plant's milk by the one word labels write it as, where a line says it is unsweetened: "unsweetened
    /// cashewmilk".
    func plantMilk(_ words: [String]) -> RecipeFoodMatch? {
        guard words.contains("unsweetened"), words.last == "milk", words.count > 2, let plant = words.dropLast().last, RecipeRowRefusals.plants.contains(plant),
              var found = packaged(Array(words.dropLast(2)) + [plant + "milk"], inAnyAisle: false) else { return nil }
        found.words = words
        return found
    }

    /// A food that is surely in the catalog without the words for its colour, taste, age or make that stand before it, however
    /// many: "sweet brown miso paste" is miso. Never when a row or a product says they make another food ("sweet cream").
    func undescribed(_ words: [String]) -> RecipeFoodMatch? {
        let known = RecipeFoodWords.styleWords.union(RecipeFoodWords.besideTheFood)
        guard words.contains(where: RecipeFoodWords.styleWords.contains) else { return nil }
        let droppable = known.union(words.filter { !index.knows($0) })
        for kept in Self.shortenings(of: words, dropping: droppable, knows: index.knows) {
            // "Fanta orange" is no orange: the food is none of the describing words.
            guard let head = kept.last, !known.contains(head) else { continue }
            let dropped = words.filter { !kept.contains($0) }, isCut = kept.contains { RecipeFoodWords.shapes.contains(FoodWordStem.of($0)) }
            guard var found = worded(kept.joined(separator: " ")) ?? plainPick(kept) ?? (isCut ? withoutShape(kept) : reference(kept, byMaker: false)),
                  !found.isAdjusted, found.statePenalty == 0, found.isSure || kept.allSatisfy({ !known.contains($0) }) || Self.isPlainly(head, of: found.item, words: kept),
                  !contradicts(found.item, dropped: dropped), !makeAnotherFood(dropped, of: kept, than: found.item) else { continue }
            found.words = kept
            return found
        }
        return nil
    }

    /// `found`, or the plain food where it is another that only ends in the line's word, and the words beside that one say how it
    /// tastes or feels: "smooth butter" is no peanut butter.
    func plainer(_ found: RecipeFoodMatch, _ words: [String]) -> RecipeFoodMatch {
        guard found.kind == .reference, words.contains(where: RecipeFoodWords.styleWords.contains),
              Self.isOfAnotherFood(found.item.name, than: words), let other = undescribed(words) else { return found }
        return marked(other)
    }

    /// Whether a row is a food of two words, the last of which is the line's and the first of which the line does not say:
    /// "Peanut butter, smooth" for butter.
    private static func isOfAnotherFood(_ name: String, than words: [String]) -> Bool {
        let opening = FoodWordStem.words(in: name.split(separator: ",").first.map(String.init) ?? "").map(FoodWordStem.of)
        let said = words.map(FoodWordStem.of)
        guard opening.count > 1, let first = opening.first, let last = opening.last, last == said.last else { return false }
        return !RecipeFoodWords.descriptors.contains(first) && !said.contains(first)
    }

    /// Whether a row opens with the food's own word and says little more than the line does: "Lentils, pink or red, raw" for red
    /// lentils, never "Almond butter, creamy" for creamy butter.
    private static func isPlainly(_ head: String, of item: FoodItem, words: [String]) -> Bool {
        let name = FoodWordStem.words(in: item.name.split(separator: "(").first.map(String.init) ?? "")
        return name.first.map(FoodWordStem.of) == FoodWordStem.of(head) && name.count <= words.count + mostBeside
    }

    /// Most words a row's name may say beside the line's.
    static let mostBeside = 3

    /// Whether words left out make another food of one: a reference row or the owner's words say one with it, or a product of
    /// the whole words is nothing like it in nutrition ("sweet tea") or cannot be held against it.
    private func makeAnotherFood(_ dropped: [String], of kept: [String], than item: FoodItem) -> Bool {
        let food = kept.filter { !RecipeFoodWords.descriptors.contains($0) }.map(FoodWordStem.of)
        let isNamed = dropped.contains { word in
            if RecipeFoodWording.entry(for: ([word] + kept).joined(separator: " ")) != nil { return true }
            return !RecipeFoodWords.descriptors.contains(word) && index.rows(sayingAll: [FoodWordStem.of(word)] + food).contains { $0.reference.id != item.id && !Self.isOfAnotherFood($0.reference.name, than: kept) }
        }
        if isNamed { return true }
        guard let product = packaged(dropped.filter { !RecipeFoodWords.descriptors.contains($0) } + kept, inAnyAisle: true)?.item else { return false }
        // One that cannot be held against the food is a food of its own ("sweet chili sauce").
        guard let one = RecipeReferenceRanking.kilocalories(per100: product), let other = RecipeReferenceRanking.kilocalories(per100: item) else { return true }
        return abs(one - other) > max(Self.alikeEnergy * max(one, other), Self.leastEnergy)
    }

    /// How far a product's energy may be from a food's and be of the same food, as a share of the larger and in kilocalories
    /// per 100 g.
    static let alikeEnergy = 0.35
    static let leastEnergy = 25.0

    /// The chocolate of its colour for what it is sold as: "white chocolate chips", "dark chocolate baking bar". A bar or a chunk of
    /// no colour is any chocolate, to check.
    func chocolate(_ words: [String]) -> RecipeFoodMatch? {
        guard let at = words.lastIndex(of: "chocolate") else { return nil }
        let joined = words[..<at].joined(separator: " ").replacingOccurrences(of: "semi sweet", with: "semisweet")
        let said = joined.split(separator: " ").map(String.init), kinds = RecipeFoodWords.chocolateColours.union(RecipeFoodWords.chocolateKinds)
        // "Semisweet baking chocolate", "German sweet chocolate": the form and the origin stand before it too.
        let before = said.filter { !Self.isChocolateOrigin($0) && !RecipeFoodWords.chocolateForms.contains($0) }
        let forms = (words[(at + 1)...].map { $0 } + said.filter(RecipeFoodWords.chocolateForms.contains)).map(FoodWordStem.of)
        let isColoured = before.contains(where: kinds.contains)
        guard !forms.isEmpty || (isColoured && before.count < said.count) else { return nil }
        guard forms.allSatisfy((isColoured ? RecipeFoodWords.chocolateForms : RecipeFoodWords.chocolatePieces).contains),
              forms.isEmpty || forms.contains(where: { $0 != "baking" && $0 != "melting" }) || at + 1 == words.count, !forms.contains("wafer") || forms.contains("baking") || forms.contains("melting"),
              before.allSatisfy({ kinds.contains($0) || RecipeFoodWords.descriptors.contains($0) || Double($0) != nil }),
              // A form said only before it is the reference row's or nothing ("bittersweet baking chocolate").
              var found = asWritten(before + ["chocolate"]) ?? (isColoured && at + 1 < words.count ? packaged(before + ["chocolate"], inAnyAisle: true) : nil) else { return nil }
        found.words = before + ["chocolate"]
        return isColoured && !said.contains(where: Self.isChocolateOrigin) ? found : marked(found)
    }

    /// Names a chocolate is sold by that are no kind of it: German's sweet chocolate is its maker's. FROZEN ENGLISH MATCHING INPUTS.
    static let chocolateNames: Set<String> = ["german", "germans"]

    /// Whether a word before chocolate says where it or its maker is from, and nothing of the chocolate.
    private static func isChocolateOrigin(_ word: String) -> Bool { RecipeFoodWords.origins.contains(word) || chocolateNames.contains(word) }

    /// Foods a powder is the dried kind of: never a grain ("rice powder" is no dry rice). FROZEN ENGLISH MATCHING INPUTS.
    static let powders: Set<String> = ["milk", "buttermilk", "egg", "white", "yolk", "cream", "whey", "coconut", "goat"]

    /// The dried food a powder is: "nonfat milk powder" is dry nonfat milk, by the owner's dry milk where its name says the
    /// other words. Never a whole class of foods ("cheese powder").
    func powdered(_ words: [String]) -> RecipeFoodMatch? {
        guard words.contains("powder"), words.count > 1 else { return nil }
        let named = words.filter { $0 != "powder" && $0 != "dry" && $0 != "dried" }.map { RecipeFoodWords.leanMilk.contains($0) ? "nonfat" : $0 }
        guard let head = named.last, Self.powders.contains(FoodWordStem.of(head)) else { return nil }
        for base in [named] + Self.wholeMilkWords(named).suffix(1) {
            for said in ["dry", "dried"] {
                guard var found = worded(said + " " + head).flatMap({ Self.says(base, $0.item) ? $0 : nil }) ?? asWritten([said] + base),
                      RecipeRowState(name: found.item.name, category: found.item.category).isDried, Self.says(base, found.item) else { continue }
                found.words = [said] + base
                return found
            }
        }
        return nil
    }

    private static func says(_ words: [String], _ item: FoodItem) -> Bool {
        FoodWordStem.stems(in: item.name).isSuperset(of: words.map(FoodWordStem.of))
    }

    /// Whether words left out are the colour of a chocolate, which a row of chocolate that does not say it is not.
    static func dropsAChocolate(_ dropped: [String], item: FoodItem) -> Bool {
        let colours = dropped.filter(RecipeFoodWords.chocolateColours.contains)
        guard !colours.isEmpty else { return false }
        let said = FoodWordStem.stems(in: item.name)
        return said.contains("chocolate") && !said.isSuperset(of: colours)
    }

    /// Whether a word left out says one of the food is of another size: "baby potatoes", "Thai eggplants".
    static func isAnotherSize(_ words: [String], kept: [String]) -> Bool {
        let others = kept.reduce(into: Set<String>()) { $0.formUnion(RecipeFoodWords.otherSized[FoodWordStem.of($1)] ?? []) }
        return words.contains { !kept.contains($0) && (RecipeFoodWords.sizeChanging.contains($0) || others.contains($0)) }
    }

    /// Whether a product says another colour than one left out ("Red Curry Paste" is no green curry paste).
    private func saysAnotherColour(_ item: FoodItem, dropped: [String]) -> Bool {
        let colours = RecipeFoodWords.colours.subtracting(["hot"]), said = colours.intersection(FoodWordStem.words(in: item.name))
        return dropped.contains(where: colours.contains) && !said.isEmpty && said.isDisjoint(with: dropped)
    }

    /// Whether a colour left out makes another food: reference rows say it of the food ("white cake mix"), or a
    /// sauce is named by it ("white barbecue sauce").
    private func dropsItsColour(_ words: [String], kept: [String]) -> Bool {
        guard let last = kept.last.map(FoodWordStem.of) else { return false }
        let food = kept.filter { !RecipeFoodWords.descriptors.contains($0) && !RecipeFoodWords.shapes.contains(FoodWordStem.of($0)) }.map(FoodWordStem.of)
        return words.contains { word in
            guard !kept.contains(word), RecipeFoodWords.colours.contains(word) else { return false }
            if words.contains("chocolate") { return true }
            return RecipeFoodWords.colouredClasses.contains(last) || !index.rows(sayingAll: [FoodWordStem.of(word)] + food).isEmpty
        }
    }

    /// The row of a food's leaner kind for a label's word for it: "light mozzarella" is part skim, "lite cheddar" reduced
    /// fat, "fat free ricotta" nonfat.
    func leaner(_ words: [String]) -> RecipeFoodMatch? {
        let named = words.filter { !RecipeFoodWords.leanLabels.contains($0) && !["fat", "free", "0"].contains($0) && !RecipeFoodWords.descriptors.contains($0) }
        // By the name of the row the owner's word is ("mayo" is "Mayonnaise, regular").
        let pick = RecipeFoodWording.entry(for: named.joined(separator: " ")).flatMap { entry -> FoodItem? in
            guard case .row(let id) = entry.target else { return nil }
            return catalog.item(id: id)
        }
        let own = pick.map { RecipeFoodMatcher.contentWords(String($0.name.prefix { $0 != "," })) } ?? []
        let isFree = (words.contains("fat") && words.contains("free")) || words.contains("0")
        guard !named.isEmpty, isFree || words.contains(where: RecipeFoodWords.leanLabels.contains) else { return nil }
        for base in named.count == 1 && !own.isEmpty && own != named ? [named, own] : [named] {
            for kind in isFree ? RecipeFoodWords.freeKinds : RecipeFoodWords.leanKinds {
                guard var found = reference(kind + base, byMaker: false) else { continue }
                found.words = kind + base
                return found
            }
        }
        return nil
    }

    /// The owner's pasta for "rigatoni noodles", whose last word only says it is pasta.
    private func pastaByItsShape(_ words: [String]) -> RecipeFoodMatch? {
        guard words.count > 1, let last = words.last.map(FoodWordStem.of), last == "noodle" || last == "pasta",
              var found = worded(words.dropLast().joined(separator: " ")), found.item.category.localizedCaseInsensitiveContains("pasta") else { return nil }
        found.words = Array(words.dropLast())
        return found
    }

    /// The row of the words with one that says how the food was prepared put in full: "powder sugar" is powdered sugar.
    func asPrepared(_ words: [String]) -> RecipeFoodMatch? {
        for position in words.indices.dropLast() {
            let word = words[position]
            guard let full = [word + "ed", word + "d"].first(where: {
                RecipeFoodState(rawValue: $0) == nil
                    && (RecipeFoodWords.descriptors.contains($0) || RecipeFoodWords.spiceForms.contains($0) || index.documentCount(of: $0) > 0)
            }) else { continue }
            let said = Array(words[..<position]) + [full] + Array(words[(position + 1)...])
            guard var found = asWritten(said) else { continue }
            found.words = said
            return found
        }
        return nil
    }

    /// A stock cube, powder or pot: the dry bouillon of its kind, else the owner's row for a stock cube; never
    /// the broth it makes.
    func dryBroth(_ name: String) -> RecipeFoodMatch? {
        let words = RecipeFoodMatcher.contentWords(name)
        let stems = words.map(FoodWordStem.of)
        guard stems.contains(where: RecipeFoodWords.broths.contains),
              request.isDryBroth || stems.contains(where: RecipeFoodWords.dryBroths.contains) else { return nil }
        if let exact = worded(name) ?? worded(name + " cube"), RecipeRowState(name: exact.item.name, category: exact.item.category).isDried {
            return exact
        }
        let kind = words.filter { !RecipeFoodWords.broths.contains(FoodWordStem.of($0)) && !RecipeFoodWords.dryBroths.contains(FoodWordStem.of($0)) }
        if let found = reference(kind + ["bouillon"]), RecipeRowState(name: found.item.name, category: found.item.category).isDried {
            return marked(found)
        }
        return worded("stock cube").map(marked)
    }

    /// `words` with what is left when nothing else names a food.
    func relaxed(_ words: [String]) -> RecipeFoodMatch? {
        if let found = withoutTail(words) ?? byBrand(words) ?? meat(words) ?? cutOfItsAnimal(words) { return marked(found) }
        let plain = words.filter { !RecipeFoodWords.descriptors.contains($0) }
        if !plain.isEmpty, plain.count < words.count, let found = packaged(plain, inAnyAisle: plain.count > 1) { return marked(found) }
        if let found = flavourless(words) { return marked(found) }
        for kept in Self.shortenings(of: words, dropping: RecipeFoodWords.besideTheFood.union(RecipeFoodWords.shellWords), knows: index.knows) {
            // "Brown sauce" is no sauce of any kind.
            if kept.count == 1, RecipeFoodWords.classWords.contains(FoodWordStem.of(kept[0])) { continue }
            if dropsItsColour(words, kept: kept) { continue }
            guard var found = asWritten(kept) ?? packaged(kept, inAnyAisle: false), !saysAnotherColour(found.item, dropped: words.filter { !kept.contains($0) }), found.statePenalty < RecipeRowState.conflict,
                  !contradicts(found.item, dropped: words.filter { !kept.contains($0) }) else { continue }
            found.isAnotherSize = found.isAnotherSize || Self.isAnotherSize(words, kept: kept)
            found.words = kept
            return marked(found)
        }
        let spelled = words.map { RecipeFoodSpelling.variants[$0] ?? $0 }
        if spelled != words, var found = asWritten(spelled) {
            found.words = spelled
            return marked(found)
        }
        let rare = RecipeFoodSpelling.corrections(of: words, in: index, catalog: catalog, includingKnown: true)
        return (firstMatch(of: rare) { asWritten($0) ?? withoutShape($0) } ?? productBesideItsClass(words)).map(marked)
    }

    /// The food without what it is kept in or comes with: "chipotle peppers in adobo", "kidney beans in chilli sauce".
    private func withoutTail(_ words: [String]) -> RecipeFoodMatch? {
        let tokens = FoodWordStem.words(in: request.name)
        guard let tail = tokens.firstIndex(where: { RecipeFoodWords.tailOpeners.contains($0) }), tail > 0 else { return nil }
        let kept = RecipeFoodMatcher.contentWords(tokens[..<tail].joined(separator: " "))
        guard !kept.isEmpty, kept.count < words.count else { return nil }
        return asWritten(kept) ?? packaged(kept, inAnyAisle: false)
    }

    /// A meat or fish sold by weight whose product also says its part or how it is kept ("Turkey Breast Cutlets", "King Crab
    /// Legs").
    private func meat(_ words: [String]) -> RecipeFoodMatch? {
        // "1 smoked mackerel fillet" counts the product's own fillets, by the cut's name.
        let cut = request.lineWords.map(FoodWordStem.of).first(where: Self.countedCuts.contains)
        guard request.isWeighed || cut != nil else { return nil }
        let named = request.isWeighed ? words : words + [cut].compactMap { $0 }.filter { !words.map(FoodWordStem.of).contains($0) }
        return RecipePackagedRanking(words: named, request: request, catalog: catalog, index: index, asMeat: true).best(inAnyAisle: false)
    }

    /// A packaged product named by the words that are food, whose maker's field says the others ("Rao's marinara").
    private func byBrand(_ words: [String]) -> RecipeFoodMatch? {
        let brand = words.filter { !index.knows($0) }
        let food = words.filter(index.knows)
        guard !brand.isEmpty, !food.isEmpty else { return nil }
        return RecipePackagedRanking(
            words: food, request: request, catalog: catalog, index: index, brand: Set(brand.map(FoodWordStem.of))).best(inAnyAisle: true)
    }
}
