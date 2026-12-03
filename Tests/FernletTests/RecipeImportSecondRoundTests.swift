// RecipeImportSecondRoundTests.swift
// FernletTests
//
// What independent readers of the recipe import found wrong after the first round (2026-12-03): amounts that were
// wrong and said to be sure, foods of the wrong animal, cans weighed with their liquid, words that hid a food the
// plain word finds, and the helper's links between a plain ingredient and another part. Made-up lines against the
// shipped catalog, no model.

import Foundation
import Testing
import AIContext
@testable import AIProviders
@testable import FernletDomainModel
@testable import FoodCatalog

/// The second round of the recipe importer's matching, against the shipped catalog.
struct RecipeImportSecondRoundTests {
    typealias Reading = ParsedIngredientLine.UnitReading
    typealias Bound = (row: PastedIngredientRow, food: FoodItem?, grams: Double?)

    private static func catalog() throws -> FoodCatalog {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        return catalog
    }

    private static func bound(
        _ quantity: Double, _ unit: String, _ food: String, _ reading: Reading = .stated, states: Set<RecipeFoodState> = [],
        line: String? = nil, in catalog: FoodCatalog
    ) -> Bound {
        var parsed = ParsedIngredientLine(quantity: quantity, unit: unit, name: food, unitReading: reading)
        parsed.states = states
        let written = PastedIngredientLine(original: line ?? "\(quantity) \(unit) \(food)", quantity: quantity, unit: unit, food: food)
        let row = PastedRecipeReader.bind(written, readAs: parsed, catalog: catalog)
        let item = row.input.selectedFoodItemId.flatMap { catalog.item(id: $0) }
        return (row, item, item.flatMap { row.input.recipeLine(for: $0).servingConversion(using: $0)?.grams })
    }

    private static func weighs(_ bound: Bound, _ grams: Double) -> Bool {
        bound.grams.map { abs($0 - grams) <= grams * 0.03 } == true
    }

    // MARK: - Cans

    /// A can's written size counts its liquid: on a row of drained food it is the agreed drained weight, in
    /// proportion, said drained or not.
    @Test func aSizedCanOfDrainedFoodIsDrained() throws {
        let catalog = try Self.catalog()
        let lines: [(line: String, quantity: Double, unit: String, states: Set<RecipeFoodState>, grams: Double)] = [
            ("1 can (15 oz) black beans, drained and rinsed", 15, "oz", [.drained], 254), ("1 (15 oz) can black beans", 15, "oz", [], 254),
            ("2 x 400g tins black beans, drained", 800, "g", [.drained], 478)
        ]
        for expected in lines {
            let bound = Self.bound(expected.quantity, expected.unit, "black beans", states: expected.states, line: expected.line, in: catalog)
            #expect(Self.weighs(bound, expected.grams), "\(expected.line) weighs \(bound.grams ?? -1)")
            #expect(bound.row.match == .check, "\(expected.line)")
        }
        let hearts = Self.bound(14, "oz", "artichoke hearts", states: [.canned, .drained], line: "1 can (14 oz) artichoke hearts, drained and chopped", in: catalog)
        #expect((hearts.grams ?? 0) < 300 && hearts.row.match == .check, "a can the line drains: \(hearts.grams ?? -1)")
        let stated = Self.bound(240, "g", "black beans", states: [.drained], line: "240 g drained black beans (1 can)", in: catalog)
        #expect(Self.weighs(stated, 240), "a drained weight the line states is the drained weight")
        let plain = Self.bound(200, "g", "black beans", line: "200 g black beans", in: catalog)
        #expect(Self.weighs(plain, 200), "no can, no liquid")
    }

    /// A can's food in another state is the same food, not another that is canned.
    @Test func aCanDoesNotChooseAnotherFood() throws {
        let catalog = try Self.catalog()
        let cream = Self.bound(13.5, "oz", "coconut cream", states: [.canned], line: "1 13.5 oz can coconut cream", in: catalog)
        #expect(cream.food?.name.contains("sweetened") == false, "\(cream.food?.name ?? "nothing")")
        let sauce = Self.bound(16, "oz", "tomato sauce", states: [.canned], line: "2 (8 oz) cans tomato sauce", in: catalog)
        #expect(sauce.food?.name.contains("chili") == false, "\(sauce.food?.name ?? "nothing")")
        let corn = Self.bound(1, "can", "sweetcorn", .countNoun(.can), line: "1 tin sweetcorn, drained", in: catalog)
        #expect(corn.food?.name.contains("canned") == true, "\(corn.food?.name ?? "nothing")")
        let sized = Self.bound(325, "g", "sweetcorn", states: [.canned, .drained], line: "1 tin sweetcorn (325g), drained", in: catalog)
        #expect(sized.food?.name.contains("canned") == true && Self.weighs(sized, 260), "\(sized.food?.name ?? "nothing") \(sized.grams ?? -1)")
    }

    // MARK: - The wrong food

    @Test func theFoodIsOfTheAnimalTheLineMeans() throws {
        let catalog = try Self.catalog()
        let foods: [(food: String, opens: String)] = [
            ("scallops", "Mollusks, scallop"), ("sirloin", "Beef"), ("flank steak", "Beef"), ("baby back ribs", "Pork"), ("whole chicken", "Chicken")
        ]
        for expected in foods {
            let found = Self.bound(1, "lb", expected.food, line: "1 lb \(expected.food)", in: catalog).food?.name ?? "nothing"
            #expect(found.hasPrefix(expected.opens), "\(expected.food) binds \(found)")
        }
        let bird = Self.bound(1, "each", "chicken", .countWord, line: "1 whole chicken", in: catalog)
        #expect(bird.food?.name.contains("meat and skin") == true && Self.weighs(bird, 920))
        for food in ["Impossible ground beef", "Beyond beef", "vegan chicken", "plant-based sausage", "meatless meatballs"] {
            let found = Self.bound(1, "lb", food, line: "1 lb \(food)", in: catalog).food
            let family = found.map { RecipeRowState(name: $0.name, category: $0.category).family }
            let isStandIn = found.map { !Set(FoodItemSearch.normalized($0.name).split(separator: " ").map(String.init)).isDisjoint(with: RecipeFoodWords.analogs) }
            #expect(family != .meat || isStandIn == true, "\(food) binds \(found?.name ?? "")")
        }
    }

    @Test func fatStatedAsFatChoosesTheLean() throws {
        let catalog = try Self.catalog()
        for line in ["500 g beef mince (5% fat)", "500 g beef mince, 5% fat", "500 g 5% fat beef mince"] {
            let bound = Self.bound(500, "g", "beef mince", line: line, in: catalog)
            #expect(bound.food?.name.contains("95% lean") == true, "\(line) binds \(bound.food?.name ?? "nothing")")
        }
        let turkey = Self.bound(1, "lb", "ground turkey", line: "1 lb 99/1 ground turkey", in: catalog)
        #expect(turkey.food?.name.contains("fat free") == true, "\(turkey.food?.name ?? "nothing")")
        #expect(RecipeLeanRatio.stated(in: "1 cup 2% fat milk") == nil)
    }

    @Test func stockByTheCubeIsDry() throws {
        let catalog = try Self.catalog()
        for (food, line) in [("beef stock", "1 beef stock cube"), ("vegetable stock", "1 vegetable stock cube"), ("chicken stock", "2 chicken stock cubes")] {
            let bound = Self.bound(1, "cube", food, .countNoun(.cube), line: line, in: catalog)
            #expect(bound.food.map { RecipeRowState(name: $0.name, category: $0.category).isDried } == true, "\(line) binds \(bound.food?.name ?? "nothing")")
        }
        let powder = Self.bound(1, "tsp", "chicken stock powder", in: catalog)
        #expect(powder.food?.name.contains("dry") == true && Self.weighs(powder, 2))
        let liquid = Self.bound(1, "cup", "chicken stock", in: catalog)
        #expect(liquid.food?.name.contains("ready-to-serve") == true)
    }

    // MARK: - The wrong weight

    @Test func aRowsOddCupIsNotUsed() throws {
        let catalog = try Self.catalog()
        let chips = Self.bound(1, "cup", "chocolate chips", in: catalog)
        #expect(Self.weighs(chips, 168) && chips.row.match == .check, "\(chips.grams ?? -1)")
        let seeds = Self.bound(0.25, "cup", "sunflower seeds", in: catalog)
        #expect(Self.weighs(seeds, 36), "shelled: \(seeds.grams ?? -1)")
        let orzo = Self.bound(1, "cup", "orzo", in: catalog)
        #expect(Self.weighs(orzo, 168), "no cup of shells: \(orzo.grams ?? -1)")
        #expect(Self.weighs(Self.bound(2, "cup", "elbow macaroni", in: catalog), 244))
        let powder = Self.bound(0.5, "cup", "protein powder", in: catalog)
        #expect((powder.grams ?? 0) < 60 && powder.row.match == .check, "\(powder.grams ?? -1)")
        let cakes = Self.bound(2, "serving", "rice cakes", .bareCount, line: "2 rice cakes", in: catalog)
        #expect(Self.weighs(cakes, 18) && cakes.row.match == .check, "\(cakes.food?.name ?? "") \(cakes.grams ?? -1)")
        let unit = Self.bound(8, "serving", "scallops", .bareCount, line: "8 scallops", in: catalog)
        #expect(Self.weighs(unit, 120) && unit.row.match == .check, "a unit of two large ones is not one scallop")
    }

    /// Weighed with a shell, a bone or a heaped spoon, or with another kind in brackets: to check.
    @Test func whatTheWeightLeavesOutIsToCheck() throws {
        let catalog = try Self.catalog()
        for (quantity, unit, food, line) in [
            (2.0, "lb", "clams", "2 lb clams"), (2, "lb", "chicken wings", "2 lb chicken wings"), (3, "lb", "short ribs", "3 lb short ribs"),
            (1, "tbsp", "flour", "1 heaped tbsp flour"), (200, "g", "raspberries", "200 g raspberrys"), (225, "g", "ring of chorizo", "1 ring of chorizo (225 g)"), (225, "g", "chorizo", "1 ring of chorizo (225 g)"), (0.5, "cup", "bread crumbs", "1/2 cup bread crums")
        ] {
            #expect(Self.bound(quantity, unit, food, line: line, in: catalog).row.match == .check, "\(line)")
        }
        let bird = Self.bound(4, "lb", "chicken", line: "1 whole chicken, 4 lb", in: catalog)
        #expect(bird.row.match == .check, "a bird's weight counts its bones")
        let thighs = Self.bound(800, "g", "chicken thighs", line: "4 bone-in chicken thighs (800g)", in: catalog)
        #expect(thighs.food?.name.contains("skinless") == false && thighs.row.match == .check, "\(thighs.food?.name ?? "nothing")")
        let lean = Self.bound(500, "g", "beef mince 95/5", line: "500 g beef mince (5% fat)", in: catalog)
        #expect(lean.food?.name.contains("95% lean") == true && lean.row.match == .confident, "the reader's own writing of the fat")
        #expect(Self.bound(200, "g", "raspberries", line: "200 g raspberries", in: catalog).row.match == .confident)
    }

    // MARK: - Coverage

    /// Words that say how a food looks, or where it is from, do not hide the food the plain word finds.
    @Test func wordsBesideTheFoodDoNotHideIt() throws {
        let catalog = try Self.catalog()
        let foods: [(food: String, says: String)] = [
            ("hot vegetable stock", "vegetable broth"), ("white rum", "Rum")
        ]
        // The owner's own words since the second list.
        for (food, says) in [("stale bread", "Bread, white"), ("ready rolled puff pastry", "Puff pastry"), ("flat leaf parsley", "Parsley, fresh"),
                             ("cooking apples", "Apples, raw"), ("english cucumber", "Cucumber"), ("granulated garlic", "garlic powder"),
                             ("rigatoni noodles", "Pasta, dry"), ("light mozzarella", "part skim"), ("whole black peppercorns", "pepper, black")] {
            #expect(Self.bound(100, "g", food, in: catalog).food?.name.contains(says) == true, "\(food)")
        }
        for expected in foods {
            let bound = Self.bound(100, "g", expected.food, in: catalog)
            #expect(bound.food?.name.contains(expected.says) == true && bound.row.match == .check, "\(expected.food) binds \(bound.food?.name ?? "nothing")")
        }
        for (food, says) in [("lite cheddar", "reduced fat")] {
            let bound = Self.bound(100, "g", food, in: catalog)
            #expect(bound.food?.name.contains(says) == true && bound.row.match == .check, "\(food) binds \(bound.food?.name ?? "nothing")")
        }
        #expect(Self.bound(100, "g", "walnuts", states: [.dried], line: "100 g dried walnuts", in: catalog).food?.name.contains("english") == true)
        for (food, isNot) in [("cacao powder", "drink"), ("rice krispies", "TREATS")] {
            let found = Self.bound(1, "cup", food, in: catalog).food?.name ?? ""
            #expect(!found.contains(isNot), "\(food) binds \(found)")
        }
        let saltfish = Self.bound(1, "serving", "saltfish", .bareCount, line: "1 saltfish", in: catalog).food
        #expect(saltfish?.name == "Fish, cod, Atlantic, dried and salted", "no canned fish with salt")
        for food in ["black pudding", "sweetener"] {
            #expect(Self.bound(100, "g", food, in: catalog).food == nil, "\(food) is a whole class of foods")
        }
        #expect(Self.bound(100, "g", "red sauce", in: catalog).food?.name.contains("Enchilada") != true)
        #expect(Self.bound(100, "ml", "cooking sherry", in: catalog).food?.name.hasPrefix("Wine") == true, "no cherry")
    }

    /// The owner's weights are reached by a line with one more word, and bind the row they are of.
    @Test func theOwnersWeightsAreReached() throws {
        let catalog = try Self.catalog()
        let lines: [(quantity: Double, unit: String, food: String, reading: Reading, line: String, says: String, grams: Double)] = [
            (2, "head", "baby gem lettuce", .countNoun(.head), "2 heads baby gem lettuce", "Lettuce", 200),
            (2, "bag", "microwave rice", .countNoun(.bag), "2 bags microwave rice", "cooked", 500),
            (2, "packet", "microwave rice", .countNoun(.packet), "2 pouches microwave rice", "cooked", 500),
            (2, "serving", "pouches microwave rice", .bareCount, "2 pouches microwave rice", "cooked", 500),
            (10, "serving", "street taco tortillas", .bareCount, "10 street taco tortillas", "Tortillas", 140),
            (20, "serving", "oreos", .bareCount, "20 oreos", "chocolate sandwich", 240),
            (4, "fillet", "anchovy", .countNoun(.fillet), "4 anchovy fillets", "canned", 16),
            (2, "fillet", "chicken breast", .countNoun(.fillet), "2 chicken breast fillets", "breast", 544),
            (2, "serving", "shallotts", .bareCount, "2 shallotts", "Shallots", 60),
            (3, "slice", "tomato", .stated, "3 slices tomato", "Tomatoes", 60)
        ]
        for expected in lines {
            let bound = Self.bound(expected.quantity, expected.unit, expected.food, expected.reading, line: expected.line, in: catalog)
            #expect(bound.food?.name.contains(expected.says) == true && Self.weighs(bound, expected.grams),
                    "\(expected.line): \(bound.food?.name ?? "nothing") \(bound.grams ?? -1)")
        }
        let punnet = Self.bound(1, "serving", "punnet cherry tomatoes", .bareCount, line: "1 punnet cherry tomatoes", in: catalog)
        #expect(punnet.food?.name.hasPrefix("Tomatoes") == true && Self.weighs(punnet, 250), "a punnet is not one tomato")
        let courgette = Self.bound(1, "each", "courgette", .countWord, line: "1 large courgette", in: catalog)
        #expect(Self.weighs(courgette, 323), "the row's own large one")
        let chiles = Self.bound(2, "serving", "ancho chiles", .bareCount, states: [.dried], line: "2 dried ancho chiles", in: catalog)
        #expect(chiles.food?.name == "Peppers, ancho, dried" && Self.weighs(chiles, 34))
        let rotel = Self.bound(1, "can", "rotel", .countNoun(.can), line: "1 can rotel", in: catalog)
        #expect(rotel.food?.name.contains("with green chilies") == true && Self.weighs(rotel, 283), "the owner wrote both names of it")
        for weight in RecipeAgreedWeight.table {
            guard let id = weight.fdc.flatMap(RecipeApprovedFood.rowID(fdc:)) else { continue }
            #expect(catalog.item(id: id) != nil, "\(weight.foods): no row \(weight.fdc ?? 0)")
        }
    }

    /// A spoon or cup its own row cannot weigh takes the plain food's of its kind, said to be an estimate.
    @Test func aMeasureIsBorrowedFromThePlainFood() throws {
        let catalog = try Self.catalog()
        let lines: [(quantity: Double, unit: String, food: String, grams: Double)] = [
            (0.25, "cup", "sweet onion", 40), (1, "cup", "vanilla greek yogurt", 245), (1, "cup", "ham", 140)
        ]
        for expected in lines {
            let bound = Self.bound(expected.quantity, expected.unit, expected.food, in: catalog)
            #expect(Self.weighs(bound, expected.grams) && bound.row.isEstimatedAmount && bound.row.match == .check,
                    "\(expected.food): \(bound.food?.name ?? "nothing") \(bound.grams ?? -1)")
        }
        for food in ["hemp hearts", "espresso powder", "corn flakes"] {
            let bound = Self.bound(2, "tbsp", food, in: catalog)
            #expect(!bound.row.isEstimatedAmount, "\(food) has no plain kind to weigh as")
        }
    }

    @Test func moreMisspellingsAreCorrected() throws {
        let catalog = try Self.catalog()
        #expect(Self.bound(200, "ml", "dashi", in: catalog).food?.name.contains("Yogurt") != true, "dashi is no misspelt dahi")
        for (food, says) in [("marscapone", "Mascarpone"), ("coco powder", "Cocoa"), ("chicken both", "chicken broth"),
                             ("nan bread", "naan"), ("white whine", "wine, table, white"), ("smoked parika", "paprika"), ("scallons", "scallions"),
                             ("creme cheese", "cream"), ("sour creme", "Cream, sour"), ("powder sugar", "Sugars, powdered")] {
            let bound = Self.bound(1, "cup", food, in: catalog)
            #expect(bound.food?.name.localizedCaseInsensitiveContains(says) == true, "\(food) binds \(bound.food?.name ?? "nothing")")
            #expect(bound.row.match == .check, "\(food) was corrected")
        }
    }

    @Test func moreThatCountsNothing() {
        for food in ["swerve brown sugar", "Lakanto monkfruit sweetener", "Tony Chachere's", "powdered erythritol"] {
            #expect(RecipeFoodWording.countsNothing(food) && RecipeSeasonings.isSeasoning(named: food), "\(food)")
        }
        #expect(!RecipeFoodWording.countsNothing("brown sugar") && !RecipeSeasonings.isSeasoning(named: "brown sugar"))
    }

    // MARK: - The helper's links

    private static func part(_ id: Int, _ title: String, _ lines: [String]) -> RecipePart {
        RecipePart(id: id, title: title, lines: lines.enumerated().map { offset, text in
            RecipePartLine(id: id * 100 + offset, line: SharedRecipePageReader.ingredientLine(text, languages: InputLanguages([.english])))
        })
    }

    /// A helper's link on a line that is a food by itself is dropped; one on a line that names none, and every
    /// link the rules made, is kept.
    @Test func aPlainFoodIsNoPart() throws {
        let catalog = try Self.catalog()
        let parts = [
            Self.part(0, "Salsa verde", ["1 bunch parsley", "2 tbsp capers", "100 ml olive oil"]),
            Self.part(1, "Horseradish & lime buttermilk", ["400 ml buttermilk", "1 lime"]),
            Self.part(2, "To serve", ["2 tbsp butter", "1 cucumber", "300 g pasta", "3 tbsp green sauce", "90 ml dill oil", "450 ml prepared buttermilk sauce"])
        ]
        var reading = RecipePartsReading(parts: parts, links: RecipePartsReader.proposedLinks(for: parts))
        let rules = reading.links
        let helped = [200, 201, 202, 203, 204].filter { id in !rules.contains { $0.lineID == id } }
        reading.links += helped.map { RecipePartLink(lineID: $0, partID: 0, isSure: false) }
        let kept = reading.droppingHelperLinks(onFoodsOf: catalog)
        #expect(Set(kept.links.map(\.lineID)) == Set(rules.map(\.lineID)).union([203, 204]), "\(kept.links)")
        #expect(kept.parts == reading.parts)
        reading.links = [RecipePartLink(lineID: 200, partID: 0, isSure: true)]
        #expect(reading.droppingHelperLinks(onFoodsOf: catalog).links.count == 1, "a link the person made is never dropped")
    }
}
