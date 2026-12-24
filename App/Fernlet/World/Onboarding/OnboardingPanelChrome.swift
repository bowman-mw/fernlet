import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

/// Whose words an onboarding heading is (owner-approved 2026-12-02): Sprout says most of them, under
/// its name tag; the first step, the intimacy page and the already-set-up screen stay in the app's own
/// plain voice.
enum OnboardingHeadingVoice: Equatable, Sendable {
    /// Sprout's line. VoiceOver reads the tag and the heading as one: "Pip says: Ready when you are."
    case sprout
    /// A plain title. VoiceOver reads the title alone; the tag stays in its place so nothing jumps.
    case app
}

extension EnvironmentValues {
    /// The name on onboarding's wooden tag: the name typed on the first step (it follows the field as
    /// it is typed), or the saved companion's on the already-set-up screen. ``OnboardingCoordinator``
    /// sets it; ``OnboardingScreenContainer`` and Welcome's hello read it.
    @Entry var onboardingCompanionName: String = CompanionName.standard
}

/// The sizes and timings of onboarding's one frame (the map on top, the paper panel below).
nonisolated enum OnboardingPanelMetrics {
    /// A step's heading: Fraunces 24, the card-title family one step up. Smaller than a page title
    /// because the map now carries the top of the screen.
    static let heading = Font.custom(FernletFontName.frauncesSemiBold, size: 24, relativeTo: .title2)
    /// The paper's side gutter, and the gap between the chips and the screen's edges.
    static let gutter: CGFloat = 16
    /// The coordinate space of the map strip, in which the chips' bottom edge is measured.
    static let mapSpace = "onboarding.map"
    /// The paper sliding away on Start Fernlet, as the map grows to fill the screen.
    static let slideAway = Animation.easeInOut(duration: 0.45)
    /// A step's words changing in the paper: the spring onboarding has always used.
    static let stepChange = Animation.spring(response: 0.34, dampingFraction: 0.88)
}

/// The paper half of onboarding's frame: the look's paper under everything a step draws, with a 2-pt
/// ink edge along the top where it meets the map. It fills whatever the map leaves, down to the
/// bottom of the screen.
struct OnboardingPanelFrame<Content: View>: View {
    /// The step on screen: its scrolling page and, below it, its pinned bar.
    @ViewBuilder var content: Content
    /// The framed look's paper and ink.
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(look?.paper ?? WorldPalette.paper)
            .overlay(alignment: .top) {
                (look?.ink ?? WorldPalette.ink)
                    .frame(height: FernletFramedLook.frameWidth)
                    .accessibilityHidden(true)
            }
    }
}

/// The wooden name tag at the top left of the paper, in the same place on every step: the
/// companion's name in small bold capitals on the App colors wood, in a 2-pt ink frame with a solid
/// shadow, as the "Today" tab on Home is drawn. A long name shortens with an ellipsis here only.
///
/// VoiceOver never reads it on its own: ``OnboardingScreenContainer`` hides it and folds the name
/// into the heading's label.
struct OnboardingPanelNameTag: View {
    /// The name as typed; drawn in capitals.
    let name: String
    /// The App colors wood and its label ink, read as the "Today" tab on Home reads them.
    @Environment(\.worldAppColors) private var appColors

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        Text(verbatim: name)
            .font(FernletFramedFont.tag)
            .textCase(.uppercase)
            .tracking(0.7)
            .foregroundStyle(appColors.wood.tones.label)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(appColors.wood.tones.wood, in: shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(WorldPalette.ink).offset(y: 2) }
    }
}

extension View {
    /// Draws this view as one of the paper chips in the map's top corners (Back, "3 of 8"): paper in
    /// a 2-pt ink frame with a small solid shadow, so it reads on the meadow and on the mist alike.
    func onboardingPaperChip() -> some View {
        modifier(OnboardingPaperChip())
    }
}

/// Implements `onboardingPaperChip()`: the chip's padding, paper, frame and shadow.
struct OnboardingPaperChip: ViewModifier {
    /// The framed look's paper and ink.
    @Environment(\.fernletFramedLook) private var look

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(look?.paper ?? WorldPalette.paper, in: shape)
            .overlay(shape.strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(look?.ink ?? WorldPalette.ink).offset(y: 2) }
    }
}

/// The step's "3 of 8" on a paper chip in the map's top right corner, in the same place on every
/// step.
struct OnboardingPanelCountChip: View {
    /// The resolved count (`OnboardingCoordinatorModel.Step.indexText`).
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(FernletFramedFont.buttonSmall)
            .foregroundStyle(WorldPalette.bark)
            .lineLimit(1)
            .fixedSize()
            .onboardingPaperChip()
            .accessibilityIdentifier("onboarding.step")
    }
}
