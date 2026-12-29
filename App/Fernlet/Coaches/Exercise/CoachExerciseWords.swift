import FernletDomainModel
import Foundation

/// A coach's own words on how to do an exercise, cut into the parts of the exercise page.
///
/// The Coach app writes them as one text: a line for each step, then "Common mistake: …" and "Easier version: …" in the
/// coach's language, which can be another one than the app's. So those two lines are told by the words they start with, in
/// every language the Coach app writes, and any other line is a step.
nonisolated struct CoachExerciseWords: Equatable, Sendable {
    private(set) var steps: [String] = []
    /// What goes wrong most often; nil when the coach wrote nothing about it.
    private(set) var mistake: String?
    /// How to do it easier; nil when the coach wrote nothing about it.
    private(set) var easier: String?

    /// What a line about the common mistake starts with, before its colon, without accents and capitals.
    private static let mistakeHeadings: Set<String> = ["common mistake", "error comun", "error frecuente"]
    /// What a line about the easier version starts with, before its colon, without accents and capitals.
    private static let easierHeadings: Set<String> = ["easier version", "version mas facil", "version facil"]

    /// Reads `text`; nil when there is nothing in it.
    init?(_ text: String) {
        for line in text.components(separatedBy: .newlines) {
            let words = line.trimmingCharacters(in: .whitespaces)
            guard !words.isEmpty else { continue }
            if let said = Self.said(in: words, under: Self.mistakeHeadings) {
                mistake = Self.joined(mistake, said)
            } else if let said = Self.said(in: words, under: Self.easierHeadings) {
                easier = Self.joined(easier, said)
            } else {
                steps.append(words)
            }
        }
        guard !steps.isEmpty || mistake != nil || easier != nil else { return nil }
    }

    /// What `line` says after one of `headings` and a colon; nil when it starts with anything else, or says nothing.
    private static func said(in line: String, under headings: Set<String>) -> String? {
        guard let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }) else { return nil }
        let heading = line[..<colon].trimmingCharacters(in: .whitespaces)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let said = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return headings.contains(heading) && !said.isEmpty ? said : nil
    }

    private static func joined(_ before: String?, _ said: String) -> String {
        before.map { "\($0)\n\(said)" } ?? said
    }
}
