// RecipeFoodWords.swift
// AIProviders
//
// The words the recipe importer's food matcher knows (`RecipeFoodMatcher`, 2026-12-02): which words of a
// recipe line say how the food is cut, sold or praised and not what it is, which words of a catalog name
// say how a row is cooked or kept, and where the catalog files dishes.
//
// Recipe lines only: no typed search reads these. Every list is a FROZEN ENGLISH MATCHING INPUT, compared
// with normalized words or with the catalog's English categories and never shown:
// `LocalizationBoundaryTests.frozenRecipeFoodLineWords`, `frozenRecipeFoodRowWords` and `frozenRecipeFoodCategories` pin them.

import Foundation
import FernletDomainModel

/// The frozen word lists of the recipe importer's matcher.
nonisolated enum RecipeFoodWords {
    /// What a line says of a herb that only a fresh one is: how it is cut or grown.
    static let freshSigns: Set<String> = [
        "fresh", "chopped", "minced", "grated", "torn", "leaf", "leaves", "sprig", "sprigs", "bunch", "handful", "stems", "packed", "picked"
    ]

    /// Colours, and how hot, left out only when they reach the owner's words.
    static let colours: Set<String> = ["white", "black", "red", "green", "golden", "yellow", "brown", "hot"]
    /// Origins, left out only when nothing else names the food.
    static let origins: Set<String> = [
        "english", "persian", "lebanese", "italian", "french", "greek", "mexican",
        "spanish", "thai", "korean", "japanese", "chinese", "indian", "turkish", "irish", "american", "european", "hawaiian"
    ]
    /// What may stand beside a food's words and not be the food.
    static let besideTheFood = descriptors.union(changingDescriptors).union(colours).union(origins)
    /// The same beside the owner's own words, whose fat and sugar stay.
    static let besideAPick = descriptors.union(colours)
    /// How a food tastes, feels, is aged or is made: left out, however many stand together, only before a food that is surely
    /// in the catalog and no other food with them ("sweet brown miso", never "sweet potato"). FROZEN ENGLISH MATCHING INPUTS.
    static let styleWords: Set<String> = [
        "sweet", "mild", "mellow", "spicy", "smoky", "tangy", "tart", "zesty", "savory", "savoury", "rich", "bold", "robust", "strong", "delicate", "aged", "young", "mature", "vintage",
        "artisan", "artisanal", "rustic", "gourmet", "country", "farmhouse", "homestyle", "deluxe", "fancy", "heirloom", "local", "seasonal", "hearty", "silky", "creamy", "smooth", "crunchy",
        "chunky", "crisp", "tender", "juicy", "sticky", "pale", "orange", "purple", "pink", "blue", "long", "short", "soft", "firm"
    ]
    /// Words for a size, a look or a style that a food's row may leave unsaid where one that says them weighs nothing. FROZEN
    /// ENGLISH MATCHING INPUTS.
    static let givesWay: Set<String> = descriptors.union(["hard", "crunchy", "sticky"]).subtracting(["cooked", "uncooked", "raw", "homemade", "virgin"])
    /// How a shell or crust is said to be crisp or soft, which no row says. FROZEN ENGLISH MATCHING INPUTS.
    static let shellWords: Set<String> = ["hard", "crunchy", "crispy"]
    /// Kinds of a counted food that are of another size than its row's, by the food. FROZEN ENGLISH MATCHING INPUTS.
    static let otherSized: [String: Set<String>] = [
        "eggplant": ["thai", "indian", "chinese", "japanese", "fairy", "graffiti"], "aubergine": ["thai", "indian", "chinese", "japanese", "fairy", "graffiti"], "garlic": ["elephant"]
    ]
    /// Flavours of a powder that is the same food without them. FROZEN ENGLISH MATCHING INPUTS.
    static let powderFlavours: Set<String> = ["vanilla", "chocolate", "strawberry", "banana", "unflavored", "unflavoured", "unsweetened"]
    /// How a line heaps its spoon, which no portion states.
    static let heapedWords: Set<String> = ["heaped", "heaping", "rounded", "generous", "overflowing", "scant"]
    /// Containers a weight may be written beside, left out of the food's name ("5.3 oz cup greek yogurt").
    static let weighedContainers: Set<String> = ["cup", "cups", "tub", "tubs", "can", "bag", "box", "pack", "package", "container", "jar", "carton", "wheel", "ring"]
    /// Words that change how fat or sweet a food is.
    static let fatWords: Set<String> = ["less", "low", "reduced", "free", "light", "lite", "fat", "zero", "skinny"]

    /// A label's words for a leaner kind, and how USDA names one, the nearest first.
    static let leanLabels: Set<String> = ["light", "lite", "reduced", "less", "low", "skinny"]
    static let leanKinds: [[String]] = [["part", "skim"], ["reduced", "fat"], ["low", "fat"], ["lowfat"]]

    /// How USDA names a kind without fat.
    static let freeKinds: [[String]] = [["nonfat"], ["fat", "free"]]

    /// How dry stock is sold.
    static let dryBroths: Set<String> = ["cube", "powder", "granule", "pot", "concentrate", "base"]

    /// Words that count a food by what it comes in or is shaped as, read off its name's start, and the noun each is
    /// nearest: what one weighs is the row's or the owner's, or left to the person.
    static let containerWords: [String: RecipeCountNoun] = [
        "nest": .container, "ring": .container, "rack": .container, "tray": .container,
        "wheel": .container, "shot": .container, "spray": .container
    ]

    /// Shapes only another kind of a food is sold in: a ring of chorizo is cured.
    static let curedShapes: Set<String> = ["ring", "rings"]

    /// The noun a shape or container word counts by, or nil.
    static func noun(of stem: String) -> RecipeCountNoun? { RecipeCountNoun.word(stem) ?? containerWords[stem] }

    /// Words that join a food's words and name nothing.
    static let joiners: Set<String> = ["and", "with", "of", "the", "an", "for", "in", "from", "my", "some", "plus", "to", "as", "on", "or"]

    /// Words that open what a food is kept in or comes with.
    static let tailOpeners: Set<String> = ["in", "with", "from"]

    /// Words that qualify the word after them: both are left out or neither ("full fat" yogurt is not
    /// "fat" yogurt).
    static let pairEnds: Set<String> = ["fat", "sodium", "free", "virgin", "temperature", "bought"]
    /// Foods whose name is joined by a joiner.
    static let fixedNames: [[String]] = [["half", "and", "half"]]

    /// "M&M's", whose every word is one letter and so none of a name's, and the word it is matched by (owner, 2026-12-04:
    /// Ingredient picks page 4). FROZEN ENGLISH MATCHING INPUTS.
    static let letterName = (pattern: #"\bm\s?&\s?m(?:['’]?s)?\b"#, word: "mms")

    /// `text` with a brand of single letters as the one word it is matched by.
    static func withLetterNames(_ text: String) -> String {
        guard text.utf8.contains(UInt8(ascii: "&")) else { return text }
        return RecipeLineText.replacing(letterName.pattern, in: text, with: letterName.word)
    }

    /// Words a recipe adds to a food without changing what it is: how big, how good, how cold, how it is
    /// cut. One of these may be left unsaid by the row that matches; the match is then one to check.
    static let descriptors: Set<String> = [
        "large", "medium", "small", "mini", "jumbo", "big", "giant", "petite", "thick", "thin", "sized", "baby", "bite", "size",
        "fresh", "freshly", "ripe", "overripe", "organic", "quality", "good", "best", "favorite", "favourite", "premium", "homemade",
        "store", "bought", "leftover", "pure", "real", "authentic", "traditional", "classic", "regular", "plain", "original",
        "natural", "cold", "warm", "lukewarm", "chilled", "melted", "softened", "soft", "room", "temperature", "thawed",
        "cooked", "uncooked", "raw", "toasted", "roasted", "chopped", "diced", "minced", "sliced", "shredded", "grated",
        "crumbled", "cubed", "crushed", "mashed", "peeled", "unpeeled", "pitted", "seeded", "deseeded", "halved", "quartered",
        "julienned", "shaved", "torn", "packed", "rinsed", "drained", "boneless", "skinless", "bone", "skin", "trimmed", "deveined",
        "shelled", "cut", "finely", "roughly", "coarsely", "thinly", "thickly", "lightly", "loosely", "tightly", "firmly", "beaten",
        "whisked", "sifted", "squeezed", "blended", "fine", "coarse", "flaky", "kosher", "sea", "himalayan", "table", "grade",
        "range", "pasture", "raised", "wild", "caught", "grass", "fed", "everyday", "style", "brand", "divided", "optional", "extra",
        "virgin", "whole", "stale", "ready", "rolled", "flat", "curly", "cooking", "eating", "center", "centre", "dissolved", "milled", "fast", "action", "acting", "easy"
    ]

    /// Size words that make one of a food weigh another amount: "8 baby potatoes" are not eight potatoes.
    static let sizeChanging: Set<String> = ["baby", "mini", "jumbo", "petite", "giant", "big", "bite"]

    /// Words that do change the food a little (its fat, salt or sugar, or how it is kept). Left out only
    /// after a packaged product of exactly these words was looked for.
    static let changingDescriptors: Set<String> = [
        "full", "fat", "unsweetened", "unsalted", "salted", "sodium", "low", "reduced", "pink", "free",
        "frozen", "dry", "dried", "canned", "jarred", "boiling", "instant", "quick", "neutral", "light", "lite", "dark", "yellow", "brown", "high"
    ]

    /// Words for the shape or part a food is cut as: "salmon fillets" is salmon, "broccoli florets"
    /// broccoli. Dropped like a ``descriptors`` word, and the word before one is the food.
    static let shapes: Set<String> = [
        "fillet", "filet", "floret", "clove", "leaf", "sprig", "stalk", "spear", "piece", "chunk", "strip", "cube", "slice", "tail", "cob", "ear",
        "kernel", "head", "bulb", "pod", "thread", "wedge", "link", "ball", "block", "crumble", "shred", "round", "stick", "pouch", "punnet", "nest", "ring", "bunch", "rack", "wrapper", "sheet", "tray", "wheel", "shot", "bit"
    ]

    /// Colours of chocolate, each a food of its own, never left out (the owner, 2026-12-03). FROZEN ENGLISH MATCHING INPUTS.
    static let chocolateColours: Set<String> = [
        "white", "milk", "dark", "semisweet", "ruby", "blond", "blonde", "gold", "golden", "caramelized", "caramelised"
    ]
    /// What else may stand before it. FROZEN ENGLISH MATCHING INPUTS.
    static let chocolateKinds: Set<String> = ["bittersweet", "unsweetened", "sweet", "toasted", "roasted"]
    /// What chocolate is sold as. FROZEN ENGLISH MATCHING INPUTS.
    static let chocolateForms: Set<String> = chocolatePieces.union([
        "chip", "baking", "melting", "melt", "wafer", "callet", "disc", "disk", "button", "pistole", "feve", "morsel", "candy"
    ])
    /// Pieces of it that name no other food. FROZEN ENGLISH MATCHING INPUTS.
    static let chocolatePieces: Set<String> = ["bar", "chunk", "square", "block", "piece"]
    /// Words for a milk without fat, which USDA calls nonfat. FROZEN ENGLISH MATCHING INPUTS.
    static let leanMilk: Set<String> = ["skim", "skimmed"]

    /// Shapes a food is cut or broken into. FROZEN ENGLISH MATCHING INPUTS.
    static let cutShapes: Set<String> = ["chunk", "strip", "cube", "piece", "crumble", "shred", "wedge", "ring", "slice"]
    /// Last words of foods that are poured or spread, never cut. FROZEN ENGLISH MATCHING INPUTS.
    static let neverCut: Set<String> = [
        "sauce", "paste", "mustard", "ketchup", "mayonnaise", "mayo", "honey", "syrup", "oil", "milk", "cream", "jam", "jelly", "juice", "vinegar", "broth", "stock", "water", "spread",
        "dressing", "salsa", "soy"
    ]

    /// Forms of a spice: "cumin powder" and "ground cumin" are the spice cumin. One may be left unsaid
    /// only by a spice row, so "garlic powder" is never raw garlic.
    static let spiceForms: Set<String> = [
        "ground", "powder", "powdered", "flake", "crushed", "cracked", "whole", "granulated", "seed", "pod", "thread", "dried", "dry",
        "rubbed"
    ]

    /// Foods that are nothing without the word before them: "harissa paste" with an unknown "harissa" is
    /// not any paste.
    static let carriers: Set<String> = [
        "paste", "sauce", "powder", "seasoning", "mix", "oil", "juice", "syrup", "spread", "dip", "dressing", "extract", "vinegar",
        "spice", "blend", "base", "water", "drink", "seed", "marinade", "glaze", "rub", "flake", "chip", "snack", "bar", "kit",
        "topping", "filling", "concentrate", "bouillon", "soup", "salad", "bowl", "wrap", "sandwich", "pizza", "roll", "substitute",
        "sweetener", "supplement", "nut", "bean", "cracker", "cereal", "cookie", "candy", "noodle", "bread", "bun", "cheese", "fish",
        "meat", "steak", "squash", "pepper", "fruit", "vegetable", "berry", "lettuce", "pudding", "jelly", "ice", "tea", "protein", "shake", "cake", "gum"
    ]
    /// Dishes a line may name by their own word, which lets a dish row answer.
    static let dishNouns: Set<String> = [
        "burger", "hamburger", "cheeseburger", "pizza", "sandwich", "taco", "burrito", "sushi", "ramen", "lasagna", "curry", "stew",
        "casserole", "enchilada", "gyro", "salad", "nacho", "quesadilla", "soup", "chili", "hummus", "guacamole", "coleslaw", "meatball",
        "dumpling", "potsticker", "falafel", "tamale", "kimchi", "fry", "tortellini"
    ]

    /// Words for a broth, whose rows USDA files as soups ("Soup, chicken broth, ready-to-serve").
    static let broths: Set<String> = ["broth", "stock", "bouillon", "consomme"]

    /// First name segments that only say what kind of thing the next segment names, for a food named by
    /// its kind alone ("worcestershire" is "Sauce, worcestershire"). Never a class whose member is a
    /// flavour of it (a soup, a bread, a cookie).
    static let kindSegments: Set<String> = [
        "sauce", "salad dressing", "cream", "seasoning mix", "sausage", "snack", "sweetener", "oil", "fat", "noodle", "pasta", "beverage",
        "roll", "luncheon meat", "candy", "syrup", "bread", "vinegar", "wheat flour", "soup"
    ]

    /// Words for a whole class of foods, whose rows are its members: "cheese" names no one cheese.
    static let classWords: Set<String> = [
        "cheese", "bread", "nut", "bean", "seed", "sauce", "cereal", "spice", "cookie", "candy", "seasoning", "bun", "roll", "cake", "meat",
        "dressing", "soup", "snack", "cracker", "chip", "juice", "syrup", "herb", "drink", "beverage", "berry", "noodle", "vegetable", "curd", "pastry", "dough", "crust", "pudding", "sweetener"
    ]
    /// Classes a colour alone does not name one of.
    static let colouredClasses: Set<String> = ["sauce", "pudding"]

    /// What a recipe makes as one of its parts.
    static let madeParts: Set<String> = ["sauce", "dressing", "dough", "crust", "soup", "pastry", "syrup", "cream", "marinade", "glaze"]

    /// Words of a name that mark a stand-in for the food, never the food unless the line says one.
    static let analogs: Set<String> = [
        "meatless", "imitation", "substitute", "vegetarian", "vegan", "veggie", "simulated", "artificial", "babyfood", "infant", "formula"
    ]

    // MARK: - A row's state

    /// Name words of a cooked, coated or ready-made row.
    static let cooked: Set<String> = [
        "cooked", "boiled", "baked", "roasted", "fried", "broiled", "braised", "stewed", "grilled", "steamed", "microwaved", "sauteed",
        "rotisserie", "simmered", "poached", "reheated", "heated", "scrambled", "breaded", "battered", "glazed", "blackened",
        "barbecue", "bbq", "barbecued", "mashed", "scalloped", "gratin", "browned", "omelet"
    ]
    /// Name words of a cooked row that is more than cooked: a plain row leads it.
    static let richlyCooked: Set<String> = ["fried", "breaded", "battered", "glazed", "barbecue", "bbq", "barbecued", "scalloped", "gratin", "omelet", "blackened", "scrambled"]
    /// Name words of a row with a coat or sauce on it.
    static let coated: Set<String> = ["breaded", "battered", "glazed", "barbecue", "bbq", "barbecued", "marinated", "stuffed", "sauced", "flavored"]
    /// Name words of a raw or not yet cooked row.
    static let uncooked: Set<String> = ["raw", "uncooked", "unprepared", "unheated", "unbaked", "dry"]
    /// Name words of a dried row.
    static let dried: Set<String> = ["dried", "dehydrated", "freeze", "powder", "flake", "sulfured", "jerky", "dry"]
    /// Name words of how a row is kept, which its state reads.
    static let kept: Set<String> = ["dried", "dehydrated", "freeze", "canned", "bottled", "frozen", "fresh"]
    /// Name words of a canned or bottled row.
    static let canned: Set<String> = ["canned", "bottled", "pickled", "jarred"]

    // MARK: - Where a row is filed

    /// Category words of assembled dishes and ready meals, matched against the normalized category.
    static let dishCategories: [String] = [
        "mixed dishes", "sandwiches", "burgers", "fried rice and lo chow mein", "egg rolls dumplings sushi", "burritos and tacos",
        "nachos", "stir fry and soy based sauce mixtures", "turnovers and other grain based items", "macaroni and cheese",
        "vegetable dishes", "legume dishes", "pizza", "fast foods", "meals entrees and side dishes", "restaurant foods",
        "ramen and asian broth based soups", "smoothies and grain drinks", "chicken patties nuggets and tenders", "fried vegetables",
        "french fries and other fried white potatoes", "coleslaw non lettuce salads", "lettuce and lettuce salads", "soups cream based",
        "stews", "antojitos", "tacos", "tortas", "egg dishes", "dishes", "pancakes waffles french toast", "vegetables on a sandwich"
    ]
    /// Categories of foods for infants, never a recipe's ingredient unless the line says so.
    static let infantCategories: [String] = ["baby food", "babyfood", "formula", "human milk", "baby juice", "baby water"]
    /// Category words of sausages and cold cuts, which are eaten as they are sold.
    static let curedMeatCategories: [String] = ["sausages", "luncheon", "cold cuts", "frankfurters"]
    /// Category words of meat, poultry and fish.
    static let meatCategories: [String] = [
        "poultry", "beef", "pork", "lamb", "veal", "finfish", "shellfish", "chicken", "turkey", "fish", "bacon", "liver", "game"
    ]
    /// Category words of drinks with alcohol, whose mixed and flavoured rows are named by a plain food
    /// ("Hard seltzer", "Cape Cod").
    static let alcoholCategories: [String] = ["liquor and cocktails", "fndds beer", "fndds wine"]
    /// Category words of sweets that are named by their flavour ("Candy, mint").
    static let candyCategories: [String] = ["candy not containing chocolate", "gelatins ices sorbets"]
    /// Category words of regional foods, which answer a recipe only where nothing else does.
    static let regionalCategories: [String] = ["spain", "mexico", "china", "vietnam", "american indian"]
    /// Category words of vegetables and fruit.
    static let produceCategories: [String] = [
        "vegetable", "fruit", "tomatoes", "carrots", "onions", "corn", "cabbage", "broccoli", "spinach", "lettuce", "string beans",
        "potatoes", "apples", "bananas", "berries", "melons", "peaches", "pears", "pineapple", "grapes", "mango"
    ]
    /// Categories of the herbs and spices.
    static let spiceCategories: Set<String> = ["spices and herbs", "herbs spices", "herbs spices extracts"]

    /// How a name says the skin comes with the food or is off it; a name that says "skin" otherwise is the
    /// skin alone.
    static let skinPhrases = ["with skin", "without skin", "and skin", "includes skin", "skin not eaten", "skin eaten", "no skin", "skin on", "skin removed", "or skin"]

    /// Cuts of a bird bought with their skin; the others are bought without.
    static let skinOnCuts: Set<String> = ["wing", "drumstick", "leg"]
    /// Words that say a food named as meat is made of plants.
    static let plantWords: Set<String> = [
        "beyond", "impossible", "vegan", "vegetarian", "veggie", "meatless", "plantbased", "chikn", "gardein", "quorn", "tofurky", "soyrizo"
    ]
    /// Two words that say the same together.
    static let plantPairs: [Set<String>] = [["plant", "based"], ["meat", "free"], ["chick", "n"]]

    /// Whether a line's words say its food is made of plants.
    static func saysPlantBased(_ words: Set<String>) -> Bool {
        !plantWords.isDisjoint(with: words) || plantPairs.contains { $0.isSubset(of: words) }
    }

    /// Animals a line may name.
    static let animals: Set<String> = ["beef", "pork", "lamb", "veal", "chicken", "turkey", "duck", "goose", "bison", "venison", "goat", "ham", "buffalo", "elk"]
    /// Birds sold whole.
    static let birds: Set<String> = ["chicken", "turkey", "duck", "goose", "hen"]
    /// Cuts that are beef when a line names no animal.
    static let beefCuts: Set<String> = [
        "sirloin", "ribeye", "flank", "skirt", "chuck", "rump", "topside", "brisket", "porterhouse", "hanger", "steak", "steaks", "london", "round", "denver", "tri", "oxtail", "oxtails"
    ]
    /// Cuts that are pork when a line names no animal.
    static let porkCuts: [Set<String>] = [["baby", "back", "ribs"], ["baby", "back", "rib"]]

    /// The animal a bare cut is of, or nil.
    static func animal(ofCutIn words: Set<String>) -> String? {
        guard animals.isDisjoint(with: words), sea.isDisjoint(with: words) else { return nil }
        if porkCuts.contains(where: { $0.isSubset(of: words) }) { return "pork" }
        return beefCuts.isDisjoint(with: words) ? nil : "beef"
    }

    /// Fish and shellfish a steak may be cut of, which is then no beef.
    static let sea: Set<String> = ["fish", "tuna", "salmon", "swordfish", "halibut", "cod", "shark", "marlin", "trout", "ahi", "snapper", "monkfish"]

    /// Words a row may not say when the line says another of its kind.
    static let opposites: [String: Set<String>] = [
        "dark": ["light", "white"], "light": ["dark", "regular"], "white": ["dark", "brown", "red", "black"], "red": ["white", "green"],
        "brown": ["white"], "black": ["white"], "yellow": ["white", "red"], "sweetened": ["unsweetened"], "unsweetened": ["sweetened"],
        "full": ["nonfat", "lowfat", "reduced", "skim", "low", "light"], "dry": ["sweet"]
    ]

    /// Foods bought by weight with a shell or bone a catalog row leaves out.
    static let boughtWithWaste: Set<String> = [
        "clam", "mussel", "oyster", "wing", "rib", "oxtail", "shank", "crab", "crayfish", "crawfish", "drumstick", "quarter", "hock", "trotter"
    ]
    /// What a whole bird's name may say beside the bird.
    static let wholeBirdWords: Set<String> = ["whole", "roasting", "broiler", "fryer", "frying", "roaster", "young", "fresh", "raw", "organic", "small", "large", "medium"]
    /// Words that say the shell or bone is off.
    static let wasteGone: Set<String> = [
        "meat", "boneless", "shelled", "shucked", "canned", "fillet", "eye", "eyes", "prime", "cooked", "shredded", "diced", "cubed", "sliced", "ground", "minced",
        "pulled", "imitation", "lump", "claw", "deli", "rotisserie", "strips", "tenders"
    ]

    /// What a food comes in with its liquid.
    static let liquidContainers: Set<String> = ["can", "cans", "tin", "tins", "jar", "jars"]
    /// How a line says a bird comes without its skin or bone.
    static let skinlessWords: Set<String> = ["skinless", "boneless"]
    /// Words of a herb's leaf beside its seed ("Dill weed, fresh" beside dill seed).
    static let leafSigns: Set<String> = ["fresh", "leaf", "weed", "raw"]
    /// How a name says a fruit or vegetable is peeled.
    static let skinlessPhrases = ["raw without skin", "without skin raw", "peeled raw"]

    // MARK: - Words that keep a row plain

    /// Words a reference name may add to the food's words and still name the plain food.
    static let plainWords: Set<String> = [
        "raw", "fresh", "uncooked", "unprepared", "unheated", "dry", "ripe", "mature", "seed", "year", "average", "include",
        "food", "for", "usda", "distribution", "program", "all", "commercial", "variety", "common", "type", "grade", "with", "without",
        "domesticated", "skin", "peel", "salt", "added", "no", "not", "and", "or", "of", "flesh", "regular", "whole", "from", "portion", "bulb",
        "top", "peeled", "domestic", "imported", "nfs", "ns", "to", "as", "in", "the", "a", "only", "meat", "separable", "lean", "fat",
        "trimmed", "choice", "select", "retail", "part", "cut", "boneless", "skinless", "bone", "out", "us", "broiler", "fryer", "fl",
        "mixed", "species", "composite", "plain", "original", "natural", "salted", "unsalted", "enriched", "unenriched", "bleached",
        "unbleached", "prepared", "commercially", "ready", "serve", "table", "salad", "cooking", "granulated", "bouillon",
        "sliced", "diced", "grated", "shredded", "crushed", "cubed", "approximately", "root", "leaf", "drained", "cooked", "boiled", "frozen",
        "solid", "summer", "s", "liquid", "unspecified", "household", "fortified", "vitamin", "d", "e", "made", "cured", "fluid", "season"
    ]

    /// Words that make a row a flavour of the food ("Yogurt, Greek, low fat milk, fruit"; "baking powder,
    /// low-sodium"): a row without one leads it.
    static let flavours: Set<String> = [
        "fruit", "flavor", "flavored", "honey", "chocolate", "vanilla", "strawberry", "vegetable", "chicory", "maple", "sodium", "sweetened"
    ]

    /// First name segments that only file a food under its group ("Spices, pepper, black"): their words
    /// add nothing to the food's name.
    static let groupSegments: Set<String> = [
        "alcoholic beverage", "beef", "beverage", "cabbage", "candy", "cereal", "cheese", "chicken", "crustacean", "duck", "egg",
        "fish", "game meat", "lamb", "leavening agent", "lettuce", "melon", "mollusk", "mushroom", "nut", "onion", "pepper", "pork",
        "seaweed", "seed", "spice", "squash", "turkey", "veal", "sauce", "oil", "soup", "bean", "syrup", "sweetener", "sugar",
        "leavening agents"
    ]

    /// Words USDA's second row of a food may add beside the first's and still be that food, when their
    /// nutrition agrees: how it is kept or which milk it is made of, never a flavour.
    static let twinWords: Set<String> = [
        "milk", "low", "lowfat", "nonfat", "skim", "reduced", "creamed", "full", "clarified", "toasted", "shelf", "stable",
        "refrigerated", "unsweetened", "dried", "kernel", "cob", "off", "white", "wheat", "whipping", "large", "small", "curd", "industry", "added", "shoyu"
    ]
    /// What may follow a cut's name in its segment ("tri-tip roast").
    static let cutFollowers: Set<String> = ["roast", "steak", "meat", "chop", "portion", "end", "cut", "for", "piece", "boneless", "blade", "fillet", "crosscut", "raw", "bone", "or"]
    /// Kinds of cut.
    static let cutKinds: Set<String> = ["steak", "roast", "chop", "cutlet", "rib"]
    /// Beef cuts that are ground.
    static let groundCuts: Set<String> = ["round", "chuck", "sirloin"]
    /// How meat is ground or any food cooked: words that name no food alone ("1 lb ground").
    static let nameless: Set<String> = ["ground", "minced", "broil", "broiled", "grilled", "baked", "boiled", "fried", "braised", "roasted", "liquid"]
    /// Shapes a bare count counts though they come before the food ("4 leaves of lettuce").
    static let countedShapes: Set<String> = ["leaf", "stalk", "spear", "floret", "wedge", "sprig"]
    /// Shapes that may be another food ("fish balls", "mustard leaves", "onion rings").
    static let doubtfulShapes: Set<String> = ["leaf", "ball", "pod", "stick", "head", "ring", "sheet", "wrapper", "steak", "bit"]
    /// Parts of an animal that are not its meat.
    static let animalParts: Set<String> = [
        "liver", "kidney", "heart", "tongue", "brain", "gizzard", "giblet", "tripe", "foot", "feet", "neck", "roe", "head", "tail", "lung", "spleen",
        "pancrea", "thymus", "chitterling", "stomach", "ear", "jowl", "blood", "marrow", "egg"
    ]
    /// Parts of a plant one word may mean.
    static let plantParts: Set<String> = ["leaf", "root", "grain", "flour", "shoot", "flower"]
    /// The parts a greengrocer sells.
    static let freshParts: Set<String> = ["leaf", "root"]
    /// The parts a recipe measures dry.
    static let milledParts: Set<String> = ["grain", "flour"]
    /// Seas a fish's name states.
    static let oceans: Set<String> = ["atlantic", "pacific"]
    /// Groups whose members carry another food's name, and the members that are named without the group:
    /// "Egg, chicken" is no chicken and "Cabbage, mustard" no mustard, but "yolk" is the egg's.
    static let namingGroups: [String: Set<String>] = [
        "egg": ["yolk", "white"], "fat": [], "cabbage": ["bok", "choy", "napa", "savoy", "kimchi", "kohlrabi"],
        "squash": ["zucchini", "butternut", "acorn", "crookneck", "hubbard", "kabocha", "delicata", "pattypan", "straightneck", "winter", "summer"]
    ]
    /// Meat words that are no cut by themselves.
    static let notCuts: Set<String> = ["half", "whole", "piece", "part", "lean", "fat", "bone", "skin", "center", "cut", "end", "and"]
    /// What "with" may open in a name and still belong to the food ("Apples, raw, with skin").
    static let keptTails: Set<String> = ["skin", "peel", "salt", "added", "bone", "rind", "liquid", "juice", "seeds", "or"]

    /// What ends a row's words for what the food is filled with ("pasta with cheese filling"), which are its kind.
    static let fillingTail = "filling"
    /// Words that say a mix was made ready to eat, which USDA writes in a segment of their own.
    static let madeReady: Set<String> = ["prepared"]

    /// Words a typed word is never corrected to: they fill names and are no food.
    static let fillers: Set<String> = joiners.union([
        "serving", "product", "style", "other", "than", "includes", "include", "food", "type", "size", "made", "brand", "home", "recipe",
        "restaurant", "fast", "commodity", "school", "lunch", "unknown", "specified", "form", "kind", "based", "added", "serve",
        "ready", "average", "year", "distribution", "program", "separable", "trimmed", "choice", "select", "approximately",
        "part", "retail", "cut", "half", "style", "flavor", "flavored", "artificial", "various", "assorted", "chain", "been"
    ])
}
