import FernletLook
import Foundation

/// The sprites the logging sheets add.
nonisolated enum LogSheetSprites {
    /// The lit side of a sleep moon.
    private static let moonLit: UInt32 = 0xF6DC8A
    /// The unlit side of a sleep moon.
    private static let moonUnlit: UInt32 = 0x6E5A8A

    /// Morning's sun, half over the horizon (the care board's Morning strip).
    static let sunrise = WorldSprite(rows: ["....y....", ".y.....y.", "...yyy...", "..yyyyy..", "yyyyyyyyy"],
                                     palette: ["y": 0xD9962A])
    /// Three dots: "more", or no fixed choice.
    static let dots = WorldSprite(rows: ["kk.kk.kk", "kk.kk.kk"], palette: ["k": WorldSprite.ink])
    /// A red push pin, seen from the front (the care board's notes).
    static let pushPin = WorldSprite(rows: [".kkkk.", "kRhRRk", "kRRRRk", ".kkkk.", "..kk..", "..kk.."],
                                     palette: ["R": 0xC8553D, "h": 0xF2B39C, "k": WorldSprite.ink])
    /// Poor sleep: a thin lit edge.
    static let moonPoor = moon(["....kkk....", "..kkknkkk..", ".kknnnnykk.", ".knnnnnnyk.", "kknnnnnnykk", "knnnnnnnyyk",
                                "kknnnnnnykk", ".knnnnnnyk.", ".kknnnnykk.", "..kkknkkk..", "....kkk...."])
    /// Ok sleep: under half lit.
    static let moonOk = moon(["....kkk....", "..kkknkkk..", ".kknnnyykk.", ".knnnnyyyk.", "kknnnnyyykk", "knnnnnyyyyk",
                              "kknnnnyyykk", ".knnnnyyyk.", ".kknnnyykk.", "..kkknkkk..", "....kkk...."])
    /// Good sleep: nearly full.
    static let moonGood = moon(["....kkk....", "..kkkykkk..", ".kknyyyykk.", ".knyyyyyyk.", "kknyyyyyykk", "knnyyyyyyyk",
                                "kknyyyyyykk", ".knyyyyyyk.", ".kknyyyykk.", "..kkkykkk..", "....kkk...."])
    /// Great sleep: the full moon.
    static let moonGreat = moon(["....kkk....", "..kkkykkk..", ".kkyyyyykk.", ".kyyyyyyyk.", "kkyyyyyyykk", "kyyyyyyyyyk",
                                 "kkyyyyyyykk", ".kyyyyyyyk.", ".kkyyyyykk.", "..kkkykkk..", "....kkk...."])

    /// Every sprite here, for a test that checks each is well formed.
    static let all: [WorldSprite] = [sunrise, dots, pushPin, moonPoor, moonOk, moonGood, moonGreat]

    /// An 11 × 11 moon in the sleep moons' three colours.
    private static func moon(_ rows: [String]) -> WorldSprite {
        WorldSprite(rows: rows, palette: ["k": WorldSprite.ink, "n": moonUnlit, "y": moonLit])
    }

    /// Whether every pixel of `sprite` is white: art drawn for an accent fill, invisible on paper.
    static func isWhiteOnly(_ sprite: WorldSprite) -> Bool {
        guard !sprite.palette.isEmpty else { return false }
        return sprite.palette.values.allSatisfy { $0 == 0xFFFFFF }
    }
}
