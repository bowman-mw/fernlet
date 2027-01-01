// RecipeRowRefusals.swift
// AIProviders
//
// Rows a recipe line's own words rule out, whatever their name (2026-12-03): a dry polenta for "cooked polenta", a can of
// beans for "dried borlotti", a full-fat feta for "fat free feta", a dairy yogurt for "coconut yogurt". A row's numbers say
// what its name leaves out. Import only; such a line finds another row or none.
//
// FROZEN ENGLISH MATCHING INPUTS, compared folded and pinned by `LocalizationBoundaryTests`.

import Foundation
import FernletDomainModel

/// Rows that contradict what a line says of its food.
nonisolated enum RecipeRowRefusals {
    /// Kilocalories in 100 g from which a grain, pasta or pulse is dry.
    static let dryEnergy = 210.0
    /// Kilocalories in 100 g up to which a pulse is cooked or canned, and a fish or fruit fresh.
    static let wetPulseEnergy = 200.0
    static let wetEnergy = 150.0
    /// Most grams of fat in 100 g of a food without fat.
    static let mostFreeFat = 4.0
    /// Last words of foods that are dry or cooked, beside ``RecipeLineRereading/grains``.
    static let starches: Set<String> = [
        "polenta", "cornmeal", "grit", "semolina", "oat", "oatmeal", "udon", "soba", "somen", "ramen", "lentil", "bean", "chickpea", "pea", "dal"
    ]
    /// Pulses among them, and the least kilocalories in 100 g of cooked ones: a soup of them has fewer.
    static let pulses: Set<String> = ["lentil", "bean", "chickpea", "dal"]
    static let thinPulseEnergy = 60.0
    /// Category words of them, normalized.
    static let starchCategories = ["cereal grains", "pasta by shape", "noodles", "pasta dinners", "flours corn meal"]
    /// Plants a milk, yogurt, cheese or cream is made of.
    static let plants: Set<String> = ["coconut", "almond", "soy", "soya", "oat", "cashew", "hemp", "macadamia", "hazelnut", "pistachio", "walnut", "flax"]
    /// What is made of them.
    static let dairy: Set<String> = ["milk", "yogurt", "yoghurt", "cheese", "cream", "creamer", "kefir"]
    /// What a line says of fruit that is not dried.
    static let freshSigns: Set<String> = ["pitted", "fresh", "frozen", "thawed", "peeled", "stemmed", "hulled"]
    /// Fruit only ever eaten dried, by the last word of its name.
    static let driedByName: Set<String> = ["prune", "raisin", "sultana"]
    /// Fruit whose name is of the dried one.
    static let driedFruit: Set<String> = ["prune", "raisin", "sultana", "currant", "date", "fig"]
    /// Plants of the sea, which are sold dried and filed raw.
    static let seaweeds: Set<String> = ["seaweed", "nori", "kombu", "wakame", "kelp", "laver", "dulse", "agar", "hijiki", "arame"]
    /// Aisles of cans, normalized.
    static let cannedAisles = ["canned vegetables", "canned fruit", "canned bottled beans", "canned seafood", "canned meat"]
    /// What a line says of food that comes from no can.
    static let rawSigns: Set<String> = ["peeled", "unpeeled", "fresh", "raw", "frozen", "scrubbed"]

    /// Whether `item` is another food, or the food in another state, than the line of `request` says.
    static func refuses(_ item: FoodItem, request: RecipeFoodRequest) -> Bool {
        let words = Set(FoodItemSearch.normalized(request.name).split(separator: " ").map(String.init))
        let state = RecipeRowState(name: item.name, category: item.category)
        return isRegionalInAnotherState(item, state: state, request: request) || isCoatedDish(item, request: request)
            || isDryForCooked(item, request: request) || isWetForDried(item, state: state, request: request) || isDriedForFresh(item, state: state, request: request) || isFat(item, words: words)
            || isDairyForAPlant(item, words: words) || isCannedForRaw(item, request: request) || isSugared(item, words: words) || isIncomplete(item)
    }

    /// A row's kilocalories in 100 g.
    private static func energy(of item: FoodItem) -> Double? {
        RecipeReferenceRanking.macros(per100: item)?.calories
    }

    /// A dish Fernlet worked out for a line whose food is dried or raw: "100 g dried crayfish" is no plate of spicy crayfish,
    /// "dried bok choy" no stir-fry. Every such dish is ready to eat, whatever its category says. One whose own
    /// name, before its brackets, says the state stays ("Hot dry noodles, Wuhan"). A food of Taiwan's table has a state of its own: fresh tofu skin or duck blood is no
    /// dried one, dried hawthorn no raw one.
    private static func isRegionalInAnotherState(_ item: FoodItem, state: RecipeRowState, request: RecipeFoodRequest) -> Bool {
        // "Dry-fried" is how it is cooked.
        let saysDry = request.states.contains(.dry) && !request.lineWords.contains("fried")
        let saysDried = saysDry || request.states.contains(.dried) || request.isDriedByName
        let saysRaw = !request.states.isDisjoint(with: [.raw, .uncooked])
        guard saysDried || saysRaw else { return false }
        if item.source == .fernletEstimate {
            let own = RecipeRowState(name: String(item.name.prefix { $0 != "(" }), category: item.category)
            return !(saysDried && own.isDried) && !(saysRaw && own.isUncooked)
        }
        guard item.source == .taiwanFDA else { return false }
        if state.isDried { return saysRaw && !saysDried }
        return saysDried && (energy(of: item).map { $0 < dryEnergy } ?? false)
    }

    /// A dish Fernlet worked out with a coat on it for a line that says none: "200 g hake" is no "Hake, battered and fried".
    private static func isCoatedDish(_ item: FoodItem, request: RecipeFoodRequest) -> Bool {
        guard item.source == .fernletEstimate else { return false }
        let own = Set(FoodItemSearch.normalized(String(item.name.prefix { $0 != "(" })).split(separator: " ").map(String.init))
        let said = Set(FoodItemSearch.normalized(request.name).split(separator: " ").map(String.init)).union(request.lineWords)
        return !own.isDisjoint(with: RecipeFoodWords.coated) && said.isDisjoint(with: RecipeFoodWords.coated.union(["fried"]))
    }

    /// A dry grain, pasta or pulse for a line that says it is cooked.
    private static func isDryForCooked(_ item: FoodItem, request: RecipeFoodRequest) -> Bool {
        guard request.states.contains(.cooked), request.states.isDisjoint(with: [.dry, .dried, .uncooked, .raw]),
              let last = RecipeFoodMatcher.contentWords(request.name).last.map(FoodWordStem.of) else { return false }
        let category = FoodItemSearch.normalized(item.category)
        guard starches.contains(last) || RecipeLineRereading.grains.contains(last) || starchCategories.contains(where: category.contains),
              !request.isCookedLater, let energy = energy(of: item) else { return false }
        return energy > dryEnergy || (pulses.contains(last) && energy < thinPulseEnergy)
    }

    /// A can's or a fresh food's row for a line that says it is dried.
    private static func isWetForDried(_ item: FoodItem, state: RecipeRowState, request: RecipeFoodRequest) -> Bool {
        let saysDried = request.states.contains(.dried) || request.isDriedByName
        guard saysDried || (request.states.contains(.dry) && state.family == .legume), !state.isDried, !request.isBySpoon,
              let energy = energy(of: item) else { return false }
        let category = FoodItemSearch.normalized(item.category)
        if saysDried, cannedAisles.contains(category) { return true }
        if state.family == .legume || category.contains("beans") { return energy < wetPulseEnergy && !FoodWordStem.stems(in: item.name).contains("green") }
        // Dried fish is no fresh, canned or fried one.
        if state.family == .meat { return request.states.contains(.dried) }
        if category.contains("fish") || category.contains("seafood") { return request.states.contains(.dried) && energy < wetEnergy }
        guard saysDried, energy < wetEnergy || state.isCooked, seaweeds.isDisjoint(with: FoodWordStem.stems(in: item.name + " " + request.name)) else { return false }
        return state.family == .produce
    }

    /// Dried fruit for a line that says it is fresh, frozen or pitted.
    private static func isDriedForFresh(_ item: FoodItem, state: RecipeRowState, request: RecipeFoodRequest) -> Bool {
        guard state.isDried, state.family == .produce, request.states.isDisjoint(with: [.dried, .dry]), !freshSigns.isDisjoint(with: request.lineWords) else { return false }
        return driedFruit.isDisjoint(with: FoodWordStem.stems(in: request.name))
    }

    /// A food with its fat for one that says it has none.
    private static func isFat(_ item: FoodItem, words: Set<String>) -> Bool {
        guard words.contains("nonfat") || words.isSuperset(of: ["fat", "free"]) || words.isSuperset(of: ["non", "fat"]),
              words.isDisjoint(with: ["spray", "lactose"]), !saysNoFat(item), let grams = RecipeReferenceRanking.macros(per100: item) else { return false }
        return grams.fat > mostFreeFat
    }

    /// Whether a row's own name says it has no fat.
    private static func saysNoFat(_ item: FoodItem) -> Bool {
        let name = FoodItemSearch.normalized(item.name)
        return name.contains("fat free") || name.contains("nonfat")
    }

    /// A dairy food for one made of a plant the line names.
    private static func isDairyForAPlant(_ item: FoodItem, words: Set<String>) -> Bool {
        let named = words.intersection(plants)
        let category = FoodItemSearch.normalized(item.category)
        guard !named.isEmpty, !words.isDisjoint(with: dairy), !words.contains("butter"), category.contains("dairy") || category == "yogurt" else { return false }
        let said = FoodItemSearch.normalized(item.name)
        return named.allSatisfy { !said.contains($0) }
    }

    /// Grams a row's fibre or sugar may be over its carbohydrate by rounding, and one of them is missing over that.
    static let roundingGrams = 2.0
    /// Category of the fruit whose rows always have energy, normalized.
    static let fruitCategory = "fruits and fruit juices"

    /// A reference row that states no carbohydrate though it has fibre or sugar ("Beans, Dry, Red (0% moisture)"), or a fruit's
    /// without any energy ("Juice, prune, shelf-stable").
    private static func isIncomplete(_ item: FoodItem) -> Bool {
        guard item.dataType != .branded else { return false }
        let macros = item.exactMacros, parts = max(item.micronutrients.fiber ?? 0, item.micronutrients.sugar ?? 0)
        if parts > macros.carbs + roundingGrams { return true }
        return FoodItemSearch.normalized(item.category) == fruitCategory && macros.protein + macros.carbs + macros.fat <= 0
    }

    /// A syrup of sugar for one that says it has none.
    private static func isSugared(_ item: FoodItem, words: Set<String>) -> Bool {
        guard words.contains("sugar"), !words.isDisjoint(with: ["free", "zero", "no"]), words.contains("syrup"), item.dataType == .branded,
              let amount = RecipeUnit.normalized(item.servingUnit)?.baseAmount(for: item.servingSize), amount > 0 else { return false }
        return item.exactMacros.carbs / amount > mostSugarFreeCarbs
    }

    /// Most grams of carbohydrate in a gram or millilitre of a syrup without sugar.
    static let mostSugarFreeCarbs = 0.6

    /// A can's product for a line whose food comes from none.
    private static func isCannedForRaw(_ item: FoodItem, request: RecipeFoodRequest) -> Bool {
        guard item.dataType == .branded, !rawSigns.isDisjoint(with: request.lineWords), request.states.isDisjoint(with: [.canned, .drained]) else { return false }
        return cannedAisles.contains(FoodItemSearch.normalized(item.category))
    }
}
