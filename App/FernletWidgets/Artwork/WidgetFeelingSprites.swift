import Foundation

/// The feelings' motifs in pixels (no app twin: the map's companion draws no feeling): ink, the bubble's
/// light paper, Home's heart red and drop blues, and the gold heart's yellows. In one colour the paper
/// drops out and the rest takes the tint (`WidgetSpritePaint.clearingPaper`).
enum WidgetFeelingSprites {
    /// The happy twinkle: a four-point star in the gold heart's yellows.
    static let twinkle = WidgetSprite(rows: ["...y...", "...y...", "..yhy..", "yyhhhyy", "..yhy..", "...y...", "...y..."],
                                      palette: ["y": 0xF2C14E, "h": 0xFFF0A8])
    /// Hungry: a thought bubble with an apple in it, its tail down toward the companion.
    static let appleBubble = WidgetSprite(rows: [".kkkkkkk.", "kwwwwgwwk", "kwwwgwwwk", "kwwrrrwwk", "kwrrhrrwk", "kwrrrrrwk",
                                                 "kwrrrrrwk", "kwwrrrwwk", ".kkkkkkk.", ".k.......", "k........"],
                                          palette: ["k": 0x4A2E1C, "w": 0xFFFBEF, "r": 0xD9532F, "h": 0xFFB27A, "g": 0x5E844D])
    /// Thirsty: a thought bubble with a drop of water in it.
    static let dropBubble = WidgetSprite(rows: [".kkkkkkk.", "kwwwbwwwk", "kwwbbbwwk", "kwwbbbwwk", "kwbbhbbwk", "kwbbbbbwk",
                                                "kwbbbbbwk", "kwwbbbwwk", ".kkkkkkk.", ".k.......", "k........"],
                                         palette: ["k": 0x4A2E1C, "w": 0xFFFBEF, "b": 0x5FB8D9, "h": 0xD8F2FF])
}
