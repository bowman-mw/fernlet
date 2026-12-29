import FernletLook
import SwiftUI

#if canImport(UIKit)
import AppServices

/// What the food camera is pointing at (owner, 2026-12-23): its icon and scan window follow this. A
/// barcode and a nutrition label are recognised from the live scanner; anything else is food, because
/// that is what the shutter would make of it, a meal photo.
nonisolated enum FoodCameraSubject: Equatable, Sendable {
    case food
    case barcode
    case label

    /// How long a barcode or label may be out of sight before the icon goes back to food, so a
    /// flickering reading doesn't make it jump.
    static let lingering: Duration = .milliseconds(800)

    /// The pixel icon over the scan window.
    var sprite: WorldSprite {
        switch self {
        case .food: WorldSprites.onigiri
        case .barcode: FoodSprites.barcode
        case .label: FoodSprites.doc
        }
    }

    /// The scan window's shape: a tall one for a label, a wide one for a barcode, a square one for a plate.
    var windowSize: CGSize {
        switch self {
        case .food: CGSize(width: 260, height: 240)
        case .barcode: CGSize(width: 260, height: 170)
        case .label: CGSize(width: 230, height: 280)
        }
    }

    /// The line under the window, drawn and spoken. `isReading` while a label's photo is being read.
    func caption(isReading: Bool) -> LocalizedStringKey {
        switch self {
        case .food: "Point at a barcode or a nutrition label, or take a photo of your meal."
        case .barcode: "Hold still while Fernlet reads the barcode."
        case .label: isReading ? "Reading the label…" : "Fit the whole label in the frame. Fernlet takes the photo by itself."
        }
    }
}

/// One piece of text the live scanner sees, and where: pieces side by side make one row of a label.
nonisolated struct FoodLiveText: Equatable, Sendable {
    let transcript: String
    let top: CGFloat
    let left: CGFloat
    let height: CGFloat

    /// The pieces as a label's lines, top to bottom. Single-line pieces on one row are joined left to
    /// right, so "Protein" and "4g" read as one line; a piece of several lines keeps its own.
    static func lines(from pieces: [FoodLiveText]) -> [String] {
        var rows: [[FoodLiveText]] = []
        for piece in pieces.prefix(FoodLabelCue.maxLines).sorted(by: { $0.middle < $1.middle }) {
            if let last = rows.last?.last, last.sharesRow(with: piece) {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.flatMap { row in
            row.sorted { $0.left < $1.left }.map(\.transcript).joined(separator: " ").components(separatedBy: .newlines)
        }
    }

    private var middle: CGFloat { top + height / 2 }

    private func sharesRow(with other: FoodLiveText) -> Bool {
        guard !transcript.contains("\n"), !other.transcript.contains("\n") else { return false }
        return abs(middle - other.middle) < min(height, other.height) / 2
    }
}

/// Decides when the food camera photographs a nutrition label by itself (owner, 2026-12-23: "take a
/// picture if the nutrition label is fully readable"). The live text is checked twice a second; as soon
/// as it holds the whole label the photo is taken. The live reading can miss what a photo shows, so a
/// label that stays in view gets a photo every three seconds anyway.
struct FoodLabelWatch {
    /// The least time between two checks of the live text, and between two photos of a readable label.
    static let checkInterval: TimeInterval = 0.5
    static let readableInterval: TimeInterval = 1
    /// How long a label that doesn't read whole stays in view before it is photographed anyway.
    static let patience: TimeInterval = 3
    /// How long a label may be out of sight and still count as the same look at it.
    static let gap: TimeInterval = 1
    /// From this photo on, a reading with only some of the numbers is taken: some labels leave one out.
    static let readsBeforePartial = 3

    private var firstSeen: Date?
    private var lastSeen: Date?
    private var lastCheck: Date?
    private var lastPhoto: Date?

    /// Whether to photograph the label now, given the live text.
    mutating func shouldPhotograph(_ lines: [String], now: Date) -> Bool {
        guard FoodLabelCue.looksLikeNutritionLabel(lines) else { return false }
        if let lastSeen, now.timeIntervalSince(lastSeen) > Self.gap { firstSeen = nil }
        lastSeen = now
        let since = firstSeen ?? now
        firstSeen = since
        if let lastCheck, now.timeIntervalSince(lastCheck) < Self.checkInterval { return false }
        lastCheck = now
        let sincePhoto = lastPhoto.map { now.timeIntervalSince($0) } ?? .infinity
        let readable = sincePhoto >= Self.readableInterval && Self.isWhole(NutritionLabelScanner.parse(lines: lines))
        let waited = now.timeIntervalSince(since) >= Self.patience && sincePhoto >= Self.patience
        guard readable || waited else { return false }
        lastPhoto = now
        return true
    }

    /// Whether a reading holds the whole label: its calories, protein, carbs and fat.
    static func isWhole(_ reading: NutritionLabelResult) -> Bool {
        reading.calories != nil && reading.protein != nil && reading.carbs != nil && reading.fat != nil
    }

    /// Whether the photo's reading is good enough to hand back, on the `reads`th photo of this label: the
    /// whole label, or after a few tries what the capture router would take from the shutter.
    static func accepts(_ reading: NutritionLabelResult, reads: Int) -> Bool {
        if isWhole(reading) { return true }
        return reads >= readsBeforePartial && reading.recognizedFieldCount >= FoodCaptureRouter.labelConfidenceFieldFloor
    }
}
#endif
