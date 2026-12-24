// RecipeOriginalWordsRow.swift
// Fernlet
//
// The recipe review's "Original words" row (owner picks 4 and 6, 2026-12-02): a recipe that was
// translated keeps what was written one tap away, and "Keep the original" puts the name and steps back
// into those words while the ingredients keep the foods they matched. It is the review's only: the words
// are not saved with the recipe, and the link it came from stays in the notes.

import AIProviders
import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// A language's name in the app's own language ("Italian"), for the review's sentences.
enum RecipeLanguageName {
    /// The name of the language `code` ("it", "zh-Hans"); the code itself when the system has none.
    static func name(of code: String, locale: Locale = .current) -> String {
        locale.localizedString(forIdentifier: code) ?? locale.localizedString(forLanguageCode: code) ?? code
    }
}

/// A collapsed row that opens a translated recipe as it was written. See the file header.
struct RecipeOriginalWordsRow: View {
    /// The recipe as written, line by line.
    let lines: [String]
    /// Whether the name and steps are in the original words now.
    let keepsOriginal: Bool
    /// Puts the name and steps into the original words, or back into the translation.
    let onToggle: () -> Void
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text("Original words")
                        .font(FernletFramedFont.rowDetailBold)
                        .foregroundStyle(WorldPalette.mossInk)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    WorldSpriteView(sprite: isExpanded ? WorldSprites.chevU : WorldSprites.chevD, scale: 2)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isExpanded ? .isSelected : [])
            .accessibilityIdentifier("recipeEditor.originalWords")
            if isExpanded {
                // R2: the lines are capped where they are read (`ForeignRecipeText.maxLines`).
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line)
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(WorldPalette.bark)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Button(action: onToggle) {
                Group {
                    if keepsOriginal { Text("Use the translation") } else { Text("Keep the original") }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary))
            .accessibilityIdentifier("recipeEditor.keepOriginal")
        }
    }
}

extension TranslatedRecipeText {
    /// `text`, a name or step as shown, in its original words; itself when no line was shown that way.
    func inOriginalWords(_ text: String) -> String { line(forDisplay: text).map { Self.unnumbered($0.original) } ?? text }

    /// `text`, in original words, as it is shown translated; itself when no line was written that way.
    func inTranslation(_ text: String) -> String {
        lines.first { Self.unnumbered($0.original) == text }.map { Self.unnumbered($0.display) } ?? text
    }
}
