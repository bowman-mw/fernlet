// RecipePackagedRanking.swift
// AIProviders
//
// The packaged product a recipe line's words name, when no reference row is the food (2026-12-02): one
// whose name says nothing but those words, how it is cut or its brand. Among many makers' labels of one
// food the most ordinary is taken, so one odd or misprinted label does not answer for all of them.

import Foundation
import FernletDomainModel
import FoodCatalog

/// The packaged products some words name.
nonisolated struct RecipePackagedRanking {
    /// The food's words.
    let words: [String]
    /// What the line says of the food.
    let request: RecipeFoodRequest
    /// The catalog searched.
    let catalog: FoodCatalog
    /// Its reference names.
    let index: FoodReferenceIndex
    /// Words its maker's field or its name must say besides.
    var brand: Set<String> = []
    /// A meat's or fish's product may add ``meatWords``.
    var asMeat = false

    /// Words a product's name may add and still be the plain product. FROZEN ENGLISH MATCHING INPUTS.
    static let variantWords: Set<String> = [
        "plain", "original", "classic", "regular", "natural", "organic", "raw", "fresh", "premium", "pure", "all", "traditional",
        "whole", "sliced", "chopped", "diced", "shredded", "grated", "crumbled", "ground", "the", "and", "of", "in", "with", "de", "plant", "based", "patty", "grass", "fed", "cut", "style", "everyday"
    ]
    /// Aisles whose products are named by their flavour, normalized. FROZEN, compared exactly.
    static let flavourAisles: Set<String> = [
        "alcohol", "baby infant foods beverages", "biscuits cookies", "cake cookie cupcake mixes", "cakes cupcakes snack cakes", "candy",
        "chewing gum mints", "chips pretzels snacks", "chocolate", "confectionery products", "cookies biscuits", "crackers biscotti",
        "energy protein muscle recovery drinks", "fruit vegetable juice nectars fruit drinks", "gelatin gels pectins desserts",
        "ice cream frozen yogurt", "iced bottle tea", "jam jelly fruit spreads", "liquid water enhancer",
        "non alcoholic beverages ready to drink", "other drinks", "other frozen desserts", "other snacks", "plant based water",
        "popcorn peanuts seeds related snacks", "powdered drinks", "puddings custards", "snack energy granola bars", "snacks", "soda",
        "sport drinks", "sweet bakery products", "water", "wholesome snacks", "yogurt", "dips salsa", "entrees sides small meals",
        "frozen dinners entrees", "other deli", "pizza", "prepared subs sandwiches", "butter spread"
    ]
    /// Words an aisle's products add to a food's name without naming another: a "Gouda Cheese" is gouda.
    /// FROZEN, the aisle compared exactly.
    static let aisleWords: [String: Set<String>] = [
        "Cheese": ["cheese"], "Pasta by Shape & Type": ["pasta"], "All Noodles": ["noodle"], "Herbs & Spices": ["spice", "seasoning"], "Rice": ["rice"],
        "Oriental, Mexican & Ethnic Sauces": ["sauce", "paste"], "Other Cooking Sauces": ["sauce", "paste"],
        "Ketchup, Mustard, BBQ & Cheese Sauce": ["sauce"], "Seasoning Mixes, Salts, Marinades & Tenderizers": ["seasoning"]
    ]
    /// Aisles of meat and fish. FROZEN, compared exactly.
    static let meatAisles: Set<String> = [
        "Frozen Fish & Seafood", "Fish & Seafood", "Frozen Poultry, Chicken & Turkey", "Poultry, Chicken & Turkey", "Sausages, Hotdogs & Brats", "Pepperoni, Salami & Cold Cuts",
        "Meat/Poultry/Other Animals  Unprepared/Unprocessed", "Meat/Poultry/Other Animals  Prepared/Processed", "Other Meats", "Bacon, Sausages & Ribs", "Canned Seafood", "Fish  Unprepared/Unprocessed", "Shellfish Unprepared/Unprocessed", "Meat/Poultry/Other Animals - Prepared/Processed",
        "Frozen Bacon, Sausages & Ribs", "Canned Meat"
    ]
    /// Words a product of those aisles adds to the meat or fish it is. FROZEN ENGLISH MATCHING INPUTS.
    static let meatWords: Set<String> = [
        "breast", "king", "snow", "cooked", "salt", "added", "boneless", "skinless", "brand", "portuguese", "fillet", "filet", "uncured", "smoked", "hot", "sweet", "mild", "frozen",
        "wild", "caught", "dry", "cured", "cluster", "tender", "young"
    ]
    /// Words that say what a sausage or cold cut is, beside its own name only ("Linguica Sausage", no "Smoked Pork Sausage" for
    /// smoked pork). FROZEN ENGLISH MATCHING INPUTS.
    static let sausageWords: Set<String> = ["sausage", "salami", "ham", "pork"]
    /// Most of them.
    static let maximumMeatWords = 3
    /// Most words of a name no reference row knows (a maker's, a line's) it may add.
    static let maximumUnknownWords = 2
    /// From how many reference names on, a maker's word is a food's ("Honey" of "Honey, Chipotle Pepper").
    static let foodWordCount = 12
    /// How many words longer than the shortest a name may be and still be compared.
    static let nameSlack = 1
    /// Most of a label's grams may be macros: a label over this is misprinted.
    static let maximumMacroShare = 1.1

    /// The product, or nil. `inAnyAisle` false leaves ``flavourAisles`` out, and takes only a name that
    /// adds nothing; true also takes one with a maker's own word before the food ("Kikkoman, Kotteri Mirin").
    func best(inAnyAisle: Bool) -> RecipeFoodMatch? {
        let query = words.joined(separator: " ")
        guard query.count >= FoodItemSearch.minimumQueryLength else { return nil }
        let stems = Set(words.map(FoodWordStem.of))
        let found = catalog.packagedFoods(
            for: query, maxNameCharacters: query.count * 2 + 24, limit: RecipeFoodMatcher.maximumPackaged)
            .filter { isPlainProduct($0, stems: stems, withMakerWords: inAnyAisle) && Self.isSound($0) && !RecipeRowRefusals.refuses($0, request: request) }
            .filter { !Self.flavourAisles.contains(FoodItemSearch.normalized($0.category)) || (inAnyAisle && isNamedByItsAisle($0)) }
        guard let item = mostOrdinary(of: found) else { return nil }
        return RecipeFoodMatch(item: item, kind: .packaged, isPlain: false)
    }

    /// Whether a flavour aisle's product is the food and not a sweet or drink named by it: the aisle names
    /// the food ("Dark Chocolate Bars" in "Chocolate"), or a word is none a reference row says ("Oreos") or only rows
    /// of the aisle's own kind do ("Tzatziki").
    private func isNamedByItsAisle(_ item: FoodItem) -> Bool {
        let aisle = FoodWordStem.stems(in: item.category)
        return !words.allSatisfy(index.knows) || (words.count > 1 && words.contains { aisle.contains(FoodWordStem.of($0)) }) || isOnlyOfKind(aisle)
    }

    /// Whether every reference row that says the words is filed with a word of `aisle`.
    private func isOnlyOfKind(_ aisle: Set<String>) -> Bool {
        let rows = index.rows(sayingAll: words.map(FoodWordStem.of)).prefix(RecipeFoodMatcher.maximumRanked)
        return !rows.isEmpty && rows.allSatisfy { !FoodWordStem.stems(in: $0.reference.category).isDisjoint(with: aisle) }
    }

    /// Whether a product's name says every word and adds only variant words, its aisle's word and its
    /// brand, or words no reference row knows before the food ("Kikkoman, Kotteri Mirin").
    private func isPlainProduct(_ item: FoodItem, stems: Set<String>, withMakerWords: Bool) -> Bool {
        let name = FoodWordStem.words(in: item.name).map(FoodWordStem.of)
        guard stems.isSubset(of: name), let head = words.last.map(FoodWordStem.of), let food = name.firstIndex(of: head) else { return false }
        let brand = FoodWordStem.stems(in: item.brandSource ?? "")
        guard self.brand.isSubset(of: brand.union(name)) else { return false }
        // "Burrata Cheese" is burrata; "Pistachio Cheese" is no pistachio, a word the reference rows know.
        let aisle = index.knows(head) ? (item.category == "Cheese" && isACheese(head) ? Self.cheeseForms : []) : Self.aisleWords[item.category] ?? []
        let extra = name.indices.filter {
            let word = name[$0]
            return !stems.contains(word) && !self.brand.contains(word) && !Self.variantWords.contains(word) && !RecipeFoodWords.origins.contains(word)
                && !(brand.contains(word) && index.documentCount(of: word) < Self.foodWordCount) && !aisle.contains(word)
                && !(request.saysTail && word == "sauce") && word.count > 1 && !isOfTheAnimal(word)
                && !(word == "frozen" && Self.frozenAisles.contains(item.category))
        }
        // "Spanish Style Rice" is no plain rice; "Spanish Style Chorizo" is Spanish chorizo.
        if name.contains("style"), name.contains(where: { RecipeFoodWords.origins.contains($0) && !stems.contains($0) }) { return false }
        if extra.isEmpty { return true }
        if asMeat {
            let allowed = stems.isDisjoint(with: RecipeFoodWords.animals) ? Self.meatWords.union(Self.sausageWords) : Self.meatWords
            return Self.meatAisles.contains(item.category) && extra.count <= Self.maximumMeatWords && extra.allSatisfy { allowed.contains(name[$0]) }
        }
        return withMakerWords && Set(extra.map { name[$0] }).count <= Self.maximumUnknownWords && !words.allSatisfy(index.knows)
            && extra.allSatisfy { $0 < food && !index.knows(name[$0]) }
            && !Self.flavourAisles.contains(FoodItemSearch.normalized(item.category))
    }

    /// What a cheese's product adds to its name. FROZEN ENGLISH MATCHING INPUTS.
    static let cheeseForms: Set<String> = ["cheese", "crumble", "crumbled", "shredded", "block", "chunk"]
    /// Aisles of plain food sold frozen. FROZEN, compared exactly.
    static let frozenAisles: Set<String> = ["Frozen Vegetables", "Frozen Fruit & Fruit Juice Concentrates", "Frozen Fish & Seafood"]
    /// Words that are a cheese and another food.
    static let otherThanCheese: Set<String> = ["cream", "goat", "blue", "cottage", "american", "swiss"]

    /// Whether a word names a cheese: USDA files one by it.
    private func isACheese(_ head: String) -> Bool {
        !Self.otherThanCheese.contains(head) && index.rows(sayingAll: ["cheese", head]).contains { $0.words.first == "cheese" && $0.words.dropFirst().first.map(FoodWordStem.of) == head }
    }

    /// Whether a word only says the animal the line means ("Angus Beef London Broil"), or "100%".
    private func isOfTheAnimal(_ word: String) -> Bool {
        if word.allSatisfy(\.isNumber) { return request.animal != nil }
        return request.animal == word || (request.animal == "beef" && word == "angus")
    }

    /// Aisles of food made of flour, grain or sugar. FROZEN, the catalog's own words, compared exactly.
    static let starchAisles: Set<String> = [
        "Cookies & Biscuits", "Biscuits/Cookies", "Breads & Buns", "Cereal", "Crackers & Biscotti", "Pasta by Shape & Type", "All Noodles", "Rice", "Flours & Corn Meal", "Other Grains & Seeds",
        "Cakes, Cupcakes, Snack Cakes", "Cake, Cookie & Cupcake Mixes", "Crusts & Dough", "Processed Cereal Products", "Dough Based Products / Meals", "Frozen Bread & Dough"
    ]

    /// Whether a label's numbers are possible: no more grams of nutrients than the serving weighs, a serving stated in a unit
    /// the converter reads, and carbohydrate in what is made of flour ("Ritz Crackers Original" states none).
    static func isSound(_ item: FoodItem) -> Bool {
        guard let unit = RecipeUnit.normalized(item.servingUnit) else { return false }
        if starchAisles.contains(item.category), item.exactMacros.carbs == 0, item.exactMacros.protein + item.exactMacros.fat > 0 { return false }
        guard let grams = unit.baseAmount(for: item.servingSize), unit.dimension == .mass || unit.dimension == .volume else { return true }
        let macros = item.exactMacros
        return macros.protein + macros.carbs + macros.fat <= grams * maximumMacroShare + 1
    }

    /// Among one food's labels: those that weigh the line, in the aisle most of them share, the one of
    /// middle energy. A name that says least leads.
    private func mostOrdinary(of items: [FoodItem]) -> FoodItem? {
        guard !items.isEmpty else { return nil }
        let weighed = items.map { (item: $0, weight: request.weighs($0, nil)) }
        let best = weighed.map(\.weight).max() ?? .unweighed
        let alike = weighed.filter { $0.weight == best }.map(\.item)
        let shortest = alike.map { FoodItemSearch.normalized($0.name).split(separator: " ").count }.min() ?? 0
        let usable = alike.filter { FoodItemSearch.normalized($0.name).split(separator: " ").count <= shortest + Self.nameSlack }
        let aisles = Dictionary(grouping: usable, by: \.category)
        guard let shared = aisles.max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) })?.value else { return nil }
        let ordered = shared.map { (item: $0, energy: Self.energyPerUnit($0)) }
            .sorted { $0.energy != $1.energy ? $0.energy < $1.energy : $0.item.id.uuidString < $1.item.id.uuidString }
        return ordered[ordered.count / 2].item
    }

    /// Kilocalories per gram or millilitre of a label's serving.
    private static func energyPerUnit(_ item: FoodItem) -> Double {
        let macros = item.exactMacros
        let amount = RecipeUnit.normalized(item.servingUnit)?.baseAmount(for: item.servingSize) ?? 100
        return (macros.protein * 4 + macros.carbs * 4 + macros.fat * 9) / max(amount, 0.01)
    }
}
