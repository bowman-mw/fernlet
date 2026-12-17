import Foundation
import Testing

/// Only acts publish (household step 2d; household plan section 18, "What goes up, and when", rule 1). Nothing in the
/// type system can say who may write the person's recipes, so the source is read: every writer of the book is named
/// here as an act of the person's or as background work, an act says so after its save, background work never does,
/// and a `recipe` row is written in one file, which is handed acts and never a book.
///
/// **When this fails:** you added something that writes recipes, foods or a recipe's photo. Ask who did it. If the
/// person did, call `noteBookAct(_:)` (a recipe) or `noteFoodAct(_:)` (a product or food, step 2e) after the save and list
/// the function under ``acts``. If nobody did (a sync, a migration, a reload, a fetched picture), list it under
/// ``background`` and call nothing. Every act that can make a new food also says in ``newFoods`` how it starts.
@Suite struct HouseholdActsOnlyWallTests {
    /// The store's functions that write the person's recipes, foods or recipe photos because the person did
    /// something. Each one notes it.
    static let acts: Set<String> = [
        "addRecipe", "updateRecipe", "setRecipeMakes", "addForkedRecipe", "addForkedSavedRecipe", "addSavedRecipe",
        "deleteRecipe", "deleteSavedRecipe", "saveCustomIngredient", "saveWebImportedFoodProduct", "saveOpenFoodFactsFood",
        "saveRecipePhoto", "deleteRecipePhoto", "applyReimportedRecipe", "importRecipe", "commitResolution",
        "saveEditedFood", "saveFoodVersion", "takeFoodOriginal", "deleteFood"
    ]

    /// How a new food starts in the household, by the act that makes it (the owner's pick 6 of 2026-12-12).
    enum Start: Equatable {
        /// Shared, whatever the household's setting says: the function says so.
        case shared
        /// Just the person's, unless its caller says it was scanned or added by hand.
        case asTheCallerSays
        /// Just the person's: it came along with a recipe. The function never says a food was added.
        case withItsRecipe
        /// It makes none.
        case none
    }

    static let newFoods: [String: Start] = [
        "saveWebImportedFoodProduct": .shared, "saveOpenFoodFactsFood": .shared, "saveFoodVersion": .shared,
        "saveCustomIngredient": .asTheCallerSays,
        "addRecipe": .withItsRecipe, "updateRecipe": .withItsRecipe, "addForkedRecipe": .withItsRecipe, "importRecipe": .withItsRecipe,
        "commitResolution": .withItsRecipe, "addForkedSavedRecipe": .none, "addSavedRecipe": .none, "setRecipeMakes": .none,
        "deleteRecipe": .none, "deleteSavedRecipe": .none, "saveRecipePhoto": .none, "deleteRecipePhoto": .none,
        "applyReimportedRecipe": .none, "saveEditedFood": .none, "takeFoodOriginal": .none, "deleteFood": .none
    ]

    /// The ones nobody did, or that are only a note, each with why it publishes nothing.
    static let background: [String: String] = [
        "updateSavedRecipe": "the row write itself; its callers say whether it was an act",
        "updateSavedRecipeNotes": "a private note is no act",
        "updateRecipeNotes": "a private note is no act",
        "markRecipeWebImageSuppressed": "where a picture may be fetched from is not carried",
        "keepFetchedRecipePhoto": "a picture fetched from a page, or that came with a copy, never replaces a photo in the household",
        "syncRecipeFoods": "stand-in foods follow the recipes by themselves",
        "migrateRecipePartsAndSync": "the parts migration",
        "readRecipeStepTagsOnce": "the step tags, read once a device",
        "ensureRecipeFoods": "a stand-in food made for an editor's row",
        "prepareRecipeFood": "a stand-in food made for an editor's row",
        "importedRecipe": "a piece of `importRecipe`, which notes it",
        "apply": "what a sync brought",
        "resetAll": "a wipe",
        "deleteAllData": "a wipe",
        "deletePhotoCorpora": "a wipe's photos",
        "writeOwnRecipe": "the household's own words put into the book, as part of a save that notes itself",
        "puttingBackBeforeAnEdit": "the recipe an editor was opened on, put back before a save that notes itself",
        "writeHouseholdCopy": "a copy from the household; whoever asked for it notes what it was",
        "addRecipesFromHousehold": "a piece of the two above",
        "adoptingHouseholdFoods": "a food the household supplied becomes the person's own, as part of a save that notes itself",
        "takeHouseholdFoods": "the household's newer copies of own foods, brought as the first part of a save that notes itself",
        "putHouseholdFoodBack": "an own food only the household had, put back before a save that notes itself",
        "pointLines": "the lines of recipes whose food was deleted, moved to its copy by `deleteFood` or after a sync",
        "markingTheirWords": "a piece of `addRecipe`, which notes it",
        "write": "the copies of a person who is out, or alone, and what points at them",
        "setBookForTesting": "tests"
    ]

    /// What writing looks like, in the app target: the diary's and the saved recipes' writers, and the photo store's.
    static let writes = [
        #"diary\.(addRecipe|updateRecipe|insertRecipe|deleteRecipe|setRecipeMakes|updateRecipeNotes|rewriteRecipes|replaceRecipe|storeFoods|deleteFood|saveCustomIngredient|syncRecipeFoods|ensureRecipeFoods|migrateRecipeParts|repointRecipes|setBookForTesting)\("#,
        #"savedRecipeService\.(add|addBeside|update|delete|reset)\("#,
        #"recipePhotoStore\.(save|delete|deleteAll)\("#
    ]

    /// Every app source, without the review demo's seeds and the tests' stubs.
    private static func appSources() throws -> [(path: String, text: String)] {
        let root = RepoRoot.url.appendingPathComponent("App/Fernlet")
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var out: [(String, String)] = []
        for case let url as URL in files where url.pathExtension == "swift" {
            out.append((url.lastPathComponent, try String(contentsOf: url, encoding: .utf8)))
        }
        return out
    }

    /// A function as the scan reads it: its name and its lines.
    struct Function {
        let file: String
        let name: String
        var body: String
    }

    /// Splits a source into its functions by their `func` lines, comments dropped. A nested function belongs to the
    /// one above it only until the next `func`, which is close enough here: none of the writers nests one.
    static func functions(in text: String, file: String) -> [Function] {
        var out = [Function(file: file, name: "", body: "")]
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let code = line.trimmingCharacters(in: .whitespaces)
            guard !code.hasPrefix("//") else { continue }
            if let match = line.firstMatch(of: /\bfunc ([A-Za-z0-9_]+)/) {
                out.append(Function(file: file, name: String(match.1), body: ""))
            }
            out[out.count - 1].body += line + "\n"
        }
        return out
    }

    static func matches(_ patterns: [String], in text: String) -> Bool {
        patterns.contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    // MARK: - The wall

    @Test func everyWriterOfTheBookIsNamedAsAnActOrAsBackgroundWork() throws {
        var found: Set<String> = []
        for source in try Self.appSources() {
            for function in Self.functions(in: source.text, file: source.path) where Self.matches(Self.writes, in: function.body) {
                found.insert(function.name)
                #expect(Self.acts.contains(function.name) || Self.background[function.name] != nil,
                        "\(function.file): \(function.name) writes the person's recipes and is in neither list")
            }
        }
        // Not a wall that found nothing.
        #expect(found.isSuperset(of: ["addRecipe", "updateRecipe", "deleteRecipe", "syncRecipeFoods", "saveRecipePhoto"]))
        #expect(Self.acts.intersection(Self.background.keys).isEmpty)
    }

    @Test func everyActNotesItselfAndNoBackgroundWorkDoes() throws {
        var noted: Set<String> = []
        for source in try Self.appSources() {
            for function in Self.functions(in: source.text, file: source.path) {
                let notes = Self.matches([#"note(Book|Food)Act\("#, #"notingCorrectedFoods[ (\{]"#, #"notingNewFood\("#], in: function.body)
                if notes, Self.acts.contains(function.name) { noted.insert(function.name) }
                guard notes, !Self.acts.contains(function.name) else { continue }
                #expect(["noteBookAct", "noteFoodAct", "notingCorrectedFoods", "notingNewFood"].contains(function.name),
                        "\(function.file): \(function.name) notes an act and is not listed as one")
            }
        }
        // `saveRecipePhoto` with an image goes through the one with bytes.
        #expect(noted == Self.acts, "an act that is not noted: \(Self.acts.subtracting(noted).sorted())")
    }

    /// EVERY save of the person's starts from what they see (rule 2), not only a save over the recipe they opened: a
    /// corrected food, a recipe deleted inside another and a switch turned off are acts on recipes nobody opened. So each
    /// act that writes a recipe or a food takes the household's words before its first write, directly or through
    /// `notingCorrectedFoods`. A photo is an act on the photo alone.
    @Test func everySaveOfThePersonsTakesTheHouseholdsWordsFirst() throws {
        let photos: Set<String> = ["saveRecipePhoto", "deleteRecipePhoto"]
        let writes = Self.writes + [#"(?<!func )updateSavedRecipe\("#]
        let takes = [#"takeHouseholdWords\(\)"#, #"notingCorrectedFoods[ (\{]"#]
        var proven: Set<String> = []
        for source in try Self.appSources() {
            for function in Self.functions(in: source.text, file: source.path) where Self.acts.contains(function.name) && !photos.contains(function.name) {
                let lines = function.body.split(separator: "\n").map(String.init)
                guard let write = lines.firstIndex(where: { Self.matches(writes, in: $0) }) else { continue }
                let take = lines.firstIndex { Self.matches(takes, in: $0) }
                #expect(take.map { $0 <= write } == true, "\(function.file): \(function.name) saves before it takes the household's words")
                proven.insert(function.name)
            }
        }
        #expect(proven == Self.acts.subtracting(photos), "not looked at: \(Self.acts.subtracting(photos).subtracting(proven).sorted())")
        // The switch turned off, and Use it here too, are acts with no save of their own.
        let callers = try Self.appSources().flatMap { Self.functions(in: $0.text, file: $0.path) }
            .filter { $0.body.contains("takeHouseholdWords()") }.map(\.name)
        #expect(Set(callers).isSuperset(of: ["stopSharingRecipe", "takeHouseholdOriginal", "notingCorrectedFoods"]))
        let stops = try Self.appSources().flatMap { Self.functions(in: $0.text, file: $0.path) }
            .filter { $0.body.contains("householdRecipes?.stopSharing(") }.map(\.name)
        #expect(stops == ["stopSharingRecipe"])
        let foodStops = try Self.appSources().flatMap { Self.functions(in: $0.text, file: $0.path) }
            .filter { Self.matches([#"(householdFoods|desk)\??\.stopSharing\("#], in: $0.body) && !$0.body.contains("householdRecipes") }
        #expect(foodStops.map(\.name) == ["setFoodShared"])
        #expect(foodStops.allSatisfy { $0.body.contains("takeHouseholdWords()") })
        // The household's own words of a food are part of the same first step, as brought and not as an edit.
        let take = try #require(Self.functions(in: try RepoRoot.source("App/Fernlet/FernletStore+HouseholdRecipes.swift"), file: "")
            .first { $0.name == "takeHouseholdWords" })
        #expect(take.body.contains("takeHouseholdFoods()"))
        let foods = try #require(Self.functions(in: try RepoRoot.source("App/Fernlet/FernletStore+HouseholdFoods.swift"), file: "")
            .first { $0.name == "takeHouseholdFoods" })
        #expect(foods.body.contains("itemsAreBrought(recipes: [], foods: foods)"))
    }

    /// Pick 6 of 2026-12-12: what starts shared is a scan, a web product and a food added by hand, and nothing else. Each act
    /// is listed in ``newFoods``; only the naming screen of a scan says that what it saves was scanned or added by hand.
    @Test func everyNewFoodSaysHowItStarts() throws {
        #expect(Set(Self.newFoods.keys) == Self.acts, "an act nobody said it of: \(Self.acts.symmetricDifference(Self.newFoods.keys).sorted())")
        let adds = [#"notingNewFood\("#, #"noteFoodAct\(\.added"#]
        var callers: Set<String> = []
        for source in try Self.appSources() {
            for function in Self.functions(in: source.text, file: source.path) {
                if Self.matches([#"saveCustomIngredient\(.*start:"#], in: function.body), function.name != "saveCustomIngredient" {
                    callers.insert("\(source.path): \(function.name)")
                }
                guard let start = Self.newFoods[function.name] else { continue }
                let says = Self.matches(adds, in: function.body)
                #expect(says == (start == .shared || start == .asTheCallerSays), "\(function.file): \(function.name)")
            }
        }
        #expect(callers == ["BarcodeScanView.swift: rememberFood"])
        let store = try RepoRoot.source("App/Fernlet/FernletStore.swift")
        #expect(store.contains("start: HouseholdFoodStart = .justMine") && store.contains("start: HouseholdFoodStart = .shared()"))
    }

    /// A `recipe` row is written in `HouseholdRecipePublishing.swift` and nowhere else.
    @Test func aRecipeRowIsWrittenInOneFile() throws {
        let kinds = [#"\b(put|remove|draftAuthored|draftOwn|draftRemoval)\(\s*\.recipe\b"#]
        var writers: Set<String> = []
        for directory in ["App/Fernlet", "FernletKit/Sources"] {
            let root = RepoRoot.url.appendingPathComponent(directory)
            let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            for case let url as URL in files where url.pathExtension == "swift" {
                if Self.matches(kinds, in: try String(contentsOf: url, encoding: .utf8)) { writers.insert(url.lastPathComponent) }
            }
        }
        #expect(writers == ["HouseholdRecipePublishing.swift"])
        let publishing = try RepoRoot.source("FernletKit/Sources/FernletHousehold/HouseholdRecipePublishing.swift")
        #expect(!publishing.contains("HouseholdRecipeBookReading"), "it is handed acts, never a book")
        // And only the desk hands it any.
        let callers = try Self.sources(in: "FernletKit/Sources/FernletHousehold").filter { $0.text.contains(".carryOut(") }.map(\.path)
        #expect(callers == ["HouseholdRecipeDesk.swift"])
        #expect(try Self.appSources().allSatisfy { !$0.text.contains(".carryOut(") })
    }

    private static func sources(in directory: String) throws -> [(path: String, text: String)] {
        let root = RepoRoot.url.appendingPathComponent(directory)
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var out: [(String, String)] = []
        for case let url as URL in files where url.pathExtension == "swift" {
            out.append((url.lastPathComponent, try String(contentsOf: url, encoding: .utf8)))
        }
        return out
    }

    /// The book has no setter anybody can reach, and what reads it for the household can't write it.
    @Test func theSettersAreClosed() throws {
        let diary = try RepoRoot.source("FernletKit/Sources/DiaryStore/DiaryStore.swift")
        #expect(diary.contains("public private(set) var recipes: [RecipeDefinition]"))
        #expect(diary.contains("public private(set) var foodItems: [FoodItem]"))
        let store = try RepoRoot.source("App/Fernlet/FernletStore.swift")
        #expect(store.contains("var recipes: [RecipeDefinition] { diary.recipes }"))
        #expect(store.contains("var foodItems: [FoodItem] { diary.foodItems }"))
        let book = try RepoRoot.source("App/Fernlet/World/Household/HouseholdStoreBook.swift")
        #expect(!Self.matches(Self.writes, in: book))
        #expect(!Self.matches([#"(writeOwnRecipe|writeHouseholdCopy|scheduleSnapshotSave)\("#], in: book))
    }

    /// Rule 11: what the synced record, the nesting graph and the recipe foods are made from names no household.
    @Test func nothingOfTheHouseholdsIsInWhatSyncs() throws {
        let store = try RepoRoot.source("App/Fernlet/FernletStore.swift")
        for name in ["currentSnapshot", "syncRecipeFoods", "migrateRecipePartsAndSync"] {
            let body = try #require(Self.functions(in: store, file: "").first { $0.name == name }).body
            #expect(!body.lowercased().contains("household"), "\(name)")
        }
        #expect(store.contains("var allRecipesForNesting: [RecipeDefinition] { recipes + savedRecipeService.savedRecipes }"))
        for module in ["DiaryStore", "StoreCore", "FernletPersistence", "LocalPersistence"] {
            for source in try Self.sources(in: "FernletKit/Sources/\(module)") {
                #expect(!source.text.contains("import FernletHousehold"), "\(module)/\(source.path)")
            }
        }
    }

    /// Both desks keep the person's answers in one drawer, which the recipe desk reads, one reading at a time: after a refresh
    /// the food desk has its turn once the recipe desk has settled.
    @Test func theFoodDeskWaitsForTheRecipeDesk() throws {
        let runtime = try RepoRoot.source("App/Fernlet/World/Household/HouseholdRuntime.swift")
        let turn = try #require(Self.functions(in: runtime, file: "").first { $0.name == "desksRefreshed" }).body
        let wait = try #require(turn.range(of: "await recipes.settled()")), foods = try #require(turn.range(of: "foods.refreshFinished()"))
        #expect(wait.upperBound < foods.lowerBound)
        let finishers = try Self.appSources().flatMap { Self.functions(in: $0.text, file: $0.path) }
            .filter { $0.body.contains(".refreshFinished()") }.map(\.name)
        #expect(finishers == ["desksRefreshed"])
    }

    /// The scan sees what it is meant to see.
    @Test func theScanFindsAPlantedWriter() {
        let planted = """
            /// diary.insertRecipe(recipe) in a comment is nothing
            func sneak(_ recipe: RecipeDefinition) {
                diary.insertRecipe(recipe)
            }
            func harmless() { print("recipes") }
        """
        let functions = Self.functions(in: planted, file: "P.swift").filter { Self.matches(Self.writes, in: $0.body) }
        #expect(functions.map(\.name) == ["sneak"])
    }

    // MARK: - Groceries (step 3c)

    /// A row of everyone's list is written in one file, the one that takes the name of a recipe that isn't shared off it; the app
    /// reaches the lists through the desk, and the desk from one file; and what a planned dinner needs goes on a list only from
    /// the sheet's button, or from a tub's own Add to list.
    @Test func everyonesListHasOneDoorAndOnlyTheButtonPutsADinnerOnIt() throws {
        let core = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/FernletHousehold"), app = try Self.appSources()
        func files(_ pattern: String) -> [String] {
            core.filter { $0.value.range(of: pattern, options: .regularExpression) != nil }.keys.map { URL(fileURLWithPath: $0).lastPathComponent }.sorted()
        }
        #expect(files(#"(putJoint|clear)\(\.grocery"#) == ["HouseholdGroceryWriting.swift"])
        #expect(files(#"putGrocery\("#) == ["HouseholdGroceryDesk+Acts.swift", "HouseholdGroceryWriting.swift"])
        #expect(files(#"removeJoint\(\.grocery"#) == ["HouseholdGroceryDesk+Acts.swift"])
        #expect(files(#"(put|remove)Joint\(\.basic"#) == ["HouseholdGroceryDesk+Acts.swift"])
        for source in app {
            #expect(!Self.matches([#"Joint\(\.(grocery|basic)\b"#, #"clear\(\.grocery"#], in: source.text), "\(source.path) writes a grocery row itself")
            for function in Self.functions(in: source.text, file: source.path) where Self.matches([#"addToHouseholdGroceries\("#], in: function.body) {
                #expect(["addToHouseholdGroceries", "makeHouseholdGroceryActions", "addHouseholdTubIngredients"].contains(function.name), "\(source.path): \(function.name)")
            }
            let isWiring = ["FernletStore+HouseholdGroceries.swift", "FernletStore+HouseholdFridge.swift", "HouseholdRuntime.swift", "FernletStore+Household.swift", "FernletStore+HouseholdActions.swift"].contains(source.path)
            #expect(isWiring || !Self.matches([#"householdGroceries\b"#, #"HouseholdGroceryDesk\("#], in: source.text), "\(source.path) reaches past the actions")
        }
    }

    /// Nothing of a grocery row says who or when: no file of the lists takes an author or a device, and the one time in a body is
    /// in whole minutes.
    @Test func noGroceryRowSaysWhoOrWhen() throws {
        let core = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/FernletHousehold")
            .filter { URL(fileURLWithPath: $0.key).lastPathComponent.hasPrefix("HouseholdGrocery") }
        #expect(core.count >= 9, "scanned \(core.count) files")
        for (path, text) in core {
            let code = text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
            for word in ["addedBy", "signing", "memberNames", "draftAuthored", "HouseholdMemberID"] { #expect(!code.contains(word), "\(path): \(word)") }
        }
        let body = try #require(core.first { $0.key.hasSuffix("/HouseholdGroceryBody.swift") }?.value)
        #expect(body.contains("case name, quantity, unit, grams, text, added, position, ticked, batch, dinner\n"), "a new key: ask what it says of a person")
    }
}
