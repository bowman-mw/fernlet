// HouseholdHouseRoomLayout.swift
// Fernlet
//
// Where things stand in the house's room (step 4a), in the drawing's own pixels (`room()` in `s4_common.js`): 100 wide, the wall
// above, the floor below. The grid's eight columns share the width; row 0 is the wall between the floor line and the top, rows 1 to
// 3 split the floor from the back to the front. A thing stands with its foot on the bottom of its spot (a wall thing hangs in the
// middle of the wall), and is drawn at two of the room's pixels per sprite pixel, as the drawing draws it. People stand on fixed
// spots in the order they joined, eight at most.

import CoreGraphics
import FernletHousehold
import FernletLook

/// The room's geometry, the same on every device.
nonisolated struct HouseholdHouseRoomLayout: Equatable, Sendable {
    /// The drawing's width in its own pixels.
    static let width: CGFloat = 100
    /// How many of the room's pixels one sprite pixel of a thing covers.
    static let thingScale: CGFloat = 2

    /// The drawing's height: a little taller at accessibility sizes, as the drawings are.
    let height: CGFloat

    /// The room, `height` pixels tall.
    init(height: CGFloat) { self.height = height }

    /// The room at the person's text size.
    init(accessibilitySize: Bool) { self.init(height: accessibilitySize ? 76 : 72) }

    /// The row where the wall meets the floor.
    var floor: CGFloat { (height * 0.45).rounded() }

    /// One floor row's depth.
    private var band: CGFloat { (height - floor) / 3 }

    /// The spot's own area, in the drawing's pixels: its tap target and its square of the grid.
    func rect(_ spot: HouseholdHouseSpot) -> CGRect {
        let columnWidth = Self.width / CGFloat(HouseholdHouseSpot.columns)
        let x = CGFloat(spot.col) * columnWidth
        guard !spot.isWall else { return CGRect(x: x, y: 2, width: columnWidth, height: floor - 4) }
        return CGRect(x: x, y: floor + CGFloat(spot.row - 1) * band, width: columnWidth, height: band)
    }

    /// Where `thing` stands on `spot`: its frame in the drawing's pixels. Centred on the column and kept inside the room; on the
    /// floor its foot on the spot's bottom; on the wall a shelf stands on the skirting and a picture hangs high, as the drawing has them.
    func frame(of thing: HouseholdHouseThing, on spot: HouseholdHouseSpot) -> CGRect {
        let sprite = HouseholdHouseSprites.sprite(thing), area = rect(spot)
        let size = CGSize(width: CGFloat(sprite.width) * Self.thingScale, height: CGFloat(sprite.height) * Self.thingScale)
        let top: CGFloat = switch (spot.isWall, thing) {
        case (true, .shelf): floor - 2 - size.height
        case (true, _): 8
        case (false, _): area.maxY - 1 - size.height
        }
        let left = spot.isWall ? Self.wallCentre(of: spot) - size.width / 2 : min(max(0, area.midX - size.width / 2), Self.width - size.width)
        return CGRect(x: left.rounded(), y: top.rounded(), width: size.width, height: size.height)
    }

    /// The window panes' inner edges in the drawing (`win(6, …)` and `win(70, …)`, 24 wide): wall things hang between them.
    static let between: ClosedRange<CGFloat> = 30 ... 70

    /// The middle of a wall spot: the wall between the windows shared evenly by its spots, so a picture or a shelf (18 wide)
    /// covers neither a window nor its neighbour.
    static func wallCentre(of spot: HouseholdHouseSpot) -> CGFloat {
        let count = CGFloat(HouseholdHouseSpot.wallColumns.count), index = CGFloat(spot.col - HouseholdHouseSpot.wallColumns.lowerBound)
        return between.lowerBound + (between.upperBound - between.lowerBound) * (index + 0.5) / count
    }

    /// Where the people stand, in the order they joined: the middle of each one's feet. The first four as the drawing has them.
    var people: [CGPoint] {
        [CGPoint(x: 16, y: floor + 9), CGPoint(x: 50, y: height - 6), CGPoint(x: 73, y: height - 12), CGPoint(x: 31, y: height - 4),
         CGPoint(x: 89, y: height - 4), CGPoint(x: 60, y: floor + 8), CGPoint(x: 6, y: height - 9), CGPoint(x: 38, y: floor + 11)]
    }

    /// Where `count` people stand: somebody alone in the middle at the front, as the drawing of living alone has them (`h1`).
    func people(count: Int) -> [CGPoint] {
        count == 1 ? [people[1]] : Array(people.prefix(max(0, count)))
    }

    /// Where pets stand (step 4b): the middle of each one's feet, in the order they were added. The first four where the drawing
    /// has them (`room()`'s `[24, 84, 56, 4]`, 16 wide, on the front row); the fifth and sixth further back, between the people.
    var pets: [CGPoint] {
        [CGPoint(x: 32, y: height - 3), CGPoint(x: 92, y: height - 3), CGPoint(x: 64, y: height - 3), CGPoint(x: 12, y: height - 3),
         CGPoint(x: 84, y: floor + 12), CGPoint(x: 41, y: floor + 13)]
    }

    /// The two windows.
    static let windows = [CGRect(x: 6, y: 6, width: 24, height: 20), CGRect(x: 70, y: 6, width: 24, height: 20)]
}

/// The room as one screen draws it: how big one of its pixels is, what is cut at the edges, and what shows. Everything is placed on
/// whole screen pixels, so no line shows between two of a sprite's (owner, 2026-12-17).
nonisolated struct HouseholdHouseRoomView: Equatable, Sendable {
    /// One pixel of the room, in points: a whole number of the screen's pixels.
    let cell: CGFloat
    /// What is cut at the left and at the top, in points.
    let cut: CGSize
    /// What shows inside the frame, in the room's pixels (whole ones).
    let shown: CGRect
    /// The screen's pixels in one of the room's.
    private let devicePixels: CGFloat

    /// The room over `size` points at `displayScale`, inside a frame `frame` points wide. It is as wide as `size` or a little wider;
    /// the same is cut left and right, and at the top no more than the bare wall there.
    init(size: CGSize, displayScale: CGFloat, layout: HouseholdHouseRoomLayout, frame: CGFloat) {
        let scale = max(1, displayScale)
        devicePixels = max(1, (size.width * scale / HouseholdHouseRoomLayout.width).rounded(.up))
        cell = devicePixels / scale
        let spareWidth = max(0, cell * HouseholdHouseRoomLayout.width - size.width), spareHeight = max(0, cell * layout.height - size.height)
        func whole(_ points: CGFloat) -> CGFloat { (points * scale).rounded(.down) / scale }
        cut = CGSize(width: whole(spareWidth / 2), height: whole(min(spareHeight, 3 * cell)))
        let left = ((cut.width + frame) / cell).rounded(.up), top = ((cut.height + frame) / cell).rounded(.up)
        let right = ((cut.width + size.width - frame) / cell).rounded(.down)
        let bottom = ((cut.height + size.height - frame) / cell).rounded(.down)
        shown = CGRect(x: left, y: top, width: max(0, right - left), height: max(0, bottom - top))
    }

    /// `frame` moved inside what shows, by whole pixels of the room.
    func kept(_ frame: CGRect) -> CGRect {
        var kept = frame
        kept.origin.x = max(shown.minX, min(frame.minX, shown.maxX - frame.width))
        kept.origin.y = max(shown.minY, min(frame.minY, shown.maxY - frame.height))
        return kept
    }

    /// Half a companion's width, in the room's pixels (its body is 20 wide).
    private static let halfPerson: CGFloat = 10

    /// The middle of somebody's feet, moved so that the whole of them shows.
    func kept(feet: CGPoint) -> CGPoint {
        CGPoint(x: max(shown.minX + Self.halfPerson, min(feet.x, shown.maxX - Self.halfPerson)), y: min(feet.y, shown.maxY - 1))
    }

    /// Where a pet `columns` by `rows` sprite pixels stands, its feet at `foot`, about `size` of the room's pixels to each of its own:
    /// drawn and placed on whole screen pixels, whatever its size, and kept inside what shows.
    func petFrame(columns: Int, rows: Int, size: CGFloat, foot: CGPoint) -> CGRect {
        let pixel = max(1, (devicePixels * size).rounded()) / devicePixels
        let width = CGFloat(columns) * pixel, height = CGFloat(rows) * pixel
        func whole(_ value: CGFloat) -> CGFloat { (value * devicePixels).rounded() / devicePixels }
        return kept(CGRect(x: whole(foot.x - width / 2), y: whole(foot.y - height), width: width, height: height))
    }
}
