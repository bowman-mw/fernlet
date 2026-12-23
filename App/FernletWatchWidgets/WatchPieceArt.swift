// WatchPieceArt.swift
// FernletWatchWidgets
//
// The pixel pictures of the watch's pieces, cards and controls (watch plan step 11), in the shapes of the app's
// `WorldSprites` and in colours that show on a watch's black: `WatchPieceTests` holds the shapes to the app's. The watch
// app compiles them too, for its Today page and the pages behind it.
//
// Artwork in this file: the leaf, the dumbbell, the water drop, the tree and the minus.
// The drawing is reserved under ARTWORK-LICENSE.md; the code is under the Mozilla Public License 2.0 (LICENSE).

/// The pieces' pictures.
enum WatchPieceArt {
    /// Breathe.
    static let leaf = WidgetSprite(rows: ["....ggg", "..ggggg", ".gggdgg", ".ggdggg", "gdggg..", "d......"],
                                   palette: ["g": 0x8FC07C, "d": 0x4E7A48])
    /// Next workout.
    static let dumbbell = WidgetSprite(rows: [".ww.....ww.", "www.....www", "wwwwwwwwwww", "www.....www", ".ww.....ww."],
                                       palette: ["w": 0xFBF1DE])
    /// A bottle drunk, and the middle of the water ring.
    static let drop = WidgetSprite(rows: dropRows, palette: ["B": 0x5FB8D9, "h": 0xD8F2FF, "k": 0x9FC3D6])
    /// A bottle still to come: its outline.
    static let emptyDrop = WidgetSprite(rows: dropRows, palette: ["k": 0x6D7F88])

    /// Grounding, on the Today page.
    static let tree = WidgetSprite(rows: ["..ggg..", ".gGggg.", "ggggggg", "ggggggg", ".ggggg.", "...b...", "...b...", "..bbb.."],
                                   palette: ["g": 0x72A364, "G": 0xA3CC8E, "b": 0xA97848])
    /// One bottle back.
    static let minus = WidgetSprite(rows: ["kkkkkk", "kkkkkk"], palette: ["k": 0xFBF1DE])

    private static let dropRows = ["..k..", ".kBk.", ".kBk.", "kBhBk", "kBBBk", "kBBBk", ".kkk."]

    /// The controls' symbols, in this target's asset catalog.
    static let dropSymbol = "fernlet.drop.pixel"
    static let leafSymbol = "fernlet.leaf.pixel"
}
