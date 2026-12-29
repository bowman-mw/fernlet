import FernletLook
import Foundation

/// The pixel sprites the Friends panel, its session pieces and the camera draw (World Review Batches 2
/// and 3: `b2-friends-root`, `b3-friends-session`, `b3-home-session`, `b3-session-menu`,
/// `b3-camera-session`). The shared set lives in ``WorldSprites``.
///
/// One-colour ink sprites (``WorldSprite/isMonoInk``) take the ink token in dark mode through
/// ``WorldSpriteView``; the two-colour ones keep their own colours on a photo or an accent fill.
nonisolated enum FriendsSprites {
    /// The carousel mark on an album tile: two stacked frames, ink with a white face, readable on any
    /// photo (`b2-friends-root` draft 3).
    static let stack = WorldSprite(
        rows: ["..kkkkkk", "..kwwwwk", "kkkkkkwk", "kwwwwkwk", "kwwwwkwk", "kwwwwkkk", "kwwwwk..", "kkkkkk.."],
        palette: ["k": WorldSprite.ink, "w": 0xFFFFFF])
    /// Two people side by side: the session row and the session button.
    static let people = WorldSprite(
        rows: [".kk...kk.", "kkkk.kkkk", ".kk...kk.", "kkkk.kkkk", "kkkk.kkkk", "k..k.k..k"],
        palette: ["k": WorldSprite.ink])
    /// A speech bubble: Messages.
    static let bubble = WorldSprite(
        rows: ["kkkkkkkkk", "k.......k", "k.kk.kk.k", "k.......k", "kkkkkkkkk", "kk.......", "k........"],
        palette: ["k": WorldSprite.ink])
    /// An "i" in a frame: Session info.
    static let info = WorldSprite(
        rows: ["kkkkkkk", "k..k..k", "k.....k", "k..k..k", "k..k..k", "k..k..k", "kkkkkkk"],
        palette: ["k": WorldSprite.ink])
    /// Two overlapping prints: Develop & finish, and Leave session (your photos develop).
    static let prints = WorldSprite(
        rows: ["...kkkkk", "...k...k", "kkkkk..k", "k...k..k", "k...kkkk", "k...k...", "kkkkk..."],
        palette: ["k": WorldSprite.ink])
    /// The disposable camera: the Camera button in the session row.
    static let camera = WorldSprite(
        rows: ["..kkk.....", "kkkkkkkkkk", "k........k", "k..kkkk..k", "k.k....k.k", "k..kkkk..k", "kkkkkkkkkk"],
        palette: ["k": WorldSprite.ink])
    /// The film counter's frame of film.
    static let film = WorldSprite(
        rows: ["kkkkkkkk", "k.k..k.k", "kkkkkkkk", "k......k", "kkkkkkkk", "k.k..k.k", "kkkkkkkk"],
        palette: ["k": WorldSprite.ink])
    /// A tray with an arrow into it: Save to Photos.
    static let download = WorldSprite(
        rows: ["...k...", "...k...", ".k.k.k.", "..kkk..", "...k...", "k.....k", "kkkkkkk"],
        palette: ["k": WorldSprite.ink])
    /// An empty heart: Favorite, not yet chosen.
    static let heartOutline = WorldSprite(
        rows: [".kk.kk.", "k..k..k", "k.....k", ".k...k.", "..k.k..", "...k..."],
        palette: ["k": WorldSprite.ink])
    /// A bin: Delete.
    static let trash = WorldSprite(
        rows: ["..kkk..", "kkkkkkk", ".k...k.", ".k.k.k.", ".k.k.k.", ".k...k.", ".kkkkk."],
        palette: ["k": WorldSprite.ink])
    /// A flag: Report.
    static let flag = WorldSprite(
        rows: ["kkkkkk", "kkkkk.", "kkkkkk", "k.....", "k.....", "k.....", "k....."],
        palette: ["k": WorldSprite.ink])
    /// An arrow up: Send.
    static let sendArrow = WorldSprite(
        rows: ["...k...", "..kkk..", ".kkkkk.", "kk.k.kk", "...k...", "...k...", "...k..."],
        palette: ["k": WorldSprite.ink])
    /// A small moss heart: Safety & reporting.
    static let heartMoss = WorldSprite(
        rows: [".kk.kk.", "kGGkGGk", "kGGGGGk", ".kGGGk.", "..kGk..", "...k..."],
        palette: ["k": WorldSprite.ink, "G": 0x5E844D])
    /// A shopping bag in gold (`b4-mem-home-shop`): Home's shop button for the hour after a session.
    static let bag = WorldSprite(
        rows: ["..kkk..", ".k...k.", "kkkkkkk", "kwwwwwk", "kwwkwwk", "kwwwwwk", "kkkkkkk"],
        palette: ["k": WorldSprite.ink, "w": 0xF2D58A])
    /// A shop's awning box: the Your shop row.
    static let shop = WorldSprite(
        rows: ["kkkkkkkkk", "k.......k", "kkkkkkkkk", ".k.....k.", ".k.kkk.k.", ".k.....k.", ".kkkkkkk."],
        palette: ["k": WorldSprite.ink])
}
