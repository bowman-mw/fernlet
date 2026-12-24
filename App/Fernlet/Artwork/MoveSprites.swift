import FernletLook
import Foundation

/// Pixel sprites the Move screens draw that the World sheet has no entry for, drawn in the approved
/// pages' style (World Review Batch 3). Kept out of the shared sprite table so lanes don't collide.
nonisolated enum MoveSprites {
    /// The terracotta bin on a custom exercise's Delete (`b3-your-exercises`).
    static let trash = WorldSprite(rows: ["..kkk..", "kkkkkkk", ".k...k.", ".k.k.k.", ".k.k.k.", ".k.k.k.", ".kkkkk."],
                                   palette: ["k": 0xB8543D])
    /// The flag on the runner's Start (`b3-runner-ready`).
    static let flag = WorldSprite(rows: ["kk.....", "kkkkkk.", "kkkkkkk", "kkkkkk.", "kk.....", "kk.....", "kk....."],
                                  palette: ["k": 0xFFFFFF])
    /// The wand on the Suggest primary (`b3-suggest-config`), drawn in the button's on-accent ink.
    static let wand = WorldSprite(rows: ["....k.k", ".....k.", "....k.k", "...k...", "..k....", ".k.....", "k......"],
                                  palette: ["k": 0xFFFFFF])
    /// The "i" on an exercise's how-to button (`b3-runner-set`).
    static let info = WorldSprite(rows: ["kkkkkkk", "k..k..k", "k.....k", "k.kk..k", "k..k..k", "k.kkk.k", "kkkkkkk"],
                                  palette: ["k": WorldSprite.ink])
    /// The hourglass on a timed hold's trail stop (the Move trail review, 2026-12-02): an ink frame
    /// round amber sand. ``MoveTrailPicture`` draws the frame in the ink token, so it reads on dark paper.
    static let hourglass = WorldSprite(rows: ["kkkkkkk", ".kyyyk.", ".kyyyk.", "..kyk..", "...k...", "..k.k..", ".k.y.k.", ".kyyyk.", "kkkkkkk"],
                                       palette: ["k": WorldSprite.ink, "y": 0xD9962A])
    /// The two-arrow cycle on "Rework today's plan" (the Move trail review): a one-colour ink icon.
    static let rework = WorldSprite(rows: ["..kkkk.", ".k....k", "kk.....", "k.....k", ".....kk", "k....k.", ".kkkk.."],
                                    palette: ["k": WorldSprite.ink])
}
