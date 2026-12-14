// PictureRecipeText.swift
// AIProviders
//
// A recipe in several pictures (owner picks 2026-11-30, build spec lane 2): the text Vision reads in
// ONE picture arrives as positioned lines, and a screenshot of a recipe slide is more than its recipe.
// This file turns those positioned lines into the picture's recipe lines, in code, with no model:
//
// 1. Screenshot clutter is dropped: text much smaller than the picture's main text, the status bar's
//    clock, a "3/9" slide counter, like / comment / follow furniture, a bare @handle.
// 2. The rest is put in reading order, top to bottom, fragments on one row joined left to right.
// 3. A line the slide wrapped is joined to the line above it, so "600g skinless, boneless trout
//    suitable" / "for eating raw" is one ingredient line and a step is one sentence, not three.
//
// Nothing here imports Vision: the app's recognizer hands over ``RecognizedTextLine`` values, and
// every rule is a pure function a test feeds with made-up boxes.

import Foundation
import FernletDomainModel

/// One line of text recognized in a picture, with where it sits. The box is normalized to the picture
/// (0…1 on both axes) with its origin at the TOP-left, so `minY` grows downward. (Vision's own boxes
/// have a bottom-left origin; the app's recognizer flips them.)
public nonisolated struct RecognizedTextLine: Equatable, Sendable {
    /// The line's text as recognized.
    public var text: String
    /// The box's left edge.
    public var minX: Double
    /// The box's top edge.
    public var minY: Double
    /// The box's width.
    public var width: Double
    /// The box's height: the text's size, which is how a title and screenshot clutter are told apart.
    public var height: Double

    public init(text: String, minX: Double, minY: Double, width: Double, height: Double) {
        self.text = text
        self.minX = minX
        self.minY = minY
        self.width = width
        self.height = height
    }

    /// The box's right edge.
    var maxX: Double { minX + width }
    /// The box's bottom edge.
    var maxY: Double { minY + height }
    /// The box's vertical middle.
    var midY: Double { minY + height / 2 }
    /// Whether the box is a real one: finite numbers and some size.
    var hasUsableBox: Bool {
        minX.isFinite && minY.isFinite && width.isFinite && height.isFinite && width > 0 && height > 0
    }
}

/// What one picture reads as: its recipe lines in reading order, and its title when the picture shows
/// one by size.
public nonisolated struct PictureRecipeLines: Equatable, Sendable {
    /// The picture's lines in reading order, clutter dropped and wrapped lines joined. When ``title``
    /// is set it is also the first line here, so ``text`` reads as a whole recipe.
    public var lines: [String]
    /// The picture's title when its first line is clearly larger than the rest of its text; nil when
    /// the text is all one size (the parts reader then takes the first short line with no amount).
    public var title: String?

    public init(lines: [String], title: String? = nil) {
        self.lines = lines
        self.title = title
    }

    /// The lines as one text, a line break between each: what ``PastedRecipeReader`` reads.
    public var text: String { lines.joined(separator: "\n") }
    /// Whether the picture holds no text at all once clutter is dropped.
    public var isEmpty: Bool { lines.isEmpty }
}

/// Turns the positioned lines read from one picture into its recipe lines. See the file header.
public nonisolated enum PictureRecipeText {
    /// Most recognized lines read from one picture (R2/R3: the recognizer's output is picture-driven).
    public static let maxRecognizedLines = 400
    /// Longest joined line, in characters: a step's cap, so a runaway join stops.
    static let maxJoinedCharacters = RecipeWebImporter.maxImportedStepTextCharacters

    /// A line under this share of the picture's main text height is screenshot clutter.
    static let clutterHeightRatio = 0.6
    /// A line at or over this multiple of the main text height is a title.
    static let titleHeightRatio = 1.4
    /// Lines whose middles are within this share of a line height sit on one row.
    static let sameRowRatio = 0.5
    /// The widest gap, in line heights, between a line and the one it continues.
    static let maxLineGapRatio = 0.9
    /// How close to the text block's right edge counts as reaching it, as a share of the block's width.
    static let rightEdgeTolerance = 0.04
    /// How far the block's right edge may sit from a mirror of its left margin and still be trusted
    /// when only one line reaches it.
    static let marginSymmetryTolerance = 0.08
    /// A status-bar or page-chrome band at the picture's top and bottom, as a share of its height.
    static let edgeBand = 0.12
    /// A slide counter sits right of this share of the picture's width.
    static let counterMinX = 0.6
    /// Most words in a first line that is a title rather than a sentence.
    static let titleMaxWords = 8
    /// Most large lines a picture may hold for them to be its title. More than that and the whole
    /// slide is simply set larger than some small text beside it (a caption under it).
    static let maxTitleRows = 2
    /// Fewest words in a paragraph before the "no full stop, then lower case" rule may join to it:
    /// shorter text is a list item, and two list items must never merge.
    static let proseMinWords = 5

    /// The picture's recipe lines and its title, from the lines recognized in it.
    public static func read(_ recognized: [RecognizedTextLine]) -> PictureRecipeLines {
        let usable = recognized.prefix(maxRecognizedLines).compactMap(cleaned)
        guard !usable.isEmpty else { return PictureRecipeLines(lines: []) }
        let mainHeight = mainTextHeight(of: usable)
        let kept = usable.filter { !isClutter($0, mainHeight: mainHeight) }
        // A slide set in columns is read column by column (`PictureRecipeColumns`), never across.
        let shortEnds = PictureRecipeColumns.shortEnds(
            among: usable.filter { isClutter($0, mainHeight: mainHeight) }, under: kept, mainHeight: mainHeight)
        if let columns = PictureRecipeColumns.split(kept + shortEnds, mainHeight: mainHeight) {
            return PictureRecipeColumns.read(columns, mainHeight: mainHeight)
        }
        let rows = rowsInReadingOrder(kept)
        guard !rows.isEmpty else { return PictureRecipeLines(lines: []) }
        let edge = TextBlockEdge(rows: rows, mainHeight: mainHeight)
        let paragraphs = joined(rows, edge: edge, mainHeight: mainHeight)
        // A title is larger than what follows it: when the next line is as large, size says nothing.
        let nextIsLarge = paragraphs.dropFirst().first?.isLargeTitle ?? false
        let title = paragraphs.first.flatMap { $0.isLargeTitle && !nextIsLarge ? $0.text : nil }
        return PictureRecipeLines(lines: paragraphs.map(\.text), title: title)
    }

    /// The picture's recipe lines alone.
    public static func lines(from recognized: [RecognizedTextLine]) -> [String] {
        read(recognized).lines
    }

    /// `line` with its text trimmed; nil when it has no text or no usable box.
    static func cleaned(_ line: RecognizedTextLine) -> RecognizedTextLine? {
        let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, line.hasUsableBox else { return nil }
        var copy = line
        copy.text = text
        return copy
    }

    // MARK: - Text size

    /// The height most of the picture's text is set at: the median line height, each line weighted by
    /// its characters, so a long body outweighs a big title and a row of small chrome.
    static func mainTextHeight(of lines: [RecognizedTextLine]) -> Double {
        let sorted = lines.sorted { $0.height < $1.height }
        let total = sorted.reduce(0) { $0 + $1.text.count }
        guard total > 0, let last = sorted.last else { return 0 }
        var seen = 0
        for line in sorted {
            seen += line.text.count
            if seen * 2 >= total { return line.height }
        }
        return last.height
    }

    // MARK: - Clutter

    /// Screen furniture a recipe never says, compared folded and without trailing dots. FROZEN matching
    /// inputs (the words a screenshot arrives with), not display copy.
    static let furniture: Set<String> = [
        "like", "likes", "comment", "comments", "share", "save", "saved", "send", "reply", "follow",
        "following", "more", "see more", "see translation", "view all comments", "add a comment",
        "view replies", "sponsored", "original audio", "for you", "reels", "message",
        "me gusta", "comentar", "comentarios", "compartir", "guardar", "enviar", "seguir", "siguiendo",
        "ver traduccion", "ver mas", "responder"
    ]

    /// Patterns for furniture that carries a number or a name. FROZEN matching inputs.
    static let furniturePatterns: [String] = [
        #"^\d{1,2}:\d{2}(\s?[ap]\.?m\.?)?$"#,                                   // the clock
        #"^@[a-z0-9._]{2,30}$"#,                                                 // a bare handle
        #"^[\d.,]+\s?[km]?\s(likes?|comments?|views?|shares?|followers|me gusta|comentarios)$"#,
        #"^view all [\d.,]+ comments$"#,
        #"^liked by .{1,80}$"#,
        #"^.{1,40}\s[•·|-]\s(follow|following|seguir|siguiendo)$"#
    ]

    /// Whether `line` is screenshot clutter: much smaller than the main text, or furniture by its words.
    static func isClutter(_ line: RecognizedTextLine, mainHeight: Double) -> Bool {
        if mainHeight > 0, line.height < clutterHeightRatio * mainHeight { return true }
        let folded = LanguagePack.folded(line.text).trimmingCharacters(in: CharacterSet(charactersIn: ".… "))
        guard !folded.isEmpty else { return true }
        if furniture.contains(folded) { return true }
        if furniturePatterns.contains(where: { folded.range(of: $0, options: .regularExpression) != nil }) {
            return true
        }
        let inEdgeBand = line.minY < edgeBand || line.maxY > 1 - edgeBand
        if inEdgeBand, folded.range(of: #"^\d{1,3}\s?%$"#, options: .regularExpression) != nil { return true }
        return isSlideCounter(folded, line: line, mainHeight: mainHeight, inEdgeBand: inEdgeBand)
    }

    /// Whether `folded` is a carousel's "3/9" counter and not an amount: a small pair of numbers, the
    /// first no larger than the second, at the picture's edge, on its right, or in smaller text.
    static func isSlideCounter(
        _ folded: String, line: RecognizedTextLine, mainHeight: Double, inEdgeBand: Bool
    ) -> Bool {
        guard folded.range(of: #"^\d{1,2}\s?/\s?\d{1,2}$"#, options: .regularExpression) != nil else { return false }
        let numbers = folded.split(separator: "/").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard numbers.count == 2, numbers[0] >= 1, numbers[0] <= numbers[1] else { return false }
        return inEdgeBand || line.minX > counterMinX || line.height < 0.85 * mainHeight
    }

    // MARK: - Reading order

    /// `lines` top to bottom, fragments that share a row joined left to right into one line whose box
    /// covers them all.
    static func rowsInReadingOrder(_ lines: [RecognizedTextLine]) -> [RecognizedTextLine] {
        let sorted = lines.sorted { $0.midY < $1.midY }
        var rows: [[RecognizedTextLine]] = []
        for line in sorted {
            if let anchor = rows.last?.first,
               abs(line.midY - anchor.midY) < sameRowRatio * min(line.height, anchor.height) {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.compactMap(mergedRow)
    }

    /// One row's fragments as a single line, left to right.
    static func mergedRow(_ fragments: [RecognizedTextLine]) -> RecognizedTextLine? {
        let ordered = fragments.sorted { $0.minX < $1.minX }
        guard let first = ordered.first else { return nil }
        guard ordered.count > 1 else { return first }
        let minX = first.minX
        let minY = ordered.map(\.minY).min() ?? first.minY
        let maxX = ordered.map(\.maxX).max() ?? first.maxX
        let maxY = ordered.map(\.maxY).max() ?? first.maxY
        return RecognizedTextLine(
            text: ordered.map(\.text).joined(separator: " "),
            minX: minX, minY: minY, width: maxX - minX, height: maxY - minY)
    }

    // MARK: - Joining wrapped lines

    /// Where the picture's body text ends on the right, and whether that edge can be believed.
    struct TextBlockEdge: Equatable {
        /// The body text's left margin.
        let left: Double
        /// The body text's right edge: the furthest any body line runs.
        let right: Double
        /// Whether lines really wrap at ``right``: two or more lines reach it, or it mirrors the left
        /// margin. A short list whose longest line merely happens to be longest wraps nowhere.
        let isTrusted: Bool

        init(rows: [RecognizedTextLine], mainHeight: Double) {
            let body = rows.filter { $0.height < PictureRecipeText.titleHeightRatio * mainHeight }
            let measured = body.isEmpty ? rows : body
            let left = measured.map(\.minX).min() ?? 0
            let right = measured.map(\.maxX).max() ?? 1
            let tolerance = PictureRecipeText.rightEdgeTolerance * max(right - left, 0)
            let reaching = measured.filter { $0.maxX >= right - tolerance }.count
            self.left = left
            self.right = right
            isTrusted = reaching >= 2 || right >= 1 - left - PictureRecipeText.marginSymmetryTolerance
        }

        /// Whether `next`'s first word would not have fit on the end of `line`: the mark of a wrap.
        func wrapped(_ line: RecognizedTextLine, before next: String) -> Bool {
            guard isTrusted, !line.text.isEmpty else { return false }
            let characterWidth = line.width / Double(line.text.count)
            let firstWord = next.split(separator: " ").first.map(String.init) ?? next
            let needed = characterWidth * Double(firstWord.count + 1)
            return line.maxX + needed > right
        }
    }

    /// A run of joined lines: one ingredient, one sentence or paragraph of a step, or a title.
    struct Paragraph: Equatable {
        /// The joined text.
        var text: String
        /// The last physical line joined in: what the next line is measured against.
        var last: RecognizedTextLine
        /// Whether the paragraph opens with an amount: an ingredient line.
        let opensWithAmount: Bool
        /// Whether the paragraph is set clearly larger than the body text.
        let isLargeTitle: Bool
        /// Whether the paragraph is the picture's first line and reads as a short title.
        let isLeadingTitle: Bool
        /// Whether the paragraph is a large title that may run on to a second large line however short
        /// it is: only when the picture's large lines are few enough to be a title and nothing else.
        let runsOnAsTitle: Bool
    }

    /// `rows` with every wrapped line joined to the line it continues.
    static func joined(_ rows: [RecognizedTextLine], edge: TextBlockEdge, mainHeight: Double) -> [Paragraph] {
        var paragraphs: [Paragraph] = []
        let largeRows = rows.filter { mainHeight > 0 && $0.height >= titleHeightRatio * mainHeight }.count
        for row in rows {
            let isLarge = mainHeight > 0 && row.height >= titleHeightRatio * mainHeight
            if var current = paragraphs.last,
               continues(current, with: row, isLarge: isLarge, edge: edge) {
                current.text = RecipeWrappedLines.together(current.text, row.text)
                current.last = row
                paragraphs[paragraphs.count - 1] = current
                continue
            }
            let item = PastedRecipeReader.strippedBullet(row.text)
            let opensWithAmount = RecipeWebImporter.startsWithAmount(item)
                && PastedRecipeReader.numberedStep(item) == nil
            let leading = paragraphs.isEmpty && !opensWithAmount && looksLikeShortTitle(row.text)
                && !edge.wrapped(row, before: "")
            paragraphs.append(Paragraph(
                text: row.text, last: row, opensWithAmount: opensWithAmount,
                isLargeTitle: isLarge, isLeadingTitle: leading,
                runsOnAsTitle: isLarge && leading && largeRows <= maxTitleRows))
        }
        return paragraphs
    }

    /// Whether `row` continues `paragraph` rather than starting a line of its own.
    ///
    /// It never does when it opens with an amount, a bullet or a step number, when either side is a
    /// heading, when it sits a paragraph's gap below, or when one is a title and the other is not (a
    /// title never joins an ingredient). Otherwise it does when the line above wrapped at the text
    /// block's right edge (an ingredient line also needs the continuation to start in lower case, or
    /// a new item would be swallowed), or when the line above is prose with no full stop and this
    /// line starts in lower case.
    static func continues(
        _ paragraph: Paragraph, with row: RecognizedTextLine, isLarge: Bool, edge: TextBlockEdge
    ) -> Bool {
        let isWrapped = edge.wrapped(paragraph.last, before: row.text)
        // An amount opens a line of its own, unless the line above is full and has not ended ("roast for" / "20 minutes").
        let goesOn = isWrapped && RecipeWrappedLines.joined(
            paragraph.text, row.text, isFull: (loose: true, strict: true), isMethod: false) != nil
        guard goesOn || !startsNewItem(row.text), !row.text.hasSuffix(":"), !paragraph.text.hasSuffix(":"),
              paragraph.text.count + row.text.count < maxJoinedCharacters else { return false }
        guard paragraph.isLargeTitle == isLarge else { return false }
        if paragraph.isLeadingTitle && !paragraph.isLargeTitle { return false }
        let lineHeight = max(paragraph.last.height, row.height)
        let gap = row.minY - paragraph.last.maxY
        guard gap <= maxLineGapRatio * lineHeight, row.minY > paragraph.last.minY else { return false }

        let startsLowercase = row.text.first.map { $0.isLowercase || !$0.isLetter } ?? false
        if isWrapped {
            return goesOn || (paragraph.opensWithAmount ? startsLowercase : true)
        }
        guard !paragraph.opensWithAmount, startsLowercase, !endsSentence(paragraph.text) else { return false }
        // A large title at the top of the picture runs on however short it is; anything else must be
        // long enough to be prose, or two list items would merge.
        return paragraph.runsOnAsTitle || paragraph.text.split(separator: " ").count >= proseMinWords
    }

    /// Whether `text` opens a line of its own whatever came before: an amount, a bullet, a step number.
    static func startsNewItem(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first else { return false }
        if "-•*▢□·–".contains(first) { return true }
        return RecipeWebImporter.startsWithAmount(trimmed)
    }

    /// Whether `text` ends a sentence.
    static func endsSentence(_ text: String) -> Bool {
        guard let last = text.trimmingCharacters(in: .whitespaces).last else { return false }
        return ".!?".contains(last)
    }

    /// Whether `text` reads as a short title: a few words and no sentence end.
    static func looksLikeShortTitle(_ text: String) -> Bool {
        text.split(separator: " ").count <= titleMaxWords && !endsSentence(text)
    }
}
