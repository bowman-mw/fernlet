// PlainToastResolutionTests.swift
// FernletTests
//
// Owner, 2026-11-29: "2 eggs and toast" logged French toast sticks. The bundled catalog answers a bare
// "toast" with French toast, so the resolver reads a plain toast as toasted white bread
// (`MealResolutionService.canonicalizedToast`). These pin the end-to-end bind on the real catalog.

import Testing
import AIProviders
import FernletDomainModel
import FoodCatalog
@testable import Fernlet

/// The deterministic plan for a typed meal with toast, over the bundled catalog's candidate pool.
@MainActor
struct PlainToastResolutionTests {
    /// Each planned item's bound food name and amount, for `typed` after the resolver's rewrite.
    private func binds(_ typed: String, catalog: FoodCatalog) -> [String] {
        let description = MealResolutionService.canonicalizedQuery(typed)
        let pool = catalog.candidates(for: description)
        let plan = FoundationFoodSelectionModel.deterministicPlan(description: description, candidates: pool, fallbackType: nil)
        return (plan?.items ?? []).flatMap(\.ingredients).map { "\($0.foodName) \($0.quantity) \($0.unit)" }
    }

    @Test func eggsAndToastBindWholeEggsAndOneSliceOfToastedBread() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        #expect(binds("2 eggs and toast", catalog: catalog) == [
            "Eggs, Grade A, Large, egg whole 2.0 each",
            "Bread, white, commercially prepared, toasted 1.0 slice"
        ])
        #expect(binds("2 eggs and 2 slices of toast", catalog: catalog) == [
            "Eggs, Grade A, Large, egg whole 2.0 each",
            "Bread, white, commercially prepared, toasted 2.0 slice"
        ])
    }
}
