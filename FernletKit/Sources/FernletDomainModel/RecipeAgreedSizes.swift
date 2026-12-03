// RecipeAgreedSizes.swift
// FernletDomainModel
//
// The weights of things a recipe counts that the catalog's rows state no weight for (owner-approved
// 2026-12-03): a head of garlic, a can of beans, a bunch of cilantro, a tortilla by its size. `isOwners`
// marks the owner's own figure, which comes before the row's own portion; the others are USDA's or Health
// Canada's, from a row of the same food, and answer where the row states none. A size written on the line comes
// before both. Always one to check. `fdc` is the row the figure is of, and `net` what the can or jar weighs on its
// label before it is drained. The recipe import weighs lines by them (`RecipeAgreedWeight`); the editor and the recipe
// page know one again by its label and grams, so it is never taken for the person's own size.
//
// FROZEN ENGLISH MATCHING INPUTS, compared with a line's singular words and never shown:
// `LocalizationBoundaryTests.frozenRecipeApprovedFoods` pins them by a digest.

import Foundation

/// One agreed weight of something a recipe counts. See the file header.
public nonisolated struct RecipeAgreedSize: Sendable, Equatable {
    /// What the line counts the food by, separated by spaces: a `RecipeCountNoun` or `RecipeUnit` token, a
    /// measure by eye's, or "each" for a bare count.
    public let nouns: String
    /// The foods it is of, separated by commas, each in the singular.
    public let foods: String
    /// What one weighs.
    public let grams: Double
    /// The owner's own figure, picked knowing what USDA's row states; else a figure of USDA's or Health Canada's.
    public let isOwners: Bool
    /// The FDC number of the row the figure is of, when one states it.
    public let fdc: Int?
    /// What the can or jar weighs on its label before it is drained.
    public let net: Double?

    init(_ nouns: String, _ foods: String, _ grams: Double, isOwners: Bool = false, fdc: Int? = nil, net: Double? = nil) {
        self.nouns = nouns
        self.foods = foods
        self.grams = grams
        self.isOwners = isOwners
        self.fdc = fdc
        self.net = net
    }

    /// How far a saved size may be from an agreed one and be it.
    static let tolerance = 0.05

    /// Whether one `label` of `food` at `grams` is an agreed weight of it: a saved line keeps only these.
    /// R2: bounded by the table.
    public static func isAgreed(label: String, grams: Double, for food: FoodItem) -> Bool {
        let noun = label == RecipePortionPicker.gramsForOneLabel ? RecipeUnit.each.rawValue : label
        let row = FoodWordStem.stems(in: food.name)
        return table.contains { size in
            abs(size.grams - grams) <= tolerance && size.nouns.split(separator: " ").contains { $0 == noun } && size.isOf(food, row: row)
        }
    }

    /// Whether the size's food is `food`: the row it cites, or one whose name says a word of it.
    private func isOf(_ food: FoodItem, row: Set<String>) -> Bool {
        if let fdc, food.id.uuidString.hasSuffix(String(repeating: "0", count: max(0, 12 - String(fdc).count)) + String(fdc)) { return true }
        return !FoodWordStem.stems(in: foods).isDisjoint(with: row)
    }
}

nonisolated extension RecipeAgreedSize {
    /// What a vegetable, herb or fruit is counted by (owner-approved 2026-12-03).
    static let grown1: [RecipeAgreedSize] = [
        .init("head bulb", "garlic", 36, isOwners: true),
        .init("head", "cauliflower", 588, fdc: 169986),
        .init("head", "cabbage", 908, fdc: 169975),
        .init("head", "red cabbage", 839, fdc: 169977),
        .init("head", "napa, napa cabbage, chinese cabbage, bok choy", 840, fdc: 170390),
        .init("head", "lettuce, iceberg", 539, fdc: 169248),
        .init("head", "romaine, romaine lettuce, cos, cos lettuce", 626, fdc: 169247),
        .init("head", "butter lettuce, boston lettuce, bibb lettuce", 163, fdc: 168429),
        .init("head", "green leaf lettuce", 360, fdc: 169249),
        .init("head", "red leaf lettuce", 309, fdc: 168431),
        .init("bulb", "fennel", 234, fdc: 169385),
        .init("head", "broccoli", 350, isOwners: true),
        .init("head bunch", "celery", 400, isOwners: true),
        .init("heart", "romaine", 170, isOwners: true),
        .init("head", "baby gem, little gem", 100, isOwners: true),
        .init("bunch", "spinach", 340, fdc: 168462),
        .init("bunch", "broccoli", 608, fdc: 170379),
        .init("bunch", "cilantro", 60, isOwners: true),
        .init("bunch", "parsley", 60, isOwners: true),
        .init("bunch", "basil", 57, isOwners: true),
        .init("bunch", "mint, dill, chive, thyme, rosemary, sage", 21, isOwners: true),
        .init("bunch", "scallion, green onion, spring onion", 100, isOwners: true),
        .init("bunch", "kale", 180, isOwners: true),
        .init("bunch", "collard green, collard, chard", 250, isOwners: true),
        .init("bunch", "asparagus", 454, isOwners: true),
        .init("bunch", "broccolini, tenderstem", 200, isOwners: true),
        .init("sprig", "parsley", 1, fdc: 170416),
        .init("sprig", "cilantro", 2.22, fdc: 169997),
        .init("sprig", "dill", 0.2, fdc: 172233),
        .init("sprig", "thyme", 0.8, isOwners: true),
        .init("sprig", "rosemary", 1.7, isOwners: true),
        .init("sprig", "mint", 1.5, isOwners: true),
        .init("sprig", "basil", 3, isOwners: true),
        .init("sprig", "oregano, tarragon, sage, marjoram", 1, isOwners: true),
        .init("leaf", "basil", 0.5, fdc: 172232),
        .init("leaf", "mint", 0.15, fdc: 173475),
        .init("leaf", "sage", 0.5, isOwners: true),
        .init("leaf each", "bay leaf, bay", 0.2, isOwners: true),
        .init("leaf", "spinach", 10, fdc: 168462),
        .init("leaf", "kale", 10, fdc: 2709599),
        .init("leaf", "cabbage", 23, fdc: 169975),
        .init("leaf", "lettuce, iceberg", 8, fdc: 169248),
        .init("leaf", "romaine", 28, fdc: 169247),
        .init("leaf", "bok choy", 14, fdc: 170390),
        .init("stalk rib", "celery", 40, fdc: 169988)
    ]

    /// What a vegetable, herb or fruit is counted by (owner-approved 2026-12-03).
    static let grown2: [RecipeAgreedSize] = [
        .init("stalk", "broccoli", 151, fdc: 170379),
        .init("stalk", "lemongrass", 15, isOwners: true),
        .init("spear", "asparagus", 16, fdc: 168389),
        .init("ear cob", "corn", 102, fdc: 169998),
        .init("floret", "broccoli", 11, fdc: 169330),
        .init("floret", "cauliflower", 13, fdc: 169986),
        .init("knob each", "thumb ginger, knob ginger", 15, isOwners: true)
    ]

    /// What a food is sold in (owner-approved 2026-12-03).
    static let containers1: [RecipeAgreedSize] = [
        .init("can", "chickpea, garbanzo bean", 254, fdc: 173801, net: 425),
        .init("can", "pinto bean", 258, fdc: 173797, net: 425),
        .init("can", "kidney bean", 266, fdc: 174285, net: 425),
        .init("can", "black bean, white bean, cannellini bean, navy bean, haricot bean, bean", 254, isOwners: true, net: 425),
        .init("can", "refried bean", 442, fdc: 172438),
        .init("can", "baked bean", 454, isOwners: true),
        .init("can", "tomato", 411, isOwners: true),
        .init("can", "crushed tomato", 794, isOwners: true),
        .init("can", "tomato paste", 170, fdc: 170459),
        .init("can", "tomato sauce", 425, isOwners: true),
        .init("can", "tomato puree", 822, fdc: 170460),
        .init("can", "rotel, tomato green chile, tomato green chili", 283, isOwners: true, fdc: 170053),
        .init("can", "green chile, green chili, green chilli", 113, isOwners: true),
        .init("can", "coconut milk", 382, isOwners: true),
        .init("can", "tuna", 107, fdc: 334194, net: 142),
        .init("can", "salmon", 315, fdc: 175175),
        .init("can", "sardine", 92, fdc: 175139),
        .init("can", "anchovy", 45, fdc: 174183),
        .init("can", "crab", 125, fdc: 171966, net: 184),
        .init("can", "chicken", 125, fdc: 171110, net: 142),
        .init("can", "corn", 298, fdc: 169214, net: 425),
        .init("can", "creamed corn, cream corn", 482, fdc: 169215),
        .init("can", "green bean", 262, fdc: 169143, net: 425),
        .init("can", "pea", 257, fdc: 170015, net: 425),
        .init("can", "mushroom", 132, fdc: 169254),
        .init("can", "pumpkin puree, pumpkin", 425, isOwners: true),
        .init("can", "evaporated milk", 369, fdc: 171276),
        .init("can", "condensed milk", 397, isOwners: true),
        .init("can", "cream chicken soup, cream mushroom soup, cream chicken, cream mushroom", 305),
        .init("can", "enchilada sauce", 283, fdc: 174074),
        .init("can", "artichoke heart, artichoke", 240, isOwners: true, net: 397),
        .init("can jar", "olive", 170, isOwners: true),
        .init("packet", "taco seasoning, fajita seasoning, chili seasoning, taco mix", 28, isOwners: true),
        .init("packet", "ranch seasoning, ranch dressing mix, ranch mix, ranch", 28, isOwners: true),
        .init("packet", "yeast", 7.2, fdc: 175043),
        .init("packet envelope", "gelatin", 7, fdc: 169599),
        .init("packet", "onion soup mix", 39, fdc: 171165),
        .init("packet box", "jello", 85, fdc: 168775),
        .init("packet box", "sugar free jello", 10, fdc: 169693),
        .init("packet box", "pudding mix, instant pudding mix, instant pudding", 99, fdc: 168784),
        .init("packet box", "sugar free pudding mix, sugar free instant pudding mix, sugar free pudding", 32, fdc: 168146),
        .init("package packet", "ramen, ramen noodle, instant noodle", 81, fdc: 171177),
        .init("packet", "sazon", 5, isOwners: true),
        .init("box", "cake mix", 524, fdc: 174947),
        .init("bag package packet", "microwave rice", 250, isOwners: true, fdc: 168878)
    ]

    /// What a food is sold in (owner-approved 2026-12-03).
    static let containers2: [RecipeAgreedSize] = [
        .init("box package", "pasta", 454, isOwners: true),
        .init("box", "lasagna noodle, lasagna", 454, isOwners: true),
        .init("box carton", "broth, stock", 926),
        .init("bag package", "spinach", 284, fdc: 168462),
        .init("bag", "baby spinach, spring mix, salad green, mixed green", 142, isOwners: true),
        .init("bag", "coleslaw mix, slaw mix", 397, isOwners: true),
        .init("bag package", "frozen pea, pea", 284, fdc: 170016),
        .init("bag package", "frozen corn, corn", 284, fdc: 168398),
        .init("bag", "frozen vegetable, mixed vegetable, cauliflower rice, broccoli", 340, isOwners: true),
        .init("bag", "frozen berry, berry, mixed berry", 340, isOwners: true),
        .init("bag", "cheese", 227, isOwners: true),
        .init("bag", "chocolate chip", 340, isOwners: true),
        .init("bag", "shrimp", 454, isOwners: true),
        .init("block package", "cream cheese", 227, isOwners: true),
        .init("block", "tofu", 397, isOwners: true),
        .init("block", "tempeh", 227, isOwners: true),
        .init("block", "feta", 200, isOwners: true),
        .init("block", "halloumi", 225, isOwners: true),
        .init("block", "cheddar, cheese", 227, isOwners: true),
        .init("block", "paneer", 226, isOwners: true),
        .init("block", "velveeta", 454, isOwners: true),
        .init("log", "goat cheese", 113, isOwners: true),
        .init("ball", "mozzarella", 125, isOwners: true),
        .init("ball", "burrata", 125, isOwners: true),
        .init("ball", "pizza dough", 454, isOwners: true),
        .init("tub", "ricotta, cottage cheese, sour cream", 425, isOwners: true),
        .init("tub", "cool whip", 227, isOwners: true),
        .init("jar", "pasta sauce, marinara, marinara sauce, spaghetti sauce", 680, isOwners: true),
        .init("jar", "alfredo sauce, alfredo", 425, isOwners: true),
        .init("jar", "pesto", 190, isOwners: true),
        .init("jar", "salsa", 454, isOwners: true),
        .init("jar", "roasted red pepper, roasted pepper", 240, isOwners: true, net: 340),
        .init("jar carton", "passata", 690, isOwners: true),
        .init("bag", "tortilla chip", 283, isOwners: true),
        .init("sleeve", "ritz, ritz cracker", 100, isOwners: true)
    ]

    /// What meat, fish, bread and dough are cut or portioned as (owner-approved 2026-12-03).
    static let cuts: [RecipeAgreedSize] = [
        .init("slice", "bread", 28, fdc: 2707598),
        .init("slice", "whole wheat bread", 32, fdc: 172688),
        .init("slice", "sourdough, sourdough bread", 31, fdc: 2707646),
        .init("slice", "french bread, baguette, ciabatta", 64, fdc: 2707610),
        .init("slice", "brioche", 38, isOwners: true),
        .init("slice", "cheese", 21, fdc: 2705704),
        .init("slice", "provolone, provolone cheese, mozzarella, mozzarella cheese, swiss, swiss cheese", 28, fdc: 170850),
        .init("slice rasher strip", "bacon", 28, fdc: 168277),
        .init("slice", "turkey bacon", 16, fdc: 174592),
        .init("slice", "ham", 28, fdc: 173864),
        .init("slice", "prosciutto", 9.2, fdc: 2705879),
        .init("slice", "salami", 9.8, fdc: 174582),
        .init("slice", "pepperoni", 2, fdc: 174575),
        .init("slice", "deli turkey", 16, fdc: 172941),
        .init("sheet each", "phyllo, filo, phyllo dough, filo pastry", 19, fdc: 172791),
        .init("sheet each", "puff pastry", 245, fdc: 172738),
        .init("sheet each", "lasagna noodle, lasagna sheet", 23, isOwners: true),
        .init("sheet each", "rice paper", 15, fdc: 2708166),
        .init("sheet each", "nori", 2.6),
        .init("scoop", "protein powder, whey, whey protein, protein", 31, fdc: 2710745),
        .init("scoop", "collagen, collagen peptide, collagen powder", 10, isOwners: true),
        .init("fillet", "salmon", 170, isOwners: true),
        .init("fillet", "cod", 231, fdc: 171955),
        .init("fillet", "tilapia", 116, fdc: 175176),
        .init("fillet", "sea bass", 129, fdc: 175142),
        .init("link each", "italian sausage", 101, fdc: 171631),
        .init("link each", "breakfast sausage, breakfast link", 25, fdc: 172934),
        .init("link each", "bratwurst", 85, fdc: 171620),
        .init("link each", "chorizo", 60, fdc: 173859),
        .init("link each", "chicken sausage, turkey sausage", 75, fdc: 2706200),
        .init("link each", "kielbasa", 396, fdc: 173879),
        .init("cube each", "bouillon cube, stock cube, bouillon, stock", 4, fdc: 171562),
        .init("cube each", "ice, ice cube", 20, fdc: 2710707),
        .init("cube each", "sugar, sugar cube", 2.3, fdc: 169655)
    ]

    /// Cups and spoons of foods whose rows state none (owner-approved 2026-12-03).
    static let spoons: [RecipeAgreedSize] = [
        .init("cup", "panko, panko breadcrumb", 60, isOwners: true),
        .init("cup", "almond flour, ground almond", 95),
        .init("cup", "coconut flour", 112, isOwners: true),
        .init("cup", "tapioca flour, tapioca starch, potato starch", 120, isOwners: true),
        .init("cup", "steel cut oat", 176, isOwners: true),
        .init("cup", "farro", 180, isOwners: true),
        .init("cup", "black bean", 172),
        .init("cup", "white bean, cannellini bean", 179),
        .init("cup", "desiccated coconut, unsweetened shredded coconut, unsweetened coconut, coconut flake", 80, isOwners: true),
        .init("cup", "cashew", 137),
        .init("cup", "goat cheese", 140),
        .init("cup", "parmigiano, parmigiano reggiano, pecorino, pecorino romano", 100),
        .init("cup", "cherry tomato", 149),
        .init("tbsp", "chia seed, chia", 10.5),
        .init("tbsp", "powdered peanut butter, peanut butter powder, pb2", 6.5, isOwners: true),
        .init("tbsp", "curry paste", 15, isOwners: true),
        .init("tbsp", "mascarpone", 14, isOwners: true),
        .init("tsp", "xanthan gum", 2.5, isOwners: true),
        .init("tbsp", "nutritional yeast", 5, isOwners: true)
    ]

    /// One of a food (owner-approved 2026-12-03).
    static let pieces1: [RecipeAgreedSize] = [
        .init("each", "carrot stick", 10, fdc: 2709660),
        .init("each", "cinnamon stick", 2.6, isOwners: true),
        .init("each", "inch ginger", 11, isOwners: true),
        .init("each", "green onion, scallion, spring onion", 15, fdc: 170005),
        .init("each", "shallot", 30, isOwners: true),
        .init("each", "chilli, red chilli, green chilli, chili, red chili, green chili", 15, isOwners: true),
        .init("each", "thai chilli, thai chili, bird eye chilli, bird eye chili", 2, isOwners: true),
        .init("each", "serrano pepper", 6.1, fdc: 169395),
        .init("each", "dried red chilli, dried red chili, dried chilli, dried chili", 0.5, fdc: 168570),
        .init("each", "ancho, ancho chile, ancho chili", 17, fdc: 169396),
        .init("each", "chipotle, chipotle pepper, chipotle adobo", 10, isOwners: true),
        .init("each", "zucchini, courgette", 196, fdc: 169291),
        .init("each", "eggplant, aubergine", 548, fdc: 169228),
        .init("each", "english cucumber", 301, fdc: 168409),
        .init("each", "persian cucumber, lebanese cucumber", 110, isOwners: true),
        .init("each", "butternut squash", 1000, isOwners: true),
        .init("each", "acorn squash", 431, fdc: 168472),
        .init("each", "spaghetti squash", 900, isOwners: true),
        .init("each", "pumpkin", 900, isOwners: true),
        .init("each", "delicata squash", 350, isOwners: true),
        .init("each", "swede, rutabaga", 386, fdc: 168454),
        .init("each", "leek", 89, fdc: 169246),
        .init("each", "portobello mushroom", 84, fdc: 169255),
        .init("each", "cremini mushroom", 20, fdc: 168434),
        .init("each", "shiitake mushroom", 19, fdc: 169242),
        .init("each", "brussels sprout", 19, fdc: 170383),
        .init("each", "radish", 4.5, fdc: 169276),
        .init("each", "baby carrot", 10, fdc: 168568),
        .init("each", "artichoke", 128, fdc: 169205),
        .init("each", "red potato", 213, fdc: 170029),
        .init("each", "baby potato, new potato", 45, isOwners: true),
        .init("each", "fingerling potato", 40, isOwners: true),
        .init("each", "baguette", 250, isOwners: true),
        .init("each", "string cheese, string cheese stick", 28.35, fdc: 2705723),
        .init("each", "tortilla, flour tortilla, 8 inch tortilla", 49, fdc: 175037),
        .init("each", "small tortilla, small flour tortilla, taco tortilla, 6 inch tortilla", 30, fdc: 175037),
        .init("each", "large tortilla, large flour tortilla, 10 inch tortilla", 72, fdc: 175037),
        .init("each", "burrito tortilla, burrito size tortilla, 12 inch tortilla", 117, fdc: 175037),
        .init("each", "corn tortilla", 24, fdc: 175036),
        .init("each", "street taco tortilla, street tortilla", 14, isOwners: true),
        .init("each", "low carb tortilla", 43, isOwners: true),
        .init("each", "taco shell", 12.9, fdc: 172800),
        .init("each", "burger bun, hamburger bun, bun", 52, fdc: 2707657),
        .init("each", "slider bun", 28, fdc: 2707657),
        .init("each", "hot dog bun", 45, fdc: 2707656)
    ]

    /// One of a food (owner-approved 2026-12-03).
    static let pieces2: [RecipeAgreedSize] = [
        .init("each", "naan", 90, fdc: 171845),
        .init("each", "pita", 60, fdc: 174915),
        .init("each", "bagel", 105, fdc: 174899),
        .init("each", "croissant", 57, fdc: 174987),
        .init("each", "graham cracker", 15, fdc: 174957),
        .init("each", "oreo", 12, fdc: 172718),
        .init("each", "pie crust", 229, fdc: 167932),
        .init("each", "wonton wrapper, dumpling wrapper, gyoza wrapper", 8, fdc: 172802),
        .init("each", "egg roll wrapper", 32, fdc: 172802),
        .init("each", "chicken breast", 272, fdc: 171077),
        .init("each", "chicken thigh", 149, fdc: 173627),
        .init("each", "bone chicken thigh, skin chicken thigh", 193, fdc: 172385),
        .init("each", "chicken drumstick, drumstick", 130, fdc: 172373),
        .init("each", "chicken leg, chicken leg quarter, leg quarter", 344, fdc: 172378),
        .init("each", "chicken wing", 107, fdc: 172390),
        .init("each", "chicken tender, chicken tenderloin", 45, isOwners: true),
        .init("each", "whole chicken", 920, isOwners: true),
        .init("each", "pork chop, pork loin chop", 170, fdc: 168286),
        .init("each", "pork tenderloin", 505, fdc: 168249),
        .init("each", "sausage, banger", 67, isOwners: true),
        .init("each", "hot dog, frankfurter", 48.6, fdc: 323121),
        .init("each", "large shrimp, large prawn", 7, fdc: 174210),
        .init("each", "medium shrimp, medium prawn", 6, fdc: 174210),
        .init("each", "anchovy fillet, anchovy", 4, fdc: 174183),
        .init("each", "egg yolk, yolk", 17, fdc: 172184),
        .init("each", "egg white", 33, fdc: 172183),
        .init("each", "almond", 1.2, fdc: 170567),
        .init("each", "cashew", 1.6, isOwners: true),
        .init("each", "walnut half", 2),
        .init("each", "pecan half", 1.5),
        .init("each", "pistachio", 0.7, fdc: 170184),
        .init("each", "hazelnut", 1.4, fdc: 170581),
        .init("each", "date", 7.1, fdc: 171726),
        .init("each", "medjool date, medjool", 24, fdc: 168191),
        .init("each", "prune", 9.5, fdc: 168162),
        .init("each", "mango", 210, fdc: 2709242),
        .init("each", "kiwi, kiwifruit", 69, fdc: 168153),
        .init("each", "cherry", 8.2, fdc: 171719),
        .init("each", "grape", 4.9, fdc: 174683),
        .init("each", "marshmallow", 7.2, fdc: 167995),
        .init("each", "star anise", 1, isOwners: true),
        .init("each", "cardamom pod, green cardamom, cardamom", 0.2, isOwners: true),
        .init("each", "clove", 0.1, isOwners: true),
        .init("each", "vanilla bean", 4, isOwners: true),
        .init("each", "cherry tomato", 17)
    ]

    /// Every agreed weight.
    public static let table: [RecipeAgreedSize] = grown1 + grown2 + containers1 + containers2 + cuts + spoons + pieces1 + pieces2
}
