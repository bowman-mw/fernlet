//
//  RowingLogEditor.swift
//  Fernlet
//
//  A row on a rowing machine, entered the way the monitor shows it (owner's picks 2026-12-11): time
//  to the tenth of a second and meters, whatever the mi/km setting, with the /500 m split worked out
//  and shown, never typed. One piece, or a set of pieces with rest between them. Used by the Log
//  sheet's Rowing activity, the Edit sheet, and the guided runner's finish (`RowingLogSheet`).
//

import SwiftUI
import FernletDomainModel
import FernletUI

/// One piece's two fields as typed, before they are read into a ``RowingPiece``.
struct RowingPieceDraft: Identifiable, Equatable {
    /// Identity for the piece rows; never stored.
    let id: UUID
    /// The time as typed ("3:45.2").
    var time: String
    /// The meters as typed ("1000").
    var meters: String

    init(id: UUID = UUID(), time: String = "", meters: String = "") {
        self.id = id
        self.time = time
        self.meters = meters
    }

    /// Whether either field has anything typed in it.
    var hasInput: Bool {
        !RowingLogDraft.isBlank(time) || !RowingLogDraft.isBlank(meters)
    }

    /// The piece these fields describe, or nil until both read as a valid time and distance.
    var piece: RowingPiece? {
        guard let seconds = RowingClock.seconds(from: time), let meters = RowingLogDraft.meters(from: meters) else {
            return nil
        }
        let piece = RowingPiece(seconds: seconds, meters: meters)
        return piece.isValid ? piece : nil
    }
}

/// The rowing fields of a sheet as typed: one piece's time and meters, or a set of pieces with the
/// rest between them. ``log`` reads them into a ``RowingLog``.
///
/// A pure value, so the sheets keep it in `@State` and the rules are testable without SwiftUI.
struct RowingLogDraft: Equatable {
    /// The fewest pieces an interval row starts with, and the fewest it may have.
    static let minimumIntervalPieces = 2
    /// Pieces an interval row starts with.
    static let startingIntervalPieces = 4

    /// Whether the row is a set of pieces rather than one.
    var isIntervals = false
    /// The single piece's fields.
    var single = RowingPieceDraft()
    /// How each interval piece was set, which decides what a new piece copies from the one before.
    var pieceKind: RowingPieceKind = .distance
    /// The interval pieces, at most ``RowingLog/maxPieces``.
    var pieces: [RowingPieceDraft] = []
    /// The rest between interval pieces as typed ("2:00").
    var rest = ""

    init() {}

    /// The draft for a stored log, so the Edit sheet opens on what was saved.
    init(log: RowingLog?) {
        guard let log, !log.isEmpty else { return }
        let drafts = log.pieces.prefix(RowingLog.maxPieces).map {
            RowingPieceDraft(time: RowingClock.text(seconds: $0.seconds), meters: String($0.meters))
        }
        if log.isIntervals {
            isIntervals = true
            pieces = Array(drafts)
            pieceKind = log.pieceKind ?? .distance
            rest = log.restSeconds.map(RowingClock.restText(seconds:)) ?? ""
        } else if let first = drafts.first {
            single = first
        }
    }

    /// The draft "Log it again" starts from: the same setup as `log` — one piece or intervals, how
    /// many, how each was set and the rest between — with the part that was set kept (a distance
    /// piece's meters, a time piece's time) and the part that was rowed left to fill in.
    init(repeating log: RowingLog?) {
        guard let log, !log.isEmpty else { return }
        guard log.isIntervals else {
            single = RowingPieceDraft(meters: String(log.totalMeters))
            return
        }
        isIntervals = true
        pieceKind = log.pieceKind ?? .distance
        rest = log.restSeconds.map(RowingClock.restText(seconds:)) ?? ""
        pieces = log.pieces.prefix(RowingLog.maxPieces).map { piece in
            switch pieceKind {
            case .distance: RowingPieceDraft(meters: String(piece.meters))
            case .time: RowingPieceDraft(time: RowingClock.text(seconds: piece.seconds))
            }
        }
    }

    /// Meters as typed: a whole number above zero, grouping allowed ("2,000"); nil otherwise.
    static func meters(from text: String) -> Int? {
        guard let value = LocaleTolerantNumber.int(from: text), value > 0, value <= RowingLog.maxPieceMeters else {
            return nil
        }
        return value
    }

    /// The row as typed, or nil while nothing reads as a full piece. Interval pieces missing a time
    /// or meters are left out; a single piece needs both.
    var log: RowingLog? {
        if isIntervals {
            let read = pieces.prefix(RowingLog.maxPieces).compactMap(\.piece)
            guard !read.isEmpty else { return nil }
            let restSeconds = RowingClock.seconds(from: rest).map { Int($0.rounded()) }
            return RowingLog(pieces: read, restSeconds: restSeconds, pieceKind: pieceKind)
        }
        guard let piece = single.piece else { return nil }
        return RowingLog(pieces: [piece])
    }

    /// Minutes the single piece's typed time stands for, for a row logged without its meters: the
    /// workout still keeps the time. Nil for intervals or no readable time.
    var minutesWithoutMeters: Int? {
        guard !isIntervals, log == nil, let seconds = RowingClock.seconds(from: single.time) else { return nil }
        return max(1, Int((seconds / 60).rounded()))
    }

    /// The minutes a row logged on the Log sheet keeps: the pieces' session when they read, else
    /// a lone piece's time typed without its meters. Nil while there is no readable time — the
    /// sheet's hidden Duration field never stands in for it.
    var loggedMinutes: Int? {
        log?.durationMinutes ?? minutesWithoutMeters
    }

    /// Whether something typed would be left out of the save: an interval piece with only one of
    /// its two fields (or one that does not read), a rest that does not read as a time, or a lone
    /// piece missing a field — except, with `allowingTimeOnly`, a lone piece's time on its own.
    func isIncomplete(allowingTimeOnly: Bool) -> Bool {
        if isIntervals {
            let halfPiece = pieces.prefix(RowingLog.maxPieces).contains { $0.hasInput && $0.piece == nil }
            return halfPiece || (!Self.isBlank(rest) && RowingClock.seconds(from: rest) == nil)
        }
        guard single.hasInput, single.piece == nil else { return false }
        return !(allowingTimeOnly && Self.isBlank(single.meters) && RowingClock.seconds(from: single.time) != nil)
    }

    /// Whether the Log sheet can save this row: nothing half-filled, and a readable time.
    var isReadyToLog: Bool {
        !isIncomplete(allowingTimeOnly: true) && loggedMinutes != nil
    }

    /// Whether `text` is empty once trimmed.
    static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Whether anything has been typed.
    var hasInput: Bool {
        let typed = [single.time, single.meters, rest] + pieces.flatMap { [$0.time, $0.meters] }
        return typed.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Switches between one piece and intervals. Intervals start with
    /// ``startingIntervalPieces`` pieces (the first one seeded from the single piece); going back
    /// keeps the first interval piece as the single one when the single fields are empty.
    mutating func setIntervals(_ on: Bool) {
        guard on != isIntervals else { return }
        isIntervals = on
        if on, pieces.isEmpty {
            pieces = [single]
            setPieceCount(Self.startingIntervalPieces)
        } else if !on, single.time.isEmpty, single.meters.isEmpty, let first = pieces.first {
            single = RowingPieceDraft(time: first.time, meters: first.meters)
        }
    }

    /// Sets how many interval pieces there are, within ``minimumIntervalPieces`` …
    /// ``RowingLog/maxPieces``. A new piece copies the fixed part of the one before it (its meters
    /// for distance pieces, its time for time pieces), so "4 × 1000 m" asks only for the times.
    mutating func setPieceCount(_ count: Int) {
        let target = min(max(count, Self.minimumIntervalPieces), RowingLog.maxPieces)
        if pieces.count > target {
            pieces = Array(pieces.prefix(target))
            return
        }
        for _ in pieces.count..<target {
            let last = pieces.last ?? RowingPieceDraft()
            switch pieceKind {
            case .distance: pieces.append(RowingPieceDraft(meters: last.meters))
            case .time: pieces.append(RowingPieceDraft(time: last.time))
            }
        }
    }
}

/// The words the rowing fields draw: a split, a total, a piece's place.
enum RowingWords {
    /// "1:53.1 /500 m" — a split as the monitor writes it, with its unit.
    static func split(_ seconds: Double) -> Text {
        Text("\(RowingClock.text(seconds: seconds)) /\u{2060}500\u{00A0}m",
             comment: "A rowing split: the time per 500 meters, as an erg monitor writes it (1:53.1 /\u{2060}500\u{00A0}m).")
    }

    /// "2,000 m" — meters in the device's own number format.
    static func meters(_ meters: Int) -> Text {
        Text("\(meters) m", comment: "A rowing distance in meters (2,000 m).")
    }

    /// The row's one-line summary: meters, time and split for one piece ("2,000 m · 7:32.4 ·
    /// 1:53.1 /500 m"); for intervals the pieces, the time working and the average split.
    static func summary(_ log: RowingLog) -> Text {
        let time = RowingClock.text(seconds: log.workSeconds)
        let split = log.averageSplitSeconds.map { RowingClock.text(seconds: $0) } ?? ""
        if log.isIntervals {
            return Text("\(log.pieces.count) pieces · \(log.totalMeters) m · \(time) rowing · \(split) /\u{2060}500\u{00A0}m average",
                        comment: "Summary of an interval row: number of pieces, total meters, time spent rowing (rests left out), average split per 500 m.")
        }
        return Text("\(log.totalMeters) m · \(time) · \(split) /\u{2060}500\u{00A0}m",
                    comment: "Summary of a single rowing piece: meters, time, split per 500 m.")
    }

    /// One interval piece's line: "1 · 1,000 m · 3:45.0 · 1:52.5 /500 m".
    static func pieceLine(_ piece: RowingPiece, number: Int) -> Text {
        let split = piece.splitSeconds.map { RowingClock.text(seconds: $0) } ?? ""
        return Text("\(number) · \(piece.meters) m · \(RowingClock.text(seconds: piece.seconds)) · \(split) /\u{2060}500\u{00A0}m",
                    comment: "One rowing interval piece: its number, meters, time, split per 500 m.")
    }

    /// The rest between interval pieces: "Rest 2:00 between pieces".
    static func rest(_ seconds: Int) -> Text {
        Text("Rest \(RowingClock.restText(seconds: seconds)) between pieces",
             comment: "The rest between rowing interval pieces, as minutes:seconds.")
    }
}

/// The rowing fields: One piece or Intervals; a time to the tenth and meters for each piece; and
/// the /500 m split worked out under them, never typed.
///
/// Intervals add how each piece was set (Distance or Time), how many pieces (2 to 30), and the rest
/// between them; each piece shows its own split, and the totals — meters, time rowing, the average
/// split — are summed from the pieces. Matches the Log sheet's field idiom (`SheetField`, the framed
/// segmented control and stepper).
struct RowingLogEditor: View {
    @Binding var draft: RowingLogDraft
    /// Prefix for the fields' accessibility identifiers ("activity.rowing", "workout.edit.rowing").
    var identifier: String = "rowing"
    /// Whether a lone piece's time may be saved without its meters (the Log sheet keeps its minutes).
    var allowsTimeOnly = false
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            fields
            if draft.isIncomplete(allowingTimeOnly: allowsTimeOnly) {
                // Save waits while a piece is half-filled, so nothing typed is quietly left out.
                Text("Add both a time and meters to each piece to save.")
                    .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.rowDetail)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                    .accessibilityIdentifier("\(identifier).incomplete")
            }
        }
    }

    /// One piece or Intervals, then the matching fields.
    @ViewBuilder private var fields: some View {
        SheetField("Row") {
            FernletSegmentedPicker("Row", selection: Binding(get: { draft.isIntervals }, set: { draft.setIntervals($0) }),
                                   options: [false, true]) { intervals in
                intervals ? Text("Intervals") : Text("One piece")
            }
            .accessibilityIdentifier("\(identifier).kind")
        }
        if draft.isIntervals {
            RowingIntervalFields(draft: $draft, identifier: identifier)
        } else {
            RowingPieceFields(piece: $draft.single, identifier: "\(identifier).single")
            RowingSplitLine(piece: draft.single.piece)
        }
    }
}

/// One piece's Time and Meters fields, side by side (stacked at accessibility sizes).
struct RowingPieceFields: View {
    @Binding var piece: RowingPieceDraft
    /// Prefix for the two fields' accessibility identifiers.
    var identifier: String

    var body: some View {
        AdaptiveStack(spacing: 12, horizontalAlignment: .leading, verticalAlignment: .top) {
            SheetField("Time (m:ss.t)", namesControl: true) {
                TextField("7:32.4", text: $piece.time, prompt: .fieldPrompt("7:32.4"))
                    .keyboardType(.numbersAndPunctuation)
                    .sheetTextInput(font: .fernlet(.label))
                    .accessibilityIdentifier("\(identifier).time")
            }
            SheetField("Meters", namesControl: true) {
                TextField("2000", text: $piece.meters, prompt: .fieldPrompt("2000"))
                    .keyboardType(.numberPad)
                    .sheetTextInput(font: .fernlet(.label))
                    .accessibilityIdentifier("\(identifier).meters")
            }
        }
    }
}

/// The split under a piece's fields: "Split · 1:53.1 /500 m" once both read, else what it waits for.
struct RowingSplitLine: View {
    /// The piece as read, or nil while its fields are incomplete.
    let piece: RowingPiece?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Group {
            if let split = piece?.splitSeconds {
                Text("Split · \(RowingWords.split(split))")
            } else {
                Text("The split shows once the time and meters are in.")
            }
        }
        .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.rowDetail)
        .foregroundStyle(look?.dim ?? Color.slate)
        .fernletWrappingText()
    }
}

/// The interval fields: how each piece was set, how many, the rest between, every piece's time and
/// meters with its split, and the totals.
struct RowingIntervalFields: View {
    @Binding var draft: RowingLogDraft
    var identifier: String
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetField("Each piece is set by") {
                FernletSegmentedPicker("Each piece is set by", selection: $draft.pieceKind, options: RowingPieceKind.allCases) { kind in
                    switch kind {
                    case .distance: Text("Distance")
                    // Its own key: the catalog's bare "Time" is a clock time ("Hora").
                    case .time: Text(LocalizedStringResource("rowing.pieceKind.time", defaultValue: "Time",
                                                             comment: "Rowing intervals: each piece lasts a set time (8 × 2:00), as opposed to a set distance."))
                    }
                }
                .accessibilityIdentifier("\(identifier).pieceKind")
            }
            FernletStepper("Pieces", value: Binding(get: { draft.pieces.count }, set: { draft.setPieceCount($0) }),
                           in: RowingLogDraft.minimumIntervalPieces...RowingLog.maxPieces, step: 1,
                           display: Text("\(draft.pieces.count)"))
                .titled(Text("Pieces").font(look == nil ? .fernlet(.label) : MoveFont.rowTitle)
                    .foregroundStyle(look?.text ?? Color.bark))
                .accessibilityIdentifier("\(identifier).pieces")
            SheetField("Rest between (m:ss)", namesControl: true) {
                TextField("2:00", text: $draft.rest, prompt: .fieldPrompt("2:00"))
                    .keyboardType(.numbersAndPunctuation)
                    .sheetTextInput(font: .fernlet(.label))
                    .accessibilityIdentifier("\(identifier).rest")
            }
            // Bounded: at most `RowingLog.maxPieces` pieces (`RowingLogDraft.setPieceCount`).
            ForEach(Array(draft.pieces.enumerated()), id: \.element.id) { index, piece in
                RowingPieceRow(piece: binding(for: piece), number: index + 1, identifier: "\(identifier).piece.\(index)")
            }
            RowingTotalsLine(log: draft.log)
        }
    }

    /// A piece's fields by its id, never by index, so a row still leaving as the count drops never
    /// reads past the list.
    private func binding(for piece: RowingPieceDraft) -> Binding<RowingPieceDraft> {
        Binding(get: { draft.pieces.first { $0.id == piece.id } ?? piece },
                set: { updated in
                    guard let at = draft.pieces.firstIndex(where: { $0.id == piece.id }) else { return }
                    draft.pieces[at] = updated
                })
    }
}

/// One interval piece: its number, its two fields, and its own split.
struct RowingPieceRow: View {
    @Binding var piece: RowingPieceDraft
    /// The piece's place, from 1.
    let number: Int
    var identifier: String
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Piece \(number)")
                .font(look == nil ? .fernlet(.label) : MoveFont.rowTitle)
                .foregroundStyle(look?.text ?? Color.bark)
                .accessibilityAddTraits(.isHeader)
            RowingPieceFields(piece: $piece, identifier: identifier)
            RowingSplitLine(piece: piece.piece)
        }
        .padding(12)
        .modifier(MoveInsetCardFrame(cornerRadius: look == nil ? 10 : 12))
    }
}

/// The interval row's totals, summed from the pieces that read: meters, time rowing, average split.
struct RowingTotalsLine: View {
    /// The row as read, or nil while no piece is complete.
    let log: RowingLog?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Group {
            if let log {
                Text("Total · \(RowingWords.summary(log))")
            } else {
                Text("Totals add up as the pieces are filled in.")
            }
        }
        .font(look == nil ? .fernlet(.label) : FernletFramedFont.body)
        .foregroundStyle(look?.text ?? Color.bark)
        .fernletWrappingText()
        .accessibilityIdentifier("rowing.totals")
    }
}

/// A logged row read back on a workout's row in Move: the summary, and for intervals each piece and
/// the rest between them.
struct RowingLogSummary: View {
    let log: RowingLog
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            RowingWords.summary(log)
                .font(look == nil ? .fernlet(.label) : FernletFramedFont.body)
                .foregroundStyle(look?.text ?? Color.bark)
            if log.isIntervals {
                // Bounded: a stored log holds at most `RowingLog.maxPieces` pieces.
                ForEach(Array(log.pieces.enumerated()), id: \.offset) { index, piece in
                    RowingWords.pieceLine(piece, number: index + 1)
                }
                if let rest = log.restSeconds {
                    RowingWords.rest(rest)
                }
            }
        }
        .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.rowDetail)
        .foregroundStyle(look?.dim ?? Color.slate)
        .fernletWrappingText()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("workout.rowing.summary")
    }
}
