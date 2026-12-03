// RecipeCountNoun.swift
// AIProviders
//
// What a recipe counts a food by when it is neither a unit nor a plain number: what it grows or is cut
// as ("1 head garlic", "2 stalks celery", "3 sprigs thyme", "2 strips bacon") and what it is sold in
// ("1 can coconut milk", "1 packet taco seasoning"). Before 2026-12-02 the word stayed in the food's
// name, so "1 head garlic" searched "head garlic" and bound Boar's Head ham.
//
// Recipe lines only. Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeCountNouns` pins them.

import Foundation
import FernletDomainModel

/// What a recipe line counts a food by. The raw value is the singular English word, a frozen token.
nonisolated enum RecipeCountNoun: String, CaseIterable, Sendable {
    // What it grows or is cut as.
    case head, bulb, stalk, rib, spear, ear, cob, leaf, sprig, bunch, fillet, strip, rasher, link, heart, floret, wedge
    // What it is sold in, or shaped as.
    case can, jar, packet, bag, box, carton, tub, container, package, tube, block, ball, log, loaf, sheet, sleeve, scoop, cube, bar, envelope

    /// Whether the word is what the food is sold in, whose weight the line or an agreed size states.
    var isContainer: Bool {
        switch self {
        case .head, .bulb, .stalk, .rib, .spear, .ear, .cob, .leaf, .sprig, .bunch, .fillet, .strip, .rasher, .link, .heart,
             .floret, .wedge: false
        case .can, .jar, .packet, .bag, .box, .carton, .tub, .container, .package, .tube, .block, .ball, .log, .loaf, .sheet,
             .sleeve, .scoop, .cube, .bar, .envelope: true
        }
    }
}

nonisolated extension RecipeCountNoun {
    /// The other ways a line writes a count noun, folded, beside its singular and its plurals in "s". A pack
    /// is a package, a tin a can, a sachet a packet. FROZEN.
    static let otherWords: [String: RecipeCountNoun] = [
        "leaves": .leaf, "leafs": .leaf, "bunches": .bunch, "filet": .fillet, "filets": .fillet, "boxes": .box, "loaves": .loaf,
        "tin": .can, "tins": .can, "pkt": .packet, "pkts": .packet, "sachet": .packet, "sachets": .packet,
        "pouch": .packet, "pouches": .packet, "punnet": .package, "punnets": .package, "crown": .head, "crowns": .head, "pkg": .package, "pkgs": .package, "pack": .package, "packs": .package
    ]
    /// Every word read as a count noun.
    static let words: [String: RecipeCountNoun] = {
        var all = otherWords
        for noun in allCases {
            all[noun.rawValue] = noun
            all[noun.rawValue + "s"] = all[noun.rawValue + "s"] ?? noun
        }
        return all
    }()

    /// The count noun `word` (folded) writes, or nil.
    static func word(_ word: String) -> RecipeCountNoun? { words[word] }

    /// The nouns a line writes after its food ("2 celery stalks", "3 sage leaves"), as well as before it.
    static let followingNouns: Set<RecipeCountNoun> = [
        .head, .bulb, .stalk, .rib, .spear, .ear, .cob, .leaf, .sprig, .fillet, .strip, .rasher, .link, .heart, .floret, .wedge, .cube, .sheet, .bunch
    ]
    /// Foods whose leaf is the food, so it stays a bare count ("2 bay leaves"). FROZEN.
    static let leafFoods: Set<String> = ["bay", "curry", "lime", "grape", "vine", "banana", "tea", "fig"]
    /// A stick of one of these is a stalk; any other stick is the food's own ("1 stick butter"). FROZEN.
    static let stalkSticks: Set<String> = ["celery", "rhubarb", "lemongrass", "carrot"]
    /// Drinks, whose can is what they are poured from: never canned food. FROZEN.
    static let cannedDrinks: Set<String> = ["beer", "lager", "ale", "cider", "soda", "cola", "coke", "pepsi", "sprite", "seltzer", "water", "drink", "tonic", "lemonade", "coffee", "tea"]
    /// Words that make the noun before them a food's own name ("strip steak", "rib eye", "head cheese"). FROZEN.
    static let ownNames: Set<String> = [
        "eye", "eyes", "steak", "steaks", "roast", "cheese", "mignon", "park", "pan", "pans", "mix", "soda", "lettuce", "chop", "chops", "tip", "tips", "cake", "cakes"
    ]
}

/// One amount of a line: how many of which unit token.
nonisolated struct RecipeLineMeasure: Equatable, Sendable {
    /// The amount.
    let quantity: Double
    /// The `RecipeUnit` token.
    let unit: String
}

/// What a line says of its food's state, beside the food's name.
nonisolated enum RecipeFoodState: String, CaseIterable, Sendable {
    case cooked, uncooked, raw, dry, dried, fresh, frozen, canned, drained, melted
}
