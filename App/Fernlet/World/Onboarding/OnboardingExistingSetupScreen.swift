import FernletLook
import SwiftUI
import FernletUI

/// The screen before step 1 on a phone that already holds a Fernlet passcode though nothing said
/// onboarding finished (``OnboardingLaunchGate``): a plain line saying so, and two cards that each act.
/// A screen of its own rather than a banner over the first step (owner, 2026-12-02).
///
/// - "Continue to Fernlet" opens the app and writes nothing over what is already there
///   (``OnboardingCoordinatorModel/continueWithExistingSetup()``).
/// - "Set up as a new person" goes through the steps again
///   (``OnboardingCoordinatorModel/startNewSetup()``). The passcode stays, Private still opens with
///   it, and nothing is erased; the lock step is left out, as it always was over an existing passcode.
///
/// Sprout says nothing here: it is a screen about the person's data. It is not one of the eight
/// steps, so the map shows no count and no Back, and there is no Continue bar.
struct OnboardingExistingSetupScreen: View {
    /// "Continue to Fernlet".
    var continueAction: () -> Void
    /// "Set up as a new person".
    var setUpNewAction: () -> Void

    var body: some View {
        OnboardingScreenContainer(
            title: "Fernlet is already set up on this iPhone, with a passcode.",
            subtitle: nil,
            voice: .app
        ) {
            VStack(spacing: 10) {
                choice(
                    title: "Continue to Fernlet",
                    detail: "Opens the app and keeps your passcode, profile and entries as they are.",
                    sprite: WorldSprites.check,
                    action: continueAction
                )
                .accessibilityIdentifier("onboarding.welcome.continueExisting")

                choice(
                    title: "Set up as a new person",
                    detail: "Go through setup again. Your passcode stays, and Private still opens with it. Nothing is erased.",
                    sprite: WorldSprites.face,
                    action: setUpNewAction
                )
                .accessibilityIdentifier("onboarding.existingSetup.new")
            }
        }
        .accessibilityIdentifier("onboarding.existingSetup")
    }

    /// One choice card, built like the lock step's: the whole card is the button. `LocalizedStringKey`
    /// so both lines are harvested and localized.
    private func choice(title: LocalizedStringKey, detail: LocalizedStringKey, sprite: WorldSprite,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            OnboardingCard(sprite: sprite, title: Text(title), detail: Text(detail))
        }
        .buttonStyle(.plain)
        .accessibilityInputLabels([Text(title)])
    }
}
