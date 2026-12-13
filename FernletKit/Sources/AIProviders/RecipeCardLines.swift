// RecipeCardLines.swift
// AIProviders
//
// What a recipe's page or card says around its recipe (2026-12-03): the votes it got, a page's buttons and its scale ("1x
// 2x 3x"), which are no part of it; and the card's facts ("Course: Dinner", "Author: Jo", "Dificultad: fácil"), which are
// notes. Neither is an ingredient, a step, a dish's name or a servings count.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeCardLines` pins them.

import Foundation
import FernletDomainModel

/// Tells a card's own lines from a recipe's. See the file header.
nonisolated enum RecipeCardLines {
    /// Lines of a page that are no part of a recipe, each pattern over the whole line.
    static let furniture: [String] = [
        // "4.9 from 212 votes", "★★★★★ 5 from 48 reviews", "Rating: 4.8 out of 5 (97 ratings)", "Valoración: 4,8/5 (126 votos)".
        #"^\W*(?:(?:rating|rated|valoracion|puntuacion)\s*:?\s*)?\d(?:[.,]\d+)?\s*(?:/\s*5|out\s+of\s+5|de\s+5|stars?|estrellas?)?\s*(?:from|de|by|based\s+on)?\W*\d[\d.,]*\s*(?:votes?|reviews?|ratings?|votos?|resenas?|opiniones|valoraciones)\b\W*$"#,
        #"^\W*(?:rating|rated|valoracion|puntuacion)\s*:?\s*\d(?:[.,]\d+)?\s*(?:/\s*5|out\s+of\s+5|de\s+5|stars?|estrellas?)?\s*(?:\(\s*\d[\d.,]*\s*\))?\W*$"#,
        #"^\W*\d[.,]\d\s*\(\s*\d[\d.,]*\s*\)\W*$"#,
        #"^\W*(?:\d(?:[.,]\d)?\s*(?:stars?|estrellas?)\W*)+(?:no\s+reviews|\(\d+\))?\W*$"#, #"^\W*(?:no|\d[\d.,]*)\s+(?:(?:user|global|customer|community|reader|total)\s+)?(?:reviews?|ratings?|votes?|comments?|saves|photos?|comentarios|fotos?)\W*$"#,
        #"^\W*\d(?:[.,]\d+)?\s*(?:/\s*5|out\s+of\s+5|de\s+5)(?:\s+(?:stars?|estrellas?))?\W*$"#, #"^\W*\d[\d.,]*\s+(?:cooks?|people|users|readers)\s+(?:have\s+)?(?:made|saved|rated|liked|cooked)\b.{0,30}$"#,
        #"^\W*(?:notes\s+)?(?:rate|write|leave|read)\s+(?:this\s+recipe|a\s+(?:review|comment)|(?:all\s+)?(?:reviews|comments)|community\s+notes)\b.{0,30}$"#,
        // "Rated 4.6 out of 5 stars | 88 ratings", "4.9 (1.2k)", "3 reviews | Write a review".
        #"^\W*(?:rated|rating)\W*\d(?:[.,]\d+)?\s*(?:/\s*5|out\s+of\s+5|de\s+5)?(?:\s*stars?)?(?:\W+(?:from|by|based\s+on)?\W*\d[\d.,]*k?\s*(?:ratings?|reviews?|votes?|readers?|users?|people)?)?\W*$"#,
        #"^\W*\d[.,]\d\W*\(\s*\d[\d.,]*k?\s*\)\W*$"#, #"^\W*\d[\d.,]*\s+(?:reviews?|ratings?|comments?)\W+(?:write|leave|add|read|see|rate)\b.{0,30}$"#,
        // "4.7 stars (89 reviews) | Save | Share | Print".
        #"^\W*\d(?:[.,]\d+)?\s*(?:stars?|/\s*5)\s*(?:\(\s*\d[\d.,]*k?\s*(?:reviews?|ratings?|votes?)?\s*\))?(?:\s*[|·•]\s*(?:print|rate|save|share|pin|email|reviews?|comments?|jump\s+to\s+recipe))+\W*$"#,
        // "* Print * Rate * Save", "Save to My Recipes", "Units: US  M".
        #"^\W*(?:(?:print|rate|save|share|pin|email|copy|comments?|reviews?|favou?rite|bookmark|like|jump\s+to\s+recipe)\b\W+){1,7}(?:print|rate|save|share|pin|email|copy|comments?|reviews?|favou?rite|bookmark|like|jump\s+to\s+recipe)\W*$"#,
        #"^\W*(?:save|add)\s+(?:this\s+)?(?:recipe\s+)?to\s+(?:my|your)\s+(?:recipes?|recipe\s+box|favou?rites|collections?)\W*$"#, #"^\W*units?\s*:?\s*(?:us|metric)\s*/?\s*(?:m|metric|us)\W*$"#, #"^\W*units?\s*:\s*(?:us|metric)\W*$"#, #"^\W*recipe\s+(?:details|card|info|information|facts)\W*$"#,
        // "SCALE 1x 2x 3x", "1/2x", "0/10 Ingredients".
        #"^\W*(?:scale|servings?)?\s*:?\s*(?:(?:\d+(?:/\d+)?|½)\s?x\b\W*)+$"#, #"^\W*scale\W*$"#, #"^\W*(?:de)?select\s+all\W*$"#, #"^\W*units?\s*:\s*us\s*/\s*m(?:etric)?\b(?:\W*scale\s*:.{0,20})?\W*$"#, #"^\W*\d+\s*/\s*\d+\s+(?:ingredients|steps)\W*$"#, #"^\W*adjust\s+servings?\b.{0,20}$"#, #"^\W*(?:us\s+customary|metric)\W*(?:us\s+customary|metric)?\W*$"#,
        #"^\W*(?:print|pin|save|share|email|rate|jump\s+to|go\s+to|skip\s+to|view|copy|download)\s*(?:the\s+|this\s+)?(?:recipe|it|to\s+recipe|recipe\s+card|video|content|main\s+content|primary\s+(?:navigation|sidebar)|footer|ingredients|page)\b.{0,24}$"#,
        #"^\W*(?:print|advertisement|cook\s+mode\b.{0,60}|prevent\s+your\s+screen\b.{0,40}|continue\s+reading|read\s+more|share\s+this.{0,20}|get\s+(?:the\s+)?ingredients|shop\s+(?:the\s+)?ingredients|add\s+to\s+(?:your\s+)?(?:cart|favou?rites|collection|(?:shopping|grocery)\s+list))\W*$"#,
        #"^\W*(?:filed\s+under|tagged(?:\s+(?:with|in|as))?|categorie?s?|posted\s+in|archivado\s+en)\s*:.{0,120}$"#, #"^\W*(?:home|inicio)\s*(?:»|>|›|/).{0,120}$"#, #"^\W*(?:did\s+you\s+make\s+this(?:\s+recipe)?|tag\s+(?:us|me|@\S+)\b|mention\s+@).{0,120}$"#
    ]
    /// A card's facts, each pattern over the whole line.
    static let facts: [String] = [
        #"^\W*(?:course|cuisine|category|keywords?|author|diet|difficulty|level|skill(?:\s+level)?|cost|occasion|special\s+diet|plato|cocina|autora?|dificultad|coste|categoria|tipo\s+de\s+plato|dieta)\s*:\s*\S.{0,80}$"#,
        #"^\W*(?:recipe\s+)?by\s*:\s*\S.{0,40}$"#, #"^\W*(?:submitted|updated|published|posted|written|photographed|tested)\s+(?:by|on)\b.{0,40}$"#, #"^\W*time\s+of\s+\p{L}+\s*:?\s*\d.{0,30}$"#, #"^\W*tiempo\s+(?:de\s+\p{L}+|total)\s*:?\s*\d.{0,40}$"#,
        #"^\W*(?:difficulty|dificultad)\s+(?:easy|medium|hard|facil|media|dificil)\W*$"#
    ]
    /// The lists as one pattern each: every line of a text is asked them.
    private static let anyFurniture = furniture.map { "(?:" + $0 + ")" }.joined(separator: "|")
    private static let anyFact = facts.map { "(?:" + $0 + ")" }.joined(separator: "|")
    /// A card's facts with no colon, capitals telling them from words ("Course Main Course", "By Anika Rao").
    static let capitalFacts = #"^(?:Course|Cuisine|Author|Keywords?|Diet)\s+\p{Lu}[\p{L} ,&-]{2,50}$|^(?:Recipe\s+)?(?:By|BY)\s+\p{Lu}[\p{L}.'’-]+(?:\s+\p{Lu}[\p{L}.'’-]+){0,2}$|^From\s+the\s+kitchen\s+of\W.{1,40}$"#
    /// How many ingredients a recipe has, said on a line of its own ("_2 ingredient_", "Only 5 ingredients!"). FROZEN.
    static let ingredientCount = #"^[\W_]*(?:only\s+|just\s+|solo\s+)?\d{1,2}[\s-](?:ingredients?|ingredientes?)(?:\s+only)?[\W_]*$"#
    /// A vessel and its count, alone on a line ("1 pot"), which is never a food. FROZEN.
    static let vesselAlone = #"^\W*(?:one|\d{1,2})[\s-](?:pots?|pans?|bowls?|sheet[\s-]pans?|trays?|skillets?|saucepans?|woks?)\W*$"#
    /// A date alone on a line, however it is written ("12 de noviembre de 2022", "3 March 2021"). FROZEN.
    static let dateAlone = #"^\W*\d{1,2}\s+(?:de\s+)?(?:jan\p{L}*|feb\p{L}*|mar(?:ch|zo)?|apr\p{L}*|abr\p{L}*|may(?:o)?|jun\p{L}*|jul\p{L}*|aug\p{L}*|ago\p{L}*|sept?\p{L}*|oct\p{L}*|nov\p{L}*|dec\p{L}*|dic\p{L}*|ene\p{L}*)\.?,?\s+(?:de\s+)?(?:19|20)\d{2}\W*$"#
    /// A tin or pan by its size, which is never a food ("2 x 20cm sandwich tins"). FROZEN.
    static let sizedVessel = #"^\W*(?:\d{1,2}\s*x?\s+|an?\s+)?\d{1,2}(?:\.\d)?\s?-?(?:cm|in|inch(?:es)?|\"|”)[\s-]+(?:\p{L}+[\s-]+){0,4}(?:tins?|pans?|trays?|dish(?:es)?|moulds?|molds?|skillets?|rings?)\W*$"#
    /// The servings of a page's own scale ("Original recipe (1X) yields 4 servings").
    static func originalYield(_ line: String) -> Int? {
        RecipeLineText.groups(#"^\W*original\s+recipe\s*\(\s*1x\s*\)\s*(?:yields|makes|serves)\s+(\d{1,2})\b"#, in: line)?[1].flatMap(Int.init)
    }

    /// Whether a line states several of a card's facts ("Category: Dinner   Method: Slow Cooker   Cuisine: Italian").
    static func isFactsLine(_ line: String) -> Bool {
        let folded = LanguagePack.folded(String(line.prefix(maxCharacters)))
        return RecipeLineText.ranges(of: factLabels, in: folded, limit: 4).count >= 2
    }

    /// What a card's facts are labelled, several on one line. FROZEN.
    static let factLabels = #"\b(?:course|cuisine|category|keywords?|author|diet|difficulty|yields?|servings?|(?:prep|cook|total|active)(?:\s+time)?)\s*:"#

    /// What a dish is served as, between its servings and its times. FROZEN.
    static let servedAs = #"(?<=\d)\s+as\s+an?\s+(?:side|starter|main|appeti[sz]er|snack)(?:\s+dish)?(?=\W+(?:prep|cook|total|ready)\b)"#

    /// A servings line that says so twice, or shows the page's scale, as it would be said once ("Serves: Serves 10", "Yield: 8
    /// servings 1x").
    static func saidOnce(_ line: String) -> String {
        guard line.count <= maxCharacters, RecipeLineText.has(#"\b(?:serves|servings?|yields?|makes)\b"#, in: line) else { return line }
        // "Servings6 servings": a label and its value with nothing between.
        let apart = RecipeLineText.replacing(#"^(servings?|serves|yields?)(?=\d)"#, in: line, with: "$1: ")
        // "SERVES 4 AS A SIDE  PREP 10 MINS": the times behind it are a card's.
        let bare = RecipeLineText.replacing(servedAs, in: apart, with: "")
        let once = RecipeLineText.replacing(#"\b(?:serves|servings?|yields?|makes)\s*:\s*(?=(?:serves|makes|yields)\s+(?:about\s+)?\d)"#, in: bare, with: "")
        return RecipeLineText.replacing(#"(?<=servings|portions|people)\s+(?:1x|x1)(?=\s|$)"#, in: once, with: "")
    }

    /// What a title's tagline counts, and never a food ("1 pot", "8 ingredients", "4.6 out of 5 stars", "88 ratings"). FROZEN.
    static let taglineCount = #"^\W*(?:(?:one|\d{1,2})[\s-](?:pots?|pans?|bowls?|sheets?(?:[\s-]pans?)?|trays?|skillets?|saucepans?|woks?|dish(?:es)?|ingredients?|steps?)|\d(?:[.,]\d+)?\s*(?:/\s*5|out\s+of\s+5|stars?)(?:\s+stars?)?|\d[\d.,]*k?\s+(?:ratings?|reviews?|votes?|comments?)|(?:serves|servings?|makes|feeds)\s*:?\s*\d{1,2}(?:\s?[-–]\s?\d{1,2})?|\d{1,2}\s+(?:servings?|people|portions?))\W*$"#
    /// Marks between the pieces of a tagline.
    private static let taglineMarks = CharacterSet(charactersIn: "|·•*")

    /// Whether a line is a title's tagline: pieces between marks, each figure in them a time, servings, a vessel, a count of
    /// ingredients or of votes ("Vegan · 1 pot · 50 minutes").
    static func isTagline(_ line: String) -> Bool {
        guard line.count <= maxCharacters, line.unicodeScalars.contains(where: { taglineMarks.contains($0) }) else { return false }
        let pieces = line.components(separatedBy: taglineMarks).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let figured = pieces.filter { $0.contains(where: \.isNumber) }
        guard pieces.count >= 2, !figured.isEmpty else { return false }
        return figured.allSatisfy { RecipeTimesCard.isTimeAlone($0) || RecipeLineText.has(taglineCount, in: LanguagePack.folded($0)) || RecipeTimesCard.pieces(of: $0) != nil }
    }

    /// How a card says a dish is made, in a word or two ("Method: Oven"), which is no method. FROZEN.
    static let methodTag = #"^\W*(?:(?:cooking|cook)\s+)?method\s*:\s*(?:the\s+)?(?:oven|stove[\s-]?top|stove|hob|slow[\s-]?cook(?:er|ed|ing)?|crock[\s-]?pot|pressure[\s-]?cook(?:er|ing)|instant[\s-]?pot|air[\s-]?fry(?:er|ing)?|microwave|skillet|one[\s-]?p(?:ot|an)|sheet[\s-]?pan|no[\s-]?(?:bake|cook)|raw|bak(?:ed?|ing)|roast(?:ed|ing)?|grill(?:ed|ing)?|bbq|barbecue|smok(?:ed?|er|ing)|pan[\s-]?fr(?:y|ied|ying)|deep[\s-]?fr(?:y|ied|ying)|stir[\s-]?fr(?:y|ied|ying)|shallow[\s-]?fr(?:y|ied|ying)|fr(?:y|ied|ying)|saut[eé](?:ed|ing)?|boil(?:ed|ing)?|simmer(?:ed|ing)?|steam(?:ed|ing)?|brais(?:ed?|ing)|poach(?:ed|ing)?|blend(?:ed|er|ing)?|mix(?:ed|ing)?|chill(?:ed|ing)?|fridge|freez(?:er|ing))\W*$"#
    /// What a recipe makes, by the cup or the glass, and the dishes that are served in them. FROZEN.
    static let vessels = #"^\W*(?:makes|yields?|rinde)\s*:?\s*(?:about\s+|unos\s+)?(\d{1,2})(?:\s*(?:-|–|to|a)\s*\d{1,2})?\s+(cups?|glass(?:es)?|vasos?|copas?)\W*$"#
    static let vesselDishes = #"\b(?:cups|pots|jars|glasses|parfaits|shots|vasos|vasitos|copas)\b"#

    /// `raws` with what a dish served in cups or glasses makes as its servings, the line itself a note ("Makes 6 cups" under
    /// "Strawberry Shortcake Cups"). A cup is a measure under any other title.
    static func vesselsCounted(_ raws: [String]) -> [String] {
        guard let title = raws.first(where: { !$0.isEmpty }), raws.contains(where: { $0.count <= maxCharacters && RecipeLineText.has(vessels, in: $0) }) else { return raws }
        let isServedSo = RecipeLineText.has(vesselDishes, in: LanguagePack.folded(String(title.prefix(maxCharacters))))
        return raws.flatMap { raw -> [String] in
            guard raw.count <= maxCharacters, !RecipeLineText.isNote(raw), let found = RecipeLineText.groups(vessels, in: raw), let count = found[1], let vessel = found[2],
                  isServedSo || !vessel.lowercased().hasPrefix("cup") else { return [raw] }
            return ["Serves " + count, String(RecipeLineText.noteMark) + raw]
        }
    }

    /// How many lines of a card are looked at either side of one.
    private static let cardReach = 2

    /// `raws` with a card's "Method: Oven" as the note it is: above any amount, or beside another of a card's facts.
    static func methodTagsNoted(_ raws: [String]) -> [String] {
        guard raws.contains(where: { $0.count <= maxCharacters && RecipeLineText.has(methodTag, in: $0) }) else { return raws }
        let firstAmount = raws.firstIndex { RecipeWebImporter.startsWithAmount(RecipeLineText.withoutBullet($0)) } ?? raws.count
        return raws.indices.map { index in
            guard raws[index].count <= maxCharacters, RecipeLineText.has(methodTag, in: raws[index]) else { return raws[index] }
            let beside = raws[max(0, index - cardReach)..<min(raws.count, index + cardReach + 1)]
            return index < firstAmount || beside.contains { $0 != raws[index] && isFact($0) } ? String(RecipeLineText.noteMark) + raws[index] : raws[index]
        }
    }

    /// A page's counts on one line ("Ingredients 8 Servings 4 Dishes 1"), each label before its figure. FROZEN.
    static let counts = #"^\W*(?:(?:ingredients?|servings?|serves|yields?|dishes|pans|pots|steps|minutes|mins|calories|kcal)\s*:?\s*\d{1,4}\b(?!\s*[/.,½¼¾⅓⅔⅛]?\d)\W*){2,8}$"#

    /// How many ingredients a page counts, behind a colon ("Ingredients: 13"). FROZEN.
    static let countAlone = #"^\W*(?:ingredients?|ingredientes)\s*:\s*\d{1,2}\W*$"#

    /// Whether a line is such a row of counts.
    static func isCounts(_ line: String) -> Bool {
        line.count <= maxCharacters && (RecipeLineText.has(counts, in: LanguagePack.folded(line)) || RecipeLineText.has(countAlone, in: LanguagePack.folded(line)))
    }

    /// The servings a line of facts states, or nil.
    static func statedServings(_ line: String) -> Int? {
        RecipeLineText.groups(#"\b(?:yields?|serves|servings?|makes|raciones|porciones)\s*:?\s*(?:about\s+)?(\d{1,2})\b(?!\s?(?:x|min|g\b|ml|oz))"#, in: line)?[1].flatMap(Int.init)
    }

    /// The price a budget page prints behind a food ("1 can pinto beans $0.89"), no part of its name. FROZEN.
    static let price = #"(?<=[\p{L})])\s+\(?\$\d{1,3}\.\d{2}\)?\*?$"#

    /// `line` without its ``price``.
    static func withoutPrice(_ line: String) -> String {
        line.contains("$") ? RecipeLineText.replacing(price, in: line, with: "") : line
    }

    /// Longest line asked.
    static let maxCharacters = 160

    /// Whether a line is a page's own and no part of a recipe.
    static func isFurniture(_ line: String) -> Bool {
        guard line.count <= maxCharacters else { return false }
        let folded = LanguagePack.folded(RecipeLineText.plain(line))
        return RecipeLineText.has(anyFurniture, in: folded)
    }

    /// Whether a line states one of a card's facts.
    static func isFact(_ line: String) -> Bool {
        guard line.count <= maxCharacters else { return false }
        let folded = LanguagePack.folded(RecipeLineText.plain(line))
        if RecipeLineText.has(ingredientCount, in: folded) || RecipeLineText.has(vesselAlone, in: folded) || RecipeLineText.has(sizedVessel, in: folded) || RecipeLineText.has(dateAlone, in: folded) || isTagline(line) { return true }
        guard !RecipeWebImporter.startsWithAmount(line) else { return false }
        return isFactsLine(line) && !folded.contains("ingredient") || RecipeLineText.has(anyFact, in: folded) || RecipeLineText.has(capitalFacts, in: RecipeLineText.plain(line), caseless: false)
    }

    /// Whether a line states servings and opens by saying so, or is a count of them ("Servings: 10 biscuits", "4 servings").
    static func isServingsLine(_ line: String) -> Bool {
        RecipeLineText.has(#"^\W*(?:serves|servings?|yields?|makes|feeds|raciones|porciones|comensales|rinde|cantidad(?=\s*:\s*\d)|para\s+\d+\s+personas|\d{1,2}\s+(?:servings|portions|people|ppl|pax|personas|raciones|porciones))\b"#, in: LanguagePack.folded(line))
    }
}
