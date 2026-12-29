import FernletDomainModel
import FernletUI
import SwiftUI

/// The app's own recipe page over the shell, for a recipe a link brought. Just saved, it has the saved line
/// with its Undo on top.
struct CoachLinkRecipePage: View {
    let store: FernletStore
    let recipeID: UUID
    /// What was just saved; nil for a recipe opened again.
    let saved: CoachLinkSavedRecipe?
    let onMealsLogged: MealLogReporter
    let onClose: () -> Void
    @State private var path: [UUID] = []
    @State private var editing: RecipeDefinition?
    @State private var sharing: ProximityRecipeShareDraft?

    var body: some View {
        WorldPanelFrame(panel: .food, title: String(localized: "Recipe"), onClose: onClose) {
            NavigationStack(path: $path) {
                page(recipeID, savedLine: saved.map(banner))
                    // The first page here, with nothing to go back to: the plate names it and shows no Back.
                    .environment(\.fernletPlateNavigation, nil)
                    .environment(\.fernletPageTitleOnPlate, true)
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: UUID.self) { page($0, savedLine: nil) }
            }
        }
        .sheet(item: $editing) { RecipeSheet(store: store, recipe: $0).recipeSheetFrame(anchor: "sheet.recipeEditor") }
        .sheet(item: $sharing) {
            ProximityRecipeShareSheet(draft: $0, manager: store.recipeShareManager, store: store).fernletSheet()
        }
        .accessibilityIdentifier("coachLink.recipePage")
    }

    /// The recipe as the book has it now, so an edit shows at once.
    @ViewBuilder private func page(_ id: UUID, savedLine: CoachLinkSavedBanner?) -> some View {
        if let recipe = store.recipeOnScreen(id, isSaved: false) {
            let isSaved = store.isSavedKind(recipe)
            RecipeDetailView(
                store: store, recipe: recipe,
                onEdit: { editing = recipe },
                onSaveFork: { fork in
                    if isSaved { store.addForkedSavedRecipe(fork) } else { store.addForkedRecipe(fork) }
                },
                onLog: { current, mealType, amount in log(current, mealType, store.todayKey, amount, isSaved: isSaved) },
                onShare: { sharing = store.recipeShareDraft(for: $0) },
                onCookLog: { current, mealType, day, amount in
                    isSaved ? store.logSavedRecipe(current, mealType: mealType, date: day, amount: amount)
                        : store.logRecipe(current, mealType: mealType, date: day, amount: amount)
                },
                onMealsLogged: onMealsLogged,
                onOpenLinked: { path.append($0) },
                savedLine: savedLine
            )
        }
    }

    /// Logs a serving and closes the page: the strip that says so, with its Undo, is behind it.
    private func log(_ recipe: RecipeDefinition, _ mealType: MealType, _ day: String, _ amount: LoggedAmount, isSaved: Bool) {
        let meal = isSaved ? store.logSavedRecipe(recipe, mealType: mealType, date: day, amount: amount)
            : store.logRecipe(recipe, mealType: mealType, date: day, amount: amount)
        guard let meal else { return }
        onClose()
        onMealsLogged([meal])
    }

    private func banner(_ saved: CoachLinkSavedRecipe) -> CoachLinkSavedBanner {
        CoachLinkSavedBanner(title: String(localized: "coachLink.saved.recipe", defaultValue: "Saved to your recipe book",
                                           comment: "Top of the page of a recipe that just came in a link"),
                             source: CoachLinkCopy.source(saved.standing)) { undo(saved) }
    }

    private func undo(_ saved: CoachLinkSavedRecipe) -> String? {
        guard CoachLinkSaver.undo(saved, in: store) else {
            let now = store.recipes.first { $0.id == saved.recipe.id }
            guard let now, now.updatedAt != saved.recipe.updatedAt else {
                return String(localized: "coachLink.undo.failed", defaultValue: "That couldn’t be undone. You can try again.",
                              comment: "Undo on a coach's plan or recipe that was just saved could not write to the phone")
            }
            return String(localized: "coachLink.undo.edited",
                          defaultValue: "You changed this recipe since, so it stays. You can delete it from the recipe book.",
                          comment: "Undo on a recipe that came in a link, after the person edited it")
        }
        onClose()
        return nil
    }
}
