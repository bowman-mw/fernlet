// RecipePageEnds.swift
// AIProviders
//
// What a web page prints around its recipe and a copied text brings along (2026-12-13): the aisles of the shop over the
// ingredients ("Produce", "Oils & Vinegars"), and behind the method its related recipes, comments, buttons and the words
// about its author. An aisle was an ingredient and a part of the dish; the rest were steps.
//
// An aisle's name is dropped, as a page's buttons are. What stands behind the method is kept as notes, and only where the
// method has begun and no list is still to come.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipePageEnds` pins them.

import Foundation
import FernletDomainModel

/// Tells a page's aisles and its end from its recipe. See the file header.
nonisolated enum RecipePageEnds {
    // MARK: - Aisles

    /// Names only a shop's aisle has, "&" between its words.
    static let aisles: Set<String> = [
        "produce", "fresh produce", "condiments", "condiments & sauces", "baking & spices", "oils & vinegars", "pasta & grains", "grains & pasta", "canned goods", "canned & jarred", "dry goods", "deli", "refrigerated", "dairy & eggs", "eggs & dairy",
        "bread & bakery", "bread & baked goods", "meat & seafood", "meat & fish", "meat & poultry", "nuts & seeds", "beer, wine & liquor", "beer, wine & spirits", "fruit & veg", "fruit & vegetables", "fruits & vegetables", "herbs & spices",
        "spices & seasonings", "store cupboard", "cupboard", "pantry", "pantry staples", "chilled", "tins & jars", "frozen foods", "frutas & verduras", "fruteria", "despensa", "lacteos"
    ]
    /// Names that are an aisle beside two of those, and else a part's or a food's.
    static let sharedAisles: Set<String> = ["meat", "dairy", "seafood", "fish", "bakery", "frozen", "spices", "bread", "drinks", "beverages", "liquids", "baking", "snacks", "desserts", "other", "grains", "carne", "carniceria", "pescaderia"]
    /// Fewest of ``aisles`` in a text for its list to be sorted by them.
    static let fewestAisles = 2

    /// The aisle a line names and nothing else, or nil.
    private static func aisle(_ line: String) -> String? {
        guard line.count <= RecipeSectionHeadings.maxServingsCharacters, !line.contains(where: \.isNumber) else { return nil }
        let name = RecipeLineText.replacing(#"\s*(?:\+|/|\band\b|\by\b)\s*"#, in: RecipeLineNoise.bare(line), with: " & ")
        return aisles.contains(name) || sharedAisles.contains(name) ? name : nil
    }

    /// `raws` without the names of a shop's aisles, when a list is sorted by them.
    static func withoutAisles(_ raws: [String]) -> [String] {
        let names = raws.map { RecipeLineText.isNote($0) ? nil : aisle($0) }
        guard Set(names.compactMap(\.self).filter(aisles.contains)).count >= fewestAisles else { return raws }
        return zip(raws, names).compactMap { $1 == nil ? $0 : nil }
    }

    // MARK: - The end of a page

    /// What heads the end of a page, over the whole line: from there on nothing is the method's.
    static let ends: [String] = [
        #"^(?:goes|go|pairs?)\s+(?:well|great|nicely|perfectly)\s+with$"#, #"^looking\s+for\s+(?:something\s+else|more)\b.{0,40}$"#,
        #"^(?:(?:get|try|see)\s+)?(?:more|similar|related|popular|latest|recent|other|trending|you\W+ll\s+love)\s+(?:[\p{L}&'-]+\s+){0,3}(?:recipes?|meals?|dinners?|ideas|favou?rites|posts?|articles?|reads|stories)(?:\s+(?:from|to|for|you)\b.{0,40})?$"#,
        #"^(?:you|readers|people)\s+(?:may|might|will|also|\W?ll)\s+(?:also\s+)?(?:like|love|enjoy|liked|loved|made)\b.{0,20}$"#,
        #"^(?:about\s+(?:the\s+author|the\s+cook|me|us)|meet\s+the\s+(?:author|cook|chef)|written\s+by)$"#,
        #"^(?:questions?|q)\s*(?:&|and)\s*(?:repl(?:y|ies)|answers?|as?)$|^(?:faqs?|frequently\s+asked\s+questions)$"#, #"^what\s+did\s+you\s+think\W*$|^(?:have\s+you\s+tried|did\s+you\s+try)\s+(?:this|it)\b.{0,20}$"#,
        #"^(?:\d+\s+)?(?:comments?|responses?|replies|thoughts)(?:\s+(?:on|to)\b.{0,80}|\s*\(\s*\d+\s*\))?$|^(?:leave|post|add)\s+a\s+(?:reply|comment|review)$|^rate\s+(?:and|&)\s+(?:comment|review)$|^join\s+the\s+conversation$"#,
        #"^(?:tambien\s+te\s+puede\s+(?:gustar|interesar)|te\s+puede\s+interesar|(?:mas|otras)\s+recetas\b.{0,30}|recetas\s+(?:relacionadas|similares)|comentarios|sobre\s+(?:mi|la\s+autora|el\s+autor)|deja\s+(?:un|tu)\s+comentario)$"#
    ]
    /// What heads storage, swaps, tips and tools under the method, over the whole line: a block of notes.
    static let asides: [String] = [
        #"^make\W+ahead\s*(?:\+|&|and|/|,)\s*(?:freez|stor)\w*$|^(?:freezing|storing|storage|leftovers)(?:\s*(?:\+|&|and|/)\s*(?:freezing|storing|storage|leftovers|reheating))?$"#,
        #"^(?:easy\s+)?swaps?\s*(?:\+|&|and|/)\s*sub(?:s|stitution|stitutions)?$"#, #"^you\W?(?:ll|\s+will)\s+also\s+need$"#, #"^(?:\p{L}+\W+){1,2}tips$"#
    ]
    /// A page's buttons and the ways on from it, over the whole line: dropped.
    static let buttons: [String] = [
        #"^\W*(?:(?:twitter|facebook|pinterest|whatsapp|instagram|reddit|tumblr|linkedin|youtube|threads|telegram|flipboard|yummly|tiktok|email|print|pocket|more|x)\b\W*){2,}$"#, #"^\W*like\s+loading\W*$"#, #"^\W*(?:previous|next|older|newer)\s+(?:post|recipe|article|entry)s?\b.{0,80}$"#,
        #"^\W*i\s+made\s+(?:it|this)\W*$"#, #"^\W*(?:email|send)\s+(?:this\s+|it\s+)?(?:recipe\s+)?to\s+a\s+friend\W*$"#, #"^\W*buy\s+(?:the\s+)?ingredients(?:\s+online)?\W*$"#, #"^\W*(?:sign|log)\s+in\s+to\b.{0,60}$"#, #"^\W*(?:local\s+offers|change(?:\s+(?:store|location))?)\W*$"#,
        #"^\W*(?:please\s+)?leave\s+(?:a|your)\s+comment\b.{0,80}$"#, #"^\W*got\s+a\s+question\W.{0,60}$"#
    ]
    /// What a page says under its method of itself, over the whole line: a note.
    static let said: [String] = [
        #"^\W*(?:©|\(c\)\s|copyright\b|all\s+rights\s+reserved).{0,80}$"#, #"^\W*(?:find\s+(?:it|this\s+recipe)\s+online|read\s+more|recipe\s+(?:url|link|source)|original\s+recipe|source)\s*:.{0,120}$"#, #"^\W*(?:\p{L}+\s+)?rating\s*:\s*\d.{0,20}$"#, #"^\W*(?:tambien\s+te\s+puede\s+(?:interesar|gustar)|(?:you\s+(?:may|might)\s+also\s+like|more\s+recipes|related))\s*:.{0,150}$"#
    ]
    /// Figures alone under the method: what it makes ("about 14 cups"), a macro with its letter ("25P"). A note.
    static let figures: [String] = [
        #"^\W*(?:about|approx\.?|around)\s+\d{1,3}\s+(?:cups?|pieces?|cookies|balls|bars|slices|jars?|total)\W*$"#,
        #"^\W*\d{1,3}\s?g?\s?[pcf](?:\s*\([^()]{0,60}\))?\W*$"#
    ]
    /// More of what heads other recipes or what readers said, over the whole line (2026-12-19). FROZEN.
    static let otherEnds: [String] = [
        #"^(?:related|recommended|trending|popular|featured)(?:\s+(?:now|today|for\s+you|reading|content|videos?))?$"#, #"^more\s+(?:like\s+this|from\s+\S.{0,40}|to\s+(?:try|explore|love|read))$"#,
        #"^(?:try\s+(?:these|one\s+of\s+these)|keep\s+reading|read\s+next|up\s+next|what\s+to\s+(?:cook|read|make)\s+next|don'?t\s+miss(?:\s+(?:these|this))?)(?:\s+(?:next|too|recipes))?$"#,
        #"^(?:you|readers|people)\s+(?:may|might|will|also|\W?ll)\s+(?:also\s+)?enjoyed$"#
    ]
    /// Which headings are over what readers said. FROZEN.
    static let remarks = #"^(?:\d+\s+)?(?:(?:(?:reader|user|customer|recent|top|all)\s+)?(?:comments?|reviews?)|responses?|replies|thoughts|comentarios)(?:\s+(?:on|to)\b.{0,80}|\s*\(\s*\d+\s*\))?$|^(?:leave|post|add|write)\s+a\s+(?:reply|comment|review)$|^rate\s+(?:and|&)\s+(?:comment|review)$|^join\s+the\s+conversation$|^deja\s+(?:un|tu)\s+comentario$"#
    /// What heads the dishes a recipe is served with, and no other recipes: the first of ``ends``.
    private static let anyOther = (ends.dropFirst() + otherEnds).map { "(?:" + $0 + ")" }.joined(separator: "|")
    private static let anyEnd = ends.map { "(?:" + $0 + ")" }.joined(separator: "|")
    private static let anyAside = asides.map { "(?:" + $0 + ")" }.joined(separator: "|")
    private static let anyButton = buttons.map { "(?:" + $0 + ")" }.joined(separator: "|")
    private static let anyFigure = figures.map { "(?:" + $0 + ")" }.joined(separator: "|")
    private static let anySaid = said.map { "(?:" + $0 + ")" }.joined(separator: "|")

    /// Whether a line under the method heads the end of the page.
    static func isEnd(_ line: String) -> Bool { heads(line, anyEnd) }

    /// Whether a line under the method heads a block of notes.
    static func isAside(_ line: String) -> Bool { heads(line, anyAside) }

    /// Whether a line heads what readers said.
    static func isRemarks(_ line: String) -> Bool { heads(line, remarks) }

    /// The lines of a web page or a text that stand under a heading of readers' comments, and those under one of other
    /// recipes ("You may also like") between a list of ingredients and the method, each heading among them (2026-12-19). What
    /// stands behind a method is for the walk to say (`RecipeTextPreparation.takesPageEnd`).
    ///
    /// Comments go on to the next heading of the recipe. A list of other recipes also ends where the recipe visibly goes on: at
    /// a measured food ("2 tbsp oil", never "5 Bean Chili"), at a part's name, or at the first step of a method with no heading
    /// of its own further down.
    static func asides(in lines: [String], languages: InputLanguages) -> (others: Set<Int>, remarks: Set<Int>) {
        var found: (others: Set<Int>, remarks: Set<Int>) = ([], [])
        var place = Place.before
        let lastHeading = lines.lastIndex { RecipeSectionHeadings.reading(of: RecipeLineText.line($0))?.kind == .steps } ?? -1
        for (index, line) in lines.enumerated() {
            let text = RecipeLineText.line(line)
            guard !text.isEmpty else { continue }
            if let heading = RecipeSectionHeadings.reading(of: text), heading.kind == .ingredients || heading.kind == .steps {
                place = heading.kind == .ingredients ? .list : .method
            } else if isRemarks(text) {
                place = .remarks
            } else if place == .list, isOtherHeading(text, over: lines[(index + 1)...], languages: languages) {
                place = .others
            } else if place == .others, goesOn(text, languages: languages) || (index > lastHeading && opensMethod(text, over: lines[(index + 1)...])) {
                place = .list
            } else if place == .before, isMeasuredFood(text, languages: languages) {
                place = .list
            } else if place == .list, PastedRecipeReader.numberedStep(text) != nil || RecipeLineKind.isInstruction(text) {
                place = .method
            }
            if place == .others { found.others.insert(index) } else if place == .remarks { found.remarks.insert(index) }
        }
        return found
    }

    /// Where a line stands, for ``asides(in:languages:)``.
    private enum Place { case before, list, method, others, remarks }

    /// Whether a line in a list heads other recipes: one of those headings, and no measured food straight under it ("You may
    /// also like to add" over "1 tsp chilli flakes").
    private static func isOtherHeading(_ line: String, over rest: ArraySlice<String>, languages: InputLanguages) -> Bool {
        guard heads(line, anyOther) else { return false }
        return rest.first { $0.contains { !$0.isWhitespace } }.map { !isMeasuredFood($0, languages: languages) } ?? true
    }

    /// Whether the recipe goes on at a line under a list of other recipes.
    private static func goesOn(_ line: String, languages: InputLanguages) -> Bool {
        isMeasuredFood(line, languages: languages) || (line.hasSuffix(":") && !RecipeWebImporter.startsWithAmount(line))
    }

    /// Whether a method opens at a line under a list of other recipes: a sentence that says what to do, or the first of several
    /// numbered ones. "1. Bake the best bread" alone, or over "2. Minute Noodles", is another recipe.
    private static func opensMethod(_ line: String, over rest: ArraySlice<String>) -> Bool {
        guard let step = PastedRecipeReader.numberedStep(line) else { return line.hasSuffix(".") && RecipeLineKind.isInstruction(line) }
        guard RecipeLineKind.isInstruction(step), let next = rest.first(where: { $0.contains { !$0.isWhitespace } }) else { return false }
        return PastedRecipeReader.numberedStep(RecipeLineText.line(next)).map(RecipeLineKind.isInstruction) ?? false
    }

    /// Whether a line is a food with its weight or its volume.
    static func isMeasuredFood(_ line: String, languages: InputLanguages) -> Bool {
        let text = PastedRecipeReader.strippedBullet(line)
        guard line.count <= RecipeCardLines.maxCharacters, RecipeWebImporter.startsWithAmount(text), let parsed = RecipeWebImporter.parseIngredientLine(text, languages: languages),
              parsed.unitReading == .stated, let unit = RecipeUnit.normalized(parsed.unit) else { return false }
        return unit.dimension == .mass || unit.dimension == .volume
    }

    private static func heads(_ line: String, _ pattern: String) -> Bool {
        guard line.count <= RecipeCardLines.maxCharacters else { return false }
        return RecipeLineText.has(pattern, in: RecipeSectionHeadings.apostrophes(RecipeLineNoise.bare(line)).trimmingCharacters(in: CharacterSet(charactersIn: "?:¿¡ ")))
    }

    /// Whether a line under the method is a page's button or a way on from it.
    static func isButton(_ line: String) -> Bool {
        line.count <= RecipeCardLines.maxCharacters && RecipeLineText.has(anyButton, in: LanguagePack.folded(RecipeLineText.plain(line)))
    }

    /// Whether a line under the method is said of the page and not of the dish.
    static func isSaid(_ line: String) -> Bool {
        line.count <= RecipeCardLines.maxCharacters && RecipeLineText.has(anySaid, in: LanguagePack.folded(RecipeLineText.plain(line)))
    }

    /// Whether a line under the method is only a figure of the dish.
    static func isFigure(_ line: String) -> Bool {
        line.count <= RecipeCardLines.maxCharacters && RecipeLineText.has(anyFigure, in: LanguagePack.folded(RecipeLineText.plain(line)))
    }
}
