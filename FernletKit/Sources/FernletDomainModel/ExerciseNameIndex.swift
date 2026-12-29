// ExerciseNameIndex.swift
// FernletDomainModel — the other exact spellings of a bundled exercise: the English name a screen draws
// today and the ones it drew before (exercise names, option A, 2026-12-22).
//
// A bundled exercise's stored name is its key for good. Its drawn name can change with a pack, so a name
// Fernlet drew comes back typed, pasted or read from a file, and has to find the same exercise.

import Foundation

/// The drawn English names, today's and former ones, that mean a bundled exercise, each pointing at the
/// exercise's stored name.
///
/// Built once from the workout pack. It holds only spellings that differ from the stored name, so it is
/// nearly empty while a screen draws what is stored. A spelling that is any exercise's stored name, or that
/// two exercises claim, is left out: a stored name always means itself. Spellings compare folded
/// (``WorkoutExerciseCatalog/foldedName(_:)``). Search aliases are not here: they only help a search.
public nonisolated struct ExerciseNameIndex: Sendable, Equatable {
    /// Every stored name of the pack, spelled exactly.
    private let storedNames: Set<String>
    /// Folded spelling → stored name.
    private let storedBySpelling: [String: String]
    /// Stored name → its other spellings, folded and sorted.
    private let spellingsByStored: [String: [String]]

    /// The most word ends of a line ``leadingName(in:)`` tries; no exercise name is as long.
    static let maximumLeadingWords = 16

    /// - Parameters:
    ///   - storedNames: every bundled exercise's stored name.
    ///   - drawnNames: stored name → the English name drawn today.
    ///   - formerNames: stored name → the English names drawn before.
    public init(storedNames: [String], drawnNames: [String: String], formerNames: [String: [String]]) {
        let stored = Set(storedNames.map(WorkoutExerciseCatalog.foldedName))
        var claims: [String: Set<String>] = [:]
        for name in storedNames {
            let spellings = [drawnNames[name]].compactMap { $0 } + (formerNames[name] ?? [])
            for spelling in spellings.map(WorkoutExerciseCatalog.foldedName)
            where !spelling.isEmpty && !stored.contains(spelling) {
                claims[spelling, default: []].insert(name)
            }
        }
        var index: [String: String] = [:]
        for (spelling, names) in claims where names.count == 1 { index[spelling] = names.first }
        self.storedNames = Set(storedNames)
        storedBySpelling = index
        spellingsByStored = Dictionary(grouping: index.keys.sorted()) { index[$0] ?? "" }
    }

    /// The index of `pack`; empty when there is none (an extension, a bare test bundle).
    public init(pack: WorkoutPackContents?) {
        var drawn: [String: String] = [:]
        for entry in pack?.howTo ?? [] { drawn[entry.name] = pack?.english["exercise.\(entry.keyStem).name"] }
        self.init(storedNames: pack?.names ?? [], drawnNames: drawn, formerNames: pack?.formerNames ?? [:])
    }

    /// The stored name `folded` is a drawn or former spelling of, or nil. A stored name is not a spelling.
    public func storedName(forFolded folded: String) -> String? { storedBySpelling[folded] }

    /// The drawn and former spellings of the exercise stored as `name`, folded; empty when a screen has only
    /// ever drawn the stored name.
    public func spellings(of name: String) -> [String] { spellingsByStored[name] ?? [] }

    /// The bundled exercise a written line starts with ("Bench press - 3 x 8"), its stored name and the text
    /// that names it, or nil.
    ///
    /// The longest match wins, spelled exactly as stored or as a drawn or former name in any case. What follows
    /// has to be numbers, a separator or a bracket, so a sentence ("Dip into the pool") and a longer name
    /// ("Goblet squat with pause") are not read as the exercise.
    public func leadingName(in line: String) -> (stored: String, text: Substring)? {
        for end in Self.wordEnds(of: line).reversed() where Self.endsAName(line[end...]) {
            let text = line[..<end]
            let written = String(text)
            if storedNames.contains(written) { return (written, text) }
            if let stored = storedBySpelling[WorkoutExerciseCatalog.foldedName(written)] { return (stored, text) }
        }
        return nil
    }

    /// Where each of the line's first words ends, at most ``maximumLeadingWords`` of them.
    private static func wordEnds(of line: String) -> [String.Index] {
        var ends: [String.Index] = []
        for index in line.indices where index > line.startIndex && (line[index].isWhitespace || line[index] == ":") {
            guard ends.count < maximumLeadingWords else { return ends }
            if !line[line.index(before: index)].isWhitespace { ends.append(index) }
        }
        if ends.count < maximumLeadingWords, let last = line.last, !last.isWhitespace { ends.append(line.endIndex) }
        return ends
    }

    /// Whether `rest`, the text after a name, is what a plan or log line puts there: nothing, or a separator, a
    /// number or a bracket, never another word.
    private static func endsAName(_ rest: Substring) -> Bool {
        guard rest.first != ":" else { return true }
        guard let next = rest.first(where: { !$0.isWhitespace }) else { return true }
        return !next.isLetter
    }
}
