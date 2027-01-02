// LiftTempo.swift
// FernletDomainModel
//
// How fast each part of a rep goes, as an imported plan writes it (owner, 2026-12-21 and 12-22, roadmap N15):
// "3-1-1-0" is three seconds lowering, one held at the stretched end, one lifting and none at the top.
//
// A tempo has no field of its own. It lives in the plan's line, written "tempo 3-1-1-0", so it travels wherever the
// line does and an older build shows it as the plan's words. The import writes that form (`LiftTempoReader.swift`);
// every screen reads it back here, and nothing in the app types one in.
//
// The value itself, `LiftTempo`, is declared in `FernletDomainCore` (re-exported by this module); reading one out of a
// plan's line needs the plan's other cues, so it stays here.

import Foundation

// MARK: - In a plan's line

nonisolated extension LiftTempo {
    /// "tempo 3-1-1-0", "Tempo: 3/1/1/0", "tempo 31X0", "31X0 tempo". The word is there, so nothing else is taken for one.
    private static var labelled: [Regex<(Substring, Substring, Substring, Substring, Substring)>] {
        [
            /\btempo\b\s*(?:of\b|is\b|[:=])?\s*(\d{1,2}|x)\s*[-–—\/:.]\s*(\d{1,2})\s*[-–—\/:.]\s*(\d{1,2}|x)\s*[-–—\/:.]\s*(\d{1,2})(?![\w\-–—\/:]|\.\d)/.ignoresCase(),
            /\btempo\b\s*(?:of\b|is\b|[:=])?\s*([\dx])(\d)([\dx])(\d)(?![\w\-–—\/:]|\.\d)/.ignoresCase(),
            /\b(\d{1,2}|x)[-–—\/](\d{1,2})[-–—\/](\d{1,2}|x)[-–—\/](\d{1,2})\s+tempo\b/.ignoresCase(),
            /\b([\dx])(\d)([\dx])(\d)\s+tempo\b/.ignoresCase(),
        ]
    }

    /// The one labelled tempo in `text`, and where it is. Nil for none, and for two that would have to be chosen between.
    static func labelled(in text: String) -> (range: Range<String.Index>, tempo: LiftTempo)? {
        guard text.range(of: "tempo", options: .caseInsensitive) != nil else { return nil }
        let found = labelled.flatMap { form in
            text.matches(of: form).compactMap { match -> (Range<String.Index>, LiftTempo)? in
                // The last four numbers of a longer run ("5-3-1-1-0 tempo") are no tempo.
                guard text[..<match.range.lowerBound].last.map({ !"-–—/:.".contains($0) }) ?? true else { return nil }
                return LiftTempo(parts: [match.output.1, match.output.2, match.output.3, match.output.4]).map { (match.range, $0) }
            }
        }
        return found.count == 1 ? found.first.map { (range: $0.0, tempo: $0.1) } : nil
    }

    /// A plan's line cut into what it says without its tempo, and the tempo. Nil when it has none that can be read, or
    /// a second one beside it ("tempo 3110, 4010"): the line then stays in the plan's own words.
    public static func split(_ line: String) -> (line: String, tempo: LiftTempo)? {
        guard let found = labelled(in: line) else { return nil }
        let rest = removing(found.range, from: line)
        let holdsAnother = rest.split { "(),;".contains($0) }.contains {
            LiftTempoReader.numbers(alone: $0.trimmingCharacters(in: .whitespaces)) != nil
        }
        return holdsAnother ? nil : (rest, found.tempo)
    }

    /// `line` with the tempo `text` ("3-1-1-0") written after what it says: "… (tempo 3-1-1-0)". A superset cue at the
    /// line's end, and a drop-set cue before it, stay last: a superset is read only from the very end of a line
    /// (``WorkoutSupersets/label(inLine:)``).
    public static func line(_ line: String, withTempo text: String) -> String {
        var body = line
        var cues = ""
        if WorkoutSupersets.label(inLine: body) != nil {
            let without = WorkoutSupersets.removingCue(body)
            cues = String(body.dropFirst(without.count))
            body = without
        }
        let withoutDrop = WorkoutDropSet.removingCue(body)
        if withoutDrop != body, body.hasPrefix(withoutDrop) {
            cues = String(body.dropFirst(withoutDrop.count)) + cues
            body = withoutDrop
        }
        return "\(body.trimmingCharacters(in: .whitespaces)) (tempo \(text))\(cues)"
    }

    /// `text` without `range`, and without the comma or the empty brackets that leaves behind.
    static func removing(_ range: Range<String.Index>, from text: String) -> String {
        let before = text[..<range.lowerBound].replacing(/[\s,;]+$/, with: "")
        let after = text[range.upperBound...].replacing(/^[\s,;]+/, with: "")
        let opens = before.isEmpty || before.hasSuffix("("), closes = after.isEmpty || after.hasPrefix(")")
        let joined = opens || closes ? before + after : "\(before), \(after)"
        return joined.replacing(/\s*\(\s*\)/, with: "").trimmingCharacters(in: .whitespaces)
    }
}
