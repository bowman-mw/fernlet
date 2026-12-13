//
//  MessagesWorkoutNotesTests.swift
//  FernletTests
//
//  Tracker §2.6 (2026-10-18), the owner's pick "2a". A planned workout's free-text notes ride inside
//  its Messages card (`ExchangeWorkoutPlanBuilder` copies them into the session), yet the composer
//  showed only "date · 1 workout", so a sender could not tell their notes were going along (the
//  2026-09-23 review: "workout notes not previewed"). The composer's row and preview now say "Notes
//  included"; the card face never shows the note text.
//
//  World Review Batch 4 (`b4-msg-bubbles`, owner, 2026-10-24): the sent card's subcaption says "Notes
//  included" too, as the recipe card's trailing caption already did — the date and the count, then the
//  flag, and still never the note text.
//
//  2026-12-12: the card's layout moved to the builder the app shares (`FernletMessagesCard`), so its
//  subcaption is checked by building it here; the composer's row says the day in words and counts the
//  exercises, and its preview line says what stays behind instead of repeating the row.
//

import Foundation
import Messages
import Testing
import FernletDomainModel
import FernletExchange
@testable import Fernlet

/// Pins when a workout card counts as carrying notes, that the card's metadata never holds the note
/// text, and that the iMessage app's composer row and the sent card's subcaption both say "Notes included".
struct MessagesWorkoutNotesTests {

    private static let sentinel = "knee still sore, go easy on lunges"

    private static func entry(notes: String, exercises: String = "") throws -> FernletMessagesWorkoutCatalogEntry {
        let workout = PlannedWorkout(name: "Leg day", split: .lower, source: .user, exercises: exercises,
                                     notes: notes, duration: 40)
        let packet = try WorkoutPlanExchangePacket(plan: ExchangeWorkoutPlanBuilder.oneDayPlan(from: workout,
                                                                                                 dayKey: "2026-10-18"))
        return try FernletMessagesWorkoutCatalogEntry(dayKey: "2026-10-18", packet: packet)
    }

    /// A workout's notes make the card carry notes, whether or not it lists exercises; a workout
    /// without notes does not. Derived, so the packet's wire and hash are what they were.
    @Test func aWorkoutWithNotesCarriesThemAndOneWithoutDoesNot() throws {
        #expect(try Self.entry(notes: Self.sentinel).packet.includesNotes)
        #expect(try Self.entry(notes: Self.sentinel, exercises: "Squat 3x8").packet.includesNotes)
        #expect(try !Self.entry(notes: "").packet.includesNotes)
        #expect(try !Self.entry(notes: "", exercises: "Squat 3x8").packet.includesNotes)

        let packet = try Self.entry(notes: Self.sentinel).packet
        let encoded = String(decoding: try packet.encodedData(), as: UTF8.self)
        #expect(!encoded.contains("includesNotes"), "the flag must stay derived, never on the wire")
        #expect(try WorkoutPlanExchangePacket.decode(packet.encodedData()) == packet)
    }

    /// The card's face is drawn from its metadata (title, sender, count, day), which never holds the
    /// note text, even when the notes travel in the packet.
    @Test func theCardsMetadataNeverHoldsTheNoteText() throws {
        let entry = try Self.entry(notes: Self.sentinel)
        let card = String(decoding: try JSONEncoder().encode(entry.card), as: UTF8.self)
        #expect(!card.contains(Self.sentinel))
        #expect(entry.card.title == "Leg day")
        #expect(entry.card.workoutCount == 1)
        #expect(entry.card.scheduledStartDayKey == "2026-10-18")
    }

    /// The sent card's subcaption is the date and the count, plus "Notes included" when the workout's
    /// notes travel (World Review Batch 4, `b4-msg-bubbles`), never the note text.
    @MainActor @Test func theCardFaceSaysNotesIncluded() throws {
        let base = "2026-10-18 · \(FernletMessagesCardCopy.workoutCount(1))"
        let noted = try Self.entry(notes: Self.sentinel, exercises: "Squat 3x8")
        #expect(FernletMessagesCard.workoutLayout(for: noted.card, packet: noted.packet).subcaption
                == FernletMessagesCardCopy.workoutSubtitleWithNotes(summary: base))
        let plain = try Self.entry(notes: "", exercises: "Squat 3x8")
        #expect(FernletMessagesCard.workoutLayout(for: plain.card, packet: plain.packet).subcaption == base)
    }

    /// The composer's workout row says when notes travel. A source pin: the view controller lives in the
    /// iMessage app, which this bundle does not link, and swapping any of the calls compiles clean.
    @Test func theComposersRowSaysNotesIncluded() throws {
        let source = try RepoRoot.source("App/FernletMessagesExtension/FernletMessagesViewController.swift")
        #expect(source.contains("subtitle: workoutComposerSummary(for: entry)"),
                "the workout row no longer says when notes travel with the card")
        let summary = try MessagesExtensionBoundaryTests.body(of: "workoutComposerSummary", in: source)
        #expect(summary.contains("guard entry.packet.includesNotes else { return summary }"))
        #expect(summary.contains("return FernletMessagesCardCopy.workoutSubtitleWithNotes(summary: summary)"))
        #expect(summary.contains("FernletMessagesCard.workoutContents(of: entry.packet, card: entry.card)"),
                "the line's base is the day and what is inside, never the notes")
        #expect(!summary.contains(".notes"))
        let copy = try RepoRoot.source("App/FernletMessagesExtension/FernletMessagesCardCopy.swift")
        #expect(copy.contains("\"messages.workout.subtitleWithNotes\""))
    }
}
