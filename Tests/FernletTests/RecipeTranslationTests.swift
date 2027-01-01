import AIContext
import Foundation
import Testing
@testable import FernletDomainModel
@testable import AIProviders

/// Recipes in another language (owner picks 2026-12-02, page CwAHZkSmw9LEzdagTYGxhg): the words are
/// translated, the amounts never are, and a line that fails a check is one to check.
///
/// The recipes are made up (this repository is public; a creator's words stay out of it). The
/// translators' slips they replay are ones the real translator made on a Mac.
@MainActor
struct RecipeTranslationTests {
    /// A translator that answers from a table, so no test needs Apple's models.
    private struct TableTranslator: RecipeTranslating {
        var answers: [String: [String: String]] = [:]
        var standing: RecipeTranslatorStanding = .ready
        var fails = false
        nonisolated var destination: AIDestination { .onDeviceFoundationModels }
        nonisolated func standing(from source: String, to target: String) async -> RecipeTranslatorStanding { standing }
        nonisolated func translate(_ lines: [String], from source: String, to target: String) async throws -> [String] {
            if fails { throw RecipeTranslationMismatch() }
            return lines.map { answers[target]?[$0] ?? $0 }
        }
    }

    private static let italian = """
    Pasta con salsiccia e noci
    Ingredienti per 2 persone
    400 g tagliatelle fresche
    1 bicchiere di birra rossa
    sale e pepe qb
    30 g parmigiano
    Procedimento
    Tostiamo le noci per 5 minuti in padella.
    """

    private static let english = [
        "Pasta con salsiccia e noci": "Pasta with sausage and walnuts",
        "Ingredienti per 2 persone": "Ingredients for 2 people",
        "400 g tagliatelle fresche": "400 g fresh tagliatelle",
        "1 bicchiere di birra rossa": "1 glass of red beer",
        "sale e pepe quanto basta": "spark",
        "30 g parmigiano": "30 g parmesan cheese",
        "Tostiamo le noci per 5 minuti in padella.": "Toast the walnuts for 5 minutes in a pan."
    ]

    private static func translation(
        _ translator: TableTranslator, aiEnabled: Bool = true, localizations: [String] = ["en"]
    ) -> RecipeTextTranslation {
        RecipeTextTranslation(
            aiEnabled: aiEnabled, translator: translator, localizations: localizations,
            log: AIAuditLog())
    }

    private static func gap<Value>(_ outcome: RecipeTranslationOutcome<Value>) -> RecipeTranslatorStanding.Reason? {
        if case .unavailable(_, let reason) = outcome { return reason }
        return nil
    }

    private static func inverse(_ table: [String: String]) -> [String: String] {
        Dictionary(table.map { ($0.value, $0.key) }, uniquingKeysWith: { first, _ in first })
    }

    private static func amount(_ line: String, _ code: String) -> String? {
        ForeignRecipeLine.amount(of: line, words: RecipeSourceWords.words(for: code))?.english(food: "X")
    }

    // MARK: - Amounts, as written

    @Test func anAmountIsReadInItsOwnLanguage() {
        #expect(Self.amount("400 g tagliatelle fresche", "it") == "400 g X")
        #expect(Self.amount("2 cucchiai di olio", "it") == "2 tbsp X")
        #expect(Self.amount("2 o 3 spicchi d'aglio", "it") == "2-3 cloves X")
        #expect(Self.amount("2 etti di prosciutto", "it") == "200 g X")
        #expect(Self.amount("1 à 2 cuillères à soupe d’huile d’olive", "fr") == "1-2 tbsp X")
        #expect(Self.amount("½ cuillère à café de sauge", "fr") == "½ tsp X")
        #expect(Self.amount("(Optionnel) ½ c. à c. de sauge", "fr") == "½ tsp X")
        #expect(Self.amount("60 cl de lait", "fr") == "600 ml X")
        #expect(Self.amount("2 EL Olivenöl", "de") == "2 tbsp X")
        #expect(Self.amount("0,5 Gurke", "de") == "0.5 X")
        #expect(Self.amount("5 Eier (Größe M)", "de") == "5 X")
        #expect(Self.amount("2 colheres de sopa de azeite", "pt") == "2 tbsp X")
        #expect(Self.amount("1/2 cucharada de mostaza", "es") == "1/2 tbsp X")
        #expect(Self.amount("1/2 cucharadita de mostaza", "es") == "1/2 tsp X")
    }

    @Test func anAmountStatedLastIsRead() {
        #expect(Self.amount("Spaghetti 320 g", "it") == "320 g X")
        #expect(Self.amount("Tuorli (di uova medie) 6", "it") == "6 X")
        #expect(Self.amount("Farina 00", "it") == nil, "a flour's own number is not an amount")
        #expect(ForeignRecipeLine.amount(of: "鶏もも肉 200g", words: nil)?.english(food: "X") == "200 g X")
    }

    @Test func aMeasureByEyeAndToTasteKeepTheirEnglishWords() {
        #expect(Self.amount("1 pincée de sel", "fr") == "1 pinch X")
        #expect(Self.amount("un filo d'olio", "it") == "1 drizzle X")
        #expect(Self.amount("sale e pepe quanto basta", "it") == "X to taste")
        #expect(Self.amount("Pfeffer nach Belieben", "de") == "X to taste")
        #expect(Self.amount("olio extravergine", "it") == nil)
    }

    @Test func aVesselWithNoFixedSizeIsMillilitersToCheck() throws {
        let glass = try #require(ForeignRecipeLine.amount(of: "1 bicchiere di birra", words: .italian))
        #expect(glass.english(food: "beer") == "200 ml beer" && glass.isAssumed)
        let spoon = try #require(ForeignRecipeLine.amount(of: "1 cucchiaio di olio", words: .italian))
        #expect(!spoon.isAssumed)
    }

    @Test func theFoodIsWhatIsLeftOfTheTranslation() {
        let cases = [
            ("400 g fresh egg tagliatelle", "fresh egg tagliatelle"), ("1 to 2 tablespoons of olive oil", "olive oil"),
            ("1 glass of red beer", "red beer"), ("80 cl to 1 L of hot water", "hot water"),
            ("2 cloves of minced garlic", "minced garlic"), ("0.5 lemon (juice)", "lemon (juice)"),
            ("Salt and pepper to taste", "Salt and pepper"), ("Extra virgin olive oil just enough", "Extra virgin olive oil"),
            ("Mirin 1 teaspoon", "Mirin"), ("Spaghetti 320 g", "Spaghetti"), ("2 tbsp gochujang", "gochujang")
        ]
        for (line, food) in cases { #expect(ForeignRecipeLine.food(inTranslation: line) == food, "\(line)") }
    }

    // MARK: - The check

    @Test func numbersMustSurvive() {
        #expect(RecipeTranslationCheck.doubt(line: "Bake at 375°F for 25 minutes.", translation: "Hornear a 190°C durante 25 minutos.", back: nil) == .numbers)
        #expect(RecipeTranslationCheck.doubt(line: "0,5 Gurke", translation: "0.5 cucumber", back: nil) == nil)
        #expect(RecipeTranslationCheck.doubt(line: "½ cuillère", translation: "1/2 spoon", back: nil) == nil)
        #expect(RecipeTranslationCheck.keepsNumbers("des trous avec 1 fourchette et 3 minutes", "holes with a fork and three minutes"))
        #expect(!RecipeTranslationCheck.keepsNumbers("Bake at 375°F.", "Hornear a 190°C."))
    }

    @Test func aMeaningLostOnTheWayIsOneToCheck() {
        #expect(RecipeTranslationCheck.doubt(line: "sal y pimienta", translation: "spark", back: "destello") == .meaning)
        #expect(RecipeTranslationCheck.doubt(line: "guanciale", translation: "pillow", back: "cuscino") == .meaning)
        #expect(RecipeTranslationCheck.doubt(line: "100 g Schmand", translation: "100 g cream cheese", back: "100 g Frischkäse") == .meaning)
        #expect(RecipeTranslationCheck.doubt(line: "鶏もも肉 200g", translation: "Chicken breast 200g", back: "鶏胸肉200g") == .meaning)
        #expect(RecipeTranslationCheck.doubt(line: "noci secche", translation: "dried walnuts", back: "Noci secche") == nil)
    }

    // MARK: - Which language

    @Test func theIngredientLinesDecideTheLanguage() {
        #expect(RecipeSourceLanguage.detect(in: Self.italian) == "it")
        let mixed = "Bananenbrot (Banana bread)\n3 reife Bananen\n200 g Mehl und Backpulver\n2 EL Sonnenblumenöl\nFull recipe in English on my blog, enjoy friends and let me know"
        #expect(RecipeSourceLanguage.detect(in: mixed) == "de")
        #expect(RecipeSourceLanguage.detect(in: "1 lb ground beef\n1 can chili con carne\n2 cups queso fresco\n1 tsp salt and pepper mixed together") != "es")
        #expect(RecipeSourceLanguage.detect(in: "400 g pasta") == nil, "too little to tell by")
        #expect(RecipeSourceLanguage.detect(in: "Ratatouille Nicoise\n2 aubergines\n3 courgettes\n4 tomatoes\n1 tbsp herbes de provence") == nil,
                "an English list of foreign foods is left alone")
    }

    @Test func whatIsTranslatedFollowsTheAppsLanguageAndNamesNone() {
        let plan = { (source: String, display: String) in RecipeTranslationPlan(source: source, display: display) }
        #expect(plan("it", "en").translatesForMatching && plan("it", "en").translatesForReading)
        #expect(!plan("en", "es-MX").translatesForMatching && plan("en", "es-MX").translatesForReading)
        #expect(!plan("es", "es-MX").isNeeded, "the readers know the app's own language")
        #expect(!plan("en", "en-GB").isNeeded)
        #expect(plan("it", "fr").isNeeded, "a localization Fernlet doesn't ship yet needs no change here")
        #expect(plan("it", "es").displayForTranslator == "es-ES" && plan("it", "es-419").displayForTranslator == "es-MX")
        #expect(RecipeTranslationPlan.plan(for: Self.italian, localizations: ["it"]) == nil)
    }

    // MARK: - The whole text

    @Test func aRecipeIsPutIntoEnglishWithTheWayBack() async throws {
        let translator = TableTranslator(answers: [
            "en": Self.english, "it": Self.inverse(Self.english).merging(["spark": "scintilla"]) { _, new in new }
        ])
        let outcome = await Self.translation(translator).text(Self.italian)
        guard case .translated(let text) = outcome else { Issue.record("not translated: \(outcome)"); return }
        #expect(text.english == """
        Pasta with sausage and walnuts
        Ingredients:
        Serves 2
        400 g fresh tagliatelle
        200 ml red beer
        spark to taste
        30 g parmesan cheese
        Method:
        Toast the walnuts for 5 minutes in a pan.
        """)
        #expect(text.line(forEnglish: "400 g fresh tagliatelle")?.isToCheck == false)
        #expect(text.line(forEnglish: "200 ml red beer")?.isToCheck == true, "a glass has no fixed size")
        let salt = try #require(text.line(forEnglish: "Spark to taste"))
        #expect(salt.isToCheck && salt.original == "sale e pepe qb", "the review shows what was written")

        let draft = try #require(PastedRecipeReader.readLineByLine(text.english, languages: .englishOnly))
        #expect(draft.name == "Pasta with sausage and walnuts" && draft.servings == 2)
        #expect(draft.ingredients.map(\.quantity) == [400, 200, nil, 30])
        #expect(draft.steps == ["Toast the walnuts for 5 minutes in a pan."])
    }

    @Test func aLanguageWithNoTableGetsItsHeadingsFromTheTranslation() {
        #expect(RecipeTextTranslation.englishHeading("Ingredients (for 2 people)") == "Ingredients:\nServes 2")
        #expect(RecipeTextTranslation.englishHeading("How to make:") == "Method:")
        #expect(RecipeTextTranslation.englishHeading("Ingredients you will love") == nil)
    }

    @Test func aWrongUnitInTheTranslationNeverReachesTheLine() {
        let line = ForeignRecipeText.Line(
            original: "1/2 cucharada de mostaza", text: "1/2 cucharada de mostaza",
            kind: .ingredient(ForeignRecipeLine.amount(of: "1/2 cucharada de mostaza", words: .spanish)))
        let read = RecipeTextTranslation.line(
            line, english: "1/2 teaspoon of mustard", back: "1/2 cucharadita de mostaza", display: "1/2 teaspoon of mustard",
            plan: RecipeTranslationPlan(source: "es", display: "en"))
        #expect(read.english == "1/2 tbsp mustard")
    }

    @Test func aStepWhoseNumbersChangedKeepsItsOwnWords() {
        let step = "Bake at 375°F for 25 minutes."
        let read = RecipeTextTranslation.line(
            .init(original: step, text: step, kind: .text), english: step, back: step,
            display: "Hornear a 190°C durante 25 minutos.", plan: RecipeTranslationPlan(source: "en", display: "es-MX"))
        #expect(read.display == step && read.english == step)
    }

    @Test func onlyTheSentenceThatFailsKeepsItsOwnWords() async {
        let recipe = "Ingredienti\n400 g pasta secca di grano duro\n30 g parmigiano grattugiato\nProcedimento\nCuocete la pasta in acqua salata. Infornate a 180 gradi."
        let translator = TableTranslator(answers: ["en": [
            "Cuocete la pasta in acqua salata.": "Cook the pasta in salted water.", "Infornate a 180 gradi.": "Bake at 350 degrees."
        ]])
        guard case .translated(let text) = await Self.translation(translator).text(recipe) else { Issue.record("not translated"); return }
        #expect(text.lines.last?.display == "Cook the pasta in salted water. Infornate a 180 gradi.")
    }

    @Test func fernletsOwnFoodWordsComeBeforeTheTranslator() {
        #expect(RecipeTextTranslation.knownFood("de harina", in: "es") == "flour")
        #expect(RecipeTextTranslation.knownFood("jugo magui", in: "es") == nil, "a word the table doesn't know goes to the translator")
        #expect(RecipeTextTranslation.knownFood("noci", in: "it") == nil)
    }

    @Test func anEnglishRecipeOnASpanishPhoneKeepsItsIngredientLines() async {
        let recipe = "Macaroni and cheese\nIngredients:\n2 cups milk\n1 tbsp butter\nMethod:\nMelt the butter and whisk in the milk until it is smooth."
        let translator = TableTranslator(answers: ["es-MX": ["Melt the butter and whisk in the milk until it is smooth.": "Derrite la mantequilla y bate la leche."]])
        let outcome = await Self.translation(translator, localizations: ["es-419"]).text(recipe)
        guard case .translated(let text) = outcome else { Issue.record("not translated: \(outcome)"); return }
        #expect(text.english.contains("2 cups milk") && text.english.contains("1 tbsp butter"))
        #expect(text.line(forEnglish: "Melt the butter and whisk in the milk until it is smooth.")?.display == "Derrite la mantequilla y bate la leche.")
        #expect(text.lines.allSatisfy { !$0.isIngredient || !$0.isToCheck })
    }

    @Test func noTranslatorLeavesTheTextAndSaysWhy() async {
        for reason in [RecipeTranslatorStanding.Reason.notInstalled, .unsupportedLanguage] {
            let outcome = await Self.translation(TableTranslator(standing: .unavailable(reason))).text(Self.italian)
            #expect(Self.gap(outcome) == reason)
        }
        #expect(Self.gap(await Self.translation(TableTranslator(), aiEnabled: false).text(Self.italian)) == .off)
        #expect(Self.gap(await Self.translation(TableTranslator(fails: true)).text(Self.italian)) == .failed)
        let english = "Mac and cheese\n2 cups of milk\n3 tablespoons of butter and flour\nMelt the butter."
        if case .notNeeded = await Self.translation(TableTranslator()).text(english) {} else { Issue.record("English was translated") }
        // English on a Spanish phone with no translator is read as it is: nothing is asked for.
        if case .notNeeded = await Self.translation(TableTranslator(standing: .unavailable(.notInstalled)), localizations: ["es"]).text(english) {} else {
            Issue.record("English should be read as it is")
        }
    }

    // MARK: - What an outside review found

    @Test func aStepThatNamesTheIngredientsStaysAStep() {
        for (step, words) in [
            ("Mélangez tous les ingrédients. Faites cuire 20 minutes.", RecipeSourceWords.french),
            ("Mescolare tutti gli ingredienti.", .italian), ("Mezcla todos los ingredientes.", .spanish),
            ("Alle Zutaten, außer der Butter, verrühren.", .german), ("Zutaten gut verrühren.", .german)
        ] {
            let lines = ForeignRecipeText.lines(of: step, words: words)
            #expect(lines.map { $0.kind } == [.text], "\(step)")
        }
        let recette = ForeignRecipeText.lines(of: "Recette facile\nRecette :\n200 g de farine\n3 œufs", words: .french)
        #expect(recette.filter { $0.isIngredient }.count == 2, "a title is not the method's heading")
    }

    @Test func aStepWithTimesAndAmountsStaysWhole() {
        for (step, words) in [
            ("Die Zwiebel 5 Minuten anbraten, dann mit 200 ml Brühe ablöschen und 10 Minuten köcheln.", RecipeSourceWords.german),
            ("Hornea 20 minutos, deja reposar 5 minutos y sirve.", .spanish),
            ("Mit 200 ml Brühe, 100 g Butter und 2 EL Mehl verrühren.", .german)
        ] { #expect(ForeignRecipeText.lines(of: step, words: words).map(\.text) == [step], "\(step)") }
        #expect(Self.amount("10 Minuten köcheln", "de") == nil && Self.amount("180 grados", "es") == nil)
    }

    @Test func numberedStepsAreSteps() {
        let lines = ForeignRecipeText.lines(of: "400 g pasta secca\n1. Far bollire l'acqua\n2. Cuocere la pasta\n3 cucchiai", words: .italian)
        #expect(lines.map { $0.isIngredient } == [true, false, false, false])
        let numbered = ForeignRecipeText.lines(of: "1. 400 g pasta\n2. 2 uova", words: nil)
        #expect(numbered.allSatisfy { $0.isIngredient })
    }

    @Test func englishOnASpanishPhoneKeepsItsLines() async {
        let recipe = "Tomato sauce\n1 to 2 cups of flour\n1 can 400g tomatoes\n1 cup sugar - divided\n1,000 g of beef\nSimmer the sauce for 10 to 12 minutes and then serve it."
        guard case .translated(let text) = await Self.translation(TableTranslator(), localizations: ["es"]).text(recipe) else {
            Issue.record("not translated"); return
        }
        #expect(text.english == recipe)
    }

    @Test func aThousandIsAThousand() {
        let read = { (line: String, words: RecipeSourceWords) in
            ForeignRecipeLine.amount(of: ForeignRecipeText.prepared(line, words: words), words: words)?.english(food: "X")
        }
        #expect(read("1.000 g Mehl", .german) == "1000 g X" && read("1.500 ml Brühe", .german) == "1500 ml X")
        #expect(read("1 000 g de farine", .french) == "1000 g X" && read("1,5 kg farina", .italian) == "1.5 kg X")
        #expect(RecipeTranslationCheck.numbers(in: "1,000 g flour") == [1000])
    }

    @Test func aMeasureNoTableKnowsIsNotTakenOff() {
        let line = ForeignRecipeText.ingredient("2 sobres de levadura", words: .spanish)
        let read = RecipeTextTranslation.line(
            line, english: "2 packets of mystery", back: "2 sobres de levadura", display: "", plan: RecipeTranslationPlan(source: "pl", display: "en"))
        #expect(read.english == "2 packets of mystery" && read.isToCheck)
        #expect(Self.amount("2 c.à.s d'huile", "fr") == "2 tbsp X" && Self.amount("2 c.à.s. de sucre", "fr") == "2 tbsp X")
        #expect(Self.amount("2 bottes de radis", "fr") == "2 bunches X")
    }

    @Test func aContainersWeightIsMultiplied() {
        #expect(Self.amount("2 x 125 g Mozzarella", "de") == "250 g X")
        #expect(Self.amount("1 boîte de 400 g de tomates", "fr") == "400 g X" && Self.amount("2 latas de 400 g de tomate", "es") == "800 g X")
        for line in ["2 x 125 g Mozzarella", "1 boîte de 400 g de tomates"] {
            #expect(ForeignRecipeText.lines(of: line, words: .french).count == 1)
        }
    }

    @Test func englishUnderEnglishProseIsEnglish() {
        let mexican = "Mexican breakfast\n2 avocados\n1 jalapeño\n1 bunch cilantro\n8 tortillas\n100 g queso fresco\nMash the avocados and spread them over the warm tortillas, then top everything with the cheese and serve right away."
        #expect(RecipeSourceLanguage.detect(in: mexican) != "es")
    }

    @Test func aWordThatIsAlsoAFoodIsAMeasureOnlyOfItsOwnFoods() {
        #expect(Self.amount("1 noix de beurre", "fr") == "1 knob X" && Self.amount("un filet d'huile", "fr") == "1 drizzle X")
        #expect(Self.amount("8 noix de Saint-Jacques", "fr") == "8 X" && Self.amount("1 filet de poulet", "fr") == "1 X")
        #expect(Self.amount("1 noce di burro", "it") == "1 knob X" && Self.amount("1 noce moscata", "it") == "1 X")
    }

    @Test func toTasteWordsInASentenceSayNothing() {
        #expect(Self.amount("Nudeln kochen und mit etwas Öl anbraten", "de") == nil && Self.amount("etwas Öl", "de") == "X to taste")
        #expect(ForeignRecipeText.lines(of: "Etwas Süßes gefällig?", words: .german).map(\.kind) == [.text])
    }

    @Test func aStepsNumberIsNotShownTwice() async {
        let recipe = "400 g di pasta secca\nProcedimento\n1. Far bollire l'acqua salata\n2. Cuocere la pasta al dente"
        let translator = TableTranslator(answers: ["en": [
            "1. Far bollire l'acqua salata": "1. Boil the salted water", "2. Cuocere la pasta al dente": "2. Cook the pasta al dente"
        ]])
        guard case .translated(let text) = await Self.translation(translator).text(recipe),
              let draft = PastedRecipeReader.readLineByLine(text.english, languages: .englishOnly) else { Issue.record("not read"); return }
        #expect(text.applied(to: draft).steps == ["Boil the salted water", "Cook the pasta al dente"])
    }

    // MARK: - Amounts in text nothing translated (pick 7)

    @Test func amountsWrittenAnotherWayAreReadWithoutATranslator() throws {
        let parse = { (line: String) in RecipeWebImporter.parseIngredientLine(line, languages: .englishOnly) }
        #expect(parse("60 cl de lait").map { "\($0.quantity) \($0.unit)" } == "600.0 ml")
        #expect(parse("2,5 dl milk").map { "\($0.quantity) \($0.unit)" } == "250.0 ml")
        #expect(parse("0,5 Gurke")?.quantity == 0.5)
        #expect(RecipeWebImporter.metricAmount("1,000 g flour") == "1,000 g flour", "a thousands comma is not a decimal one")
        let first = { (line: String) in PastedRecipeReader.amountFirst(line, languages: .englishOnly, isIngredient: true) }
        #expect(first("Spaghetti 320 g") == "320 g Spaghetti")
        for line in ["Farina 00", "Makes 500 ml", "Add the milk, 200 ml", "Protein 40g", "Carbs: 30 g"] { #expect(first(line) == line) }
        #expect(PastedRecipeReader.amountFirst("Spaghetti 320 g", languages: .englishOnly) == "Spaghetti 320 g", "only under the ingredients")
        let page = SharedRecipePageReader.ingredientLine("Guanciale 150 g")
        #expect(page.quantity == 150 && page.unit == "g" && page.food == "Guanciale")
        #expect(RecipeAmountRange.lowEnd(of: "2 bis 3 Eier") == "2 Eier")
        // Chinese brings headings of its own. All of them are in Chinese characters, so none can match on a page in Latin
        // letters, whose only heading beside "ingredient" stays "Zutaten".
        let headings = SharedRecipePageReader.otherIngredientHeadings
        let latin = headings.filter { $0.unicodeScalars.contains { !(0x4E00...0x9FFF).contains($0.value) } }
        #expect(latin == ["zutaten"])
        #expect(headings.contains("食材") && headings.contains("用料"))
    }

    // MARK: - Every reader quotes what was written

    @Test func aPagesOwnDataIsTranslatedLineByLine() async {
        let draft = PastedRecipeDraft(
            name: "Crema di noci", servings: 4,
            ingredients: ["Noci secche 100 g", "Parmigiano grattugiato 30 g", "Olio di oliva q.b."].map { SharedRecipePageReader.ingredientLine($0) },
            steps: ["Frullate le noci con il parmigiano per 2 minuti."], reader: .pageData)
        let table = [
            "Crema di noci": "Walnut cream", "Noci secche 100 g": "100 g dried walnuts",
            "100 g Noci secche": "100 g dried walnuts", "30 g Parmigiano grattugiato": "30 g grated parmesan",
            "Olio di oliva quanto basta": "Olive oil to taste",
            "Frullate le noci con il parmigiano per 2 minuti.": "Blend the walnuts with the parmesan for 2 minutes."
        ]
        let translator = TableTranslator(answers: ["en": table, "it": Self.inverse(table)])
        guard case .translated(let read) = await Self.translation(translator).draft(draft) else { Issue.record("not translated"); return }
        #expect(read.name == "Walnut cream" && read.servings == 4)
        #expect(read.ingredients.map(\.quantity) == [100, 30, nil])
        #expect(read.ingredients.map(\.food) == ["walnuts", "parmesan", "Olive oil"])
        #expect(read.ingredients.allSatisfy { $0.written != nil })
        #expect(read.steps == ["Blend the walnuts with the parmesan for 2 minutes."])
        #expect(RecipeWebImporter.keptLines(of: read).first == "100 g dried walnuts")
    }

    @Test func aRowQuotesTheLineAsWritten() {
        var line = PastedIngredientLine(original: "200 ml red beer", quantity: 200, unit: "ml", food: "red beer")
        line.written = "1 bicchiere di birra rossa"
        let row = PastedRecipeReader.quotingWritten(
            line, PastedIngredientRow(input: ManualRecipeIngredientInput(name: "Beer"), match: .confident, original: line.original))
        #expect(row.match == .confident && row.isTranslated && row.original == "1 bicchiere di birra rossa")
        line.isDoubted = true
        #expect(PastedRecipeReader.quotingWritten(line, row).match == .check)
    }

    @Test func speechWithNoSentenceMarksSaysSo() async {
        let marked = "Tostiamo le noci in padella per bene.\nAggiungiamo la salsiccia e la birra rossa."
        let translation = Self.translation(TableTranslator())
        guard case .translated(let speech) = await translation.speech(marked) else { Issue.record("not translated"); return }
        #expect(speech.hasSentenceMarks)
        guard case .translated(let run) = await translation.speech("tostiamo le noci in padella per bene aggiungiamo la salsiccia e la birra rossa") else {
            Issue.record("not translated"); return
        }
        #expect(!run.hasSentenceMarks)
    }

    @Test func picturesKeepTheirOwnLines() async {
        let pictures = [
            PictureRecipeLines(lines: ["Pasta con le noci", "400 g tagliatelle fresche all'uovo"], title: "Pasta con le noci"),
            PictureRecipeLines(lines: ["Procedimento", "Cuocete la pasta e conditela con le noci tostate."])
        ]
        let table = ["Pasta con le noci": "Pasta with walnuts", "400 g tagliatelle fresche all'uovo": "400 g fresh egg tagliatelle",
                     "Cuocete la pasta e conditela con le noci tostate.": "Cook the pasta and dress it with the toasted walnuts."]
        let outcome = await Self.translation(TableTranslator(answers: ["en": table])).pictures(pictures)
        guard case .translated(let read) = outcome else { Issue.record("not translated"); return }
        #expect(read.pictures.map(\.lines) == [
            ["Pasta with walnuts", "400 g fresh egg tagliatelle"],
            ["Method:", "Cook the pasta and dress it with the toasted walnuts."]
        ])
        #expect(read.pictures.map(\.title) == ["Pasta with walnuts", nil])
    }

    // MARK: - Lines

    @Test func aRunOnCaptionGetsItsLinesBack() {
        let caption = "PASTA CON LE NOCI 😍 Vi piace? INGREDIENTI per 2 persone 👇🏻 - 400 g tagliatelle - 1 bicchiere di birra - olio evo qb Per il pesto: - 100 g noci - olio qb per renderlo cremoso Ora non vi resta che provarla e raccontarmi come è venuta #pasta"
        let lines = ForeignRecipeText.lines(of: caption, words: .italian)
        let ingredients = lines.filter { if case .ingredient = $0.kind { true } else { false } }.map(\.text)
        #expect(ingredients == [
            "400 g tagliatelle", "1 bicchiere di birra", "olio extravergine di oliva quanto basta", "100 g noci",
            "olio quanto basta per renderlo cremoso"
        ])
        #expect(lines.first?.text == "Pasta con le noci", "a title in capitals is calmed and stands alone")
        #expect(lines.contains { $0.kind == .heading("Serves 2") })
        #expect(lines.contains { $0.text == "Per il pesto:" && $0.kind == .text })
        let spanish = ForeignRecipeText.lines(of: "1 cucharada de vinagre Sal y pimienta Un chorrito de leche 2 cucharadas Aceite de oliva suave", words: .spanish)
        #expect(spanish.map(\.text) == ["1 cucharada de vinagre", "Sal y pimienta", "Un chorrito de leche", "2 cucharadas Aceite de oliva suave"])
        let german = ForeignRecipeText.lines(of: "Salat: 1 rote Zwiebel 1 Bund Petersilie 0,5 Gurke 100 g Schmand 2 EL Olivenöl", words: .german)
        #expect(german.map(\.text).suffix(4) == ["1 Bund Petersilie", "0.5 Gurke", "100 g Schmand", "2 EL Olivenöl"])
        let french = ForeignRecipeText.lines(of: "Ingrédients : \t•\t1 oignon \t•\t1 à 2 gousses d’ail \t•\t80 cl à 1 L d’eau", words: .french)
        #expect(french.filter { if case .ingredient = $0.kind { true } else { false } }.map(\.text) == ["1 oignon", "1 à 2 gousses d’ail", "80 cl à 1 L d’eau"])
    }
}

/// Apple's Translation framework stays in the one file that asks first whether the languages are on the
/// phone, so no other code can hand it text or show its download sheet.
struct RecipeTranslationConfinementTests {
    @Test func onlyOneFileImportsTranslation() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var importers: [String] = []
        var scanned = 0
        for folder in ["App", "FernletKit/Sources"] {
            let files = FileManager.default.enumerator(at: root.appending(path: folder), includingPropertiesForKeys: nil)
            // R2: bounded by the repository's own files.
            while let file = files?.nextObject() as? URL {
                guard file.pathExtension == "swift" else { continue }
                scanned += 1
                let source = try String(contentsOf: file, encoding: .utf8)
                let imports = source.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { $0.hasPrefix("import ") || $0.contains(" import ") }
                if imports.contains(where: { $0.split(separator: " ").last == "Translation" }) { importers.append(file.lastPathComponent) }
            }
        }
        #expect(scanned > 500, "the scan found too few files to mean anything")
        #expect(importers == ["AppleRecipeTranslator.swift"])
    }
}

/// The amount-word tables are in the form the reader looks words up in.
struct RecipeSourceWordsTests {
    @Test func everyEntryIsFolded() {
        for table in RecipeSourceWords.all {
            let words = Array(table.measures.keys) + table.toTaste + table.ingredientHeadings + table.stepHeadings
                + table.servingOpeners + table.servingNouns + table.partOpeners + table.rangeWords
            for word in words { #expect(word == LanguagePack.folded(word) && !word.isEmpty, "\(table.code): \"\(word)\"") }
            #expect(!table.ingredientHeadings.isEmpty && !table.stepHeadings.isEmpty && !table.measures.isEmpty)
        }
    }

    @Test func everyLanguageHasOneTableAndAnIdentifierFindsIt() {
        #expect(Set(RecipeSourceWords.all.map(\.code)).count == RecipeSourceWords.all.count)
        #expect(RecipeSourceWords.words(for: "it-CH")?.code == "it" && RecipeSourceWords.words(for: "pt-BR")?.code == "pt")
        #expect(RecipeSourceWords.words(for: "sv") == nil)
    }

    @Test func everyMeasureIsAWordTheReadersKnow() {
        let byEye: Set<String> = ["pinch", "pinches", "drizzle", "splash", "handful", "handfuls", "bunch", "bunches", "sprig", "sprigs", "knob", "clove", "cloves", "100 g"]
        for table in RecipeSourceWords.all {
            for (word, measure) in table.measures {
                guard case .word(let english) = measure else { continue }
                #expect(RecipeUnit.normalized(english) != nil || byEye.contains(english), "\(table.code): \(word) → \(english)")
            }
        }
    }
}
