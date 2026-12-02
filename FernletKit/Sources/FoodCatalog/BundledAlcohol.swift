import Foundation
import FernletFoundation
import FernletDomainModel

/// The alcohol grams of the bundled catalog's drinks, and the spirits the catalog builds left out —
/// read from `Resources/FoodCatalogAlcohol.json`.
///
/// Calories used to count protein, carbohydrate and fat alone, so alcohol (about 7 kcal per gram, and
/// in none of the three) counted as nothing: table wine showed 12 kcal per 100 g where USDA publishes
/// 83, and a typed "vodka" landed on a row that showed 0. The owner's decision of 2026-11-30 is that
/// alcohol grams ride beside the three (`Macros/alcohol`) and count at
/// `Macros/kcalPerGramAlcohol`. No committed catalog file keeps an alcohol figure, and the base file
/// is never regenerated for a data fix, so the figures ship beside the files and are applied as each
/// row is read:
///
/// - **The table** (`alcoholGrams`, 154 rows): catalog id to whole grams of alcohol in the row's
///   stored 100 g, for every generic row of the base and of the two layers whose source states at
///   least half a gram (USDA nutrient 1018, Health Canada nutrient 221). `applied(to:)` is the
///   per-row step `BundledRowCorrection/corrected(_:)` ends with: one dictionary read, and only a
///   row with an entry is changed.
/// - **The restored rows** (`restored`, 19): the drinks whose protein, carbohydrate and fat are all
///   zero while their energy is not. The catalog builds dropped them because a 0/0/0 row would have
///   claimed vodka is free; with the alcohol term they are ordinary rows. Six SR Legacy spirits join
///   the base beside ``BundledFoodSupplement``'s zero-energy foods; eleven FNDDS drinks ("Vodka",
///   "Gin", "Whiskey") and Health Canada's two join their own layers (``BundledFoodLayers``), each
///   with the id, provenance and data type its own file would have stored.
///
/// Generated, never authored: `Scripts/food-catalog/alcohol_figures.py` writes the file by rule from
/// the manifest-pinned USDA and Health Canada archives. Branded rows are not covered — USDA's branded
/// records state no alcohol figure.
///
/// Bounded: a file with more than ``maximumEntries`` table rows or ``maximumRestoredRows`` restored
/// rows is refused whole, not truncated. An absent or unreadable file is logged and leaves the
/// catalog as it was before this type (4/4/9 on every row).
public nonisolated enum BundledAlcohol {
    /// The resource's base name in this module's bundle.
    public static let resourceName = "FoodCatalogAlcohol"
    /// The most table rows the file may carry. The shipped file has 154.
    public static let maximumEntries = 1_000
    /// The most restored rows the file may carry. The shipped file has 19.
    public static let maximumRestoredRows = 64

    /// The decoded file: the table keyed by catalog id, and the restored rows as foods.
    struct Contents: Sendable {
        var gramsByID: [UUID: Int] = [:]
        var restored: [FoodItem] = []
    }

    /// This module's own file, read once: what ``applied(to:)`` looks rows up in, and what every
    /// call that names no bundle answers from.
    private static let module = load(from: .module)

    /// Grams of alcohol in the stored serving of the bundled row `id`; 0 for a row with no entry.
    public static func grams(for id: UUID) -> Int {
        module.gramsByID[id] ?? RegionalFoods.alcoholGrams[id.uuidString] ?? 0
    }

    /// `item` carrying its table grams as ``Macros/alcohol``. A row with no entry, or one that already
    /// carries alcohol (a restored row), is returned unchanged.
    static func applied(to item: FoodItem) -> FoodItem {
        // The figures are per 100 g, the serving every table row is stored on; a row on any other
        // serving is left as it is rather than given grams that are not its own.
        guard item.macros.alcohol == 0,
              let grams = module.gramsByID[item.id] ?? RegionalFoods.alcoholGrams[item.id.uuidString], grams > 0,
              item.servingSize == Double(maximumGramsPerServing),
              RecipeUnit.normalized(item.servingUnit) == .gram else { return item }
        var carrying = item
        carrying.macros.alcohol = grams
        return carrying
    }

    /// The restored SR Legacy spirits: rows of the base catalog, served with its supplement.
    public static func restoredBaseItems(bundle: Bundle? = nil) -> [FoodItem] {
        contents(bundle: bundle).restored.filter { $0.dataType != .supplementalReference }
    }

    /// The restored rows of the layer whose rows come from `source` (`FoodItemSource/usda` for the
    /// FNDDS layer, `FoodItemSource/canadianNutrientFile` for Health Canada's).
    public static func restoredLayerItems(source: FoodItemSource, bundle: Bundle? = nil) -> [FoodItem] {
        contents(bundle: bundle).restored.filter { $0.dataType == .supplementalReference && $0.source == source }
    }

    /// The file in `bundle`, or this module's own (read once) when `bundle` is nil.
    static func contents(bundle: Bundle?) -> Contents {
        bundle.map(load(from:)) ?? module
    }

    /// Reads the file in `bundle`: empty contents when it is absent, unreadable, malformed or over a
    /// bound (each case logged).
    private static func load(from bundle: Bundle) -> Contents {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json") else {
            FernletAuditLog.log("foodCatalog.alcohol.missing")
            return Contents()
        }
        do {
            return contents(from: try Data(contentsOf: url))
        } catch {
            FernletAuditLog.log("foodCatalog.alcohol.unreadable", context: ["error": "\(error)"])
            return Contents()
        }
    }

    /// Decodes the file's bytes; empty contents when they are malformed or over a bound.
    static func contents(from data: Data) -> Contents {
        let document: Document
        do {
            document = try JSONDecoder().decode(Document.self, from: data)
        } catch {
            FernletAuditLog.log("foodCatalog.alcohol.malformed", context: ["error": "\(error)"])
            return Contents()
        }
        guard document.alcoholGrams.count <= maximumEntries, document.restored.count <= maximumRestoredRows else {
            FernletAuditLog.log("foodCatalog.alcohol.oversized", context: [
                "entries": "\(document.alcoholGrams.count)", "restored": "\(document.restored.count)"
            ])
            return Contents()
        }
        var contents = Contents()
        for (text, grams) in document.alcoholGrams {
            guard let id = UUID(uuidString: text), grams > 0, grams <= maximumGramsPerServing else { continue }
            contents.gramsByID[id] = grams
        }
        contents.restored = document.restored.compactMap(\.foodItem)
        return contents
    }

    /// A stored 100 g serving cannot hold more alcohol than its own weight; a larger figure is not data.
    static let maximumGramsPerServing = 100

    /// The file's shape. Frozen keys: they are what the generator writes.
    private struct Document: Decodable {
        let alcoholGrams: [String: Int]
        let restored: [Row]
    }

    /// One restored row, in the runtime catalog's column shape (``FoodCatalogSchema``) plus `alcohol`.
    private struct Row: Decodable {
        let id: String
        let name: String
        let brandSource: String?
        let servingSize: Double
        let servingUnit: String
        let protein: Int
        let carbs: Int
        let fat: Int
        let alcohol: Int
        let category: String
        let source: String
        let dataType: String
        let micronutrients: Micronutrients
        let tags: [String]
        let portions: [FoodPortion]

        /// The row as a food, or nil when its id, source or data type is not one this build knows, or
        /// it carries no alcohol (a restored row exists only because of its alcohol).
        var foodItem: FoodItem? {
            guard let id = UUID(uuidString: id), let source = FoodItemSource(rawValue: source),
                  let dataType = FoodDataType(rawValue: dataType),
                  alcohol > 0, alcohol <= BundledAlcohol.maximumGramsPerServing else { return nil }
            return FoodItem(
                id: id,
                name: name,
                brandSource: brandSource,
                servingSize: max(servingSize, 0.01),
                servingUnit: servingUnit,
                macros: Macros(protein: protein, carbs: carbs, fat: fat, alcohol: alcohol),
                micronutrients: micronutrients,
                category: category,
                source: source,
                dataType: dataType,
                tags: tags,
                portions: portions
            )
        }
    }
}
