import Foundation
import FernletDomainModel

/// Load-time corrections applied to every row the SQLite read path hydrates, so a known defect in
/// the committed `FoodCatalog.sqlite` is fixed without regenerating (and re-committing) the binary.
///
/// Docs/Ingredient-Search-Deep-Research-2026-09-29.md §3.4, §6.5 / §8 F1(a), F2. Each correction is a pure,
/// per-row, O(1) function of the hydrated `FoodItem` — no searches, no loops beyond a row's own
/// portion list, and one read of ``BundledAlcohol``'s table by id — so it costs nothing measurable
/// on the ~9,000-row broad-prefix fetches and cannot change which rows a query retrieves, only what a
/// retrieved row says.
///
/// **The branded per-100 g basis (F2).** The 59,227 rows that came from the repo's compact
/// `FoodDataSource/USDAFoodItems.json` with a branded origin (ids `00000000-0000-5000-…`, data type
/// `branded` or — for a chain's packaged product — `restaurant`) carry USDA's branded
/// `foodNutrients`, which are per 100 g (or 100 ml), next to the product's LABEL serving. The app read
/// the macros as belonging to the label serving: "String Cheese" said P29 for a 28 g stick (the label
/// says P8), "Organic Semi-Sweet Chocolate Chips" P7 C60 F33 for 15 g (3,767 kcal per 100 g). A
/// pairing test against the GTIN rows put 89% of the set on the per-100 g basis, so the whole set is
/// rebased: the serving becomes 100 g (100 ml), the macros and micronutrients are left exactly as
/// stored, and — for a gram label — the label serving is appended as a COUNT portion ("1 serving
/// (28 g)", unit `each`). The count portion is what keeps a bare count honest: quick-log turns
/// "2 string cheese" into `2 × defaultRecipeQuantity(for: preferredRecipeUnit)`, and with the portion
/// in place `preferredRecipeUnit` is `each`, so "2" means two 28 g sticks, not 2 × 100 g.
///
/// A milliliter label gets no count portion: the converter can only bridge a count to a volume
/// serving through a density, and a label volume carries none (inventing 1 g/ml is not source data),
/// so such a portion would make the row fail on tap. Those rows keep "100 ml" as their serving and a
/// bare count logs 100 ml per count — the same nutrition a count logged before, now with an honest
/// amount.
///
/// The attachable branded catalog (`BrandedFoodPack/`) was
/// MEASURED on the label basis (its "String Cheese" says P8 for 28 g; 0.14% of its gram rows exceed
/// 900 kcal per 100 g, against 49% of the rows rebased here) and carries none of these ids, so the
/// id guard leaves it untouched.
///
/// **Raw FDC unit codes (F1(a)).** 14,600 rows (and 86,651 in the branded pack) carry
/// USDA's raw serving-unit codes — `GRM` and `GM` for grams, `MLT` for milliliters — which
/// `RecipeUnit.normalized` does not read, so those rows converted nothing, not even grams, and failed
/// the moment they were tapped. They are rewritten to the canonical `g` / `ml` tokens at load. `IU`,
/// `MC` and the survey units ("sandwich") name no mass or volume and are left as they are; the
/// converter now lets them resolve "1 serving" (`RecipeServingConversion`).
///
/// **A glass of table wine (2026-11-30).** The owner's decision: a glass of wine is five fluid ounces
/// where the source states no glass. USDA's SR Legacy table wines state a "serving (5 fl oz)" and a
/// fluid ounce but no glass, so "a glass of wine" was converted through the app's 12 fl oz drinking
/// glass. ``pouringTableWineByTheGlass(_:)`` gives each of those 33 rows one "glass" portion of five of
/// its own fluid ounces, which the converter reads as a stated portion. A glass the source states
/// (FNDDS's 6 fl oz on its wines, USDA's 3.5 fl oz on a dessert wine) is left as it is. The same 33
/// rows state no bottle either, so ``bottlingTableWine(_:)`` gives each a 750 ml one, the bottle
/// USDA's survey wines state, and a recipe's "1 bottle white wine" is weighed on them.
///
/// **Branded products filed as SR Legacy (F6).** 763 compact-source rows are typed `srLegacy` though
/// they are packaged products the source file carried without a brand owner — "Annies Hmgrwn Org
/// Cookie Bites Choc Chip", 718 of them with carbohydrate 0 — so they sat in the generic tier above
/// every real branded row and crowded plain answers out of the six (report §5, D2). None of them is
/// an SR Legacy food, and every one carries a branded-food category ("Confectionery Products",
/// "Cheese/Cheese Substitutes") rather than one of SR Legacy's 25 food groups, so they are retyped
/// `branded` BY CATEGORY — not by FDC-id range, which also holds real generics (FDC 746761, a beef
/// round). Ten more sit under an SR food group ("Snacks": Chex Mix, two fruit snacks, seven Ritz
/// rows), where no category rule can see them, so they are retyped by FDC id
/// (``brandedFDCIDsInSRFoodGroups``). FDC's own `food.csv` is the referee for both halves: it types
/// exactly these 773 compact `srLegacy` rows `branded_food` and every other one `sr_legacy_food` or
/// `foundation_food` (`Scripts/food-catalog/misfiled_branded_audit.py` re-checks that against the
/// manifest-pinned archive). Retyped before the F2 rebase, so the 49 of them on a label serving are
/// rebased too.
///
/// **A negative carbohydrate (2026-12-19).** USDA works carbohydrate out by subtraction, and for four
/// raw Foundation meats the remainder is about -0.5 g, stored as -1 (chicken drumstick and wing, pork
/// chop, pork belly). ``liftingNegativeCarbohydrate(_:)`` reads it as 0, so a meat never takes calories off.
///
/// One defect is judged here and not corrected: ``isMissingCarbohydrate(_:)`` names the reference rows
/// whose source gives no carbohydrate figure, which a typed search leaves out.
nonisolated enum BundledRowCorrection {
    /// The id prefix the catalog generator mints for rows decoded from the compact USDA source JSON
    /// (`00000000-0000-5000-8000-<12-digit fdcId>`, see `USDAFoodItemRecord.stableUSDAID`). A frozen
    /// token: it is the stable-id scheme saved recipes resolve by.
    static let compactSourceIDPrefix = "00000000-0000-5000-"

    /// The basis the compact source's branded nutrients are stated on, in grams or milliliters.
    static let brandedNutrientBasis: Double = 100

    /// USDA's raw FDC serving-unit codes and the canonical `RecipeUnit` token each one means. Both
    /// sides are FROZEN tokens (localization wall): the keys are matching inputs read from the
    /// committed files, the values are persisted `RecipeUnit` raw values.
    static let rawServingUnitAliases: [String: String] = [
        "GRM": RecipeUnit.gram.rawValue,
        "GM": RecipeUnit.gram.rawValue,
        "MLT": RecipeUnit.milliliter.rawValue
    ]

    /// SR Legacy's 25 food groups — the FDC `foodCategory.description` of every SR Legacy food, read
    /// from USDA's April 2018 SR Legacy file. FROZEN matching inputs (localization wall): they are
    /// compared with the English category strings stored in the catalog files.
    static let srLegacyFoodGroups: Set<String> = [
        "American Indian/Alaska Native Foods", "Baby Foods", "Baked Products", "Beef Products",
        "Beverages", "Breakfast Cereals", "Cereal Grains and Pasta", "Dairy and Egg Products",
        "Fast Foods", "Fats and Oils", "Finfish and Shellfish Products", "Fruits and Fruit Juices",
        "Lamb, Veal, and Game Products", "Legumes and Legume Products",
        "Meals, Entrees, and Side Dishes", "Nut and Seed Products", "Pork Products",
        "Poultry Products", "Restaurant Foods", "Sausages and Luncheon Meats", "Snacks",
        "Soups, Sauces, and Gravies", "Spices and Herbs", "Sweets",
        "Vegetables and Vegetable Products"
    ]

    /// The branded products the source filed as SR Legacy UNDER one of SR Legacy's food groups, so the
    /// category rule cannot see them: "Chex Mix Popped! Sweet and Salty Snack Mix" (610514), two fruit
    /// snacks (610498, 759352) — all three on a label serving with per-100 g macros — and seven Ritz
    /// rows (769386 … 770888), all filed "Snacks". Keyed by FDC id, the stable id's last 12 digits.
    /// FROZEN: the committed catalog is never regenerated, and FDC's `food.csv` types these ten, and no
    /// other compact `srLegacy` row in an SR food group, `branded_food`
    /// (`Scripts/food-catalog/misfiled_branded_audit.py` reads this literal and re-checks it).
    static let brandedFDCIDsInSRFoodGroups: Set<Int> = [
        610498, 610514, 759352, 769386, 770136, 770372, 770410, 770436, 770678, 770888
    ]

    /// Every load-time correction, in order, applied to one hydrated row. The last three are the
    /// drinks': a drink gets the alcohol grams no catalog file keeps (``BundledAlcohol``: one
    /// dictionary read by id, so it too is O(1) per row and changes only what a retrieved row says),
    /// a table wine that states no glass gets a five fluid ounce one (``pouringTableWineByTheGlass(_:)``),
    /// and one that states no bottle a 750 ml one (``bottlingTableWine(_:)``).
    static func corrected(_ item: FoodItem) -> FoodItem {
        let fixed = rebasingBrandedNutrients(
            retypingMisfiledBrandedProducts(aliasingRawServingUnit(liftingNegativeCarbohydrate(item))))
        return bottlingTableWine(pouringTableWineByTheGlass(BundledAlcohol.applied(to: fixed)))
    }

    /// A carbohydrate below 0 read as 0; every other row is returned unchanged.
    static func liftingNegativeCarbohydrate(_ item: FoodItem) -> FoodItem {
        guard item.macros.carbs < 0 else { return item }
        var lifted = item
        lifted.macros.carbs = 0
        return lifted
    }

    /// Grams of fibre from which a row with no carbohydrate contradicts itself: fibre is part of USDA's
    /// carbohydrate, so a row with a gram of it has a gram to state.
    static let fibreNeedingCarbohydrate: Double = 1

    /// The food group whose every food has carbohydrate. FROZEN matching input (localization wall).
    static let fruitFoodGroup = "Fruits and Fruit Juices"

    /// Whether a reference row's carbohydrate is unknown rather than none (the owner's decision,
    /// 2026-12-04): the catalog stores a figure USDA never gave as 0. On the shipped files this is 30
    /// Foundation rows: the 17 dry beans at 0 % moisture, ten vegetables and fruits ("Blackberries,
    /// raw" at 8 kcal), prune and tart cherry juice, and seedless watermelon.
    ///
    /// USDA's file gives none for two sticks of butter either, and those stay: butter has none to speak
    /// of, and the rule reads the food (its fibre, or that it is a fruit), not the gap. A packaged or
    /// restaurant product is never judged; its label is its maker's.
    ///
    /// Only a typed search asks (``FoodCatalog``). The row still resolves by id, so a logged meal or a
    /// saved recipe keeps its food, and every machine-generated search still sees it.
    static func isMissingCarbohydrate(_ item: FoodItem) -> Bool {
        guard item.dataType != .branded, item.dataType != .restaurant, item.macros.carbs <= 0 else { return false }
        return (item.micronutrients.fiber ?? 0) >= fibreNeedingCarbohydrate || item.category == fruitFoodGroup
    }

    /// Millilitres in a bottle of table wine: the standard bottle, and the one USDA's own survey
    /// wines state ("0.5 bottle" = 375 g on "Wine, red"). The owner's decision, 2026-11-30.
    static let wineBottleMilliliters: Double = 750

    /// A bottle of table wine is ``wineBottleMilliliters`` where the row states no bottle of its own
    /// (the owner's decision, 2026-11-30). USDA's survey wines state half a bottle, so a recipe's "1
    /// bottle red wine" is weighed on them; its SR Legacy table wines, which the recipe editor and
    /// the pasted-recipe reader bind, state a fluid ounce and no bottle, so the same line there could
    /// only ask what one weighs. Such a row gets one "bottle" portion weighing 750 ml of its own
    /// stated fluid ounce (746 g at 29.4 g an ounce), read by `FoodPortionReader.bottleGrams(in:)`.
    ///
    /// A bottle the source states is never replaced, and every other row, and a wine that states no
    /// fluid ounce, is returned unchanged. A bottle is no `RecipeUnit`, so the portion joins no
    /// volume reading and moves no cup, glass or tap default. R2: passes over the row's own portions.
    static func bottlingTableWine(_ item: FoodItem) -> FoodItem {
        guard isTableWine(item), FoodPortionReader.bottleGrams(in: item.portions) == nil,
              !item.portions.contains(where: { FoodItemSearch.normalized($0.unit).contains(FoodPortionReader.bottleWord) }),
              let fluidOunce = item.portions.first(where: { $0.exactRecipeUnit == .fluidOunce && $0.amount > 0 && $0.gramWeight > 0 }),
              let bottleMilliliters = RecipeUnit.milliliter.baseAmount(for: wineBottleMilliliters),
              let ounceMilliliters = RecipeUnit.fluidOunce.baseAmount(for: 1)
        else { return item }
        let grams = fluidOunce.gramWeight / fluidOunce.amount * bottleMilliliters / ounceMilliliters
        guard grams.isFinite, grams > 0 else { return item }
        var bottled = item
        bottled.portions.append(FoodPortion(
            amount: 1, unit: FoodPortionReader.bottleWord, gramWeight: (grams * 10).rounded() / 10,
            description: "bottle (\(String(format: "%g", wineBottleMilliliters)) ml)"
        ))
        return bottled
    }

    /// US fluid ounces in a glass of table wine: the standard pour, and USDA's own stated serving on
    /// its SR Legacy table wines ("serving (5 fl oz)"). The owner's decision, 2026-11-30.
    static let wineGlassFluidOunces: Double = 5

    /// How an SR Legacy table wine's normalized name begins ("Alcoholic beverage, wine, table, red,
    /// Merlot"), or reads whole for the two USDA files without "table" (light and rosé). FROZEN
    /// matching inputs (localization wall): compared with the English names the catalog files store.
    /// Dessert wines state USDA's own 3.5 fl oz glass, and cooking wine is not poured by the glass.
    static let srLegacyTableWineNames: (prefix: String, whole: Set<String>) = (
        "alcoholic beverage wine table", ["alcoholic beverage wine light", "alcoholic beverages wine rose"]
    )

    /// Whether `item` is one of USDA's SR Legacy table wines (``srLegacyTableWineNames``).
    static func isTableWine(_ item: FoodItem) -> Bool {
        guard item.dataType == .srLegacy, item.category == "Beverages" else { return false }
        let name = FoodItemSearch.normalized(item.name)
        return name.hasPrefix(srLegacyTableWineNames.prefix) || srLegacyTableWineNames.whole.contains(name)
    }

    /// A glass of table wine is ``wineGlassFluidOunces`` fluid ounces where the row states no glass of
    /// its own (the owner's decision, 2026-11-30). USDA's SR Legacy table wines state a fluid ounce
    /// and a "serving (5 fl oz)" but no glass, so "a glass of wine" was read through the app's 12 fl
    /// oz drinking glass: 289 kcal where a pour is about 121. Such a row gets one portion stated
    /// exactly as a glass, weighing five of its own stated fluid ounces, which the converter then
    /// reads like any portion the source states.
    ///
    /// A glass the source states is never replaced (the owner's decision too): FNDDS's "Wine, red",
    /// "Wine, white", "Wine, rose" and "Wine, sparkling" keep their 6 fl oz glass, and a dessert wine
    /// its 3.5 fl oz one. Every other row, and a wine that states no fluid ounce, is returned
    /// unchanged; a glass of any other drink stays the 12 fl oz default. R2: passes over the row's
    /// own portions.
    static func pouringTableWineByTheGlass(_ item: FoodItem) -> FoodItem {
        guard isTableWine(item), !item.portions.contains(where: { $0.exactRecipeUnit == .glass }),
              let fluidOunce = item.portions.first(where: { $0.exactRecipeUnit == .fluidOunce && $0.amount > 0 && $0.gramWeight > 0 })
        else { return item }
        let grams = fluidOunce.gramWeight / fluidOunce.amount * wineGlassFluidOunces
        guard grams.isFinite, grams > 0 else { return item }
        var poured = item
        poured.portions.append(FoodPortion(
            amount: 1, unit: RecipeUnit.glass.rawValue, gramWeight: (grams * 10).rounded() / 10,
            description: "glass (\(String(format: "%g", wineGlassFluidOunces)) fl oz)"
        ))
        return poured
    }

    /// F6: types a compact-source `srLegacy` row `branded` when its category is not an SR Legacy food
    /// group, or when it is one of the ``brandedFDCIDsInSRFoodGroups``. Every other row is returned
    /// unchanged.
    static func retypingMisfiledBrandedProducts(_ item: FoodItem) -> FoodItem {
        guard isMisfiledBrandedProduct(id: item.id, category: item.category, dataType: item.dataType) else { return item }
        var retyped = item
        retyped.dataType = .branded
        return retyped
    }

    /// Whether a compact-source row is a packaged product the source filed as SR Legacy. Also asked of a
    /// row's name alone (``SQLiteBundledFoodSource/referenceNames(limit:)``).
    static func isMisfiledBrandedProduct(id: UUID, category: String, dataType: FoodDataType) -> Bool {
        guard dataType == .srLegacy, let fdcID = compactSourceFDCID(id) else { return false }
        return !srLegacyFoodGroups.contains(category) || brandedFDCIDsInSRFoodGroups.contains(fdcID)
    }

    /// The FDC id a compact-source stable id carries (`00000000-0000-5000-8000-<12-digit fdcId>`), or
    /// nil for any other id.
    static func compactSourceFDCID(_ id: UUID) -> Int? {
        let text = id.uuidString
        guard text.hasPrefix(compactSourceIDPrefix) else { return nil }
        return Int(text.suffix(12))
    }

    /// F1(a): rewrites a raw FDC serving-unit code (`GRM`, `GM`, `MLT`) to the token it means.
    /// Every other row is returned unchanged.
    static func aliasingRawServingUnit(_ item: FoodItem) -> FoodItem {
        let code = item.servingUnit.trimmingCharacters(in: .whitespaces).uppercased()
        guard let canonical = rawServingUnitAliases[code] else { return item }
        var aliased = item
        aliased.servingUnit = canonical
        return aliased
    }

    /// F2: puts a compact-source branded row on the per-100 g (ml) basis its macros are stated on,
    /// keeping a gram label serving as a count portion. Every other row is returned unchanged.
    static func rebasingBrandedNutrients(_ item: FoodItem) -> FoodItem {
        guard item.dataType == .branded || item.dataType == .restaurant,
              item.id.uuidString.hasPrefix(compactSourceIDPrefix),
              let unit = RecipeUnit.normalized(item.servingUnit),
              unit == .gram || unit == .milliliter else { return item }
        let label = item.servingSize
        guard label.isFinite, label > 0, label != brandedNutrientBasis else { return item }
        var rebased = item
        rebased.servingSize = brandedNutrientBasis
        rebased.servingUnit = unit.rawValue
        if unit == .gram {
            rebased.portions.append(FoodPortion(
                amount: 1,
                unit: RecipeUnit.each.rawValue,
                gramWeight: label,
                description: "1 serving (\(String(format: "%g", label)) g)"
            ))
        }
        return rebased
    }
}
