import Foundation
import FernletDomainModel

// MARK: - Per-GTIN last-used serving memory

/// Device-local memory of the last serving count logged for a scanned product, keyed by normalized
/// GTIN, so the quick serving step can prefill the amount the user chose last time.
///
/// Deliberately a `UserDefaults` sidecar and NOT a `FernletSettings` field: the synced blob is
/// strip-migrated on decode (the blob-strip landmine in NutritionModels.swift) and rides the
/// seal/sync path. This is a small, non-sensitive, device-local convenience that must stay off that
/// path — it never needs to sync and must not widen the synced surface. Stored as one bounded
/// dictionary under a single key so it stays easy to inspect and clear.
enum BarcodeServingMemory {
    static let defaultsKey = "fernlet.barcodeLastServings.v1"

    /// R3: one entry appears per distinct scanned product, so the dictionary is explicitly capped —
    /// at the cap a newly scanned product evicts the lowest-sorted remembered key.
    static let maxRememberedBarcodes = 500

    /// Last serving count recorded for `barcode`, or `nil` when the code is unrecognizable (e.g. the
    /// empty barcode of a label-scanned item) or nothing has been logged for it yet. Only positive
    /// counts are returned.
    static func lastServings(for barcode: String?, defaults: UserDefaults = .standard) -> Double? {
        guard let key = FoodBarcode.normalized(barcode) else { return nil }
        guard let stored = defaults.dictionary(forKey: defaultsKey)?[key] as? NSNumber else { return nil }
        let value = stored.doubleValue
        return value > 0 ? value : nil
    }

    /// Records `servings` as the last count for `barcode`. No-ops for unrecognizable codes or a
    /// non-positive count (those carry no useful prefill).
    static func setLastServings(_ servings: Double, for barcode: String?, defaults: UserDefaults = .standard) {
        guard let key = FoodBarcode.normalized(barcode), servings.isFinite, servings > 0 else { return }
        var map = defaults.dictionary(forKey: defaultsKey) ?? [:]
        if map[key] == nil, map.count >= maxRememberedBarcodes, let evicted = map.keys.sorted().first {
            map.removeValue(forKey: evicted)
        }
        map[key] = servings
        defaults.set(map, forKey: defaultsKey)
    }

    /// Forgets every remembered per-GTIN serving count. Invoked from the store's wipe paths
    /// (`resetAll` / `deleteAllData`) so this device-local sidecar is cleared alongside the other
    /// device-local ledgers (heart, closeness, moderation…) rather than surviving a "Delete all data".
    static func clearAll(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }
}

#if canImport(UIKit)
import SwiftUI
import FernletUI
import FoodCatalog

// MARK: - Quick serving step

/// The confirmation shown after a barcode or label resolves, before the meal is logged: the amount sheet
/// (``HowMuchSheet``) for the scanned product, on the last count used for it, so accepting it is a single
/// tap on Log. Grams are offered when the product's own serving states them.
struct BarcodeServingStepView: View {
    let foodItem: FoodItem
    /// The count the sheet opens on; a remembered half-serving stays a half.
    let initialServings: Double
    /// What a household adds to the sheet (step 2e); nothing without one.
    var extras = HowMuchExtras()
    /// Fires when the user abandons the serving step (Cancel). The caller aborts the whole scan-log
    /// flow — clearing the pending food and exiting the scanner — rather than just closing this sheet,
    /// which would strand the user on a now-paused (frozen) viewfinder.
    var onCancel: () -> Void
    /// Fires with the confirmed amount when the user taps Log. The caller performs the actual log
    /// (barcode vs. label provenance) and dismisses the surrounding flow.
    var onLog: (LoggedAmount) -> Void

    var body: some View {
        HowMuchSheet(
            question: HowMuchQuestion(
                name: FoodNames.shown(foodItem),
                subject: foodItem.amountSubject,
                macros: { foodItem.scaledMacros(by: $0) },
                initial: ChosenAmount(quantity: initialServings, unit: .servings),
                servingLine: Self.servingLine(of: foodItem)
            ),
            extras: extras,
            onCancel: onCancel,
            onSave: { amount, _ in onLog(amount) }
        )
        .accessibilityIdentifier("barcodeServingStep")
    }

    /// One serving in the product's own words ("2 cookies (30g)"), falling back to its serving size and
    /// unit when no descriptive line was captured; nil where that would only say "1 serving".
    static func servingLine(of foodItem: FoodItem) -> String? {
        if let description = foodItem.servingDescription?.trimmingCharacters(in: .whitespacesAndNewlines),
           description.isEmpty == false {
            return description
        }
        guard foodItem.servingSize > 0 else { return nil }
        guard let unit = RecipeUnit.normalized(foodItem.servingUnit) else {
            return "\(RecipeQuantityDisplay.display(foodItem.servingSize)) \(foodItem.servingUnit)"
        }
        return unit == .serving ? nil : AmountText.measure(foodItem.servingSize, unit: unit)
    }
}
#endif
