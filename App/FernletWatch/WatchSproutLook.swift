import Foundation

/// Sprout's look for the watch's map (watch plan step 10b) and for its faces, cards and Today page (step 11): the body, what
/// is worn and the colours, as the widget's look says them, with the same keys. Never the state or the feeling, which say
/// how the day goes, nor the name.
nonisolated struct WatchSproutLook: Codable, Hashable, Sendable {
    var bodyStyleRaw: String
    var bodyColorHex: String?
    var accessoryRaw: String
    var accessoryColorHex: String?
    var scarfColorHex: String?
    var capColorHex: String?
    var sideItemRaw: String?
    var sideItemColorHex: String?
    var items: [Item]?
    var hairRaw: String?
    var hairColorHex: String?
    var eyesRaw: String?
    var eyeColorHex: String?
    var patternRaw: String?
    var faceRaw: String?
    var faceColorHex: String?

    /// One worn piece the person drew, as the widget's look holds it.
    struct Item: Codable, Hashable, Sendable {
        var x: Int
        var y: Int
        var width: Int
        var height: Int
        var palette: [String]
        var pixels: [Int]
        var coversHead: Bool
    }
}
