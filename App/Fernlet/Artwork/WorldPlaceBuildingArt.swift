import Foundation
import WorldMapStore

/// The little buildings kept places stand as on the map (owner-approved draft 3, 2026-12-01: "I like the new
/// icons"), key for key from the design page's own tables: the three bodies (`BODY.shop`, `BODY.hall`,
/// `BODY.studio`, 19 × 14), the 13-wide board on two posts with an 11 × 9 cream picture (`buildingRows`),
/// the board's ink emblems (`S`, centred as `emblem()` does), and each kind's wall and awning (`KINDS`,
/// `WALL`, `AWN`). Awning stripes are two pixels wide.
nonisolated enum WorldPlaceBuildingArt {
    /// A building's wall colour (`WALL`). The raw values are frozen tokens (the person's picks keep them).
    enum Wall: String, CaseIterable, Sendable {
        case cream, sage, butter, rose, sky, stone

        /// The colour, as `0xRRGGBB`.
        var rgb: UInt32 {
            switch self {
            case .cream: 0xF2E3C2
            case .sage: 0xCFE0BE
            case .butter: 0xF6E3A8
            case .rose: 0xF2CFC0
            case .sky: 0xCFE0EE
            case .stone: 0xD8D2C8
            }
        }
    }

    /// A shop's awning colour (`AWN`); the stripes between are cream. The raw values are frozen tokens.
    enum Awning: String, CaseIterable, Sendable {
        case red, green, blue, gold, pink, plum

        /// The colour, as `0xRRGGBB`.
        var rgb: UInt32 {
            switch self {
            case .red: 0xB4573E
            case .green: 0x5E844D
            case .blue: 0x7E9CC4
            case .gold: 0xD9A43A
            case .pink: 0xD98AA0
            case .plum: 0x8A5A8C
            }
        }
    }

    /// The three bodies under the board.
    enum Body: Sendable {
        /// A shop front with a striped awning (every place to eat).
        case shop
        /// A hall with roller doors (gym, boxing).
        case hall
        /// A studio with a rounded roof (yoga, pool).
        case studio

        /// Whether the body has an awning, so its colour shows.
        var hasAwning: Bool { self == .shop }
    }

    /// A building's width in art pixels.
    static let width = 19
    /// The cream of the board and of the awning's stripes.
    static let cream: UInt32 = 0xFFF6E2

    /// What a kind looks like before any neighbour asks for other colours (`KINDS`).
    static func standard(_ building: PlaceBuilding) -> (body: Body, wall: Wall, awning: Awning) {
        switch building {
        case .restaurant: (.shop, .cream, .red)
        case .noodles: (.shop, .butter, .red)
        case .cafe: (.shop, .sage, .green)
        case .pizza: (.shop, .rose, .gold)
        case .bakery: (.shop, .cream, .pink)
        case .bar: (.shop, .stone, .plum)
        case .iceCream: (.shop, .rose, .blue)
        case .gym: (.hall, .stone, .red)
        case .boxing: (.hall, .rose, .red)
        case .yoga: (.studio, .sage, .red)
        case .pool: (.studio, .sky, .red)
        }
    }

    /// The body's rows (`BODY`): k ink, W wall, S awning stripe, b window, d door, y knob, s shutter.
    static func rows(of body: Body) -> [String] {
        switch body {
        case .shop:
            ["kkkkkkkkkkkkkkkkkkk", "kWWWWWWWWWWWWWWWWWk", "kWWWWWWWWWWWWWWWWWk", "SSSSSSSSSSSSSSSSSSS", "SSSSSSSSSSSSSSSSSSS",
             "SSSSSSSSSSSSSSSSSSS", ".S.S.S.S.S.S.S.S.S.", "kWWWWWWWWWWWWWWWWWk", "kWkkkkkkkWWWkkkkkWk", "kWkbbbbbkWWWkdddkWk",
             "kWkbbbbbkWWWkdddkWk", "kWkbbbbbkWWWkddykWk", "kWkkkkkkkWWWkdddkWk", "kkkkkkkkkkkkkkkkkkk"]
        case .hall:
            ["kkkkkkkkkkkkkkkkkkk", "kWWWWWWWWWWWWWWWWWk", "kWkkkkWWWWWWWkkkkWk", "kWkbbkWWWWWWWkbbkWk", "kWkbbkWWWWWWWkbbkWk",
             "kWkkkkWWWWWWWkkkkWk", "kWWWWWWWWWWWWWWWWWk", "kWWkkkkkkkkkkkkkWWk", "kWWkssssssssssskWWk",
             "kWWkkkkkkkkkkkkkWWk", "kWWkssssssssssskWWk", "kWWkkkkkkkkkkkkkWWk", "kWWkssssssssssskWWk", "kkkkkkkkkkkkkkkkkkk"]
        case .studio:
            ["......kkkkkkk......", "...kkkWWWWWWWkkk...", ".kkWWWWWWWWWWWWWkk.", "kWWWWWWWWWWWWWWWWWk", "kWkkkkWWWWWWWkkkkWk",
             "kWkbbkWWWWWWWkbbkWk", "kWkbbkWWWWWWWkbbkWk", "kWkkkkWWWWWWWkkkkWk", "kWWWWWWkkkkkWWWWWWk", "kWWWWWWkdddkWWWWWWk",
             "kWWWWWWkdddkWWWWWWk", "kWWWWWWkddykWWWWWWk", "kWWWWWWkdddkWWWWWWk", "kkkkkkkkkkkkkkkkkkk"]
        }
    }

    /// The board's ink picture for a kind (`S` via `EMB_SRC`), k on clear.
    static func emblem(of building: PlaceBuilding) -> [String] {
        switch building {
        case .restaurant: ["......kk.", ".....k...", "kkkkkkkkk", "k.......k", ".k.....k.", "..kkkkk.."]
        case .noodles: ["..k..k..k..", ".k..k..k...", "..k..k..k..", "kkkkkkkkkkk", "k.k.k.k.k.k", ".k.......k.", "..kkkkkkk.."]
        case .cafe: ["...k..k....", "..k..k.....", "...k..k....", "kkkkkkkk...", "k......kkk.", "k......k.k.", "k......kkk.",
                     ".k....k....", "kkkkkkkkk.."]
        case .pizza: ["kkkkkkkkk", "kkkkkkkkk", ".k.....k.", ".k.k...k.", "..k...k..", "..k.k.k..", "...k.k...", "...k.k...", "....k...."]
        case .bakery: ["...kkkkk...", ".kk..k..kk.", "k...k..k..k", "k..k..k...k", "k.........k", "kkkkkkkkkkk"]
        case .bar: [".kkkkk....", "k.k.k.k...", "kkkkkkkkk.", "k.....k.k.", "k.k...k.k.", "k.....k.k.", "k...k.kkk.", "k.....k...",
                    "kkkkkkk..."]
        case .iceCream: ["..kkk..", ".k...k.", "k.....k", "kkkkkkk", ".k.k.k.", ".kk.kk.", "..k.k..", "..kkk..", "...k..."]
        case .gym: [".kk.....kk.", "kkk.....kkk", "kkkkkkkkkkk", "kkk.....kkk", ".kk.....kk."]
        case .boxing: [".kkkkk...", "k.....k..", "k......k.", "k..kkk.k.", "k.....k..", ".k...k...", ".kkkkk...", ".k...k...", ".kkkkk..."]
        case .yoga: [".....k.....", "....k.k....", ".k..k.k..k.", "k.k.k.k.k.k", ".k.k...k.k.", "..kkkkkkk.."]
        case .pool: [".kk..kk..kk", "k..kk..kk..", "...........", ".kk..kk..kk", "k..kk..kk..", "...........", ".kk..kk..kk",
                     "k..kk..kk.."]
        }
    }

    /// The board's 11 × 9 picture: cream, with the emblem's ink centred (`emblem()`: floor of the spare
    /// rows and columns above and to the left).
    static func board(_ emblem: [String]) -> [String] {
        let height = 9, width = 11
        var out = Array(repeating: Array(repeating: Character("c"), count: width), count: height)
        let top = max(0, (height - emblem.count) / 2), left = max(0, (width - (emblem.first?.count ?? 0)) / 2)
        for (j, row) in emblem.prefix(height).enumerated() {
            for (i, key) in row.prefix(width).enumerated() where key == "k" && left + i < width && top + j < height {
                out[top + j][left + i] = "k"
            }
        }
        return out.map { String($0) }
    }

    /// The whole building's rows (`buildingRows`): the board's frame and picture, its two posts, then the
    /// body, with each awning stripe resolved to the awning (A) or cream (c) two columns at a time.
    static func rows(for building: PlaceBuilding, body: Body) -> [String] {
        let frame = "...kkkkkkkkkkkkk...", post = ".....k.......k....."
        let board = Self.board(emblem(of: building)).map { "...k" + $0 + "k..." }
        let all = [frame] + board + [frame, post, post] + rows(of: body)
        return all.map { row in
            String(row.enumerated().map { index, key in key == "S" ? (index / 2 % 2 == 0 ? "A" : "c") : key })
        }
    }

    /// The building's sprite in `wall` and `awning`.
    static func sprite(for building: PlaceBuilding, wall: Wall, awning: Awning) -> WorldSprite {
        let body = standard(building).body
        return WorldSprite(rows: rows(for: building, body: body),
                           palette: ["k": WorldSprite.ink, "W": wall.rgb, "A": awning.rgb, "c": cream, "b": 0x7E9CC4,
                                     "d": 0x7A4B2A, "y": 0xF2D58A, "s": 0xA9B4BE])
    }
}
