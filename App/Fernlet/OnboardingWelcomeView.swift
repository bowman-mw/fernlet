import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

/// The first onboarding step, where Sprout says hello: "Hi, I'm Sprout. Welcome to Fernlet." over
/// Fernlet's three privacy pillars (private by default, no shame loops, share only what you choose).
/// It comes before "Make Sprout yours" (the owner's note, 2026-12-02), so Sprout introduces itself by
/// its own name here; a person who comes Back after naming it hears the name they chose.
///
/// Purely informational — the only interaction is Continue, which advances the
/// ``OnboardingCoordinatorModel``. Sets the tone before any question is asked. Sprout itself is on the
/// map above, on the first stone.
struct OnboardingWelcomeView: View {
    var continueAction: () -> Void
    /// The term of address onboarding derives from the profile it is editing: masculine here, early in
    /// the flow, because the Sex question has not been asked yet (an unanswered profile's own
    /// default), and it follows the answer if the person comes back.
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    /// The name Sprout introduces itself by: "Sprout" until one is typed on the next step.
    @Environment(\.onboardingCompanionName) private var companionName

    var body: some View {
        VStack(spacing: 0) {
            OnboardingScreenContainer(
                title: hello,
                subtitle: "A small daily care companion built around privacy, local control, and enoughness.",
                voice: .sprout
            ) {
                VStack(spacing: 10) {
                    privacyRow(WorldSprites.lock, title: "Private by default", body: "Your personal logs stay in your own storage unless you choose iCloud sync.")
                    privacyRow(WorldSprites.check, title: "No shame loops", body: "Fernlet avoids streaks, ranking, and body-goal pressure.")
                    privacyRow(WorldSprites.face, title: "You choose what to share", body: "Friends and helpers only see data you explicitly share.")
                }
            }
            SheetSaveBar(label: "Continue") { continueAction() }
        }
        .accessibilityIdentifier("onboarding.welcome")
    }

    /// The heading, one sentence pair: Sprout's hello with its name, then today's "Welcome to Fernlet",
    /// which still agrees with the person in Spanish (*Bienvenido* / *Bienvenida*).
    private var hello: Text {
        let welcome = Text(AddressedCopy.attributed("Welcome to Fernlet", addressing: termOfAddress))
        return Text("Hi, I'm \(Text(verbatim: companionName)). \(welcome).",
                    comment: "Onboarding step 1 heading, said by the companion. Arguments: the companion's name, then the line 'Welcome to Fernlet' (its own key).")
    }

    /// One privacy pillar. `LocalizedStringKey`, not `String`: every caller passes authored literals,
    /// and the `String` this took sent all six through `Text`'s verbatim overload, so the first
    /// screen of the app was English in every language.
    private func privacyRow(_ sprite: WorldSprite, title: LocalizedStringKey, body: LocalizedStringKey) -> some View {
        OnboardingCard(sprite: sprite, title: Text(title), detail: Text(body))
            .accessibilityElement(children: .combine)
    }
}
