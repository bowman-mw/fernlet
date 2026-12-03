// RecipeSeasonings.swift
// FernletDomainModel
//
// Herbs, spices, salt and pepper in a recipe (owner, 2026-12-02: "some ingredients don't matter in the
// grand scheme of things so it's ok that they don't match. Think of spices and herbs"). A recipe line
// that is one of them and has no nutrition never makes the recipe's totals "low". A seasoning that can
// be weighed still counts in the totals like any other food. Seasoning blends and sweeteners without
// calories ("Old Bay", stevia) count nothing either (the owner's pick 11, 2026-12-03).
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
        "sazon", "tajin", "msg", "asafoetida", "erythritol", "swerve", "allulose", "stevia", "truvia", "splenda", "monkfruit",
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
        ["creole", "seasoning"], ["steak", "seasoning"], ["jerk", "seasoning"], ["blackening", "seasoning"], ["adobo", "seasoning"],
        ["old", "bay"], ["tony", "chachere"], ["tony", "chacheres"], ["lemon", "pepper"], ["five", "spice"], ["star", "anise"], ["curry", "leaf"],
        ["curry", "leaves"], ["monk", "fruit"], ["zero", "calorie", "sweetener"], ["sugar", "substitute"],
        ["ajo", "polvo"], ["cebolla", "polvo"], ["chile", "polvo"], ["nuez", "moscada"], ["clavo", "olor"],
        ["pimenton", "dulce"], ["pimenton", "ahumado"], ["pimenton", "picante"], ["hojas", "laurel"]
    ]

    /// The sweeteners among ``seasoningWords``.
    static let sweeteners: Set<String> = ["erythritol", "swerve", "allulose", "stevia", "truvia", "splenda", "monkfruit", "monk"]

    /// Words a sweetener's line may add too ("Swerve brown sugar"); beside a spice they are a food ("cinnamon sugar").
    static let sweetenerCompanions: Set<String> = [
        "brown", "sugar", "golden", "granulated", "powdered", "packet", "packets", "lakanto"
    ]

    /// Words a seasoning's line may add: how it is kept or cut, how little of it there is, and what it
    /// is for. None of them is a food.
    static let companionWords: Set<String> = [
        "a", "an", "and", "or", "to", "the", "of", "for", "with", "as", "in", "your", "some", "few", "more", "extra",
        "optional", "needed", "taste", "garnish", "serve", "serving", "topping", "fresh", "freshly", "dried",
        "dry", "ground", "cracked", "crushed", "chopped", "finely", "minced", "sea", "kosher", "table", "flaky",
        "coarse", "fine", "black", "white", "leaf", "leaves", "sprig", "sprigs", "pinch", "dash", "sprinkle",
        "handful", "bunch", "seed", "seeds", "spice", "weed", "raw", "freeze", "iodized", "favorite", "favourite",
        "seasoning", "powder", "blend", "sweetener",
        "y", "o", "al", "a", "de", "del", "la", "el", "para", "en", "un", "una", "unas", "unos", "gusto", "decorar",
        "adornar", "servir", "fresco", "fresca", "frescas", "frescos", "seco", "seca", "picado", "picada", "molido",
        "molida", "negra", "blanca", "marina", "fina", "gruesa", "hoja", "hojas", "ramita", "ramitas", "pizca",
        "pizcas", "punado", "poco", "polvo"
    ]

    /// Most words of a name read (R2: the walk is bounded by it); a longer name is no seasoning.
    static let maxNameWords = 12

    /// Whether `foodItem` is an herb, a spice, salt or pepper: filed in the catalog's herb and spice
    /// aisles, or named as nothing else (``isSeasoning(named:)``).
    public static func isSeasoning(_ foodItem: FoodItem) -> Bool {
        categories.contains(foodItem.category) || isSeasoning(named: foodItem.name)
    }

    /// Whether `name` is only seasonings and the words they come with: "Salt and pepper", "Chives to
    /// garnish", "Spices, oregano, dried", "sal y pimienta al gusto". "Bell pepper", "garlic" and
    /// "dill pickles" are not.
    public static func isSeasoning(named name: String) -> Bool {
        // "Tony Chachere's" is one name.
        let words = LanguagePack.folded(name).filter { $0 != "'" && $0 != "\u{2019}" }.split { !$0.isLetter }.map(String.init)
        guard !words.isEmpty, words.count <= maxNameWords else { return false }
        let said = Set(words)
        let phrased = seasoningPhrases.filter { $0.isSubset(of: said) }.reduce(into: Set<String>()) { $0.formUnion($1) }
        let named = said.intersection(seasoningWords).union(phrased)
        let companions = named.isDisjoint(with: sweeteners) ? companionWords : companionWords.union(sweetenerCompanions)
        return !named.isEmpty && said.subtracting(named).isSubset(of: companions)
    }
}
