import FernletDomainModel
import FernletExerciseArt
import FernletLook
import FernletUI
import SwiftUI

/// An exercise's page: the coach's, when it was opened from a workout of theirs and they have something to say about it, and Fernlet's
/// own ``ExerciseHowToSheet`` otherwise. "See Fernlet's version" goes from the one to the other until the sheet is closed.
struct CoachExerciseHowToPage: View {
    let request: ExerciseHowToRequest
    let sex: BiologicalSex
    let store: FernletStore?
    @State private var showsFernlets = false

    var body: some View {
        if !showsFernlets, let store, let source = request.plannedIn, let content = store.coachExercise(request.name, in: source) {
            CoachExercisePage(content: content, source: source, sex: sex, store: store) { showsFernlets = true }
        } else {
            ExerciseHowToSheet(exerciseName: request.name, sex: sex, preferences: store)
        }
    }
}

/// What the coach has to say about one exercise of their plan.
struct CoachExercisePage: View {
    let content: CoachExerciseContent
    let source: PlannedExerciseSource
    let sex: BiologicalSex
    let store: FernletStore
    let onSeeFernlets: () -> Void
    @State private var isSwapping = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.exerciseHowToRunFooter) private var runFooter

    /// Fernlet has a page of its own to show for it.
    private var hasFernletsVersion: Bool {
        ExerciseHowToCatalog.entry(for: content.name) != nil || !WorkoutExerciseCatalog.howToSteps(for: content.name).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: Text(verbatim: content.title), onDone: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    CoachFromLine(coach: content.coach)
                    CoachExercisePicture(content: content, sex: sex, vault: store.coachFiles.vault)
                    CoachExerciseFacts(content: content) { isSwapping = true }
                    if let words = content.words { CoachExerciseWordsView(words: words) }
                    if hasFernletsVersion { fernletsLink }
                }
                .padding(20)
            }
            if let runFooter { HowToRunFooterBar(footer: runFooter) }
        }
        .background(WorldPalette.paper.ignoresSafeArea())
        .uxScreenAnchor("sheet.coachExercise")
        .sheet(isPresented: $isSwapping) {
            CoachExerciseSwapSheet(content: content, source: source, sex: sex, store: store) { dismiss() }
                .fernletSheet()
        }
    }

    private var fernletsLink: some View {
        Button(action: onSeeFernlets) {
            Text(verbatim: CoachExerciseCopy.fernletsVersion)
                .font(FernletFramedFont.body)
                .underline()
                .foregroundStyle(WorldPalette.mossInk)
                .fernletWrappingText()
        }
        .buttonStyle(.plain)
        .fernletTapTarget()
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("coach.exercise.fernlets")
    }
}

/// Who a page or a day's workout is from.
struct CoachFromLine: View {
    /// The coach's name as it stands in a sentence.
    let coach: String

    var body: some View {
        HStack(spacing: 8) {
            WorldSpriteView(sprite: FriendsSprites.people, scale: 2, tint: CoachLinkPalette.icon).accessibilityHidden(true)
            Text(verbatim: CoachLinkCopy.from(coach))
                .font(FernletFramedFont.keyValueBold)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
        }
        .accessibilityElement(children: .combine)
    }
}

/// The coach's video, or Fernlet's drawing while the video isn't on the phone or the coach has none.
private struct CoachExercisePicture: View {
    let content: CoachExerciseContent
    let sex: BiologicalSex
    let vault: CoachFileVault
    /// The video that can't be read. Another one that comes later is tried again.
    @State private var unreadable: CoachKeptFile?

    var body: some View {
        if let video = content.video, video != unreadable {
            CoachVideoPlayerView(entry: video, vault: vault, label: content.title) { unreadable = video }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ExerciseDemonstrationSlot(exerciseName: content.name, sex: sex, side: ExerciseDemonstrationLayout.maxSide)
                    .frame(maxWidth: ExerciseDemonstrationLayout.maxSide)
                    .modifier(CoachVideoFrame())
                    .frame(maxWidth: .infinity)
                if content.hasVideo, content.video == nil {
                    CoachLinkNote(text: CoachExerciseCopy.videoComesNextTime(content.coach), fill: CoachLinkPalette.yellow) {
                        WorldSpriteView(sprite: FoodSprites.camera, scale: 2).accessibilityHidden(true)
                    }
                }
            }
        }
    }
}

/// The main muscles, the plan's sets, and the coach's backup with its way in.
private struct CoachExerciseFacts: View {
    let content: CoachExerciseContent
    let onSwap: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let target = WorkoutExerciseCatalog.exercise(named: content.name)
        if target != nil || content.plan != nil || content.backup != nil {
            VStack(spacing: 0) {
                if let target {
                    FernletKeyValueRow("Main muscles", value: Text(verbatim: ExerciseHowToFacts.muscles(of: target)), showsRule: false)
                }
                if let plan = content.plan {
                    FernletKeyValueRow(key: Text(verbatim: CoachExerciseCopy.thisPlan), value: Text(verbatim: CoachExerciseCopy.sets(plan)), showsRule: target != nil)
                }
                if let backup = content.backup {
                    if target != nil || content.plan != nil { FernletDottedRule() }
                    backupRow(backup)
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 4)
            .modifier(MoveInsetCardFrame())
        }
    }

    /// The backup and "Swap for today" beside each other, or under each other at accessibility text sizes.
    private func backupRow(_ backup: CoachExerciseContent.Backup) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0)) : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            FernletKeyValueRow(key: Text(verbatim: CoachExerciseCopy.backup(of: content.coach)),
                               value: Text(verbatim: ExerciseHowToCatalog.displayName(for: backup.name)), showsRule: false)
            swapButton
        }
    }

    private var swapButton: some View {
        Button(action: onSwap) {
            Text(verbatim: CoachExerciseCopy.swapForToday)
                .font(FernletFramedFont.buttonSmall)
                .foregroundStyle(WorldPalette.mossInk)
                .fernletWrappingText()
        }
        .buttonStyle(.plain)
        .fernletTapTarget()
        .accessibilityIdentifier("coach.exercise.swap")
    }
}

/// The coach's steps, common mistake and easier version, drawn like Fernlet's own.
private struct CoachExerciseWordsView: View {
    let words: CoachExerciseWords

    var body: some View {
        if !words.steps.isEmpty { ExerciseHowToSteps(cues: words.steps) }
        if let mistake = words.mistake { ExerciseHowToNote(title: "Common mistake", text: mistake) }
        if let easier = words.easier { ExerciseHowToNote(title: "Easier version", text: easier) }
    }
}
