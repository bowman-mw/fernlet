// RecipeSpokenWordsRow.swift
// Fernlet
//
// The recipe review's "What was said" row (owner pick 2A, 2026-12-02). When a shared video's steps
// were written from its spoken words, the steps leave out the chat and may be reworded by the quiet
// helper, so the review keeps what was actually said one tap away: the method's stretch of the
// speech, sentence by sentence. It is the review's only: nothing here is saved with the recipe, and
// the row is gone once the review closes (the video's link stays in the recipe's notes).

import FernletLook
import SwiftUI
import FernletUI

/// A collapsed row under the review's steps that opens the sentences spoken in the video.
struct RecipeSpokenWordsRow: View {
    /// What was said, one sentence each, in the order spoken.
    let sentences: [String]
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text("What was said")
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
            .accessibilityIdentifier("recipeEditor.spokenWords")
            if isExpanded {
                // R2: the sentences are capped where they are read (`RecipePostCaption.maxSpokenSteps`).
                ForEach(Array(sentences.enumerated()), id: \.offset) { _, sentence in
                    Text(verbatim: sentence)
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(WorldPalette.bark)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
