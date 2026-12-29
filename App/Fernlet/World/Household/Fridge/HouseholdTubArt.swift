// HouseholdTubArt.swift
// Fernlet
//
// The tubs of the household's fridge (step 4d), pixel for pixel from the approved drawings (`sprites_built.js`: `TUB`, `t_*`,
// `tub`, `fridgeI`): one clear tub, 20 × 15, whose lid, food colour and pieces come from the dish's main ingredient. Fifteen
// kinds, and which one a dish gets is the recipe book's icon rule (`DishArt`, `RecipeTileModel`): its main ingredient, then the
// words of its name, else Anything else. Display only: nothing is stored, so a dish is the same tub on every device.
//
// Artwork in this file: the fridge's tubs and their colours.
// The drawing is reserved under ARTWORK-LICENSE.md; the code is under the Mozilla Public License 2.0 (LICENSE).

import FernletDomainModel
import FernletHousehold
import FernletLook
import Foundation

/// The fridge's tubs and its two small icons.
nonisolated enum TubArt {
    /// What a tub holds, by its dish's main ingredient.
    enum Kind: String, CaseIterable, Sendable {
        case turkey, beef, chicken, fish, eggs, tofu, beans, lentils, rice, pasta, potato, bread, greens, berries, other
    }

    /// The tub of a dish's recipe: its main ingredient (the line that gives the most energy, or a web recipe's first line a
    /// rule knows), then the words of its name.
    static func kind(of content: HouseholdRecipeContent) -> Kind {
        let recipe = content.recipe
        if let lines = recipe.webImport?.ingredientLines, !lines.isEmpty {
            // R2: a web recipe's first 60 lines.
            for line in lines.prefix(60) { if let kind = rule(for: line) { return kind } }
        } else if let main = RecipeTileModel.mainIngredient(of: recipe, foods: RecipeTileModel.foodIndex(content.foods)), let kind = rule(for: main) {
            return kind
        }
        return rule(for: recipe.name) ?? .other
    }

    /// The first kind one of whose words is in `text`.
    static func rule(for text: String) -> Kind? {
        let lowered = text.lowercased()
        let words = lowered.split { !$0.isLetter }.prefix(32).map(String.init)
        return rules.first { _, list in list.contains { matches($0, lowered: lowered, words: words) } }?.kind
    }

    /// A rule's word in a text: with a space, as a phrase; ending in "$", a whole word; otherwise the start of a word.
    private static func matches(_ word: String, lowered: String, words: [String]) -> Bool {
        if word.contains(" ") { return lowered.contains(word) }
        if word.hasSuffix("$") { return words.contains(String(word.dropLast())) }
        return words.contains { $0.hasPrefix(word) }
    }

    /// The word rules, English and Spanish, in the order they are tried.
    private static let rules: [(kind: Kind, words: [String])] = [
        (.turkey, ["turkey", "pavo"]),
        (.beef, ["beef", "steak", "brisket", "ternera", "carne de res", "res$", "buey"]),
        (.chicken, ["chicken", "pollo"]),
        (.fish, ["fish", "salmon", "tuna", "cod$", "tilapia", "trout", "shrimp", "prawn", "pescado", "salmón", "atún", "merluza", "bacalao", "gamba",
                 "camarón", "camaron"]),
        (.eggs, ["egg$", "eggs$", "huevo", "omelet", "frittata"]),
        (.tofu, ["tofu", "tempeh"]),
        (.beans, ["bean", "chickpea", "alubia", "frijol", "garbanzo", "judía", "judia"]),
        (.lentils, ["lentil", "lenteja", "dal$"]),
        (.rice, ["rice$", "arroz", "risotto", "paella"]),
        (.pasta, ["pasta", "spaghetti", "noodle", "macaroni", "penne", "lasagn", "fideo", "espagueti", "macarrones", "tallarín", "tallarin", "ramen", "udon"]),
        (.potato, ["potato", "patata", "papa$", "papas$"]),
        (.bread, ["bread", "toast", "baguette", "bagel", "pan$", "tostada"]),
        (.greens, ["spinach", "lettuce", "kale", "greens", "chard", "arugula", "espinaca", "lechuga", "acelga", "rúcula", "rucula"]),
        (.berries, ["berr", "arándano", "arandano", "fresa", "frambuesa", "mora$", "moras$"]),
    ]

    // MARK: - Lids

    /// The lids a second tub of a kind and the ones after it take, in turn: the drawing's blue first.
    static let extraLids: [UInt32] = [0x5FB8C9, 0xE8B83A, 0xB67073, 0x72A364]

    /// The lid of the tub at `place` among those of its kind, oldest first: `nil` (its own) for the first, then the extra lids
    /// in turn, leaving out one that is its own.
    static func lid(_ kind: Kind, place: Int) -> UInt32? {
        guard place > 0 else { return nil }
        let others = extraLids.filter { $0 != art(kind).lid }
        return others.isEmpty ? nil : others[(place - 1) % others.count]
    }

    // MARK: - Pixels

    /// A tub's sprite, with another lid where one is given.
    static func sprite(_ kind: Kind, lid: UInt32? = nil) -> WorldSprite {
        let art = art(kind)
        var palette: [Character: UInt32] = ["k": WorldSprite.ink, "L": art.lid, "a": 0xE4EFEF, "s": art.sauce, "h": 0xFFFFFF]
        palette.merge(art.colours) { _, piece in piece }
        if let lid { palette["L"] = lid }
        return WorldSprite(rows: rows(art.pieces), palette: palette)
    }

    /// One kind's lid, sauce, pieces and their colours (`TUB(lid, sauce, pieces, cols)`).
    private struct Art {
        let lid: UInt32
        let sauce: UInt32
        let pieces: [(x: Int, y: Int, rows: [String])]
        let colours: [Character: UInt32]
    }

    /// Pieces of one shape at several places (`at`).
    private static func at(_ places: [(Int, Int)], _ rows: [String]) -> [(x: Int, y: Int, rows: [String])] {
        places.map { (x: $0.0, y: $0.1, rows: rows) }
    }

    private static func art(_ kind: Kind) -> Art {
        switch kind {
        case .turkey: Art(lid: 0xB4573E, sauce: 0xC8553D, pieces: at([(5, 7), (11, 9)], [".mm.", "mmmm", ".mmw"]) + at([(10, 6), (5, 11), (15, 12)], ["bb", "bb"]),
                          colours: ["m": 0xE2B08A, "w": 0xFFF6E2, "b": 0x6B2E22])
        case .beef: Art(lid: 0x7E9CC4, sauce: 0x8A5A34, pieces: at([(4, 6), (10, 8), (6, 10)], ["mmm", "mdm", "mmm"]) + at([(8, 6), (13, 11), (14, 6)], ["oo", "oo"]),
                        colours: ["m": 0x5A3322, "d": 0x7A4A34, "o": 0xE08A3C])
        case .lentils: Art(lid: 0xE8B83A, sauce: 0xC79A4A, pieces: at([(5, 8), (8, 7), (11, 9), (14, 8), (6, 11), (9, 12), (13, 12), (15, 10), (4, 10), (10, 10)], ["ll"]),
                           colours: ["l": 0x7A6A2E])
        case .chicken: Art(lid: 0x72A364, sauce: 0xF0D9A8, pieces: at([(4, 7), (10, 6), (7, 10), (12, 10)], [".mmm", "mmmm", "mmw."]), colours: ["m": 0xD9954A, "w": 0xFFF6E2])
        case .pasta: Art(lid: 0xB67073, sauce: 0xE8C35A, pieces: at([(4, 7), (9, 9), (12, 6), (5, 11)], ["n..n", ".nn.", "n..n"]) + at([(8, 7), (14, 11)], ["gg"]),
                         colours: ["n": 0xFFF2B0, "g": 0x5E844D])
        case .rice: Art(lid: 0x5FB8C9, sauce: 0xFFF8E8, pieces: at([(5, 8), (9, 7), (13, 9), (7, 11), (12, 12), (4, 12)], ["r.", ".r"]) + at([(10, 10), (6, 9)], ["gg"]),
                        colours: ["r": 0xD8C9A8, "g": 0x5E844D])
        case .eggs: Art(lid: 0xE8B83A, sauce: 0xF6E3A8, pieces: at([(4, 7), (10, 8), (6, 11), (13, 11)], [".ww.", "wyyw", ".ww."]), colours: ["w": 0xFFFDF8, "y": 0xF2A83A])
        case .greens: Art(lid: 0x5E844D, sauce: 0x8DB050, pieces: at([(4, 6), (8, 8), (12, 6), (5, 10), (10, 11), (14, 10)], [".g.", "gdg", ".g."]),
                          colours: ["g": 0x4E7A48, "d": 0xA9C990])
        case .fish: Art(lid: 0x7E9CC4, sauce: 0xCFE0EE, pieces: at([(4, 7), (10, 10)], [".ppp..p", "pepppp.", ".ppp..p"]), colours: ["p": 0xE58F6A, "e": 0x33201A])
        case .beans: Art(lid: 0x8A5E36, sauce: 0x7A3A2A, pieces: at([(4, 7), (8, 9), (12, 7), (6, 11), (11, 12), (15, 10)], ["bb", "bB"]), colours: ["b": 0x33201A, "B": 0x6B4A44])
        case .tofu: Art(lid: 0xB67073, sauce: 0xD9B06A, pieces: at([(4, 7), (9, 8), (13, 7), (6, 11), (11, 11)], ["wwx", "wwx", "xxx"]), colours: ["w": 0xFFFDF8, "x": 0xE2D5BC])
        case .potato: Art(lid: 0xC98A4A, sauce: 0xE8D3A0, pieces: at([(4, 7), (9, 9), (13, 7), (6, 11), (12, 12)], [".pp.", "pPpp", ".pp."]), colours: ["p": 0xC99A54, "P": 0x8A6A34])
        case .berries: Art(lid: 0x8A78B4, sauce: 0xE8B3C0, pieces: at([(4, 8), (8, 7), (12, 9), (6, 11), (10, 11), (14, 12)], ["bb", "bh"]), colours: ["b": 0x4F5FA8, "h": 0x9AA8E0])
        case .bread: Art(lid: 0xC98A4A, sauce: 0xF3E2B3, pieces: at([(4, 7), (10, 8), (6, 11)], [".bbb.", "bccbb", "bbbbb"]), colours: ["b": 0xB9783F, "c": 0xE8C9A0])
        case .other: Art(lid: 0x9C9A92, sauce: 0xD9B77E, pieces: at([(5, 8), (10, 10), (13, 7)], ["oo", "oo"]), colours: ["o": 0xA86A34])
        }
    }

    /// The tub's 20 × 15 rows with its pieces in it: an ink lid with a handle, clear sides, the food below, a highlight down the
    /// left. A piece only covers the food and the clear top, never the tub.
    private static func rows(_ pieces: [(x: Int, y: Int, rows: [String])]) -> [String] {
        var grid = Array(repeating: Array(repeating: Character("."), count: 20), count: 15)
        // R2: the lid's 18 columns, then its handle's 6.
        for x in 1 ..< 19 { (grid[2][x], grid[3][x], grid[4][x]) = ("k", "L", "k") }
        (grid[3][0], grid[3][19], grid[2][1], grid[2][18], grid[2][6], grid[2][13]) = ("k", "k", ".", ".", "k", "k")
        for x in 7 ..< 13 { grid[1][x] = "k" }
        // R2: the body's 9 rows of at most 16 columns.
        for y in 5 ..< 14 {
            let side = y > 11 ? 3 : 2
            (grid[y][side], grid[y][19 - side]) = ("k", "k")
            for x in side + 1 ..< 19 - side { grid[y][x] = y < 7 ? "a" : "s" }
        }
        for x in 4 ..< 16 { grid[14][x] = "k" }
        // R2: at most ten pieces of at most 3 × 7.
        for piece in pieces {
            for (row, line) in piece.rows.enumerated() {
                for (column, key) in line.enumerated() where key != "." {
                    let (y, x) = (piece.y + row, piece.x + column)
                    guard y < 15, x < 20, grid[y][x] == "s" || grid[y][x] == "a" else { continue }
                    grid[y][x] = key
                }
            }
        }
        (grid[5][4], grid[6][4], grid[7][4]) = ("h", "h", "h")
        return grid.map { String($0) }
    }

    // MARK: - Small icons

    /// A plain tub, on the strips after Put away, Leftovers and Gone, and on the notice that it is in already.
    static let tub = WorldSprite(rows: ["kkkkkkkkkk", "kTTTTTTTTk", "kkkkkkkkkk", ".kwcccccwk", ".kwcccccwk", ".kwcccccwk", "..kkkkkkk."],
                                 palette: ["k": WorldSprite.ink, "T": 0x7E9CC4, "w": 0xFFFDF8, "c": 0xC8553D])
    /// The fridge, on its row on Food and on the helper in Log meal.
    static let fridge = WorldSprite(rows: ["kkkkkkk", "kwwwwwk", "kwkwwwk", "kkkkkkk", "kwwwwwk", "kwkwwwk", "kwwwwwk", "kkkkkkk"],
                                    palette: ["k": WorldSprite.ink, "w": 0xDCEBF2])
}
