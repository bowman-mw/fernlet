import FernletFoundation
import FernletDomainModel
import FernletExchange
import FoodCatalog
import Foundation

/// What the recipe Share screen's "Send in Messages" row can offer for one recipe, decided before the
/// row is drawn so it never offers a card Messages would refuse.
///
/// - `ready` carries the packet the card is built from (`FernletMessagesCard.recipeMessage(for:)`).
/// - `webImported`: a recipe saved from a web page. Its card would carry no ingredients — the pinned
///   defect `FernletExchangeTests.webImportedRecipesShareWithNoIngredientsAPinnedDefect`, which is
///   the owner's call — so this new entry point does not widen it; the row points to text instead.
/// - `file` carries a packet too long for a card (`ExchangeLimits`: the 5,000-character URL, the
///   compressed frame, the 12 KiB card packet) or whose name is over the card's 120-character title
///   limit. It goes into the Messages draft as a `.fernletrecipe` attachment instead
///   (`ExchangeMessageFile`, the owner's 2026-11-30 call), which Fernlet on the recipient's iPhone
///   opens into the same review a card does.
/// - `tooLarge`: past even the recipe FILE bound (64 KiB), so the packet itself was refused.
/// - `unavailable`: any other refusal from the packet's validation. Logged, never silent.
enum RecipeMessagesCardOffer: Equatable {
    case ready(RecipeExchangePacket)
    case file(RecipeExchangePacket)
    case webImported
    case tooLarge
    case unavailable
}

extension FernletStore {
    /// The Share screen's draft for `recipe`, from either half of the recipe book: its title, the
    /// recipe itself (the sheet builds the text and the Messages card from it, for the current
    /// "Include notes" choice) and the nearby payload.
    func recipeShareDraft(for recipe: RecipeDefinition) -> ProximityRecipeShareDraft {
        ProximityRecipeShareDraft(
            title: recipe.name,
            recipe: recipe,
            payload: proximityRecipeSharePayload(for: recipe)
        )
    }

    /// The readable text "Share as text" hands the system share sheet — see ``RecipeShareText``. It
    /// carries no Fernlet data; calories appear only when the person shows calories.
    func recipeShareText(for recipe: RecipeDefinition, includesNotes: Bool) -> String {
        RecipeShareText.text(
            for: recipe,
            foodItems: foodCatalog.items(forRecipe: recipe),
            showCalories: settings.showCalories,
            includesNotes: includesNotes,
            linesWithoutNutrition: linesWithoutNutrition(in: recipe)
        )
    }

    /// What "Send in Messages" can offer for `recipe` — see ``RecipeMessagesCardOffer``.
    func recipeMessagesCardOffer(for recipe: RecipeDefinition, includesNotes: Bool) -> RecipeMessagesCardOffer {
        Self.messagesCardOffer(for: sharingDefinition(for: recipe), foodItems: foodCatalog.items(forRecipe: recipe),
                               includesNotes: includesNotes)
    }

    /// The pure half of ``recipeMessagesCardOffer(for:includesNotes:)``.
    ///
    /// "Include notes" off withholds what the nearby share withholds for a recipe the person made:
    /// the notes AND the steps (`ProximityRecipeSharePayload.omittingShareNotes()` — step text is
    /// free-form and can carry the same personal remarks). The fit is checked by building the card's
    /// URL here, so the row is only offered for a card `MSConversation` would accept.
    static func messagesCardOffer(
        for recipe: RecipeDefinition, foodItems: [FoodItem], includesNotes: Bool
    ) -> RecipeMessagesCardOffer {
        guard recipe.webImport == nil else { return .webImported }
        var shared = recipe
        if !includesNotes {
            shared.notes = ""
            shared.steps = nil
        }
        let packet: RecipeExchangePacket
        do {
            packet = try RecipeExchangePacket(recipe: shared, foodItems: foodItems, includesNotes: includesNotes)
        } catch ExchangePacketError.tooLarge {
            return .tooLarge
        } catch {
            FernletAuditLog.log("recipeShare.messagesCard.unavailable", context: ["error": String(describing: error)])
            return .unavailable
        }
        return cardOrFileOffer(for: packet)
    }

    /// `.ready` when `packet` fits a card, `.file` when it is too long for one (or its name too long
    /// for the card's title) but its `.fernletrecipe` builds, and `.unavailable` otherwise.
    private static func cardOrFileOffer(for packet: RecipeExchangePacket) -> RecipeMessagesCardOffer {
        do {
            _ = try ExchangeMessageEnvelope(recipe: packet).messageURL()
            return .ready(packet)
        } catch ExchangePacketError.tooLarge, ExchangePacketError.invalidMessageURL,
                ExchangePacketError.invalidCardMetadata {
            do {
                _ = try ExchangeMessageFile(recipe: packet)
                return .file(packet)
            } catch {
                return .tooLarge
            }
        } catch {
            FernletAuditLog.log("recipeShare.messagesCard.unavailable", context: ["error": String(describing: error)])
            return .unavailable
        }
    }
}
