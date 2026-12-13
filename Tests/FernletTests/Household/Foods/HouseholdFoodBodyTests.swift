import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// What a `product` or `food` row says, what it never carries, and what somebody else's may do to this device: nothing.
@MainActor
@Suite struct HouseholdFoodBodyTests {
    nonisolated static let at = Date(timeIntervalSince1970: 1_800_000_000.75)
    private static let item = HouseholdItemID(uuid: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!)

    private func theirs(_ json: String) -> (body: HouseholdFoodBody, food: FoodItem)? {
        HouseholdFoodBody.readingTheirs(Data(json.utf8), item: Self.item)
    }

    /// A food as JSON with some keys replaced by what a changed app might write.
    private func json(_ changes: [String: Any], body: [String: Any] = [:]) throws -> String {
        let bytes = try HouseholdRecipeCoding.encoder().encode(PantryFixtures.scanned("Cereal"))
        var food = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        food.merge(changes) { _, new in new }
        return String(decoding: try JSONSerialization.data(withJSONObject: ["food": food].merging(body) { _, new in new }), as: UTF8.self)
    }

    // MARK: - What never travels

    /// When it was scanned and what was searched for are in no byte that leaves, nor the mark of a recipe's copy, and the link
    /// says nothing of who shared it.
    @Test func noScanTimeSearchTextOrMarkIsInTheRowOrTheFile() async throws {
        let pantry = try await SimPantry.make()
        var food = PantryFixtures.scanned("Cereal", sourceURL: "https://shop.example/oats?utm_source=mum&igsh=abc")
        food.tags = ["web-import", "web-query:what mum typed"]
        food = food.householdCopy(id: food.id)
        pantry.desk("rae").cameToFront()
        await pantry.make("rae", food, shares: true)
        let filed = try #require(pantry.filings["rae"]?.loadFoodLedger())
        let file = String(decoding: try JSONEncoder().encode(filed), as: UTF8.self)
        await pantry.refresh()
        let row = try #require(await pantry.house.phone("mike").session.replica.visibleRows(of: .product).first)
        let text = String(decoding: row.row.body, as: UTF8.self)
        #expect(text.contains("web-import") && file.contains("web-import"))
        for word in ["web-query", "mum", "lastVerified", "1799000123", "household-copy", "igsh"] {
            #expect(!text.contains(word), "\(word) in the row")
            #expect(!file.contains(word), "\(word) in what waits")
        }
        #expect(pantry.book("rae").food(food.id) == food, "her own keeps all of it")
        #expect(pantry.row(food.id)?.shown.lastVerified == nil)
    }

    /// What was searched for leaves in no link either: a shop puts it in the address of the product. What names the item stays,
    /// when it looks like a number or a code; her own link keeps all of it, and is no change made anywhere.
    @Test func searchWordsLeaveInNoLink() async throws {
        let pantry = try await SimPantry.make()
        let link = "https://rae:secret@shop.example/Oat-Bar/dp/B000?crid=2X&Keywords=low+sodium+diabetic+oat+bar&qid=1799000123&productID=77-a&v=oat%20bar#diabetic"
        var food = PantryFixtures.scanned("Oat bar", sourceURL: link)
        food.tags = ["web-import"]
        await pantry.make("rae", food)
        await pantry.refresh()
        let row = try #require(await pantry.house.phone("mike").session.replica.visibleRows(of: .product).first)
        let text = String(decoding: row.row.body, as: UTF8.self)
        for word in ["diabetic", "sodium+", "1799000123", "secret", "crid", "oat%20bar"] { #expect(!text.contains(word), "\(word)") }
        let clean = "https://shop.example/Oat-Bar/dp/B000?productID=77-a"
        #expect(pantry.row(food.id)?.shown.sourceURL?.absoluteString == clean)
        pantry.sync("rae", to: "pad")
        for _ in 0 ..< 3 {
            await pantry.advance(86_400 * 2)
            await pantry.refresh()
        }
        #expect(pantry.desk("rae").questions.isEmpty && pantry.desk("pad").questions.isEmpty, "nobody is asked about it")
        #expect(pantry.desk("rae").index.ownAsShown.isEmpty)
        // Changed on the iPad, what she sees on the phone still opens the page she saved.
        await pantry.save("pad", food.id) { $0.macros.protein = 9 }
        await pantry.refresh()
        pantry.takeWords("rae")
        #expect(pantry.book("rae").food(food.id)?.macros.protein == 9 && pantry.book("rae").food(food.id)?.sourceURL?.absoluteString == link)
        // A link a changed app sends is cleaned as it is read.
        let read = try #require(theirs(try json(["sourceURL": link]))?.food)
        #expect(read.sourceURL?.absoluteString == clean)
    }

    @Test(arguments: [
        ("https://shop.example/a", "https://shop.example/a"), ("https://shop.example/a?", "https://shop.example/a"),
        ("https://shop.example/?ID=5&q=oats&sku=A_1-2", "https://shop.example/?ID=5&sku=A_1-2"), ("https://shop.example/?p=12&p=low-sodium", "https://shop.example/?p=12"),
        ("https://shop.example/?id=low+sodium&item=\(String(repeating: "x", count: 41))&variant=", "https://shop.example/"),
        ("https://shop.example/?utm_source=x&page=2#top", "https://shop.example/"), ("not a link", "not a link"), ("https://[bad?q=oats", "https://[bad")
    ]) func aHouseholdLinkSaysWhichItemAndNoMore(_ link: String, _ clean: String) {
        #expect(HouseholdLinkCleaning.cleaned(link) == clean)
        #expect(HouseholdLinkCleaning.cleaned(clean) == clean, "cleaned twice is cleaned once")
        #expect(SharedLinkCleaning.cleaned("https://shop.example/?q=oats&igsh=1") == "https://shop.example/?q=oats", "the rest of the app keeps its links as before")
    }

    // MARK: - Somebody else's

    @Test func wildNumbersAndLengthsAreBounded() throws {
        let long = String(repeating: "x", count: 3_000)
        let read = try #require(theirs(try json([
            "name": "Ce\u{0007}re\u{200B}al\n\(long)", "brandSource": long, "servingDescription": long, "category": long,
            "macros": ["protein": 99_999_999, "carbs": -5, "fat": 3, "alcohol": -1], "preciseMacros": ["protein": -3.5, "carbs": 1.5, "fat": 0.5, "alcohol": 0],
            "micronutrients": ["sugar": 1e300, "fiber": -4], "tags": (0 ..< 900).map { "t\($0)" } + ["web-query:x"],
            "portions": (0 ..< 300).map { ["amount": 1, "unit": "u\($0)", "gramWeight": $0 == 0 ? 1e200 : 5] },
            "sourceURL": "file:///etc/passwd", "lastVerified": 5
        ])))
        let food = read.food
        #expect(food.id == Self.item.uuid, "read under the row's id, whatever it says")
        #expect(food.name.hasPrefix("Cereal xxx") && food.name.count <= SharedRecipeLimits.maxIngredientNameCharacters)
        #expect((food.brandSource?.count ?? 0) <= 120 && (food.servingDescription?.count ?? 0) <= 120 && food.category.count <= 120)
        #expect(food.macros == Macros(protein: SharedRecipeLimits.maxMacroGrams, carbs: 0, fat: 3) && food.preciseMacros == nil)
        #expect(food.micronutrients.sugar == nil && food.micronutrients.fiber == nil)
        #expect(food.tags.count <= 32 && food.portions.count <= 64 && food.portions.allSatisfy { $0.gramWeight == 5 })
        #expect(food.sourceURL == nil && food.lastVerified == nil)
    }

    @Test(arguments: [
        #"{"food":{}}"#, #"{"food":[]}"#, #"{}"#, "", "[[[[", #"{"food":{"name":"x"}}"#
    ]) func whatIsNoFoodIsNone(_ text: String) {
        #expect(theirs(text) == nil)
    }

    @Test(arguments: [0, -40, 1e-9, 1e12]) func aServingThatIsNoAmountIsNoFood(_ size: Double) throws {
        #expect(theirs(try json(["servingSize": 40.0])) != nil)
        #expect(theirs(try json(["servingSize": size])) == nil)
    }

    /// A food can't pass itself off as one of Fernlet's own list, or as a recipe.
    @Test(arguments: ["usda", "canadianNutrientFile", "recipe"]) func aFoodThatClaimsToBeAnothersIsNone(_ source: String) throws {
        let token = try #require(FoodItemSource(rawValue: source)?.rawValue)
        #expect(theirs(try json(["source": token])) == nil)
    }

    @Test func aBodyLargerThanARowIsNotRead() throws {
        let text = try json(["category": String(repeating: "x", count: HouseholdBounds.maxBodyBytes)])
        #expect(theirs(text) == nil)
        #expect(throws: HouseholdRecipeBodyError.tooLarge) { try HouseholdFoodBody(decoding: Data(text.utf8)) }
    }

    /// Marks that mean something on the person's own devices are never taken from anybody else: a food of Rae's can't answer for
    /// what Mike once searched for, or keep his own from scanning.
    @Test func somebodyElsesPrivateMarksAreLeftOut() throws {
        for hidden in ["", "\u{200B}", " ", "\u{0007}\u{2060}"] {
            let food = try #require(theirs(try json(["tags": [hidden + "web-query:banana", hidden + "household-copy:\(UUID().uuidString)", "web-import", "\u{200B}"]]))?.food)
            #expect(food.tags == ["web-import"] && !food.isHouseholdCopy, "behind \(hidden.unicodeScalars.map(\.value))")
        }
    }

    @Test func aWildDateOrLinkIsNone() throws {
        let read = try #require(theirs(try json([:], body: ["at": -9, "sharedAt": "soon", "bookID": 7, "earlier": Array(repeating: "x", count: 900),
                                                            "original": ["by": "zz", "item": String(repeating: "a", count: 900)], "kept": ["name": "Old\u{0007} name"]])))
        #expect(read.body.actAt == nil && read.body.sharedAt == nil && read.body.bookID == nil && read.body.original == nil && read.body.earlier.isEmpty)
        #expect(read.body.keptName == "Old name")
    }

    /// A name that holds a word Fernlet doesn't show is replaced wherever it is shown or found, and so is the brand.
    @Test func aNameFernletDoesNotShowIsReplaced() async throws {
        let pantry = try await SimPantry.make()
        let term = "bastard"
        var food = PantryFixtures.scanned("Cereal \(term)")
        food.brandSource = term
        await pantry.make("rae", food)
        await pantry.refresh()
        let entry = try #require(await pantry.entry("mike", food.id))
        #expect(entry.nameIsScreened && entry.food.name == "Hidden name" && entry.food.brandSource == nil)
        #expect(pantry.desk("mike").index.foods.map(\.name) == ["Hidden name"])
        #expect(await pantry.entry("rae", food.id)?.food.name == food.name, "her own words are hers")
    }

    // MARK: - Writing

    @Test func anEditKeepsWhatItsBuildDoesNotKnowAndClearsWhatItDoes() throws {
        var body = HouseholdFoodBody()
        try body.take(PantryFixtures.scanned("Cereal"), at: Self.at)
        let newer = String(decoding: try body.encoded(), as: UTF8.self)
            .replacingOccurrences(of: #"{"at":"#, with: #"{"aisle":4,"at":"#).replacingOccurrences(of: #""name":"Cereal""#, with: #""name":"Cereal","organic":true"#)
        body = try HouseholdFoodBody(decoding: Data(newer.utf8))
        var edited = PantryFixtures.scanned("Cereal")
        edited.barcode = nil
        try body.take(edited, at: Self.at)
        let text = String(decoding: try body.encoded(), as: UTF8.self)
        #expect(text.contains(#""aisle":4"#) && text.contains(#""organic":true"#))
        #expect(!text.contains("barcode"))
    }

    @Test func whatItWasIsListedNewestFirstSixteenAtMostAndWhatItIsNever() throws {
        var body = HouseholdFoodBody(), digests: [String] = []
        for number in 0 ..< 20 {
            let food = PantryFixtures.scanned("Cereal \(number)")
            digests.insert(HouseholdRecipeParts.food(food).full, at: 0)
            try body.take(food, at: Self.at)
        }
        #expect(body.earlier.map(\.full) == Array(digests[1 ... 16]))
        try body.take(PantryFixtures.scanned("Cereal 18"), at: Self.at)
        #expect(body.earlier.map(\.full) == [digests[0]] + digests[2 ... 16], "and back again")
    }

    /// Every field of a food that a Fernlet writes is one this body writes or clears.
    @Test func everyKeyOfAFoodIsListed() throws {
        var food = PantryFixtures.scanned("Cereal", sourceURL: "https://shop.example/oats")
        food = FoodItem(id: food.id, name: food.name, brandSource: food.brandSource, servingSize: 40, servingUnit: "g", macros: Macros(protein: 3, carbs: 1, fat: 1),
                        micronutrients: food.micronutrients, category: "c", source: .manual, sourceURL: food.sourceURL, servingDescription: "x", lastVerified: Self.at,
                        tags: ["a"], portions: food.portions, barcode: food.barcode, preciseMacros: PreciseMacros(protein: 3.4, carbs: 1, fat: 1))
        food.unknownSourceToken = "s"
        food.unknownDataTypeToken = "d"
        #expect(Set(try HouseholdRecipeCoding.object(food).keys) == HouseholdRecipeKeys.food)
    }

    // MARK: - Frozen

    /// The bytes of a filled-in body. They are inside signed rows: a change here means another body format.
    @Test func theBytesAreFrozen() throws {
        let id = Self.item.uuid, food = FoodItem(
            id: id, name: "Cereal", brandSource: "Mills", servingSize: 40, servingUnit: "g", macros: Macros(protein: 4, carbs: 28, fat: 3),
            micronutrients: Micronutrients(fiber: 5), category: "c", source: .openFoodFacts, dataType: .branded, servingDescription: "1 bowl",
            lastVerified: Self.at, tags: ["label-scan", "web-query:x"], portions: [FoodPortion(amount: 1, unit: "cup", gramWeight: 55)], barcode: "00012345678905")
        var body = HouseholdFoodBody()
        var before = food
        before.macros.protein = 3
        try body.take(before, at: Date(timeIntervalSince1970: 1_799_999_000))
        try body.take(food, at: Self.at)
        body.setSharedAt(Self.at)
        try body.setVersion(HouseholdFoodLink(original: HouseholdFoodKey(author: HouseholdMemberID(unchecked: Data(repeating: 7, count: 16)), item: Self.item), now: before))
        body.setBookID(id)
        #expect(String(decoding: try body.encoded(), as: UTF8.self) == Self.frozenBody)
        #expect(Set(HouseholdFoodBody.Key.allCases.map(\.rawValue)) == ["food", "at", "sharedAt", "earlier", "original", "basedOn", "kept", "bookID"])
        #expect(try HouseholdFoodBody(decoding: Data(Self.frozenBody.utf8)) == body, "and they read back")
    }

    static let frozenBody = #"""
        {"at":1800000000,"basedOn":"713cf4e6b1afadc8","bookID":"11111111-2222-3333-4444-555555555555","earlier":["713cf4e6b1afadc8~3ede269458217535"],\#
        "food":{"barcode":"00012345678905","brandSource":"Mills","category":"c","dataType":"branded","id":"11111111-2222-3333-4444-555555555555","macros":{"carbs":28,"fat":3,"protein":4},"micronutrients":{"fiber":5},"name":"Cereal","portions":[{"amount":1,"gramWeight":55,"unit":"cup"}],"servingDescription":"1 bowl","servingSize":40,"servingUnit":"g","source":"openFoodFacts","tags":["label-scan"],"verificationPolicyDays":180},\#
        "kept":{"barcode":"00012345678905","brandSource":"Mills","category":"c","dataType":"branded","id":"11111111-2222-3333-4444-555555555555","macros":{"carbs":28,"fat":3,"protein":3},"micronutrients":{"fiber":5},"name":"Cereal","portions":[{"amount":1,"gramWeight":55,"unit":"cup"}],"servingDescription":"1 bowl","servingSize":40,"servingUnit":"g","source":"openFoodFacts","tags":["label-scan"],"verificationPolicyDays":180},\#
        "original":{"by":"07070707070707070707070707070707","item":"11111111222233334444555555555555"},"sharedAt":1800000000}
        """#

    /// The answers' bytes and item: they are in the person's drawer, and their other devices look for the same.
    @Test func anAnswersBytesAreFrozen() throws {
        let question = HouseholdFoodQuestion(item: Self.item, bookID: Self.item.uuid, theirs: PantryFixtures.byHand("A"), mine: PantryFixtures.byHand("B"),
                                             text: try #require(HouseholdTextDigest(hex: "0123456789abcdef")))
        #expect(String(decoding: HouseholdFoodAnswer.leave.body(for: Self.item), as: UTF8.self) == #"{"answer":"food-leave","item":"11111111222233334444555555555555"}"#)
        #expect(question.id.hex == "7c5a44b21911c134c61be44b09416840")
        #expect(HouseholdRecipeAnswer.read(HouseholdFoodAnswer.leave.body(for: Self.item)) == nil, "no answer of the recipes', whose desk would tidy it away")
    }
}
