// RecipeSeasonings.swift
// FernletDomainModel
//
// Herbs, spices, salt and pepper in a recipe (owner, 2026-12-02: "some ingredients don't matter in the
// grand scheme of things so it's ok that they don't match. Think of spices and herbs"). A recipe line
// that is one of them and has no nutrition never makes the recipe's totals "low". A seasoning that can
// be weighed still counts in the totals like any other food. Seasoning blends and sweeteners without
// calories ("Old Bay", stevia) count nothing either (the owner's pick 11, 2026-12-03), nor do the spices of the
// third list; of a blend or such a spice only in little (`RecipeCountsNothing.Amount`).
//
// Every word and category below is a FROZEN MATCHING TOKEN, English and Spanish, written folded
// (`LanguagePack.folded`) and compared whole. `RecipeSeasoningTests` pins the sets.

import Foundation

/// Whether a recipe's line is an herb, a spice, salt or pepper, which add too little nutrition to a
/// dish for a missing amount of them to leave its totals low. Pure word and category matching.
public nonisolated enum RecipeSeasonings {
    /// The catalog's herb and spice aisles: USDA SR Legacy and the Canadian file, then the branded ones.
    /// Not the branded seasoning mixes and marinades, which hold breadings and sauces.
    static let categories: Set<String> = ["Spices and Herbs", "Herbs & Spices", "Herbs/Spices/Extracts"]

    /// Words that name a seasoning on their own.
    static let seasoningWords: Set<String> = [
        "salt", "pepper", "peppercorn", "peppercorns", "parsley", "cilantro", "coriander", "chive", "chives",
        "basil", "dill", "thyme", "rosemary", "sage", "oregano", "marjoram", "tarragon", "mint", "spearmint",
        "peppermint", "chervil", "cumin", "paprika", "cayenne", "turmeric", "cinnamon", "nutmeg", "allspice",
        "cardamom", "saffron", "caraway", "anise", "sumac", "zaatar", "fenugreek", "epazote", "herbs", "spices",
        "sazon", "tajin", "msg", "asafoetida",
        "sal", "pimienta", "perejil", "cebollino", "cebollin", "albahaca", "eneldo", "tomillo", "romero",
        "salvia", "mejorana", "estragon", "menta", "hierbabuena", "laurel", "comino", "pimenton", "curcuma",
        "canela", "cardamomo", "azafran", "achiote", "hierbas", "especias"
    ]

    /// Words that name a seasoning only together: garlic is a vegetable, garlic powder is not.
    static let seasoningPhrases: [Set<String>] = [
        ["red", "pepper", "flakes"], ["chili", "flakes"], ["chile", "flakes"], ["chilli", "flakes"],
        ["garlic", "powder"], ["onion", "powder"], ["chili", "powder"], ["chile", "powder"], ["chilli", "powder"],
        ["curry", "powder"], ["garlic", "salt"], ["onion", "salt"], ["celery", "salt"], ["celery", "seed"],
        ["mustard", "seed"], ["mustard", "seeds"], ["fennel", "seed"], ["fennel", "seeds"], ["bay", "leaf"],
        ["bay", "leaves"], ["smoked", "paprika"], ["sweet", "paprika"], ["hot", "paprika"], ["garam", "masala"],
        ["italian", "seasoning"], ["poultry", "seasoning"], ["cajun", "seasoning"], ["ground", "cloves"],
        ["old", "bay"], ["five", "spice"], ["star", "anise"], ["curry", "leaf"],
        ["curry", "leaves"],
        ["ajo", "polvo"], ["cebolla", "polvo"], ["chile", "polvo"], ["nuez", "moscada"], ["clavo", "olor"],
        ["pimenton", "dulce"], ["pimenton", "ahumado"], ["pimenton", "picante"], ["hojas", "laurel"]
    ]

    /// Words a seasoning's line may add: how it is kept or cut, how little of it there is, and what it
    /// is for. None of them is a food.
    static let companionWords: Set<String> = [
        "a", "an", "and", "or", "to", "the", "of", "for", "with", "as", "in", "your", "some", "few", "more", "extra",
        "optional", "needed", "taste", "garnish", "serve", "serving", "topping", "fresh", "freshly", "dried",
        "dry", "ground", "cracked", "crushed", "chopped", "finely", "minced", "sea", "kosher", "table", "flaky",
        "coarse", "fine", "black", "white", "leaf", "leaves", "sprig", "sprigs", "pinch", "dash", "sprinkle",
        "handful", "bunch", "seed", "seeds", "spice", "weed", "raw", "freeze", "iodized", "favorite", "favourite",
        "seasoning", "powder", "blend",
        "y", "o", "al", "a", "de", "del", "la", "el", "para", "en", "un", "una", "unas", "unos", "gusto", "decorar",
        "adornar", "servir", "fresco", "fresca", "frescas", "frescos", "seco", "seca", "picado", "picada", "molido",
        "molida", "negra", "blanca", "marina", "fina", "gruesa", "hoja", "hojas", "ramita", "ramitas", "pizca",
        "pizcas", "punado", "poco", "polvo"
    ]

    /// Most words of a name read (R2: the walk is bounded by it); a longer name is no seasoning.
    static let maxNameWords = 12

    /// Whether `foodItem` is an herb, a spice, salt or pepper: filed in the catalog's herb and spice
    /// aisles, or named as nothing else (``isSeasoning(named:amount:)``).
    /// What counts nothing only in little (`RecipeCountsNothing.Amount`) is one in so much of it, whatever aisle it is filed in.
    public static func isSeasoning(_ foodItem: FoodItem, amount: RecipeCountsNothing.Amount = .unstated) -> Bool {
        if categories.contains(foodItem.category), amount.isLittle || !RecipeCountsNothing.kinds(named: foodItem.name).contains(.seasoning) { return true }
        return isSeasoning(named: foodItem.name, amount: amount)
    }

    /// Whether `name` is only seasonings and the words they come with: "Salt and pepper", "Chives to
    /// garnish", "Spices, oregano, dried", "sal y pimienta al gusto". "Bell pepper", "garlic" and
    /// "dill pickles" are not, nor is a cup of garam masala.
    public static func isSeasoning(named name: String, amount: RecipeCountsNothing.Amount = .unstated) -> Bool {
        let parts = RecipeCountsNothing.parts(of: name)
        guard !parts.isEmpty, parts.reduce(0, { $0 + $1.count }) <= maxNameWords else { return false }
        if RecipeCountsNothing.isNothing(named: name, amount: amount) { return true }
        guard amount.isLittle || !RecipeCountsNothing.kinds(named: name).contains(where: { $0 == .seasoning }) else { return false }
        // "Steak with seasoning" is a steak: each food of the name must be one.
        var isNamed = false
        for part in parts {
            guard let names = isSeasoning(part: part) else { return false }
            isNamed = isNamed || names
        }
        return isNamed
    }

    /// Whether one food's words name a seasoning (true), only say how one comes ("dried": false), or name another
    /// food (nil).
    private static func isSeasoning(part: [String]) -> Bool? {
        if RecipeCountsNothing.kind(part: part) != nil { return true }
        let said = Set(part.map { String($0.filter(\.isLetter)) }.filter { !$0.isEmpty })
        let phrased = seasoningPhrases.filter { $0.isSubset(of: said) }.reduce(into: Set<String>()) { $0.formUnion($1) }
        let named = said.intersection(seasoningWords).union(phrased)
        guard said.subtracting(named).isSubset(of: companionWords) else { return nil }
        return !named.isEmpty
    }
}
