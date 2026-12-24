import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// "Packaged foods" on Settings › AI & data sources: the full packaged-food list, which iOS never clears by
/// itself, so the person can remove it and get it back (owner's picks and wording, 2026-12-12).
///
/// One framed box in one of four states (``PackagedFoodListState``). Removing asks first, and says how many
/// recipes lose a food by it: a recipe stores which food it uses, not a copy. Logged meals keep their own
/// numbers.
struct SettingsPackagedFoodsSection: View {
    let store: FernletStore
    @Binding var pendingDestructiveAction: DestructiveConfirmation?

    private var loader: BrandedCatalogResourceLoader { store.brandedCatalogLoader }

    var body: some View {
        SettingsPackagedFoodsCard(
            state: loader.state,
            remove: askToRemove(bytes:),
            download: { Task { await loader.downloadAgain(into: store.foodCatalog) } })
    }

    private func askToRemove(bytes: Int64) {
        let size = SettingsPackagedFoodsCard.size(bytes)
        let recipes = recipesUsingTheList
        let message: LocalizedStringKey = recipes == 0
            ? "This frees \(size). Meals you've logged keep their numbers. It stays off until you download it again."
            : "This frees \(size). Meals you've logged keep their numbers. \(recipes) of your recipes use foods from this list: those foods will be missing from them until you download it again."
        pendingDestructiveAction = DestructiveConfirmation(
            title: "Remove the full list?",
            message: message,
            confirmLabel: "Remove",
            cancelLabel: "Keep",
            auditEvent: "settings.packagedFoods.removeConfirmed"
        ) {
            await loader.remove(from: store.foodCatalog)
        }
    }

    /// How many recipes use a food only the full list holds.
    private var recipesUsingTheList: Int {
        let recipes = store.allRecipesForNesting
        let listed = loader.foodsOnlyInTheList(among: Set(recipes.flatMap { $0.ingredients.map(\.foodItemId) }))
        return Set(recipes.filter { $0.ingredients.contains { listed.contains($0.foodItemId) } }.map(\.id)).count
    }
}

/// The box itself, for one state: what ``SettingsPackagedFoodsSection`` draws.
struct SettingsPackagedFoodsCard: View {
    let state: PackagedFoodListState
    let remove: (Int64) -> Void
    let download: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        FernletFramedSection(header: Text("Packaged foods")) {
            VStack(alignment: .leading, spacing: 10) {
                switch state {
                case .onThisPhone(let foods, let bytes):
                    onThisPhone(foods: foods, bytes: bytes)
                case .downloading(let part):
                    downloading(part)
                case .removed:
                    row(Text("Full list not on this iPhone"),
                        Text("Search and scans still use Fernlet's built-in foods."))
                    downloadButton(Text("Download (\(Self.size(AppleHostedFoodPack.downloadBytes)))"))
                case .failed:
                    row(Text("Couldn't download the full list"),
                        Text("Check your connection. Fernlet also tries again by itself."))
                    downloadButton(Text("Try again"))
                }
            }
            .padding(.vertical, 7)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.packagedFoods")
    }

    private func row(_ title: Text, _ detail: Text) -> some View {
        SettingsIconRowLabel(sprite: WorldSprites.basket, title: title, detail: detail)
    }

    @ViewBuilder
    private func onThisPhone(foods: Int, bytes: Int64) -> some View {
        row(Text("Full list on this iPhone"),
            Text("\(foods) packaged foods for search and barcode scans. Uses \(Self.size(bytes))."))
        Button {
            remove(bytes)
        } label: {
            Text("Remove from this iPhone").frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.destructive))
        .accessibilityIdentifier("settings.packagedFoods.remove")
    }

    @ViewBuilder
    private func downloading(_ part: Double) -> some View {
        row(Text("Downloading the full list"),
            Text("\(Self.size(AppleHostedFoodPack.downloadBytes)). You can leave this page."))
        ProgressView(value: part)
            .tint(look?.accent ?? Color.moss)
            .accessibilityLabel(Text("Downloading the full list"))
    }

    private func downloadButton(_ title: Text) -> some View {
        Button {
            download()
        } label: {
            title.frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.primary))
        .accessibilityIdentifier("settings.packagedFoods.download")
    }

    /// A size in whole megabytes, in the person's own number format.
    static func size(_ bytes: Int64) -> String {
        let megabyte: Int64 = 1_000_000
        return ((bytes + megabyte / 2) / megabyte * megabyte).formatted(.byteCount(style: .file))
    }
}
