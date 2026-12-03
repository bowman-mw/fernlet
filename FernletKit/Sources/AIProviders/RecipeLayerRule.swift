// RecipeLayerRule.swift
// AIProviders
//
// Which rows of the generic layers (the survey foods, Canada's, the regional ones) a recipe line may bind by itself
// (2026-12-03). The owner's standing decision (2026-11-13, the exception of 2026-11-29): the layers are for the typed
// search, where a person chooses; an automatic bind reads the base file and only the layers' BARE rows for the words.
// The owner's recipe picks and the rows their weights cite are named by id and come before any of this. One gate,
// one switch: ``RecipeLayerRule/setting``.

import Foundation
import FernletDomainModel
import FoodCatalog

/// The gate between the generic layers and an imported line.
nonisolated enum RecipeLayerRule {
    /// What a layer's row may do.
    enum Setting: Sendable {
        /// The decision as it stands: only a row that is bare for the words.
        case bareOnly
        /// The others too, each one to check.
        case othersToCheck
        /// Every row, like the base's.
        case all
    }

    /// The setting in force. Changing it is the owner's call.
    static let setting = Setting.bareOnly

    /// Whether a row belongs to a layer.
    static func isLayer(_ row: FoodReferenceName) -> Bool { row.dataType == .supplementalReference }

    /// Whether `row` may answer `words`.
    static func admits(_ row: FoodReferenceRow, as readings: [Reading]) -> Bool {
        setting != .bareOnly || !isLayer(row.reference) || isBare(row, as: readings)
    }

    /// Whether `row` answers `words` only as one to check.
    static func isToCheck(_ row: FoodReferenceRow, as readings: [Reading]) -> Bool {
        setting == .othersToCheck && isLayer(row.reference) && !isBare(row, as: readings)
    }

    /// One wording of a line a row is held against.
    struct Reading {
        let words: [String]
        let plainness: FoodPlainness.Reading
    }

    /// The wordings of `words` a row may be bare for: themselves, and with a state the line says of the food, which
    /// the reader keeps beside its name ("canned salmon").
    static func readings(of words: [String], states: Set<RecipeFoodState>) -> [Reading] {
        let said = states.map(\.rawValue).sorted().filter { !words.contains($0) }
        let wordings = [words] + said.map { [$0] + words } + (said.count > 1 ? [said + words] : [])
        return wordings.compactMap { wording in
            FoodPlainness.Reading(searchTokens: wording, normalizedQuery: wording.joined(separator: " ")).map { Reading(words: wording, plainness: $0) }
        }
    }

    /// Whether a row is the words and nothing else (``FoodPlainness/bareFloor``), or a regional food named whole.
    private static func isBare(_ row: FoodReferenceRow, as readings: [Reading]) -> Bool {
        let item = RecipeReferenceRanking.stub(of: row)
        let tokens = Set(row.words), name = row.words.joined(separator: " ")
        return readings.contains { reading in
            reading.plainness.level(of: item, nameTokens: tokens, normalizedName: name) >= FoodPlainness.bareFloor
                || RegionalFoods.isNamed(item, by: reading.words.joined(separator: " "))
        }
    }
}
