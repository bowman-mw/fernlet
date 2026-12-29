import FernletLook
import FernletUI
import SwiftUI

/// Setup's "Download better maps?" (owner, 2026-12-27): the approved question and its two answers, alike in size and
/// weight, with neither chosen beforehand. Each answer moves setup on.
///
/// The second page of the step before permissions, so setup still counts eight steps. The answer is draft state until
/// setup finishes, so nothing is downloaded during setup, and leaving setup half way answers nothing.
struct OnboardingMapsScreen: View {
    /// Receives the answer.
    var answer: (MapsChoice) -> Void

    var body: some View {
        OnboardingScreenContainer(title: Text(MapsCopy.question), subtitle: nil, voice: .app) {
            VStack(alignment: .leading, spacing: 16) {
                Text(MapsCopy.what)
                    .font(.fernlet(.body))
                    .foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
                Text(MapsCopy.privacy)
                    .font(.fernlet(.body))
                    .foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
                VStack(spacing: 10) {
                    button(MapsCopy.download, .download, identifier: "onboarding.maps.download")
                    button(MapsCopy.standard, .standard, identifier: "onboarding.maps.standard")
                }
            }
        }
        .accessibilityIdentifier("onboarding.maps")
    }

    /// One answer. Both are drawn alike, so neither is the one to pick.
    private func button(_ title: LocalizedStringResource, _ choice: MapsChoice, identifier: String) -> some View {
        Button { answer(choice) } label: {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.secondary))
        .accessibilityIdentifier(identifier)
    }
}
