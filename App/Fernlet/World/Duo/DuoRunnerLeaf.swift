import FernletDomainModel
import FernletUI
import SwiftUI

/// What stands left of the fold during a workout on the open iPhone Duo (`duo-prop-runner`): the exercise's approved
/// animation, its steps, and what it works. The how-to sheet's own pieces, so an exercise reads the same in both; one of
/// the person's own, which has no animation, shows that sheet's icon.
struct DuoRunnerHowTo: View {
    /// The exercise being done, or the one after this rest: its frozen catalog name.
    let exerciseName: String
    let sex: BiologicalSex
    /// Half speed, until the workout closes.
    @Binding var isSlow: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.fernletFramedLook) private var look

    private var animation: ExerciseAnimationEntry? { ExerciseAnimationCatalog.entry(forExerciseName: exerciseName) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                figure
                if let entry = ExerciseHowToCatalog.entry(for: exerciseName) {
                    ExerciseHowToSteps(cues: entry.cues)
                }
                if let words = Self.works(exerciseName) {
                    Text(verbatim: words)
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fernletWrappingText()
                }
            }
            .padding(.top, 2)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        // Each exercise starts at its own top, its figure its own.
        .id(exerciseName)
    }

    /// The moving figure with Slow under it, or its two ends side by side with Reduce Motion (approved note).
    @ViewBuilder private var figure: some View {
        if let animation, reduceMotion, !animation.hold {
            DuoPosePair(entry: animation, character: ExerciseAnimationCharacter(sex: sex), exerciseName: exerciseName)
        } else {
            VStack(alignment: .trailing, spacing: 8) {
                ExerciseDemonstrationSlot(exerciseName: exerciseName, sex: sex, side: Self.figureWidth)
                    .environment(\.exerciseAnimationPace, isSlow ? 0.5 : 1)
                if let animation, !animation.hold {
                    Toggle(isOn: $isSlow) { Text(DuoCopy.slow) }
                        .toggleStyle(DuoChipToggleStyle())
                        .accessibilityIdentifier("workout.guided.slow")
                }
            }
        }
    }

    /// The figure's widest: 240 pt tall at its 4:3 shape.
    static let figureWidth: CGFloat = 320

    /// "Quads and glutes · Dumbbell", from the catalog's own names; nil for an exercise it does not know.
    static func works(_ exerciseName: String) -> String? {
        guard let target = WorkoutExerciseCatalog.exercise(named: exerciseName) else { return nil }
        let parts = [ExerciseHowToFacts.muscles(of: target), ExerciseHowToFacts.equipment(of: target)]
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// A framed chip that stays pressed while on, in a 44-pt target.
private struct DuoChipToggleStyle: ToggleStyle {
    @Environment(\.fernletFramedLook) private var look

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .font(FernletFramedFont.buttonSmall)
                .foregroundStyle(configuration.isOn ? (look?.onAccent ?? Color.onMoss) : (look?.text ?? Color.bark))
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background(configuration.isOn ? (look?.accent ?? Color.moss) : (look?.raised ?? Color.cream),
                            in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(look?.ink ?? Color.bark, lineWidth: FernletFramedLook.frameWidth))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? [.isToggle, .isSelected] : .isToggle)
    }
}

/// The exercise's two ends as still pictures, side by side: what Reduce Motion shows in place of the loop.
private struct DuoPosePair: View {
    let entry: ExerciseAnimationEntry
    let character: ExerciseAnimationCharacter
    let exerciseName: String
    /// Where the loop starts, drawn once.
    @State private var start: CGImage?
    /// The far end: the still every list shows.
    @State private var middle: CGImage?

    var body: some View {
        HStack(spacing: 10) {
            pose(start)
            pose(middle)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ExerciseDemonstrationSpokenName.text(for: exerciseName))
        .accessibilityAddTraits(.isImage)
        .accessibilityIgnoresInvertColors()
        .task {
            middle = ExerciseAnimationCatalog.still(for: entry, character: character)
            let worker = ExerciseAnimationRenderWorker()
            let request = ExerciseAnimationFrameRequest(exerciseID: entry.id, progress: 0, character: character)
            if case .frame(let image) = await worker.frame(request) { start = image }
        }
    }

    private func pose(_ image: CGImage?) -> some View {
        ZStack {
            Color.cream
            if let image { Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit() }
        }
        .aspectRatio(ExerciseAnimationPlayback.aspectRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: ExerciseDemonstrationLayout.cornerRadius))
    }
}

extension EnvironmentValues {
    /// How fast an exercise's animation loops: 1 as approved, 0.5 for the open iPhone Duo's Slow.
    @Entry var exerciseAnimationPace: Double = 1
}
