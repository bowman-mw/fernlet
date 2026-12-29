import FernletCoachLink
import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// The two words every "keep it or not" page has, and who it is about.
enum CoachLinkReviewCopy {
    static var dontKeep: String {
        String(localized: "coachLink.dontKeep", defaultValue: "Don’t keep it", comment: "Button: closes a plan or recipe without saving it")
    }

    static var keepAnyway: String {
        String(localized: "coachLink.keepAnyway", defaultValue: "Keep it anyway",
               comment: "Button and choice: keeps a plan, a recipe or an exercise although Fernlet asked about it")
    }

    static func title(_ standing: CoachLinkStanding) -> String {
        if case .cannotTellWhose = standing {
            return String(localized: "coachLink.unsure.title", defaultValue: "Check that this is for you",
                          comment: "Title of the page for a plan or recipe from the person's own coach when Fernlet can't tell whom it was made for")
        }
        guard !standing.isStranger else { return CoachLinkCopy.notFromYourCoach }
        return String(localized: "coachLink.someoneElse.title", defaultValue: "Meant for someone else",
                      comment: "Title of the page for a plan or recipe the person's own coach made for somebody else")
    }

    static func sentence(_ standing: CoachLinkStanding, isRecipe: Bool) -> String {
        if case .cannotTellWhose(let coach) = standing {
            return String(localized: "coachLink.unsure.sentence", defaultValue: "This came from \(coach), but Fernlet can’t tell yet if it was made for you.",
                          comment: "A plan or recipe from the person's own coach that may be for somebody else. Argument: the coach's first name.")
        }
        if standing.isStranger {
            return String(localized: "coachLink.stranger.sentence",
                          defaultValue: "You haven’t paired with this coach, so Fernlet can’t tell who made this. It may not be what’s best for you.",
                          comment: "A plan or recipe nobody vouches for")
        }
        return isRecipe
            ? String(localized: "coachLink.someoneElse.recipe",
                     defaultValue: "This recipe was picked for someone else and may not be what’s best for you.",
                     comment: "A recipe the person's own coach picked for somebody else")
            : String(localized: "coachLink.someoneElse.plan",
                     defaultValue: "This workout was intended for someone else and may not be what’s best for you.",
                     comment: "A plan the person's own coach made for somebody else")
    }

    /// The line at the foot of the card: who it is from, and what that is worth.
    static func source(_ standing: CoachLinkStanding) -> String {
        switch standing {
        case .stranger(let name): CoachLinkCopy.claimedName(name)
        case .someoneElse, .yourCoach, .cannotTellWhose: CoachLinkCopy.source(standing)
        }
    }
}

/// "Meant for someone else" and "Not from your coach", for a plan. Not keeping it is the green button.
struct CoachLinkPlanReviewView: View {
    let decision: CoachLinkDecision
    let onDontKeep: () -> Void
    let onKeep: () -> Void

    var body: some View {
        let standing = decision.standing
        CoachLinkSheetPage(title: CoachLinkReviewCopy.title(standing)) {
            CoachLinkLead(text: CoachLinkReviewCopy.sentence(standing, isRecipe: false)) {
                if standing.isStranger { CoachLinkMark(text: "?", size: 40) } else { WorldSpriteView(sprite: WorldSprites.pair, scale: 4, tint: WorldPalette.bark) }
            }
            CoachLinkPlanCard(title: decision.reviewedPlan.title, detail: CoachLinkCopy.summary(of: decision.reviewedPlan),
                              days: CoachLinkTrail.days(of: decision.reviewedPlan)) {
                FernletDottedRule()
                CoachLinkIconLine(sprite: standing.isStranger ? MoveSprites.info : WorldSprites.pair,
                                  tint: standing.isStranger ? nil : CoachLinkPalette.icon, text: CoachLinkReviewCopy.source(standing))
            }
            FernletFramedSection(header: Text(verbatim: String(localized: "coachLink.ifYouKeepIt", defaultValue: "If you keep it",
                                                          comment: "Heading over what happens when the person keeps a plan"))) {
                CoachLinkIconLine(sprite: CoachLinkSprites.shield, text: checked).padding(.vertical, 10)
                CoachLinkIconLine(sprite: WorldSprites.calendar, text: startDay).padding(.vertical, 10)
            }
        } footer: {
            CoachLinkKeepButtons(onDontKeep: onDontKeep, onKeep: onKeep)
        }
        .accessibilityIdentifier("coachLink.reviewPlan")
    }

    private var checked: String {
        String(localized: "coachLink.keep.checked",
               defaultValue: "Fernlet checks it first against what you avoid and the equipment you have.",
               comment: "What happens when the person keeps a plan that was not made for them")
    }

    private var startDay: String {
        String(localized: "coachLink.keep.start", defaultValue: "You pick the day it starts.",
               comment: "What happens when the person keeps a plan that was not made for them")
    }
}

/// The two buttons under a plan or recipe that was not made for the person.
struct CoachLinkKeepButtons: View {
    let onDontKeep: () -> Void
    let onKeep: () -> Void

    var body: some View {
        CoachLinkButton(title: CoachLinkReviewCopy.dontKeep, identifier: "coachLink.dontKeep", action: onDontKeep)
        CoachLinkButton(title: CoachLinkReviewCopy.keepAnyway, kind: .secondary, identifier: "coachLink.keep", action: onKeep)
    }
}

/// The same two pages for a recipe, with everything that is in it.
struct CoachLinkRecipeReviewView: View {
    let recipe: SharedRecipePayload
    let standing: CoachLinkStanding
    let onDontKeep: () -> Void
    let onKeep: () -> Void

    var body: some View {
        CoachLinkSheetPage(title: CoachLinkReviewCopy.title(standing)) {
            CoachLinkLead(text: CoachLinkReviewCopy.sentence(standing, isRecipe: true)) {
                if standing.isStranger { CoachLinkMark(text: "?", size: 40) } else { WorldSpriteView(sprite: DishPictures.bowl, scale: 5) }
            }
            card
            FernletFramedSection(header: Text(verbatim: String(localized: "coachLink.recipe.check", defaultValue: "Check what’s in it",
                                                          comment: "Heading over the ingredients of a recipe that was not picked for the person"))) {
                ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { _, ingredient in
                    CoachLinkIngredientRow(ingredient: ingredient)
                }
            }
        } footer: {
            CoachLinkKeepButtons(onDontKeep: onDontKeep, onKeep: onKeep)
        }
        .accessibilityIdentifier("coachLink.reviewRecipe")
    }

    /// Who the recipe is from. The page's own sentence has already said it was picked for somebody else.
    private var from: String {
        if case .someoneElse(let name) = standing { return CoachLinkCopy.from(name) }
        return CoachLinkReviewCopy.source(standing)
    }

    private var card: some View {
        CoachLinkCard {
            HStack(alignment: .top, spacing: 14) {
                RecipeSpriteTile(sprite: DishPictures.bowl, size: 68, scale: 5, isControl: true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: recipe.name).font(FernletFramedFont.cardTitle).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                    Text(verbatim: CoachLinkCopy.servings(recipe)).font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                    Text(verbatim: from).font(FernletFramedFont.note).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// An ingredient and how much of it; the amount goes under the name where a word would break.
struct CoachLinkIngredientRow: View {
    let ingredient: SharedRecipeIngredient

    var body: some View {
        WholeWordsStack {
            Text(verbatim: ingredient.name)
                .font(FernletFramedFont.body)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
                .frame(maxWidth: .infinity, alignment: .leading)
                .keepsWholeWords(ingredient.name, font: FernletFramedFont.body)
            Text(verbatim: CoachLinkCopy.amount(ingredient))
                .font(FernletFramedFont.rowValue)
                .foregroundStyle(WorldPalette.dim)
                .layoutPriority(1)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}
