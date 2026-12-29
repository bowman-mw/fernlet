#if DEBUG
import AVFoundation
import CoreImage.CIFilterBuiltins
import CoreVideo
import CryptoKit
import FernletCoachPairing
import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// DEBUG-only: a coach's exercise with sample data, on a store in memory (`FERNLET_UI_TEST_COACH_EXERCISE=<scene>`, with the launch
/// argument `-coachMeetingOn`). The buttons work, so a tap goes on as it would.
struct CoachExerciseTestScene: View {
    /// Every scene, for the screenshot script.
    static let names = ["video", "comes", "words", "fernlets", "swap", "day", "daySwapped"]

    let scene: String
    @State private var stage: CoachExerciseStage?

    var body: some View {
        ZStack {
            WorldPageBackground().ignoresSafeArea()
            if let stage { content(stage) }
        }
        .worldDesignLanguage()
        .task {
            guard stage == nil else { return }
            stage = await CoachExerciseStage.make(scene)
        }
    }

    @ViewBuilder private func content(_ stage: CoachExerciseStage) -> some View {
        if scene.hasPrefix("day") {
            ScrollView {
                MoveCardList(header: Text("Today's movement")) {
                    ForEach(stage.store.day.plannedWorkouts) { row in
                        PlannedWorkoutRow(plannedWorkout: row, showsPlanSourceTag: false, showsCompleteAction: true, onComplete: {}, onEdit: {}, onDelete: {},
                                          sharing: .init(store: stage.store, dayKey: stage.store.todayKey))
                    }
                }
                .padding(20)
            }
        } else if scene == "swap", let content = stage.content {
            CoachExerciseSwapSheet(content: content, source: stage.source, sex: .female, store: stage.store) {}
        } else {
            CoachExerciseHowToPage(request: ExerciseHowToRequest(name: "Goblet squat", plannedIn: scene == "fernlets" ? nil : stage.source),
                                   sex: .female, store: stage.store)
        }
    }
}

/// The store of a scene: Sam, and today's workout from them.
@MainActor final class CoachExerciseStage {
    let store: FernletStore
    let source: PlannedExerciseSource

    var content: CoachExerciseContent? { store.coachExercise("Goblet squat", in: source) }

    private init(store: FernletStore, source: PlannedExerciseSource) { (self.store, self.source) = (store, source) }

    static func make(_ scene: String) async -> CoachExerciseStage? {
        guard let store = CoachMeetStage("coach")?.store else { return nil }
        let coachID = CoachLinkSceneStore.coachID, videoID = UUID()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("coach-exercise-scene-\(UUID().uuidString)", isDirectory: true)
        store.coachFiles = CoachFiles(vault: CoachFileVault(folder: folder, key: .inMemory()))
        let text = """
        Hold the bell close to your chest.
        Sit down between your knees.
        Push the floor away to stand up.
        Common mistake: Your heels come up. Sit back a little more.
        Easier version: Squat to a box and stand up again.
        """
        let row = PlannedWorkout(
            name: "Lower", split: .legs, source: .coach, exercises: "Goblet squat - 4 x 8-10 @ 16 kg (rest 120 s)\nGlute bridge - 3 x 15 (rest 60 s)", notes: "", duration: nil,
            coach: PlannedWorkoutCoach(id: coachID, videoIDs: scene == "words" ? [:] : ["Goblet squat": videoID], words: ["Goblet squat": text],
                                       backups: ["Goblet squat": "Box squat"]))
        store.planWorkout(row, date: store.todayKey)
        do {
            try store.coachLinkInbox.update {
                $0.receipts.append(CoachLinkReceipt(
                    digest: UUID().uuidString, kind: .plan, contentID: UUID(), title: "Lower", coachID: coachID, isFromPairedCoach: true, coachName: "Sam", savedAt: Date(),
                    rows: [CoachLinkReceiptRow(slot: CoachLinkSlot(day: 1, session: 0), rowID: row.id, dayKey: store.todayKey, written: "", sent: "")]))
            }
        } catch {
            return nil
        }
        store.refreshShownCoaches()
        do {
            if ["video", "swap", "day"].contains(scene) { try CoachTestMovie.keep(try await CoachTestMovie.data(), as: .coachVideo, id: videoID, from: coachID, in: store.coachFiles.vault) }
        } catch {
            return nil
        }
        store.refreshShownCoaches()
        let source = PlannedExerciseSource(workoutID: row.id, dayKey: store.todayKey)
        if scene == "daySwapped", !store.swapForDay("Goblet squat", in: source) { return nil }
        return CoachExerciseStage(store: store, source: source)
    }
}

/// DEBUG-only: a real small movie made on the spot, for the scenes and the tests.
nonisolated enum CoachTestMovie {
    /// The writer refused.
    struct NotMade: Error {}

    private static let side = 480
    private static let framesPerSecond: Int32 = 30

    /// A movie of coloured noise, so that it doesn't shrink to nothing: `frames` pictures at 30 a second.
    static func data(frames: Int = 60, type: AVFileType = .mp4) async throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("movie-\(UUID().uuidString)")
        let writer = try AVAssetWriter(outputURL: url, fileType: type)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: side, AVVideoHeightKey: side,
        ])
        let pictures = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)
        try writer.start()
        writer.startSession(atSourceTime: .zero)
        for number in 0..<frames {
            try await pictures.append(try picture(number), with: CMTime(value: Int64(number), timescale: framesPerSecond))
        }
        pictures.finish()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? NotMade() }
        let movie = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        return movie
    }

    /// Puts a movie where a hand-over would.
    static func keep(_ movie: Data, as kind: HandOverFile.Kind, id: UUID, from coach: UUID, in vault: CoachFileVault) throws {
        guard let file = HandOverFile(id: id, kind: kind, bytes: movie.count, hash: Data(SHA256.hash(data: movie))) else { throw NotMade() }
        try vault.begin(file, from: coach)
        for offset in stride(from: 0, to: movie.count, by: HandOverFile.pieceBytes) {
            try vault.write(Data(movie.dropFirst(offset).prefix(HandOverFile.pieceBytes)), to: file, from: coach, at: offset)
        }
        try vault.finish(file, from: coach)
    }

    private static func picture(_ number: Int) throws -> CVReadOnlyPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, side, side, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        guard let made else { throw NotMade() }
        let noise = (CIFilter.randomGenerator().outputImage ?? CIImage(color: .gray)).transformed(by: CGAffineTransform(translationX: CGFloat(-7 * number), y: 0))
        CIContext().render(noise, to: made)
        return CVReadOnlyPixelBuffer(unsafeBuffer: made)
    }
}
#endif
