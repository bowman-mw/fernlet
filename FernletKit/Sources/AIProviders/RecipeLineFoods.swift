// RecipeLineFoods.swift
// AIProviders
//
// The food a recipe line names (2026-12-02): its words without how it is cut, cooked or kept, without the
// notes, tags and brands around it, and the first of "X or Y". What is taken off and says the food's state
// ("cooked rice", "flour (sifted)") is remembered beside the name. Before, "2 tbsp butter divided",
// "finely grated Parmesan" and "@fairlife milk" were searched as written and matched nothing.
//
// Words that ARE the food stay: ground beef, crushed tomatoes, whole milk, brown sugar, sun-dried tomatoes.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeLineFoods` pins them.

import Foundation
import FernletDomainModel

/// Reads a food's name out of a recipe line. See the file header.
nonisolated enum RecipeLineFoods {
    /// How a food is cut, cleaned or kept, at either end of its name. Never what it is.
    static let preparation: Set<String> = [
        "chopped", "minced", "diced", "sliced", "grated", "shredded", "crushed", "cracked", "peeled", "deveined", "rinsed", "drained", "halved", "quartered",
        "divided", "beaten", "melted", "softened", "cubed", "packed", "boneless", "skinless", "trimmed", "washed", "cleaned", "torn", "crumbled", "julienned", "shaved",
        "sifted", "chilled", "strained", "stemmed", "hulled", "cored", "thawed", "defrosted", "pitted", "seeded", "deseeded", "toasted", "warmed", "heated", "juiced", "zested",
        "squeezed", "picked", "slivered", "mashed", "ripe", "organic", "reserved", "cold", "warm", "lukewarm", "room-temperature", "bite-sized", "thick-cut", "thin-cut",
        "fresh", "frozen", "dried", "raw", "cooked", "uncooked", "canned", "tinned", "jarred", "unpeeled", "undrained", "separated", "leftover", "good-quality",
        "quality", "large", "medium", "small", "thinly", "thickly", "finely", "roughly", "coarsely", "freshly", "lightly", "loosely", "firmly", "tightly", "gently", "well",
        "heaping", "heaped", "rounded", "scant", "level", "patted", "split", "pulled", "spiralized", "skin-on", "bone-in", "skin-off", "overripe", "medium-sized", "large-sized", "small-sized", "medium-size", "large-size", "small-size", "medium-large", "loosely-packed", "firmly-packed", "tightly-packed", "lightly-packed", "freshly-grated", "finely-chopped", "finely-grated", "roughly-chopped", "thinly-sliced", "smashed"
    ]
    /// Adverbs that only say how the cutting after them is done.
    static let adverbs: Set<String> = [
        "finely", "roughly", "coarsely", "freshly", "thinly", "thickly", "lightly", "loosely", "firmly", "tightly", "very", "well", "gently", "good", "nicely"
    ]
    /// Words that join two preparations, left at an end once one is taken off.
    static let joins: Set<String> = ["and", "&", "or", "then", "of", "a", "an", "the", "some", "your", "my", "more", "extra", "with", "in", "to", "for", "but", "-", "–", "+", "/"]
    /// Words that open a name without being any of it.
    static let openers: [String] = [
        "optional:", "optional", "of ", "some ", "a little bit of ", "a little ", "a bit of ", "enough ", "plus ", "additional ", "i added extra ", "i added ", "i used ", "i use ",
        "a ", "an ", "the ", "more ", "each ", "your favourite brand of ", "your favorite brand of ", "your favourite ", "your favorite ", "un poco de "
    ]
    /// Names kept whole although their first word is a preparation: the two words are the food.
    static let wholeNames: [String] = [
        "crushed tomato", "crushed pineapple", "crushed red", "crushed chil", "crushed ice", "shredded wheat", "shredded coconut", "minced beef", "minced meat",
        "minced pork", "minced lamb", "minced turkey", "minced chicken", "mashed potato", "mashed sweet potato", "hot sauce", "hot dog", "hot chocolate", "hot cocoa", "hot pepper", "hot chil",
        "hot honey", "hot paprika", "hot italian", "hot mustard", "hot smoked", "cold brew", "cold cut", "cold-pressed", "cold pressed", "small curd", "large curd", "medium grain",
        "medium-grain", "medium firm", "medium roast", "medium cheddar", "medium sharp", "medium salsa", "toasted sesame", "split pea", "split lentil", "split chickpea", "pulled pork", "dried beef", "dried minced", "raw sugar", "raw cacao", "raw honey",
        "cracked wheat", "large shell", "toasted coconut", "cooked ham", "slivered almond"
    ]
    /// Words after a food's name that end it: a note, a purpose, what it is cut into.
    static let tails: [String] = [
        #"\s+plus\s+[\d½¼¾⅓⅔⅛][\d\s./½¼¾⅓⅔⅛]*\s*(?:tsps?|tbsps?|teaspoons?|tablespoons?|cups?|g|ml|oz|cdas?|cditas?)\.?$"#,
        #"\s+(?:plus|\+|and|&)\s+(?:a\s+(?:little|bit|few|touch)\s+)?(?:more|extra|additional)\b.*$"#,
        #"\s+(?:or|and)\s+(?:as\s+needed|to\s+taste|more(?:\s+to\s+taste)?|less|similar|equivalent|any\s+.*)$"#,
        #"\s+(?:as|if)\s+(?:needed|desired|required|necessary|preferred|you\s+like)\b.*$"#,
        #"\s+to\s+(?:taste|serve|garnish|finish|fry|deglaze|make|loosen|cook|coat|grease|top|drizzle|season|thin|thicken|brush|cover|decorate|bind|dust|sprinkle|bake|spray|roast|saut[eé]|assemble|your|use|go|dip|cut|fill|stir|add|melt)\b.*$"#,
        #"\s+for\s+\p{L}.*$"#,
        #"\s+(?:at\s+)?room\s+temp(?:erature)?\b.*$"#,
        #"\s+(?:cut|sliced|chopped|broken|torn|shredded|separated|divided|halved|split|diced|minced|mashed|cubed|peeled|grated|crushed|pulled|drained|rinsed|melted|softened|mixed|thawed|dissolved|soaked|stirred|whisked|crumbled|blended|combined)\s+(?:in|into|to|from|on|up|with|and|lengthwise|crosswise|thin|thinly|thick|small|finely|roughly|for|off|at|over|through|if)\b.*$"#,
        #"\s+such\s+as\b.*$"#, #"\s+like\s+\p{Lu}.*$"#, #"\s+on\s+the\s+vine\b.*$"#, #"\s+\(?optional\)?\s*$"#, #"\s+of\s+course$"#, #"\s+(?:i|we)\s+(?:used?|like|love|prefer)\b.*$"#,
        #"\s+from\s+(?:the|a)\s+(?:can|jar|packet|tin|store|freezer)\b.*$"#, #"\s+in\s+total\b.*$"#, #"\s+about\s+\d.*$"#, #"\s+with\s+(?:the\s+)?(?:skin|bone|stem|tops?|rind)s?\b.*$"#,
        #"\s+(?:leaves|leaf)\s+only$"#, #"\s+al\s+gusto$"#, #"\s+para\s+(?:servir|decorar|adornar)$"#
    ]
    /// Two-word notes taken off either end.
    static let phrases: [String] = ["room temperature", "room temp", "thick cut", "thin cut", "bite sized", "bite size", "good quality", "high quality", "freshly squeezed", "cold pressed extra"]
    /// Most words taken off one end (R2).
    static let maxDrops = 8

    /// A food's name and what the line says of its state.
    struct Reading: Equatable, Sendable {
        /// The name the catalog is searched for.
        var name: String
        /// Its state.
        var states: Set<RecipeFoodState>
    }

    /// The food `text` (a line after its amount) names.
    static func reading(_ text: String, languages: InputLanguages) -> Reading {
        // "5 g instant yeast or 12 g cake yeast": the second choice, with an amount of its own, is not this one.
        // "tomatoes sun dried", "tomato, sun dried": what it is, not what was done to it.
        let said = RecipeLineText.replacing(#"^(.+?\p{L}),?\s+(sun|oven|freeze)[\s-]dried$"#, in: text, with: "$2-dried $1")
        let chosen = RecipeLineText.replacing(#"\s+or\s+(?:about\s+)?\d[\d./½¼¾]*\s*\p{L}.*$"#, in: said, with: "")
        // "soft butter" is butter; a soft cheese is a cheese of its own.
        let softened = RecipeLineText.replacing(#"\bsoft\s+(?=(?:(?:un)?salted\s+)?butter\b)"#, in: chosen, with: "")
        // "150g noodles, cooked according to the packet" is 150 g of dry noodles.
        let text = RecipeLineText.replacing(#"\s*[,(–-]?\s*(?:cooked|boiled|prepared)\s+(?:according\s+to|as\s+per|per|following|as\s+directed)\b.*$"#, in: softened, with: "")
        // What it is suitable for ("… for eating raw") is not its state.
        let states = states(in: text.range(of: RecipeWebImporter.suitabilityTail, options: .caseInsensitive).map { String(text[..<$0.lowerBound]) } ?? text)
        var name = choiceAfterDash(withoutMarks(text))
        name = RecipeLineText.replacing(#"\s*[(\[][^()\[\]]*[)\]]"#, in: name, with: " ")
        name = RecipeLineText.replacing(#"\s+[(\[][^()\[\]]*$"#, in: name, with: "")
        name = RecipeLineText.replacing(#"(?<=\S)\s+[-–—]\s*(?=[\p{L}\d]).*$"#, in: name, with: "")
        name = name.split(separator: " ").joined(separator: " ")
        name = RecipeWebImporter.foodSegment(of: name)
        if let tail = name.range(of: RecipeWebImporter.suitabilityTail, options: .caseInsensitive) { name = String(name[name.startIndex..<tail.lowerBound]) }
        name = withoutTails(withoutOpeners(name, languages: languages))
        name = RecipeLineText.replacing(#"^(?:boiling|hot|iced?|ice-cold)\s+(?=(?:water|milk|stock|broth|coffee)\b)"#, in: name, with: "")
        name = withoutPreparation(name)
        name = firstChoice(name)
        name = withoutPreparation(withoutBrand(name))
        name = RecipeWebImporter.droppingDryBeforeWine(trimmed(name))
        name = withoutHerbLeaves(respelled(name))
        return Reading(name: withLeanRatio(name, of: text), states: name.isEmpty ? [] : states)
    }

    // MARK: - States

    /// Words that say a food's state. FROZEN.
    static let stateWords: [String: RecipeFoodState] = [
        "cooked": .cooked, "uncooked": .uncooked, "raw": .raw, "dry": .dry, "dried": .dried, "fresh": .fresh, "frozen": .frozen, "canned": .canned, "tinned": .canned,
        "drained": .drained, "melted": .melted
    ]
    /// Words before a state that make it another thing ("sun-dried", "pat dry"). FROZEN.
    static let stateBlockers: Set<String> = ["sun", "freeze", "pat", "patted", "squeezed", "oven", "extra", "un", "towel", "until", "not"]
    /// Foods whose "dry" is a kind, not a state. FROZEN.
    static let dryKinds: Set<String> = ["wine", "vermouth", "sherry", "marsala", "mustard", "champagne", "cider", "riesling", "prosecco", "cava", "rub", "yeast", "powder", "seasoning", "mix"]

    /// The states `text` says, wherever it says them.
    static func states(in text: String) -> Set<RecipeFoodState> {
        let words = LanguagePack.folded(text).split { !$0.isLetter }.map(String.init)
        var found: Set<RecipeFoodState> = []
        for (index, word) in words.enumerated() {
            guard let state = stateWords[word] else { continue }
            let before = index > 0 ? words[index - 1] : ""
            guard !stateBlockers.contains(before) else { continue }
            if state == .dry, words.contains(where: { dryKinds.contains($0) }) { continue }
            found.insert(state)
        }
        return found
    }

    /// Whether the food in a can is canned food: a drink's can only holds it.
    static func isCannedFood(_ name: String) -> Bool {
        !LanguagePack.folded(name).split(separator: " ").contains { RecipeCountNoun.cannedDrinks.contains(String($0)) }
    }

    // MARK: - Marks and notes

    /// `text` without links, tags, handles, emoji and a macros tail.
    static func withoutMarks(_ text: String) -> String {
        var name = RecipeLineText.withoutEmoji(text)
        name = RecipeLineText.replacing(#"\s*(?:https?://|www\.)\S+"#, in: name, with: "")
        name = RecipeLineText.replacing(#"(?:^|\s)[#@][\p{L}\p{N}_.]+"#, in: name, with: " ")
        if let range = RecipeLineText.range(of: #"\s*[-–—|]\s*\d[\d.,]*\s*(?:g|kcal|cals?|calories|%)?\b.*$"#, in: name, caseless: true),
           RecipeLineNoise.isMacros(String(name[range].drop { "-–—| ".contains($0) })) {
            name = String(name[name.startIndex..<range.lowerBound])
        }
        return RecipeLineText.replacing(#"\s+\d[\d.,]*\s*(?:kcal|cals?|calories)\b.*$"#, in: name, with: "")
    }

    /// `name` without the marks and spaces at its ends.
    static func trimmed(_ name: String) -> String {
        name.trimmingCharacters(in: CharacterSet(charactersIn: " \t-–—|*•·.,;:/+&=~>\"“”").union(.whitespacesAndNewlines))
    }

    private static func withoutOpeners(_ name: String, languages: InputLanguages) -> String {
        let all = openers + languages.packs.flatMap(\.quantityConnectors).map { $0 + " " }
        var rest = name.trimmingCharacters(in: .whitespaces)
        // R2: a name opens with a few such words at most.
        for _ in 0..<maxDrops {
            let lower = rest.lowercased()
            guard let opener = all.first(where: { lower.hasPrefix($0) }), rest.count > opener.count + 1 else { break }
            if opener == "more " || opener == "a ", rest.count < opener.count + 3 { break }
            if opener == "optional", rest.dropFirst(opener.count).first?.isLetter == true { break }
            let cut = rest.dropFirst(opener.count).trimmingCharacters(in: .whitespaces)
            guard cut.contains(where: \.isLetter) else { break }
            rest = cut
        }
        return rest
    }

    private static func withoutTails(_ name: String) -> String {
        var rest = name
        // R2: a fixed list.
        for tail in tails {
            let cut = RecipeLineText.replacing(tail, in: rest, with: "")
            if cut.contains(where: \.isLetter) { rest = cut }
        }
        return rest
    }

    // MARK: - Preparation

    /// `name` without the preparation it opens or ends with, as long as a food is left.
    static func withoutPreparation(_ name: String) -> String {
        var words = trimmed(name).split(separator: " ").map(String.init)
        // R2: at most `maxDrops` from each end.
        for _ in 0..<maxDrops {
            guard words.count > 1, !isWhole(words), let first = words.first.map(bare) else { break }
            if phrases.contains(where: { opens(words, with: $0) }), words.count > 2 { words.removeFirst(2); continue }
            let leads = preparation.contains(first) || (joins.contains(first) && first != "extra" && first != "of" && first != "your" && first != "more")
            guard leads, keepsAFood(Array(words.dropFirst())) else { break }
            words.removeFirst()
        }
        for _ in 0..<maxDrops {
            guard words.count > 1, let last = words.last.map(bare) else { break }
            if phrases.contains(where: { ends(words, with: $0) }), words.count > 2 { words.removeLast(2); continue }
            guard preparation.contains(last) || joins.contains(last) || last == "optional" || last == "each" || last == "total" || last.isEmpty,
                  keepsAFood(Array(words.dropLast())), !(last == "minced" && meats.contains(bare(words[words.count - 2]))) else { break }
            words.removeLast()
        }
        return trimmed(words.joined(separator: " "))
    }

    /// Meats whose "minced" is the food ("500g beef minced"). FROZEN.
    static let meats: Set<String> = ["beef", "pork", "lamb", "turkey", "veal", "meat"]

    private static func bare(_ word: String) -> String {
        LanguagePack.folded(word).trimmingCharacters(in: CharacterSet(charactersIn: ",.;:()*"))
    }

    private static func isWhole(_ words: [String]) -> Bool {
        let folded = LanguagePack.folded(words.joined(separator: " "))
        return wholeNames.contains { folded.hasPrefix($0) }
    }

    private static func opens(_ words: [String], with phrase: String) -> Bool {
        LanguagePack.folded(words.joined(separator: " ")).hasPrefix(phrase + " ")
    }

    private static func ends(_ words: [String], with phrase: String) -> Bool {
        LanguagePack.folded(words.joined(separator: " ")).hasSuffix(" " + phrase)
    }

    /// Whether some word left is more than a preparation or a joining word.
    private static func keepsAFood(_ words: [String]) -> Bool {
        words.contains { word in
            let plain = bare(word)
            return plain.count > 1 && !preparation.contains(plain) && !joins.contains(plain) && !adverbs.contains(plain)
        }
    }

    // MARK: - Choices, brands and slips

    /// Head nouns the two sides of an "or" share ("fontina or Swiss cheese"). FROZEN.
    static let sharedHeads: Set<String> = [
        "cheese", "oil", "stock", "broth", "vinegar", "wine", "milk", "sugar", "flour", "beans", "bean", "lettuce", "onion", "onions", "pepper", "peppers", "rice", "salt", "mustard",
        "potatoes", "potato", "pasta", "noodles", "bread", "mince", "meat", "seeds", "nuts", "paprika", "tomatoes", "sausage", "sausages", "yogurt", "yoghurt", "chips", "powder", "sauce", "paste", "thighs",
        "breasts", "steak", "steaks", "chocolate", "cabbage", "apples", "apple", "syrup", "butter", "flakes", "tortillas"
    ]
    /// Words that are a food alone, so nothing is shared with the other side ("butter or olive oil"). FROZEN.
    static let wholeFoods: Set<String> = [
        "butter", "milk", "cream", "ghee", "water", "shallot", "shallots", "margarine", "lard", "mayo", "mayonnaise", "yogurt", "yoghurt", "honey", "salt", "sugar", "ketchup", "parsley",
        "cilantro", "basil", "oil", "spray", "tallow", "shortening", "bacon", "ham", "chicken", "turkey", "beef", "pork", "shrimp", "prawns", "tofu", "feta", "spinach", "kale", "thyme", "rosemary", "oregano", "leek", "leeks",
        "lemon", "lime", "stock", "broth", "tamari", "dashi", "rice", "pasta", "spaghetti", "penne", "linguine", "macaroni", "cornstarch", "cornflour", "vinegar", "wine", "beer", "legs", "breasts", "thighs", "onion", "onions", "garlic"
    ]

    /// The first of "X or Y" and "X/Y", with the head noun the two share.
    static func firstChoice(_ name: String) -> String {
        let pattern = #"^(.*?\p{L}[\p{L}'’.%-]*)\s*(?:\s+(?:and/or|or)\s+|/)\s*(\p{L}.*)$"#
        // Longer than any line no choice is looked for: the pattern tries every letter as the last before one.
        guard !RecipeLineText.isProse(name), let found = RecipeLineText.groups(pattern, in: name), let first = found[1], let second = found[2] else { return name }
        let own = first.split(separator: " ").map(String.init)
        let other = second.split(separator: " ").map(String.init)
        guard let lastOwn = own.last.map(bare), let head = other.last.map(bare) else { return name }
        // "1/2 and 1/2" and "half/half" are no choice.
        guard lastOwn != "half", lastOwn.count > 1 else { return name }
        let shares = other.count >= 2 && sharedHeads.contains(head) && lastOwn != head
        let complete = wholeFoods.contains(lastOwn) && !((head == "stock" || head == "broth" || head == "mince" || head == "thighs" || head == "breasts") && meatsAndFowl.contains(lastOwn))
        guard shares, !complete, let noun = other.last else { return trimmed(first) }
        return trimmed(first + " " + noun)
    }

    /// "chops — loin, leg or shoulder" is the first of the kinds behind the dash: "loin chop".
    static func choiceAfterDash(_ name: String) -> String {
        // Each piece opens with its comma, so a list is taken apart one way only.
        guard name.range(of: " or ", options: .caseInsensitive) != nil,
              let found = RecipeLineText.groups(#"^(\p{L}{3,}?)s?\s+[—–-]\s+(\p{L}[\p{L} ]{1,30}?)(?:,[\p{L} ]+)*\s+or\s+[\p{L} ]++(?:,.*)?$"#, in: name),
              let food = found[1], let first = found[2] else { return name }
        return first + " " + food
    }

    /// Animals whose stock or mince an "or" may share. FROZEN.
    static let meatsAndFowl: Set<String> = ["chicken", "beef", "turkey", "pork", "lamb", "veal", "vegetable", "fish"]

    /// Possessives that are the food's own word, not a brand ("baker's chocolate", "goat's cheese"). FROZEN.
    static let ownPossessives: Set<String> = [
        "confectioner", "confectioners", "baker", "bakers", "goat", "goats", "sheep", "cow", "cows", "lady", "farmer", "farmers", "shepherd", "brewer", "brewers", "devil", "hunter", "butcher", "chef",
        "bird", "birds", "pig", "lamb", "ewe", "buffalo", "dog", "general", "granny", "reese", "mother", "grandma", "bragg", "pot", "elephant", "nature"
    ]

    /// `name` without a brand's possessive in front ("Corner Shop's smoked cheddar").
    static func withoutBrand(_ name: String) -> String {
        guard let found = RecipeLineText.groups(#"^((?:\p{Lu}[\p{L}&.]*\s+){0,2})(\p{Lu}[\p{L}]*)['’]s\s+(\S.*)$"#, in: name, caseless: false),
              let owner = found[2], let rest = found[3], !ownPossessives.contains(LanguagePack.folded(owner)) else { return name }
        // One made-up word is the brand's product, not a food ("Frank's RedHot").
        guard rest.contains(" ") || !RecipeLineText.has(#"\p{Ll}\p{Lu}"#, in: rest, caseless: false) else { return name }
        return rest
    }

    /// Real words a spelling check cannot see, right only beside the word that tells: the pattern and what
    /// it means. FROZEN.
    static let realWordSlips: [(pattern: String, meant: String)] = [
        (#"^sticks?\s+string cheese"#, "string cheese"), (#"^root\s+ginger"#, "ginger"),
        (#"\blines?(?= juice\b| zest\b)"#, "lime"), (#"\bgloves?\s+(?:of\s+)?(?=garl)"#, "cloves "), (#"(?<=garlic )gloves?\b"#, "cloves"),
        (#"(?<=\b(?:garlic|onion|chili|chilli|baking|cocoa|curry|mustard) )power\b"#, "powder"),
        (#"(?<=\b(?:all-purpose|all purpose|plain|self-rising|self rising|self-raising|bread|cake|wheat|almond|oat|coconut|rice) )flower\b"#, "flour")
    ]
    /// A whole name that is a slip ("1 cup flower", "2 leaks"). FROZEN.
    static let wholeNameSlips: [String: String] = ["flower": "flour", "ap flower": "ap flour", "leak": "leek", "leaks": "leeks", "pb": "peanut butter", "bred": "bread", "bread crums": "bread crumbs"]

    /// `name` with a real-word slip put right.
    static func respelled(_ name: String) -> String {
        if let whole = wholeNameSlips[LanguagePack.folded(name)] { return whole }
        // R2: a fixed list.
        return realWordSlips.reduce(name) { RecipeLineText.replacing($1.pattern, in: $0, with: $1.meant) }
    }

    /// Herbs and leaves whose "leaves" and "sprigs" are the same food ("1 tsp thyme leaves"). FROZEN.
    static let herbs: Set<String> = [
        "parsley", "thyme", "basil", "mint", "cilantro", "coriander", "sage", "tarragon", "oregano", "rosemary", "dill", "spinach", "chervil", "marjoram", "arugula", "rocket", "kale", "celery", "savory"
    ]

    /// `name` without the "leaves" or "sprigs" a herb ends with.
    static func withoutHerbLeaves(_ name: String) -> String {
        var words = name.split(separator: " ").map(String.init)
        guard words.count >= 2, let last = words.last.map(bare), ["leaves", "leaf", "sprigs", "sprig"].contains(last),
              herbs.contains(bare(words[words.count - 2])) else { return name }
        words.removeLast()
        return words.joined(separator: " ")
    }

    /// Meats sold by how lean they are. FROZEN.
    static let groundMeat = #"\b(?:ground|minced|mince)\b"#

    /// `name` with the lean ratio the line states elsewhere ("ground beef (93/7)"), for a ground meat.
    static func withLeanRatio(_ name: String, of text: String) -> String {
        // "lean beef mince 5%" is 5 % fat.
        let bare = RecipeLineText.replacing(#"\s+\d{1,2}\s*%$"#, in: name, with: "")
        guard RecipeLineText.has(groundMeat, in: name), !RecipeLineText.has(#"\d\s*(?:%|/\s*\d)"#, in: bare), let lean = leanShare(of: text) else { return name }
        return bare + " \(lean)/\(100 - lean)"
    }

    /// How lean a line says its meat is: "93/7", "(5% fat)", "(99%)", "95% lean". FROZEN.
    private static func leanShare(of text: String) -> Int? {
        if let found = RecipeLineText.groups(#"(?<!\d)(\d{2})\s*/\s*(\d{1,2})(?!\d)"#, in: text),
           let lean = found[1].flatMap(Int.init), let fat = found[2].flatMap(Int.init), lean + fat == 100 { return lean }
        if let found = RecipeLineText.groups(#"(?<!\d)(\d{1,2})\s*%\s*fat\b"#, in: text), let fat = found[1].flatMap(Int.init), fat <= 40 { return 100 - fat }
        if let found = RecipeLineText.groups(#"(?<!\d)(\d{2})\s*%(?:\s*lean)?(?!\s*\p{L})"#, in: text), let lean = found[1].flatMap(Int.init), lean >= 60 { return lean }
        if let found = RecipeLineText.groups(#"(?<!\d)(\d{1,2})\s*%\W*$"#, in: text), let fat = found[1].flatMap(Int.init), fat > 0, fat <= 30 { return 100 - fat }
        return nil
    }
}
