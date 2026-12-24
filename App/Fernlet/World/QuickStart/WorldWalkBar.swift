import FernletLook
import FernletUI
import Foundation
import SwiftUI

/// The walk bar across the top while walking together (design `b1-home-walk`, approved 2026-10-23): the
/// distance so far, "Walking together", the precise-location line, and End. It takes the photo strip's
/// place under the status plate.
///
/// **The line tells the truth** (state map `walk-recording#3`, owner 2026-12-01): the recorder keeps only precise
/// readings, so while precise location is off (declined at the start, or switched off in iOS's Settings mid-walk)
/// the line reads "Precise location is off · this walk isn't recording" in the bar's ink, and goes back when precise
/// returns. The walk stays on; the Approximate plate under the bar keeps its Use precise.
///
/// VoiceOver hears the distance in 100 m steps, not every reading, with the precise-off line after it while it
/// stands, and End is the first control after the status plate.
struct WorldWalkBar: View {
    /// Metres walked so far.
    let metres: Double
    /// A walk, or a run on a saved route ("Running", "Precise location on for this run").
    var kind: WorldWalkRecorder.Kind = .walk
    /// Whether precise location is on now (``WorldLocationSource/isPrecise``): off, the walk records nothing.
    var isPrecise = true
    /// Who came along (household step 4b): "With Biscuit" under the precise line; empty for nobody, and always in a decoy.
    var cameAlong: [String] = []
    /// Who walks together (household step 4c): "Rae came too!", "With Rae", and on a walk that joined Mike's its note; empty for
    /// nobody, and always in a decoy.
    var together = HouseholdWalksBoard()
    let onEnd: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: WorldWalkCopy.distance(metres))
                        .font(WorldWalkType.distance)
                        .monospacedDigit()
                    Text(kind == .run ? WorldWalkCopy.running : WorldWalkCopy.walking)
                        .font(WorldWalkType.title)
                }
                .foregroundStyle(WorldPalette.bark)
                Text(WorldWalkCopy.preciseLine(kind: kind, isPrecise: isPrecise))
                    .font(WorldWalkType.line)
                    .foregroundStyle(isPrecise ? WorldWalkPalette.preciseInk : WorldPalette.bark)
            }
            .fernletWrappingText()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: WorldWalkCopy.spoken(metres, kind: kind, isPrecise: isPrecise)))
            .accessibilityAddTraits(.updatesFrequently)
            .withCameAlong(cameAlong)
            .withWalkedWith(together)
            Spacer(minLength: 4)
            endButton
        }
        .padding(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 9))
        .background(WorldPalette.paper, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WorldPalette.ink, lineWidth: 3))
        .background {
            RoundedRectangle(cornerRadius: 10).fill(WorldPalette.ink.opacity(0.4)).offset(y: 3)
        }
        .accessibilityElement(children: .contain)
        // Over the map it grows with text size up to the first accessibility size, so End stays in view.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityIdentifier("world.walkBar")
    }

    /// End: stops the walk and logs it.
    private var endButton: some View {
        Button(action: onEnd) {
            Text("End")
                .font(FernletFramedFont.button)
                .foregroundStyle(WorldWalkPalette.onEnd)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(WorldWalkPalette.end, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(WorldPalette.ink, lineWidth: 3))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(kind == .run ? WorldWalkCopy.endRunLabel : WorldWalkCopy.endLabel))
        .accessibilityInputLabels([Text("End"), Text(kind == .run ? WorldWalkCopy.endRunLabel : WorldWalkCopy.endLabel)])
        .accessibilityIdentifier("world.walkBar.end")
    }
}

/// The note that a walk was logged, over the map's bottom edge with Undo: the logged strip (Game feel
/// item 2, owner 2026-12-02, in place of the dark pill of `b1-home-bike`). It stays four seconds, or
/// the longer assistive window.
struct WorldWalkToast: View {
    let walk: WorldLoggedWalk
    let onUndo: () -> Void

    var body: some View {
        WorldLoggedNote(words: WorldWalkCopy.logged(walk), identifier: .walk, onUndo: onUndo)
    }

    /// The note's distance off the physical bottom, as the approved note sits (just above the item bar).
    static let bottomLift = WorldItemBar.height + WorldItemBar.bottomGap + 14
}

/// The note that something was logged on the map, with Undo: the app's one logged strip
/// (`FernletUI/FernletToast`), shared by the walk's note (``WorldWalkToast``), the bike ride's
/// (``WorldRideNote``), a Flighty import's, Friend shops' closing note and a road trip catching up
/// (the last two have nothing to undo). Words that carry " · " put what was logged on the first line
/// and the rest on the second ("Walk logged" over "0.6 km · 12 min"); the words themselves are unchanged.
struct WorldLoggedNote: View {
    /// What was logged ("Walk logged · 0.6 km · 12 min"), already in the person's language.
    let words: String
    /// Whose note it is, for its automation identifiers and its icon.
    let identifier: Identifier
    /// The note's Undo; nil draws the note as words only.
    let onUndo: (() -> Void)?

    /// The note's automation identifiers (frozen tokens): the walk's, the bike ride's, a Flighty import's and
    /// Friend shops' closing note.
    enum Identifier: String {
        case walk = "world.walkToast"
        case ride = "world.rideToast"
        case flights = "world.flightsToast"
        case shopsClosed = "friendShop.closedToast"
        /// A road trip's "Caught up: 84 km of road, 6 photos." (World-RoadTrip-Spec PR 2).
        case roadTripCaughtUp = "roadTrip.caughtUpToast"

        /// The Undo button's.
        var undo: String { rawValue + ".undo" }

        /// The note's pixel icon.
        var sprite: WorldSprite {
            switch self {
            case .walk: WorldSprites.shoe
            case .ride: WorldSprites.rideBike
            case .flights: WorldSprites.plane
            case .shopsClosed: FriendsSprites.shop
            case .roadTripCaughtUp: WorldDriveSprites.car
            }
        }
    }

    /// The words as the strip's two lines: split at the first " · ", or one line when there is none.
    nonisolated static func lines(_ words: String) -> (title: String, detail: String?) {
        guard let cut = words.range(of: " · ") else { return (words, nil) }
        return (String(words[..<cut.lowerBound]), String(words[cut.upperBound...]))
    }

    var body: some View {
        let lines = Self.lines(words)
        FernletToast(FernletToastItem(
            title: Text(verbatim: lines.title), detail: lines.detail.map { Text(verbatim: $0) },
            identifier: identifier.rawValue, landing: nil, onUndo: onUndo
        ) {
            // The car is white art for the blue button; every other one-colour icon takes the ink too.
            WorldSpriteView(sprite: identifier.sprite, scale: identifier == .ride ? 1 : 2,
                            tint: identifier == .roadTripCaughtUp ? WorldPalette.iconInk : nil)
        })
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// A walk just logged, for its toast and its Undo.
nonisolated struct WorldLoggedWalk: Equatable, Identifiable, Sendable {
    /// The logged workout's id (Undo removes it, and its line with it).
    let id: UUID
    /// The day it was logged to.
    let dayKey: String
    let metres: Double
    let minutes: Int
    /// Whether it was logged (false in a decoy, where a walk leaves nothing behind; Undo then only closes
    /// the note).
    let isKept: Bool
    /// A walk or a run.
    var kind: WorldWalkRecorder.Kind = .walk
    /// Who came along (household step 4b), as the logged workout has it; empty for nobody.
    var cameAlong: [String] = []
    /// Who walked together (household step 4c), as the logged workout has it; empty for nobody.
    var walkedWith: [String] = []
    /// Whether an earlier launch saved it as Fernlet closed (owner 2026-11-30): its note says so.
    var wasSaved = false
}

/// The walk bar's colours: the End button's brick and the precise line's blue (both from the
/// approved kit, AA on paper in both modes).
nonisolated enum WorldWalkPalette {
    static let end = WorldPalette.adaptive(light: 0x9A4A31, dark: 0x9A4A31)
    static let onEnd = WorldPalette.rgb(0xFFF6E6)
    static let preciseInk = WorldPalette.adaptive(light: 0x1F4E8C, dark: 0x9CC3F0)
}

/// The walk bar's type (DM Sans): the distance 21 pt bold, the title 15 pt, the line 13 pt semibold.
nonisolated enum WorldWalkType {
    static let distance = Font.custom(FernletFontName.dmSansBold, size: 21, relativeTo: .title3)
    static let title = Font.custom(FernletFontName.dmSans, size: 15, relativeTo: .subheadline)
    static let line = Font.custom(FernletFontName.dmSansBold, size: 13, relativeTo: .footnote)
}

/// The walk's words.
nonisolated enum WorldWalkCopy {
    static let walking = LocalizedStringResource("worldWalk.title", defaultValue: "Walking together",
                                                 comment: "World Home walk bar: what is happening while a walk records")
    static let precise = LocalizedStringResource("worldWalk.precise", defaultValue: "Precise location on for this walk",
                                                 comment: "World Home walk bar: precise location is used for this walk only")
    static let endLabel = LocalizedStringResource("worldWalk.end", defaultValue: "End walk",
                                                  comment: "World Home walk bar, VoiceOver: the End button stops and logs the walk")
    static let undone = LocalizedStringResource("worldWalk.undone", defaultValue: "Walk removed.",
                                                comment: "World Home, VoiceOver: said after the walk note's Undo removed the walk")
    static let running = LocalizedStringResource("worldWalk.running", defaultValue: "Running",
                                                 comment: "World Home walk bar: what is happening while a run on a saved route records")
    static let preciseRun = LocalizedStringResource("worldWalk.precise.run", defaultValue: "Precise location on for this run",
                                                    comment: "World Home walk bar during a run: precise location is used for this run only")
    static let endRunLabel = LocalizedStringResource("worldWalk.end.run", defaultValue: "End run",
                                                     comment: "World Home walk bar, VoiceOver: the End button stops and logs the run")
    static let undoneRun = LocalizedStringResource("worldWalk.undone.run", defaultValue: "Run removed.",
                                                   comment: "World Home, VoiceOver: said after the run note's Undo removed the run")
    static let preciseOff = LocalizedStringResource("worldWalk.precise.off", defaultValue: "Precise location is off · this walk isn't recording",
                                                    comment: "World Home walk bar: precise location is off (declined, or switched off in Settings), so the walk under way records nothing")
    static let preciseOffRun = LocalizedStringResource("worldWalk.precise.off.run", defaultValue: "Precise location is off · this run isn't recording",
                                                       comment: "World Home walk bar during a run: precise location is off (declined, or switched off in Settings), so the run under way records nothing")

    /// The bar's line under the title: precise location on for this walk (or run), or, while it is off, that it is
    /// off and nothing is recording (owner 2026-12-01).
    static func preciseLine(kind: WorldWalkRecorder.Kind, isPrecise: Bool) -> LocalizedStringResource {
        switch (kind, isPrecise) {
        case (.walk, true): precise
        case (.run, true): preciseRun
        case (.walk, false): preciseOff
        case (.run, false): preciseOffRun
        }
    }

    /// The distance as the person's region writes a road distance ("0.6 km", "0.4 mi").
    static func distance(_ metres: Double) -> String {
        Measurement(value: max(0, metres), unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.significantDigits(1...2))))
    }

    /// What VoiceOver reads: the distance in 100 m steps, so it changes every 100 m, not every reading; while precise
    /// location is off, that it is off and nothing is recording comes after it.
    static func spoken(_ metres: Double, kind: WorldWalkRecorder.Kind = .walk, isPrecise: Bool = true) -> String {
        let stepped = (max(0, metres) / 100).rounded(.down) * 100
        let distance = Measurement(value: stepped, unit: UnitLength.meters)
            .formatted(.measurement(width: .wide, usage: .road, numberFormatStyle: .number.precision(.significantDigits(1...2))))
        guard isPrecise else { return spokenOff(distance, kind: kind) }
        guard kind == .walk else {
            return String(localized: "worldWalk.spoken.run", defaultValue: "Running, \(distance)",
                          comment: "World Home walk bar, VoiceOver: the run so far, e.g. 'Running, 0.6 kilometres'")
        }
        return String(localized: "worldWalk.spoken", defaultValue: "Walking together, \(distance)",
                      comment: "World Home walk bar, VoiceOver: the walk so far, e.g. 'Walking together, 0.6 kilometres'")
    }

    /// What VoiceOver reads while precise location is off: the walk so far, then that nothing is recording.
    private static func spokenOff(_ distance: String, kind: WorldWalkRecorder.Kind) -> String {
        guard kind == .walk else {
            return String(localized: "worldWalk.spoken.off.run", defaultValue: "Running, \(distance). Precise location is off, so this run isn't recording.",
                          comment: "World Home walk bar, VoiceOver, while precise location is off during a run: the run so far, then that it isn't recording")
        }
        return String(localized: "worldWalk.spoken.off", defaultValue: "Walking together, \(distance). Precise location is off, so this walk isn't recording.",
                      comment: "World Home walk bar, VoiceOver, while precise location is off during a walk: the walk so far, then that it isn't recording")
    }

    /// The toast's line: "Walk logged · 0.6 km · 12 min".
    static func logged(_ walk: WorldLoggedWalk) -> String {
        let distance = Self.distance(walk.metres)
        if walk.wasSaved { return saved(walk, distance: distance) }
        guard walk.kind == .walk else {
            return String(localized: "worldWalk.logged.run", defaultValue: "Run logged · \(distance) · \(walk.minutes) min",
                          comment: "World Home: the note after a run ends; its distance and minutes")
        }
        return String(localized: "worldWalk.logged", defaultValue: "Walk logged · \(distance) · \(walk.minutes) min",
                      comment: "World Home: the note after a walk ends; its distance and minutes")
    }

    /// The note for a walk an earlier launch saved as Fernlet closed (owner 2026-11-30).
    private static func saved(_ walk: WorldLoggedWalk, distance: String) -> String {
        guard walk.kind == .walk else {
            return String(localized: "worldWalk.saved.run", defaultValue: "Your run was saved when Fernlet closed · \(distance) · \(walk.minutes) min",
                          comment: "World Home: the note after Fernlet reopens on a run it closed during and logged; its distance and minutes")
        }
        return String(localized: "worldWalk.saved", defaultValue: "Your walk was saved when Fernlet closed · \(distance) · \(walk.minutes) min",
                      comment: "World Home: the note after Fernlet reopens on a walk it closed during and logged; its distance and minutes")
    }
}
