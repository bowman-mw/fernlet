// PictureRecipeColumns.swift
// AIProviders
//
// A recipe slide set in columns (owner's example, 2026-12-02: a TikTok photo post whose recipe slides
// put two columns of headed ingredient lists beside one column of method). Read row by row, such a
// slide comes out as one ingredient, the ingredient beside it and a line of the method on every line.
// This file finds the columns and reads each one top to bottom, left column first:
//
// 1. Columns are found by their left edges: three or more lines of body text that start at the same
//    place make a column. Two columns that are a table (bare amounts beside names) are not columns,
//    and neither is text where a line of one column runs on beside the lines of the next. A recognizer
//    sometimes returns two headings that share a row as ONE line across the gutter: that line is cut
//    at the gutter. A short last line set smaller than the clutter rule allows ("water") is kept when
//    it sits straight under a line of its column.
// 2. A column of ingredients is told from a column of prose by how many of its lines open with an
//    amount. In a narrow column every line nearly reaches the edge, so a wrapped ingredient is told
//    from the next ingredient by the line pitch (a wrapped line sits closer) and by its first letter.
// 3. The slide's furniture is put in words the text readers know: a title in capitals with a subtitle
//    becomes one name, a heading in capitals over a list becomes a part heading with a colon, a
//    "(makes about 2 cups)" line loses its brackets, "1½ hr • serves 2-3" keeps its servings, and the
//    method column gets the steps heading in front of it.
// 4. Old-style numerals a text recognizer reads as letters are put back where an amount belongs
//    ("i tsp" is "1 tsp", "8-1o minutes" is "8-10 minutes").
//
// Nothing here imports Vision, and every rule is a pure function a test feeds with made-up boxes.

import Foundation
import FernletDomainModel

/// Finds the columns of a recipe slide and reads them into recipe lines. See the file header.
nonisolated enum PictureRecipeColumns {
    /// Fewest body lines that start at one left edge for that edge to be a column's.
    static let minColumnLines = 3
    /// Most columns a slide is read as (R2).
    static let maxColumns = 4
    /// How far apart two left edges may be and still be the same edge, as a share of the picture's width.
    static let edgeTolerance = 0.012
    /// A line pitch at or under this share of the column's usual pitch is a wrapped line's.
    static let tightPitchRatio = 0.9
    /// A line pitch over this multiple of the column's usual pitch starts a new paragraph of prose.
    static let paragraphPitchRatio = 1.25
    /// The share of a column's lines that must open with an amount for it to be a list of ingredients.
    static let listAmountShare = 0.15
    /// How far along its column a line of prose must run for the next line to continue it.
    static let fullLineShare = 0.8
    /// How many characters a cut may sit from where the gutter falls in a line that crosses it.
    static let maxCutDrift = 3
    /// A dropped line at least this share of the main text height may be a wrapped line's short end.
    static let minShortEndRatio = 0.35
    /// How far under a kept line, in main text heights, a short end may start.
    static let maxShortEndDrop = 1.6
    /// Most large lines at the top of the first column that make the slide's title.
    static let maxTitleRows = 3
    /// What separates the pieces of a "1½ hr • serves 2-3" line. FROZEN matching inputs.
    static let metaSeparators: Set<Character> = ["•", "·", "|"]
    /// A piece that is only a time ("1½-2 hours"). A FROZEN matching input (folded text).
    static let durationPattern = #"^[\d½¼¾⅓⅔\s./⁄–-]+\s?(h|hr|hrs|hours?|min|mins|minutes?|horas?|minutos?)$"#
    /// A bare amount, with or without a unit: one cell of a table's amount column. A FROZEN matching input.
    static let bareAmountPattern = #"^[\d½¼¾⅓⅔⅛/⁄.,\s–-]+\s?[a-z]{0,6}\.?$"#
    /// What a bracketed line opens with when it states what a part makes or serves. FROZEN matching inputs.
    static let bracketedOpeners = ["makes", "yields", "yield", "serves", "rinde"]

    // MARK: - Finding the columns

    /// `lines` as columns, left to right, each in reading order; nil when the picture is not set in
    /// columns (it is then read row by row, as before).
    static func split(_ lines: [RecognizedTextLine], mainHeight: Double) -> [[RecognizedTextLine]]? {
        let body = lines.filter { mainHeight <= 0 || $0.height < PictureRecipeText.titleHeightRatio * mainHeight }
        let edges = sharedLeftEdges(of: body)
        guard edges.count >= 2 else { return nil }
        var columns = assigned(lines, to: edges)
        guard columns.allSatisfy({ !$0.isEmpty }), !runsTogether(columns, edges: edges),
              !columns.contains(where: isAmountColumn) else { return nil }
        // Only now: a line that runs on BESIDE the next column's lines has just ruled columns out, so
        // one that still crosses a gutter sits above or below them (two headings read as one line).
        let cut = lines.flatMap { cutAtGutters($0, edges: edges, mainHeight: mainHeight) }
        if cut.count != lines.count { columns = assigned(cut, to: edges) }
        return columns.map(PictureRecipeText.rowsInReadingOrder)
    }

    /// `lines` sorted into the columns that start at `edges`: each goes to the last column whose edge
    /// is at or left of where it starts (a heading may start a little left of its column's text).
    static func assigned(_ lines: [RecognizedTextLine], to edges: [Double]) -> [[RecognizedTextLine]] {
        var columns = [[RecognizedTextLine]](repeating: [], count: edges.count)
        for line in lines {
            let index = edges.lastIndex { $0 <= line.minX + 2 * edgeTolerance } ?? 0
            columns[index].append(line)
        }
        return columns
    }

    /// A body line that crosses a later column's left edge, cut into two lines at the space nearest
    /// that edge (the recognizer's box gives each character the same share of the width). Any other
    /// line, a title, and a line with no space near the edge come back whole.
    static func cutAtGutters(_ line: RecognizedTextLine, edges: [Double], mainHeight: Double) -> [RecognizedTextLine] {
        let isTitle = mainHeight > 0 && line.height >= PictureRecipeText.titleHeightRatio * mainHeight
        guard !isTitle, line.width > 0, line.text.count > 2,
              let edge = edges.first(where: { $0 > line.minX + 2 * edgeTolerance && line.maxX > $0 + 2 * edgeTolerance })
        else { return [line] }
        let characters = Array(line.text)
        let wanted = Int((Double(characters.count) * (edge - line.minX) / line.width).rounded())
        let spaces = characters.indices.filter { characters[$0] == " " }
        guard let space = spaces.min(by: { abs($0 - wanted) < abs($1 - wanted) }), abs(space - wanted) <= maxCutDrift,
              space > 0, space < characters.count - 1 else { return [line] }
        let share = line.width / Double(characters.count)
        let left = RecognizedTextLine(
            text: String(characters[..<space]), minX: line.minX, minY: line.minY,
            width: share * Double(space), height: line.height)
        let right = RecognizedTextLine(
            text: String(characters[(space + 1)...]), minX: edge, minY: line.minY,
            width: max(line.maxX - edge, share), height: line.height)
        return [left, right]
    }

    /// The small lines the clutter rule dropped that are a wrapped line's short end, not clutter:
    /// each starts where a kept line straight above it starts ("½-1 cup reserved pasta" / "water",
    /// whose box is only as tall as its letters). Looked for only when a picture is tried as columns.
    static func shortEnds(among dropped: [RecognizedTextLine], under kept: [RecognizedTextLine], mainHeight: Double) -> [RecognizedTextLine] {
        dropped.filter { line in
            line.height >= minShortEndRatio * mainHeight && line.text.allSatisfy { $0.isLetter || $0 == " " }
                && kept.contains { above in
                    abs(above.minX - line.minX) <= edgeTolerance && line.minY > above.minY
                        && line.minY - above.minY <= maxShortEndDrop * mainHeight
                }
        }
    }

    /// The left edges three or more of `body`'s lines share, left to right, at most ``maxColumns``.
    static func sharedLeftEdges(of body: [RecognizedTextLine]) -> [Double] {
        var groups: [(edge: Double, count: Int)] = []
        for line in body.sorted(by: { $0.minX < $1.minX }) {
            if let last = groups.last, line.minX - last.edge <= edgeTolerance {
                groups[groups.count - 1].count += 1
            } else {
                groups.append((line.minX, 1))
            }
        }
        return Array(groups.filter { $0.count >= minColumnLines }.map(\.edge).prefix(maxColumns))
    }

    /// Whether a line of an earlier column runs on beside the lines of a later one: text indented at
    /// two depths (a numbered list and its wrapped lines) and not columns.
    static func runsTogether(_ columns: [[RecognizedTextLine]], edges: [Double]) -> Bool {
        for index in columns.indices.dropFirst() {
            let top = columns[index].map(\.minY).min() ?? 0
            let bottom = columns[index].map(\.maxY).max() ?? 0
            let earlier = columns[..<index].joined()
            if earlier.contains(where: { $0.maxX > edges[index] + edgeTolerance && $0.maxY > top && $0.minY < bottom }) {
                return true
            }
        }
        return false
    }

    /// Whether half or more of `column`'s lines are bare amounts: the amount column of a table, whose
    /// rows are read across.
    static func isAmountColumn(_ column: [RecognizedTextLine]) -> Bool {
        let bare = column.filter {
            LanguagePack.folded($0.text).range(of: bareAmountPattern, options: .regularExpression) != nil
        }
        return bare.count * 2 >= column.count
    }

    // MARK: - Reading the columns

    /// The picture's recipe lines and title, read column by column.
    static func read(_ columns: [[RecognizedTextLine]], mainHeight: Double) -> PictureRecipeLines {
        var lines: [String] = []
        var title: String?
        var sawList = false
        var wroteStepsHeading = false
        for (index, column) in columns.prefix(maxColumns).enumerated() {
            var rows = column
            if index == 0, let name = takeTitle(from: &rows, mainHeight: mainHeight) {
                title = name
                lines.append(name)
            }
            let asList = rows.map { withRepairedNumerals($0, inList: true) }
            let isList = isListColumn(asList)
            let repaired = isList ? asList : rows.map { withRepairedNumerals($0, inList: false) }
            if !isList, sawList, !wroteStepsHeading, !repaired.isEmpty {
                lines.append(RecipePartsReader.stepsHeadingLine)
                wroteStepsHeading = true
            }
            sawList = sawList || isList
            let paragraphs = isList ? listParagraphs(repaired) : proseParagraphs(repaired)
            lines += paragraphs.flatMap { written($0, inList: isList) }
        }
        return PictureRecipeLines(lines: lines, title: title)
    }

    /// The slide's title: the large lines that open the first column, taken out of `rows`. Lines in
    /// capitals are set in title case and joined; a subtitle that is not in capitals follows a comma.
    static func takeTitle(from rows: inout [RecognizedTextLine], mainHeight: Double) -> String? {
        guard mainHeight > 0 else { return nil }
        let large = rows.prefix(maxTitleRows).prefix { $0.height >= PictureRecipeText.titleHeightRatio * mainHeight }
        guard !large.isEmpty else { return nil }
        let texts = large.map(\.text)
        rows.removeFirst(texts.count)
        let capitals = texts.prefix { isCapitals($0) }
        let name = capitals.map(\.capitalized).joined(separator: " ")
        let subtitle = texts.dropFirst(capitals.count).joined(separator: " ")
        let joined = [name, subtitle].filter { !$0.isEmpty }.joined(separator: ", ")
        return String(joined.prefix(RecipeWebImporter.maxImportedNameCharacters))
    }

    /// Whether `rows` are a list of ingredients: at least two lines, and a fair share of them, open
    /// with an amount.
    static func isListColumn(_ rows: [RecognizedTextLine]) -> Bool {
        let amounts = rows.filter { opensWithAmount($0.text) }.count
        return amounts >= 2 && Double(amounts) >= listAmountShare * Double(rows.count)
    }

    /// Whether `text` opens with an amount and is not a numbered step.
    static func opensWithAmount(_ text: String) -> Bool {
        let item = PastedRecipeReader.strippedBullet(text)
        return RecipeWebImporter.startsWithAmount(item) && PastedRecipeReader.numberedStep(item) == nil
    }

    /// Whether `text` is set in capitals: it has a letter, and none in lower case.
    static func isCapitals(_ text: String) -> Bool {
        text.contains(where: \.isLetter) && !text.contains(where: \.isLowercase)
    }

    /// One or more physical lines of a column joined into one line of the recipe.
    struct Paragraph: Equatable {
        /// The joined text.
        var text: String
        /// The last physical line joined in: what the next line is measured against.
        var last: RecognizedTextLine
        /// Whether the paragraph is set in capitals: a heading over a list.
        let isCapitals: Bool
    }

    /// The usual distance from one ingredient to the next in `rows`, by their tops and by their
    /// bottoms: the (lower) medians over each line that opens with an amount and the line above it,
    /// which is certainly another ingredient's. With fewer than two such lines, over every line and
    /// the one above it.
    static func usualPitch(of rows: [RecognizedTextLine]) -> (top: Double, bottom: Double) {
        let pairs = Array(zip(rows, rows.dropFirst()))
        let certain = pairs.filter { opensWithAmount($0.1.text) }
        let measured = certain.count >= 2 ? certain : pairs
        let tops = measured.map { $0.1.minY - $0.0.minY }.sorted()
        let bottoms = measured.map { $0.1.maxY - $0.0.maxY }.sorted()
        guard !tops.isEmpty else { return (0, 0) }
        return (tops[(tops.count - 1) / 2], bottoms[(bottoms.count - 1) / 2])
    }

    /// A list column's rows with each wrapped line joined to the line it continues.
    ///
    /// A line that opens with an amount always starts an ingredient, and a line in capitals never
    /// joins one that is not (two lines in capitals are one heading). Otherwise a line continues the
    /// one above when it sits closer than the column's usual pitch by both its top and its bottom, or
    /// by one of them and either starts in lower case or follows an amount that names no food yet
    /// ("½ cup finely grated" / "Parmesan" joins; "Olive oil" / "Salt and black pepper" does not).
    static func listParagraphs(_ rows: [RecognizedTextLine]) -> [Paragraph] {
        let usual = usualPitch(of: rows)
        var paragraphs: [Paragraph] = []
        for row in rows {
            let capitals = isCapitals(row.text)
            if var current = paragraphs.last, !opensWithAmount(row.text), current.isCapitals == capitals,
               current.text.count + row.text.count < PictureRecipeText.maxJoinedCharacters {
                let tightTop = row.minY - current.last.minY <= tightPitchRatio * usual.top
                let tightBottom = row.maxY - current.last.maxY <= tightPitchRatio * usual.bottom
                let startsLowercase = row.text.first.map { $0.isLowercase || !$0.isLetter } ?? false
                let awaitsFood = opensWithAmount(current.text) && RecipePartLinker.contentWords(current.text).isEmpty
                if capitals || (tightTop && tightBottom) || ((tightTop || tightBottom) && (startsLowercase || awaitsFood)) {
                    current.text = RecipeWrappedLines.together(current.text, row.text)
                    current.last = row
                    paragraphs[paragraphs.count - 1] = current
                    continue
                }
            }
            paragraphs.append(Paragraph(text: row.text, last: row, isCapitals: capitals))
        }
        return paragraphs
    }

    /// A prose column's rows joined into paragraphs: a line continues the one above unless it sits a
    /// paragraph's pitch below, opens a numbered step or a bullet, or follows a line that stopped
    /// short of the column's width and starts a sentence of its own.
    static func proseParagraphs(_ rows: [RecognizedTextLine]) -> [Paragraph] {
        let pitches = zip(rows, rows.dropFirst()).map { $1.midY - $0.midY }.sorted()
        let usual = pitches.isEmpty ? 0 : pitches[pitches.count / 2]
        let left = rows.map(\.minX).min() ?? 0
        let width = max((rows.map(\.maxX).max() ?? 1) - left, 0)
        var paragraphs: [Paragraph] = []
        for row in rows {
            if var current = paragraphs.last, !startsListItem(row.text),
               current.text.count + row.text.count < PictureRecipeText.maxJoinedCharacters,
               row.midY - current.last.midY <= paragraphPitchRatio * usual {
                let isFull = current.last.maxX - left >= fullLineShare * width
                let runsOn = (row.text.first?.isLowercase ?? false) && !PictureRecipeText.endsSentence(current.text)
                if isFull || runsOn {
                    current.text = RecipeWrappedLines.together(current.text, row.text)
                    current.last = row
                    paragraphs[paragraphs.count - 1] = current
                    continue
                }
            }
            paragraphs.append(Paragraph(text: row.text, last: row, isCapitals: false))
        }
        return paragraphs
    }

    /// Whether `text` opens a numbered step or a bulleted line.
    static func startsListItem(_ text: String) -> Bool {
        guard let first = text.trimmingCharacters(in: .whitespaces).first else { return false }
        return "-•*▢□·–".contains(first) || PastedRecipeReader.numberedStep(text) != nil
    }

    // MARK: - Writing a paragraph as recipe lines

    /// `paragraph` as the lines the text readers take: a heading in capitals over a list as a part
    /// heading ("Rapini pesto:"), a bracketed "(makes about 2 cups)" without its brackets, a
    /// "1½ hr • serves 2-3" line as its pieces without the time.
    static func written(_ paragraph: Paragraph, inList: Bool) -> [String] {
        let text = paragraph.text.trimmingCharacters(in: .whitespaces)
        if inList, paragraph.isCapitals, !opensWithAmount(text),
           PastedRecipeReader.wordCount(text) <= RecipePartsReader.maxTitleWords {
            let lowered = text.lowercased()
            return [lowered.prefix(1).uppercased() + lowered.dropFirst() + ":"]
        }
        if let stated = unbracketed(text) { return [stated] }
        guard text.contains(where: { metaSeparators.contains($0) }) else { return [text] }
        let pieces = text.split(whereSeparator: { metaSeparators.contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return pieces.filter { LanguagePack.folded($0).range(of: durationPattern, options: .regularExpression) == nil }
    }

    /// A line that is wholly in brackets and states what a part makes or serves, without the brackets;
    /// nil for any other line ("(approximately 20% fat)" stays as it is).
    static func unbracketed(_ text: String) -> String? {
        guard text.hasPrefix("("), text.hasSuffix(")") else { return nil }
        let inner = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        let folded = LanguagePack.folded(inner)
        return bracketedOpeners.contains { folded.hasPrefix($0 + " ") } ? inner : nil
    }

    // MARK: - Old-style numerals

    /// A lone letter read in place of the numeral 1 at the start of an ingredient: before a space and
    /// a lower-case letter or a digit ("i tsp", "I medium"), or before a hyphen ("I-inch"). Only for a
    /// list: a sentence may open with "I". A FROZEN matching input.
    static let leadingOnePattern = #"^[iIl](?=[ -][a-z0-9½¼¾⅓⅔])"#
    /// A lone letter read in place of the numeral 1 inside a line, before a measure or a countable
    /// food ("Melt i tbsp butter", "Zest of i lemon", "into I-inch cubes"). FROZEN matching inputs.
    static let innerOnePatterns: [String] = [
        #"(?<= )[il](?= (?:tsp|tbsp|cups?|g|kg|ml|l|oz|lb|inch|large|small|medium|lemons?|limes?|eggs?|cloves?)\b)"#,
        #"(?<= )[iI](?=-inch)"#
    ]
    /// The letter o read in place of a number's zero ("1o", "6o"). A FROZEN matching input.
    static let letterZeroPattern = #"(?<![A-Za-z]\d)(?<=\d)o(?![A-Za-z])"#

    /// `row` with old-style numerals a recognizer read as letters put back. See the file header.
    static func withRepairedNumerals(_ row: RecognizedTextLine, inList: Bool) -> RecognizedTextLine {
        var copy = row
        copy.text = repairedNumerals(in: row.text, inList: inList)
        return copy
    }

    /// `text` with a lone "i", "I" or "l" where an amount belongs read as 1, and the letter o after a
    /// digit read as zero. A line of a list also has a lone letter at its start read as 1.
    static func repairedNumerals(in text: String, inList: Bool) -> String {
        var repaired = text.replacingOccurrences(of: letterZeroPattern, with: "0", options: .regularExpression)
        // R2: at most three patterns.
        for pattern in (inList ? [leadingOnePattern] : []) + innerOnePatterns {
            repaired = repaired.replacingOccurrences(of: pattern, with: "1", options: .regularExpression)
        }
        return repaired
    }
}
