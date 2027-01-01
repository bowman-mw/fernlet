//
//  WatchTopoPainter.swift
//  Fernlet
//
//  Draws the Apple Watch's topographic map into pictures (watch plan step 10c, build step 8): the ground once for a zoom step
//  and a stretch of ground, as the forest is (`WatchForestPainter`), and the names over it, which go above the person's line.
//  Both are drawn off the main thread; on it a picture is only moved.
//
//  Compiled into the watch app, which shows them, and the iPhone app, whose tests look at them.
//

import CoreText
import SwiftUI

/// The ground of the topographic map, drawn.
nonisolated struct WatchTopoPicture: Sendable {
    /// What a picture is drawn from. Another one needs another picture.
    struct Subject: Hashable, Sendable {
        /// Which cut (``WatchTopoCut/mark``).
        let cut: Data
        let look: WatchTopoScene.Look
        /// Pixels per point.
        let scale: Double
    }

    let subject: Subject
    let frame: WatchForestFrame
    let image: CGImage
    /// What it was drawn from, for the names. Its lines are let go.
    let scene: WatchTopoScene
    /// Who measured the heights, for the credit.
    let sources: Set<WatchTopoHeightSource>

    /// Whether the picture does for `subject` as `camera` shows it.
    func fits(_ subject: Subject, _ camera: WatchMapCamera) -> Bool { self.subject == subject && frame.covers(camera) }
}

/// The names of the topographic map, drawn, and what they were placed for.
nonisolated struct WatchTopoLettering: Sendable {
    /// What names are placed for.
    struct Subject: Hashable, Sendable {
        let picture: WatchTopoPicture.Subject
        let frame: WatchForestFrame
        let room: WatchTopoRoom
        /// How much larger the person's text size makes them.
        let grow: Double
    }

    let subject: Subject
    /// The screen's top left corner on the picture when they were placed.
    let corner: CGPoint
    /// As large as the ground's picture, clear where nothing is written.
    let image: CGImage

    /// How far the person's map may move before names are placed again, in points. Until then they move with the map.
    static let farthest = 20.0

    /// Whether they still do for `subject` with the screen's corner at `corner`.
    func fits(_ subject: Subject, _ corner: CGPoint) -> Bool {
        self.subject == subject && hypot(corner.x - self.corner.x, corner.y - self.corner.y) < Self.farthest
    }
}

/// Draws the topographic map.
nonisolated enum WatchTopoPainter {
    /// The picture of `cut` over `frame`; nil when there is no memory for one.
    static func picture(of cut: WatchTopoCut, _ subject: WatchTopoPicture.Subject, over frame: WatchForestFrame) -> WatchTopoPicture? {
        guard let scene = WatchTopoScene(cut.contents, over: frame, look: subject.look), let context = context(frame, subject.scale) else { return nil }
        drawGround(scene, frame, in: context)
        fill(scene.woods, WatchTopoInk.woods, in: context)
        fill(scene.water, WatchTopoInk.water, in: context)
        context.setLineJoin(.round)
        for layer in WatchTopoInk.layers(at: subject.look.zoom) { stroke(scene.lines[layer.stroke] ?? [], layer.pen, in: context) }
        return context.makeImage().map {
            WatchTopoPicture(subject: subject, frame: frame, image: $0, scene: scene.withoutLines, sources: cut.contents.sources)
        }
    }

    /// The names of `picture` for a screen whose top left corner lies at `corner` of it.
    static func lettering(on picture: WatchTopoPicture, _ subject: WatchTopoLettering.Subject, corner: CGPoint) -> WatchTopoLettering? {
        guard let context = context(subject.frame, subject.picture.scale) else { return nil }
        let words = WatchTopoWordPlacer(picture.scene, room: subject.room, corner: corner, grow: subject.grow, measure: width)
        for peak in words.peaks { drawPeak(at: peak, in: context) }
        for word in words.placed { draw(word, in: context) }
        return context.makeImage().map { WatchTopoLettering(subject: subject, corner: corner, image: $0) }
    }

    /// A clear sheet over `frame`, measured in points with y down.
    private static func context(_ frame: WatchForestFrame, _ scale: Double) -> CGContext? {
        let wide = (frame.width * scale).rounded(.up), high = (frame.height * scale).rounded(.up)
        guard (1...4_096).contains(wide), (1...4_096).contains(high), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(wide), height: Int(high), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: high)
        context.scaleBy(x: scale, y: -scale)
        return context
    }

    // MARK: The ground

    /// Paper where there is a map, and faint slanted lines where there is none. The lines lie still on the ground: they start
    /// from the same place whatever the picture covers.
    private static func drawGround(_ scene: WatchTopoScene, _ frame: WatchForestFrame, in context: CGContext) {
        context.setFillColor(colour(WatchTopoInk.plain))
        context.fill(CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
        let every = WatchTopoInk.slantEvery, slants = CGMutablePath()
        let start = -((frame.minX - frame.minY) * frame.perUnit).truncatingRemainder(dividingBy: every)
        for x in stride(from: start - frame.height - every, through: frame.width, by: every) {
            slants.addLines(between: [CGPoint(x: x, y: 0), CGPoint(x: x + frame.height, y: frame.height)])
        }
        context.addPath(slants)
        context.setStrokeColor(colour(WatchTopoInk.slant))
        context.setLineWidth(WatchTopoInk.slantWidth)
        context.strokePath()
        // On whole pixels, so no seam shows where two pieces of the map meet.
        context.setShouldAntialias(false)
        context.setFillColor(colour(WatchTopoInk.ground))
        for part in scene.paper { context.fill(part) }
        context.setShouldAntialias(true)
    }

    /// Woods or water. The thin line of the same colour closes the seam where an area was cut in two.
    private static func fill(_ areas: [[[CGPoint]]], _ ink: UInt32, in context: CGContext) {
        context.setFillColor(colour(ink))
        context.setStrokeColor(colour(ink))
        context.setLineWidth(0.6)
        for rings in areas {
            for ring in rings {
                context.addLines(between: ring)
                context.closePath()
            }
            context.drawPath(using: .eoFillStroke)
        }
    }

    private static func stroke(_ runs: [[CGPoint]], _ pen: WatchTopoPen, in context: CGContext) {
        guard !runs.isEmpty else { return }
        let path = CGMutablePath()
        for run in runs { path.addLines(between: run) }
        context.saveGState()
        context.addPath(path)
        context.setAlpha(pen.opacity)
        context.setStrokeColor(colour(pen.colour))
        context.setLineWidth(pen.width)
        context.setLineCap(pen.dashes.isEmpty ? .round : .butt)
        context.setLineDash(phase: 0, lengths: pen.dashes.map { CGFloat($0) })
        context.strokePath()
        context.restoreGState()
    }

    // MARK: The names

    /// A little stepped mountain in whole pixels, with a light rim.
    private static func drawPeak(at spot: CGPoint, in context: CGContext) {
        let x: Double = spot.x.rounded(), y: Double = spot.y.rounded()
        // Six steps, from the narrow top down.
        let steps: [CGRect] = (1...6).map { step in
            let half: Double = 0.75 * Double(step), top: Double = y - 6 + 1.5 * Double(step)
            return CGRect(x: x - half, y: top, width: 2 * half, height: 1.5)
        }
        context.setFillColor(colour(WatchTopoInk.cream))
        for step in steps { context.fill(step.insetBy(dx: -1.2, dy: -1.2)) }
        context.setFillColor(colour(WatchTopoInk.bark))
        for step in steps { context.fill(step) }
    }

    /// Words with a light rim, or a sign on its plate.
    private static func draw(_ word: WatchTopoPlaced, in context: CGContext) {
        let isSign = word.look == .name(.sign), ink = ink(of: word.look)
        if isSign {
            let plate = CGPath(roundedRect: word.box, cornerWidth: 4, cornerHeight: 4, transform: nil)
            context.addPath(plate)
            context.setFillColor(colour(WatchTopoInk.route))
            context.fillPath()
            context.addPath(plate)
            context.setStrokeColor(colour(WatchTopoInk.cream))
            context.setLineWidth(1)
            context.strokePath()
        }
        let apart = word.size * WatchTopoWordPlacer.lineHeight, first = word.box.midY - apart * Double(word.lines.count - 1) / 2
        // Letters are drawn y up, on a sheet that is y down.
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for (index, text) in word.lines.enumerated() {
            let line = line(text, word.size), size = measured(line)
            let base = CGPoint(x: word.box.midX - size.width / 2, y: first + apart * Double(index) + (size.ascent - size.descent) / 2)
            if !isSign {
                context.setTextDrawingMode(.stroke)
                context.setStrokeColor(colour(WatchTopoInk.cream))
                context.setLineWidth(3.2)
                context.textPosition = base
                CTLineDraw(line, context)
            }
            context.setTextDrawingMode(.fill)
            context.setFillColor(colour(ink))
            context.textPosition = base
            CTLineDraw(line, context)
        }
    }

    private static func ink(of look: WatchTopoPlaced.Look) -> UInt32 {
        switch look {
        case .peak: WatchTopoInk.bark
        case .name(.sign): WatchTopoInk.white
        case .name(.route): WatchTopoInk.route
        case .name(.trail): WatchTopoInk.trail
        case .name(.park): WatchTopoInk.park
        case .name(.height): WatchTopoInk.boldContour
        }
    }

    /// How wide `text` is in the map's letters of `size` points.
    static func width(of text: String, size: Double) -> Double { measured(line(text, size)).width }

    private static func line(_ text: String, _ size: Double) -> CTLine {
        let font = CTFontCreateWithName("DMSans-Bold" as CFString, size, nil)
        let look: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: look))
    }

    private static func measured(_ line: CTLine) -> (width: Double, ascent: Double, descent: Double) {
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        return (width, ascent, descent)
    }

    private static func colour(_ ink: UInt32) -> CGColor { NatureFogPalette.color(rgb: ink) }
}
