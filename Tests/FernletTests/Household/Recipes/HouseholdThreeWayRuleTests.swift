import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// THE ONE RULE (household step 2d, `HouseholdRecipeMerge`), by its table in the module's landing page: which words of a
/// person's own shared recipe stand, for every combination, in every part of a recipe.
@Suite struct HouseholdThreeWayRuleTests {
    /// One part of a recipe, with a text for each thing it can say.
    enum Part: CaseIterable {
        case name, servings, lines, steps, makes, page, food, block

        /// The recipe with this part saying `text`, and nothing else different.
        func saying(_ text: Int) -> HouseholdRecipeContent {
            var content = HouseholdThreeWayRuleTests.plain
            switch self {
            case .name: content.recipe.name = "Name \(text)"
            case .servings: content.recipe.servings = 10 + text
            case .lines: content.recipe.ingredients[0].quantity = 100 + Double(text)
            case .steps: content.recipe.steps = [RecipeStep(text: "Step \(text).", method: .mix)]
            case .makes: content.recipe.makes = RecipeYield(quantity: 10 + Double(text), unit: "cup")
            case .page: content.recipe.webImport?.ingredientLines = ["line \(text)"]
            case .food: content.foods[HouseholdThreeWayRuleTests.flourIndex].macros.protein = 10 + text
            case .block: content.blocks[0].name = "Sauce \(text)"
            }
            return content
        }

        func key(in content: HouseholdRecipeContent) -> HouseholdPartKey {
            switch self {
            case .name: .name
            case .servings: .servings
            case .lines: .lines
            case .steps: .steps
            case .makes: .makes
            case .page: .page
            case .food: .food(HouseholdThreeWayRuleTests.flour.id)
            case .block: .block(content.blocks[0].id)
            }
        }
    }

    /// What a copy says: the text once, the one both last had, the household's newer one, or what the person typed.
    enum Text: Int { case once = 0, agreed = 1, newer = 2, typed = 3 }

    private static let flour = KitchenFixtures.food("Flour", barcode: "00000000000017")
    /// Foods are listed by id, which is another each run.
    private static let flourIndex = plain.foods.firstIndex { $0.id == flour.id } ?? 0

    private static let plain: HouseholdRecipeContent = {
        let oil = KitchenFixtures.food("Oil")
        let sauce = KitchenFixtures.recipe("Sauce", [oil])
        var bread = KitchenFixtures.recipe("Bread", [flour])
        bread.ingredients.append(RecipeFood.line(using: sauce, servings: 2))
        bread.webImport = RecipeWebImport(sourceURLString: "https://example.com", ingredientLines: ["line"], macros: Macros(protein: 1, carbs: 1, fat: 1),
                                          uncountedIngredientLines: 0)
        return HouseholdRecipeContent(recipe: bread, foods: [flour, oil], blocks: [sauce]).replacing(recipes: [:], foods: [:])
    }()

    /// A row and a ledger hold digests a build made whose step reader found other tags in the same words. A copy nobody tagged by
    /// hand is still known by them; one with a time set by hand is not.
    @Test func anotherBuildsReadingOfTheStepsChangesNothing() throws {
        let text = "Simmer for 20 minutes."
        var untouched = Self.plain, otherwise = Self.plain, byHand = Self.plain
        untouched.recipe.steps = [RecipeStep(text: text)]
        untouched.blocks[0].steps = [RecipeStep(text: text)]
        otherwise.recipe.steps = [RecipeStep(text: text, durationSeconds: 60, method: .mix)]
        otherwise.blocks[0].steps = [RecipeStep(text: text, durationSeconds: 60, method: .mix)]
        byHand.recipe.steps = [RecipeStep(text: text, durationSeconds: 5 * 60)]
        byHand.blocks[0].steps = [RecipeStep(text: text, durationSeconds: 5 * 60)]
        let older = HouseholdRecipeParts(otherwise)
        for key in [HouseholdPartKey.steps, .block(Self.plain.blocks[0].id)] {
            // As it is written down and read back.
            let digest = try #require(older[key].flatMap { HouseholdPartDigest(token: $0.token) })
            #expect(digest == older[key])
            #expect(HouseholdRecipeParts(untouched)[key]?.full != digest.full)
            #expect(HouseholdRecipeParts(untouched).says(key, digest))
            #expect(!HouseholdRecipeParts(byHand).says(key, digest))
        }
    }

    /// Whoever reads a row later reads its steps as they were read when it was written.
    @Test func aRowCarriesItsStepsAsTheyWereRead() throws {
        var content = Self.plain
        content.recipe.steps = [RecipeStep(text: "Simmer for 20 minutes.")]
        let sent = HouseholdRecipeSending.outgoing(content, at: Date())
        #expect(sent.recipe.steps?.first?.durationSeconds == 20 * 60)
        #expect(HouseholdRecipeParts(sent)[.steps] == HouseholdRecipeParts(content)[.steps])
    }

    /// One row of the table.
    struct Case {
        /// Whether what both last said is known here; which of the older texts the household's row lists; whether its list has no
        /// more room, so that one may have fallen off.
        let knowsAgreed: Bool, listsAgreed: Bool, listsOnce: Bool, isFull: Bool
        let book: Text, household: Text
        /// Whose words stand, and whether the person is asked.
        let stands: Text, isAsked: Bool
    }

    /// Every combination of what the book says, what the household says, and what is known.
    private static let table: [Case] = {
        var out: [Case] = []
        for known in 0 ..< 16 {
            let (knowsAgreed, listsAgreed, listsOnce, isFull) = (known & 1 != 0, known & 2 != 0, known & 4 != 0, known & 8 != 0)
            for household in [Text.agreed, .newer] {
                for book in [Text.once, .agreed, .newer, .typed] where !(book == .newer && household == .agreed) {
                    let isOld = (book == .agreed && (listsAgreed || (knowsAgreed && isFull))) || (book == .once && listsOnce)
                    let isTheSame = book == household
                    out.append(Case(knowsAgreed: knowsAgreed, listsAgreed: listsAgreed, listsOnce: listsOnce, isFull: isFull, book: book, household: household,
                                    stands: isTheSame || isOld ? household : book, isAsked: !isTheSame && !isOld))
                }
            }
        }
        return out
    }()

    @Test(arguments: Part.allCases) func theBookAndTheHousehold(_ part: Part) {
        #expect(Self.table.count == 112)
        for row in Self.table {
            let mine = part.saying(row.book.rawValue), theirs = part.saying(row.household.rawValue), key = part.key(in: mine)
            let older = { (text: Text) in HouseholdPartEntry(key: key, digest: HouseholdRecipeParts(part.saying(text.rawValue))[key] ?? .plain(Data())) }
            var listed = (row.listsAgreed && row.household != .agreed ? [older(.agreed)] : []) + (row.listsOnce ? [older(.once)] : [])
            if row.isFull {
                listed += (0 ..< HouseholdRecipePolicy.maxEarlierTexts).map { HouseholdPartEntry(key: key, digest: .plain(Data([UInt8($0)]))) }
            }
            let known = HouseholdRecipeMerge.Known(agreed: row.knowsAgreed ? HouseholdRecipeParts(part.saying(Text.agreed.rawValue)) : HouseholdRecipeParts(),
                                                   listed: listed)
            let parts = HouseholdRecipeParts(mine)
            let merged = HouseholdRecipeMerge.book(mine, parts: parts, with: theirs, theirParts: HouseholdRecipeParts(theirs), known: known)
            let what = "\(part): the book says \(row.book), the household \(row.household), both last said it: \(row.knowsAgreed), listed: \(row.listsAgreed) \(row.listsOnce), full: \(row.isFull)"
            // SHOWN, LOADED BY THE EDITOR, and WRITTEN TO THE BOOK before a save: one and the same.
            #expect(HouseholdRecipeParts(merged.content)[key] == HouseholdRecipeParts(part.saying(row.stands.rawValue))[key], "\(what)")
            #expect(merged.taken == (row.stands == row.book ? [] : [key]), "\(what)")
            // ASKED: exactly where the person's words stand against the household's.
            #expect(merged.kept.map(\.key) == (row.isAsked ? [key] : []), "\(what)")
            #expect(merged.lost.isEmpty, "\(what)")
            // Nothing else moved.
            let others = HouseholdRecipeParts(merged.content).differing(from: parts).map(\.key).filter { $0 != key }
            #expect(others.isEmpty, "\(what): \(others)")
        }
    }

    /// PUBLISHED: what an act says, put together with what the household says since.
    @Test(arguments: Part.allCases, [true, false]) func anActAndTheHousehold(_ part: Part, isLater: Bool) {
        let base = HouseholdRecipeParts(part.saying(Text.agreed.rawValue))
        for mine in [Text.agreed, .typed] {
            for household in [Text.agreed, .newer] {
                let said = part.saying(mine.rawValue), theirs = part.saying(household.rawValue), key = part.key(in: said)
                let changed: Set<HouseholdPartKey> = mine == .typed ? [key] : []
                let merged = HouseholdRecipeMerge.act(said, said: changed, base: base, with: theirs) { _ in isLater }
                let wins = mine == .typed && (household == .agreed || isLater) ? mine : household
                #expect(HouseholdRecipeParts(merged.content)[key] == HouseholdRecipeParts(part.saying(wins.rawValue))[key], "\(part) \(mine) \(household)")
                #expect(merged.lost.map(\.key) == (mine == .typed && household == .newer && !isLater ? [key] : []), "\(part) \(mine) \(household)")
            }
        }
    }

    /// Two parts, changed on two devices: both stand. The older rule took one side whole.
    @Test func twoPartsChangedApartAreBothKept() {
        for one in Part.allCases {
            for other in Part.allCases where other != one {
                let base = HouseholdRecipeParts(Self.plain), mine = one.saying(3), theirs = other.saying(2)
                let shown = HouseholdRecipeMerge.book(mine, parts: HouseholdRecipeParts(mine), with: theirs, theirParts: HouseholdRecipeParts(theirs),
                                                      known: HouseholdRecipeMerge.Known(agreed: base, listed: base.entries))
                let act = HouseholdRecipeMerge.act(mine, said: [one.key(in: mine)], base: base, with: theirs) { _ in false }
                for merged in [shown, act] {
                    let parts = HouseholdRecipeParts(merged.content)
                    #expect(parts[one.key(in: mine)] == HouseholdRecipeParts(mine)[one.key(in: mine)], "\(one) beside \(other)")
                    #expect(parts[other.key(in: theirs)] == HouseholdRecipeParts(theirs)[other.key(in: theirs)], "\(other) beside \(one)")
                }
            }
        }
    }

    /// An older Fernlet's copy gives back what it dropped, whether the rest is old, the same, or typed there.
    @Test func whatAnOlderFernletDroppedIsPutBack() {
        var stripped = Self.plain
        stripped.recipe = SimKitchen.asAnOlderFernletWrites(stripped.recipe)
        stripped.recipe.webImport?.uncountedIngredientLines = nil
        let parts = HouseholdRecipeParts(Self.plain)
        for name in ["Bread", "Typed on the old one"] {
            stripped.recipe.name = name
            let merged = HouseholdRecipeMerge.book(stripped, parts: HouseholdRecipeParts(stripped), with: Self.plain, theirParts: parts,
                                                   known: HouseholdRecipeMerge.Known(agreed: parts))
            #expect(merged.content.recipe.steps == Self.plain.recipe.steps && merged.content.recipe.makes == Self.plain.recipe.makes)
            #expect(merged.content.recipe.name == name)
            #expect(merged.kept.map(\.key) == (name == "Bread" ? [] : [.name]))
        }
    }
}
