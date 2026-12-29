// WidgetCompanionSprite.swift
// FernletWidgets
//
// The view that draws the pixel companion (`WidgetPixelCompanion.swift`) on the iPhone's widgets, in its colours or in
// one, with the asleep "z" or a feeling's motif beside it. In a file of its own since watch plan step 11: the Apple
// Watch's widgets compile the painter and draw it themselves, and no feeling may reach them.

import SwiftUI

/// How the companion is painted for one surface.
enum WidgetCompanionInk: Equatable {
    /// Its own colours, over the soft ground shadow.
    case color
    /// One colour, by the approved thin-outline rule (phone test W-11, the twin's
    /// ``WidgetCompanionGrid/takesOneColour(frameX:y:)``): the face, the glasses and the flower's centre
    /// cut out, and a 1-pixel cut line wherever a worn piece meets the body or a piece under it. The
    /// Lock Screen and the tinted and clear Home Screens (white, which iOS tints), or the placeholder's
    /// pale ghost.
    case silhouette(UInt32)
}

/// The companion as a pixel sprite in its 24 × 24 item frame, with the asleep "z" or a feeling's motif
/// beside it — what every widget family draws.
///
/// One `Canvas`, hidden from VoiceOver: each family labels the element around it.
struct WidgetCompanionSprite: View {
    let grid: WidgetCompanionGrid
    /// Points per sprite pixel.
    var scale: CGFloat = 3
    var ink: WidgetCompanionInk = .color
    /// Draws the pixel "z" at the top right (asleep).
    var showsZee = false
    /// A feeling's motif beside the head (owner's Q37; never with the "z"), where the twin's
    /// ``WidgetCompanionMotifPlacement`` puts it (Refinements group 16).
    var motif: WidgetFeelingMotif? = nil
    /// Moves the companion right as far as the motif reaches past the frame when it goes to the top-left
    /// corner, so it stays clear of the widget's rounded corner: the small card only (group 16).
    var makesRoomForALeftMotif = false
    @Environment(\.redactionReasons) private var redaction

    /// The sprite's size at `scale`: the whole item frame, so a drawn piece never clips.
    static func size(scale: CGFloat) -> CGSize {
        CGSize(width: CGFloat(WidgetCompanionGrid.frameWidth) * scale, height: CGFloat(WidgetCompanionGrid.frameHeight) * scale)
    }

    var body: some View {
        // A Canvas is not redacted by iOS on its own: under the privacy reason (a locked Lock Screen,
        // StandBy) the companion gives way to a round placeholder, so its state face never shows.
        let hidden = redaction.contains(.privacy)
        let placement = hidden || showsZee ? nil : motifPlacement
        Group {
            if hidden {
                Circle().fill(.tertiary).padding(scale * 4)
            } else {
                canvas
            }
        }
        .frame(width: Self.size(scale: scale).width, height: Self.size(scale: scale).height)
        .overlay(alignment: .topTrailing) {
            if showsZee && !hidden {
                // Where it sat beside the 20 × 22 body before the frame grew round it.
                WidgetSpriteView(sprite: WidgetSprites.zee, scale: scale, paint: zeePaint)
                    .offset(x: scale * 2.5, y: scale)
            }
        }
        .overlay(alignment: .topLeading) {
            if let motif, let placement {
                // Top right, 3 pixels past the frame; top left, mirrored, beside a worn piece; or behind.
                // Behind, the placement has already cleared the cells the companion hides.
                WidgetSpriteView(sprite: WidgetSprite(rows: placement.rows, palette: motif.sprite.palette), scale: scale,
                                 paint: motifPaint)
                    .offset(x: CGFloat(placement.x) * scale, y: 0)
            }
        }
        .padding(.leading, leftRoom(placement))
        .accessibilityHidden(true)
    }

    /// Where the motif goes on this grid and surface, or nil without one. The twinkle never moves.
    private var motifPlacement: WidgetCompanionMotifPlacement? {
        guard let motif else { return nil }
        return WidgetCompanionMotifPlacement(rows: motif.sprite.rows, on: grid, movable: motif != .twinkle,
                                             oneColour: ink != .color)
    }

    /// The small card's room for a motif at the top left: as far as it reaches past the frame.
    private func leftRoom(_ placement: WidgetCompanionMotifPlacement?) -> CGFloat {
        guard makesRoomForALeftMotif, let placement, placement.spot == .topLeft else { return 0 }
        return CGFloat(-placement.x) * scale
    }

    /// A motif as drawn, or in one colour with its bubble's paper dropped out.
    private var motifPaint: WidgetSpritePaint {
        if case .silhouette(let hex) = ink { return .clearingPaper(hex) }
        return .plain
    }

    private var zeePaint: WidgetSpritePaint {
        if case .silhouette(let hex) = ink { return .solid(hex) }
        return .plain
    }

    private var canvas: some View {
        Canvas { context, _ in
            let originX = CGFloat(WidgetCompanionGrid.frameX), originY = CGFloat(WidgetCompanionGrid.frameY)
            if ink == .color {
                context.fill(Path(CGRect(x: (originX + 5) * scale, y: (originY + 21) * scale, width: 10 * scale, height: scale)),
                             with: .color(Color(.sRGB, red: 40 / 255, green: 22 / 255, blue: 8 / 255, opacity: 0.28)))
            }
            for y in 0..<WidgetCompanionGrid.frameHeight {
                for x in 0..<WidgetCompanionGrid.frameWidth {
                    guard let hex = paintedColour(x: x, y: y) else { continue }
                    context.fill(Path(CGRect(x: CGFloat(x) * scale, y: CGFloat(y) * scale, width: scale, height: scale)),
                                 with: .color(Color(widgetRGB: hex)))
                }
            }
        }
    }

    /// A frame cell's colour on this surface: its own, or the one colour where the twin's rule fills it.
    private func paintedColour(x: Int, y: Int) -> UInt32? {
        guard let cell = grid.frameColor(x: x, y: y) else { return nil }
        switch ink {
        case .color: return cell
        case .silhouette(let hex): return grid.takesOneColour(frameX: x, y: y) ? hex : nil
        }
    }
}
