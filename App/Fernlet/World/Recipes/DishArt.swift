import FernletDomainModel
import WorldMapStore
import Foundation

/// Which picture a dish gets when it has no photo: the recipe book's tiles, the Food panel's recipe row
/// and the meals on today's tray (game-feel items 5 and 6, approved by the owner 2026-12-02: "Approve
/// with my picks", review page `Rg2AnDCS4BJo8h9ULevfxu`, draft 3).
///
/// The rules are the page's icon list, key for key (`gf-food/tiles.js`: `DISH`, `ING`, `FALLBACK`):
/// a word in the dish's own name first, then its main ingredient (the line that gives the most energy),
/// then the name's own words against the ingredient rules, then the plain dish. A word matches when a
/// word of the name starts with it; a rule word with a space matches as a phrase. Display only: nothing
/// is stored, so the same dish draws the same icon on every device.
nonisolated enum DishArt {
    /// A tile's background: the place buildings' six wall colours, with a dark-paper twin each.
    enum Tint: String, CaseIterable, Sendable {
        case cream, sage, butter, rose, sky, stone

        /// The light-mode colour, as `0xRRGGBB` (`WorldPlaceBuildingArt.Wall`).
        var light: UInt32 {
            switch self {
            case .cream: WorldPlaceBuildingArt.Wall.cream.rgb
            case .sage: WorldPlaceBuildingArt.Wall.sage.rgb
            case .butter: WorldPlaceBuildingArt.Wall.butter.rgb
            case .rose: WorldPlaceBuildingArt.Wall.rose.rgb
            case .sky: WorldPlaceBuildingArt.Wall.sky.rgb
            case .stone: WorldPlaceBuildingArt.Wall.stone.rgb
            }
        }

        /// The dark-paper twin, as `0xRRGGBB` (drawn on the review page's dark phones).
        var dark: UInt32 {
            switch self {
            case .cream: 0x45372A
            case .sage: 0x2F3829
            case .butter: 0x4A3E22
            case .rose: 0x46302A
            case .sky: 0x26343F
            case .stone: 0x3A3834
            }
        }
    }

    /// One picture a dish can get. Every case is art the app already has.
    enum Icon: String, CaseIterable, Sendable {
        case pizza, noodles, fruitSalad, soup, salad, drink, bakery, cookie, iceCream, cocktail, rice, egg
        case oats, yogurt, berries, meat, banana, greens, grain, fat, dish

        /// The pixel art. Main actor: the stamp sprites it borrows live there.
        @MainActor var sprite: WorldSprite {
            switch self {
            case .pizza: WorldStampArt.pizza
            case .noodles: DishArt.roofSign(.noodles)
            case .fruitSalad, .berries: WorldSprites.berries
            case .soup: WorldStampArt.bowl
            case .salad, .greens: WorldSprites.leaf
            case .drink: WorldStampArt.cup
            case .bakery: DishArt.roofSign(.bakery)
            case .cookie: WorldSprites.cookie
            case .iceCream: DishArt.roofSign(.iceCream)
            case .cocktail: DishArt.roofSign(.bar)
            case .rice: WorldSprites.onigiri
            case .egg: WorldSprites.egg
            case .oats: WorldSprites.oats
            case .yogurt: WorldSprites.yogurt
            case .meat: WorldSprites.drumstick
            case .banana: WorldStampArt.banana
            case .grain: WorldSprites.wheat
            case .fat: WorldSprites.fatDrop
            case .dish: WorldSprites.bowlInk
            }
        }

        /// The tile's colour behind the art.
        var tint: Tint {
            switch self {
            case .pizza, .meat, .iceCream: .rose
            case .noodles, .bakery, .egg, .oats, .banana, .grain, .fat: .butter
            case .fruitSalad, .drink, .yogurt, .berries: .sky
            case .soup, .cookie, .dish: .cream
            case .salad, .rice, .greens: .sage
            case .cocktail: .stone
            }
        }
    }

    /// One rule: any of `words` in a name draws `icon`.
    private struct Rule {
        let words: [String]
        let icon: Icon
    }

    /// Step 1, a word in the dish's own name. "pan" is left out on purpose (Sheet pan chicken is not a
    /// loaf) and so is "tortilla" (an omelette in Spain, a wrap elsewhere).
    private static let dishRules: [Rule] = [
        Rule(words: ["pizza", "flatbread", "calzone"], icon: .pizza),
        Rule(words: ["ramen", "noodle", "pho", "udon", "soba", "pasta", "spaghetti", "macaroni", "lasagn", "orzo", "fideo"],
             icon: .noodles),
        Rule(words: ["fruit salad", "macedonia"], icon: .fruitSalad),
        Rule(words: ["soup", "stew", "chili", "chilli", "curry", "broth", "dal", "sopa", "guiso", "caldo", "potaje", "crema de"],
             icon: .soup),
        Rule(words: ["salad", "slaw", "ensalada"], icon: .salad),
        Rule(words: ["smoothie", "shake", "latte", "coffee", "tea", "cocoa", "cold brew", "batido", "café", "cafe"], icon: .drink),
        Rule(words: ["bread", "loaf", "toast", "bagel", "muffin", "scone", "pancake", "waffle", "cake", "bizcocho", "magdalena",
                     "tostada"], icon: .bakery),
        Rule(words: ["cookie", "brownie", "biscuit", "galleta"], icon: .cookie),
        Rule(words: ["ice cream", "frozen yogurt", "gelato", "sorbet", "popsicle", "helado", "polo"], icon: .iceCream),
        Rule(words: ["cocktail", "margarita", "sangria", "mojito", "punch", "cóctel", "coctel"], icon: .cocktail),
        Rule(words: ["rice", "sushi", "onigiri", "poke", "risotto", "paella", "arroz"], icon: .rice),
        Rule(words: ["omelette", "omelet", "frittata", "scramble", "quiche", "huevos", "revuelto"], icon: .egg),
    ]

    /// Step 2, the main ingredient (then the name's own words): the recipe page's ingredient rules,
    /// plus banana.
    private static let ingredientRules: [Rule] = [
        Rule(words: ["oat", "avena", "granola", "muesli"], icon: .oats),
        Rule(words: ["yogurt", "yoghurt", "yogur", "skyr", "kefir"], icon: .yogurt),
        Rule(words: ["berr", "blueberr", "strawberr", "raspberr", "arándano", "fresa", "frambuesa"], icon: .berries),
        Rule(words: ["chicken", "turkey", "beef", "pork", "steak", "lamb", "meat", "sausage", "bacon", "ham", "pollo", "pavo",
                     "carne", "cerdo"], icon: .meat),
        Rule(words: ["egg", "huevo"], icon: .egg),
        Rule(words: ["banana", "plátano", "platano"], icon: .banana),
        Rule(words: ["spinach", "lettuce", "kale", "greens", "chard", "espinaca", "lechuga"], icon: .greens),
        Rule(words: ["rice", "flour", "bread", "pasta", "noodle", "quinoa", "barley", "couscous", "arroz", "harina"], icon: .grain),
        Rule(words: ["oil", "butter", "ghee", "aceite", "mantequilla"], icon: .fat),
    ]

    /// The icon for a dish named `name` whose main ingredient is `mainIngredient` (nil when unknown).
    static func icon(forDishNamed name: String, mainIngredient: String?) -> Icon {
        let lowered = name.lowercased()
        if let rule = dishRules.first(where: { matches($0, lowered) }) { return rule.icon }
        if let mainIngredient, let rule = ingredientRules.first(where: { matches($0, mainIngredient.lowercased()) }) {
            return rule.icon
        }
        return ingredientRules.first { matches($0, lowered) }?.icon ?? .dish
    }

    /// The line that gives the most energy, or nil when there are no lines. A tie goes to the earlier line.
    static func mainIngredient(of lines: [(name: String, macros: Macros)]) -> String? {
        var best: (name: String, energy: Int)?
        for line in lines.prefix(200) {
            let energy = line.macros.protein * 4 + line.macros.carbs * 4 + line.macros.fat * 9
            if best == nil || energy > (best?.energy ?? 0) { best = (line.name, energy) }
        }
        return best?.name
    }

    /// Whether one of the rule's words is in `lowered`. Bounded: the text's first 32 words.
    private static func matches(_ rule: Rule, _ lowered: String) -> Bool {
        let words = lowered.split { !$0.isLetter }.prefix(32)
        return rule.words.contains { word in
            word.contains(" ") ? lowered.contains(word) : words.contains { $0.hasPrefix(word) }
        }
    }

    /// A place building's roof-sign emblem as a one-colour ink icon (it turns cream on dark paper).
    private static func roofSign(_ building: PlaceBuilding) -> WorldSprite {
        WorldSprite(rows: WorldPlaceBuildingArt.emblem(of: building), palette: ["k": WorldSprite.ink])
    }
}

/// Which of protein, carbs and fat lead a dish: the three squares on a recipe tile. A square is filled
/// when that macro gives a quarter or more of the energy (owner pick Q2 A, 2026-12-02). Alcohol is left
/// out on purpose, so a drink with no macros lights nothing.
nonisolated struct DishMacroLead: Equatable, Sendable {
    /// Protein gives at least a quarter of the energy.
    let protein: Bool
    /// Carbs give at least a quarter of the energy.
    let carbs: Bool
    /// Fat gives at least a quarter of the energy.
    let fat: Bool

    /// The lead for `macros` (any amount: per serving or whole recipe gives the same answer).
    init(_ macros: Macros) {
        let protein = Double(max(macros.protein, 0)) * 4
        let carbs = Double(max(macros.carbs, 0)) * 4
        let fat = Double(max(macros.fat, 0)) * 9
        let energy = protein + carbs + fat
        self.protein = energy > 0 && protein / energy >= 0.25
        self.carbs = energy > 0 && carbs / energy >= 0.25
        self.fat = energy > 0 && fat / energy >= 0.25
    }
}

extension DishMacroLead {
    /// A lead from three flags (tests and previews).
    init(protein: Bool, carbs: Bool, fat: Bool) {
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }
}
