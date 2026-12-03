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
