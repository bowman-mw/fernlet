import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

/// The line above the recipe editor's save buttons that says what is still missing while they are off
/// (owner 2026-12-02: the buttons only faded, and nothing said why). Drawn on the save bar's own paper.
struct RecipeSaveBlockNote: View {
    /// What keeps the draft from saving.
    let block: RecipeSaveBlock

    /// The line for `block`.
    static func line(for block: RecipeSaveBlock) -> LocalizedStringKey {
        switch block {
        case .missingName: "Add a name to save."
        case .missingIngredient: "Add an ingredient to save."
        case .row(let name): "Check \u{201C}\(name)\u{201D} to save."
        }
    }

    var body: some View {
        Text(Self.line(for: block))
            .font(FernletFramedFont.note)
            .foregroundStyle(WorldPalette.dim)
            .fernletWrappingText()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .background(WorldPalette.paper)
            .accessibilityIdentifier("recipeEditor.saveBlock")
    }
}
