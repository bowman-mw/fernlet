// HouseholdGrocerySprites.swift
// Fernlet
//
// The pictures on a grocery list (step 3c): a recipe's ingredient icons, and five the list needs besides, copied key for key
// from the approved drawings' table (`carrot`, `carton`, `tomato`, `can`, `jar`). Decorative: the line says what it is.

import FernletLook
import Foundation

/// The grocery list's own pixel icons, and which one a thing gets.
nonisolated enum HouseholdGrocerySprites {
    private static let ink = WorldSprite.ink

    /// A jar: spices and dry goods.
    static let jar = WorldSprite(rows: [".kkkkk.", ".kbbbk.", "kkkkkkk", "kwcccck", "kccccck", "kccccck", "kccccck", "kkkkkkk"],
                                 palette: ["k": ink, "b": 0xC98A4A, "c": 0xE6C88A, "w": 0xFFFDF8])
    /// A carton of milk.
    static let carton = WorldSprite(rows: ["..kkkk..", ".kwwwwk.", "kkkkkkkk", "kBBBBBBk", "kBwwwwBk", "kBwwwwBk", "kBBBBBBk", "kkkkkkkk"],
                                    palette: ["k": ink, "B": 0x7E9CC4, "w": 0xFFFDF8])
    /// A carrot.
    static let carrot = WorldSprite(rows: [".....g.g", "....ggg.", "...kkgg.", "..kOOk..", ".kOOOk..", "kOOOk...", "kOOk....", ".kk....."],
                                    palette: ["k": ink, "g": 0x5E844D, "O": 0xE08A3C])
    /// A tomato.
    static let tomato = WorldSprite(rows: ["..gg.g..", ".kkggkk.", "kRRgRRRk", "kRhRRRRk", "kRRRRRRk", "kRRRRRRk", ".kkkkkk."],
                                    palette: ["k": ink, "g": 0x5E844D, "R": 0xC8553D, "h": 0xF0A890])
    /// A can.
    static let can = WorldSprite(rows: [".kkkkkk.", "kggggggk", "kkkkkkkk", "kRRRRRRk", "kRwwwwRk", "kRRRRRRk", "kkkkkkkk", "kggggggk", ".kkkkkk."],
                                 palette: ["k": ink, "g": 0xB9B4A8, "R": 0xC8553D, "w": 0xFFFDF8])

    /// One rule: a word of the name starting with any of `starts` draws `sprite`. Earlier rules win.
    private struct Rule {
        let starts: [String]
        let sprite: WorldSprite
    }

    /// What a recipe's ingredients have no icon for, in English and Spanish. The near-misses come first: coconut milk and peanut
    /// butter come in a can and a jar.
    private static let rules: [Rule] = [
        Rule(starts: ["coconut", "bean", "chickpea", "garbanzo", "canned", "tuna", "alubia", "frijol", "atún", "atun"], sprite: can),
        Rule(starts: ["peanut", "honey", "salt", "sugar", "lentil", "cumin", "spice", "cacahuete", "cacahuate", "mermelada", "miel",
                      "pimienta", "azúcar", "azucar", "lenteja", "comino", "especia"], sprite: jar),
        Rule(starts: ["tomato", "ketchup", "tomate", "jitomate"], sprite: tomato),
        Rule(starts: ["carrot", "zanahoria"], sprite: carrot),
        Rule(starts: ["milk", "juice", "cream", "leche", "zumo", "jugo", "nata", "crema"], sprite: carton),
        Rule(starts: ["cookie", "biscuit", "galleta"], sprite: WorldSprites.cookie),
        Rule(starts: ["saffron", "thyme", "oregano", "azafrán", "azafran", "tomillo", "orégano"], sprite: WorldSprites.leaf),
        Rule(starts: ["paper", "towel", "soap", "detergent", "foil", "papel", "toalla", "jabón", "jabon", "lavavajillas", "detergente"], sprite: WorldSprites.box)
    ]

    /// The icon of a thing named `name`: one of the list's own, else what a recipe's ingredient of that name has.
    static func sprite(named name: String) -> WorldSprite {
        // R2: bounded by a name's first 32 words.
        let words = name.lowercased().split { !$0.isLetter }.prefix(32)
        let rule = rules.first { rule in words.contains { word in rule.starts.contains { word.hasPrefix($0) } } }
        return rule?.sprite ?? RecipeIngredientArt.sprite(forIngredientNamed: name)
    }
}
