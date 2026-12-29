import FernletLook
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Fernlet

/// The plaque under an icon that loses its outline on dark paper (owner, 2026-12-19): which sprites stand on
/// it, that the outline reads on it, and that no screen draws one of the five bare on paper.
@MainActor
struct WorldPlaqueIconTests {

    /// The five the owner picked, in dark mode only.
    @Test func onlyTheFiveHardToSeeStandOnThePlaqueAndOnlyInDarkMode() {
        let five = [WorldSprites.pen, WorldSprites.lock, WorldSprites.tub, WorldSprites.floss, WorldSprites.basket]
        #expect(WorldPlaqueIcon.hardToSee == five)
        for sprite in five {
            #expect(WorldPlaqueIcon.needsPlaque(sprite, dark: true))
            #expect(!WorldPlaqueIcon.needsPlaque(sprite, dark: false), "light mode is unchanged")
            #expect(!WorldPlaqueIcon.needsPlaque(sprite, tinted: true, dark: true), "one colour, picked for its own background")
        }
    }

    /// One-colour icons take the ink token, and the art that reads without its outline stays bare.
    @Test func otherSpritesStayBare() {
        for sprite in [WorldSprites.penInk, WorldSprites.check, WorldSprites.search, WorldSprites.heart, WorldSprites.star,
                       WorldSprites.pin, WorldSprites.face, WorldSprites.tooth, WorldSprites.onigiri] {
            #expect(!WorldPlaqueIcon.needsPlaque(sprite, dark: true))
        }
    }

    /// Each of the five has an outline that reads on the plaque, and that does not on dark paper.
    @Test func theOutlineReadsOnThePlaque() throws {
        let plaque = UIColor(SettingsIconPlaque.paper)
        let darkPaper = UIColor(WorldPalette.paper).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        for sprite in WorldPlaqueIcon.hardToSee {
            let outline = UIColor(WorldPalette.rgb(try #require(sprite.palette["k"])))
            #expect(try Self.contrast(outline, plaque) >= 3)
            #expect(try Self.contrast(outline, darkPaper) < 3, "it needs no plaque any more")
        }
    }

    /// No screen draws one of the five bare, outside the few places that are not dark paper.
    @Test func noScreenDrawsOneOfTheFiveBare() throws {
        // The moss button that carries the basket in, and the basket drawn as a picture (the empty list, the
        // walk home).
        let exempt = ["HouseholdGroceryBasketSheet.swift", "HouseholdGroceryPage.swift"]
        let bare = #/WorldSpriteView\(sprite: (?:WorldSprites\.(?:pen|lock|tub|floss|basket)\b|PersonalCareSprites\.sprite)/#
        let walker = try #require(FileManager.default.enumerator(at: RepoRoot.url("App/Fernlet"), includingPropertiesForKeys: nil))
        var scanned = 0
        while let url = walker.nextObject() as? URL {
            guard url.pathExtension == "swift", !exempt.contains(url.lastPathComponent) else { continue }
            let source = try String(contentsOf: url, encoding: .utf8)
            #expect(source.firstMatch(of: bare) == nil, "\(url.lastPathComponent) draws a hard-to-see icon without WorldPlaqueIcon")
            scanned += 1
        }
        #expect(scanned > 300, "the walk found no app sources")
    }

    /// The pieces that are handed their icon, and the framed look's own lock, draw it through the same view.
    @Test func theSharedPiecesDrawThroughThePlaqueIcon() throws {
        let theme = try RepoRoot.source("App/Fernlet/World/Theme/WorldTheme.swift")
        #expect(theme.contains("AnyView(WorldPlaqueIcon(sprite: WorldSprites.sprite(for: icon), scale: scale, tint: tint))"))
        for path in ["App/Fernlet/World/Today/WorldCardIcons.swift", "App/Fernlet/World/Private/CarePinBoard.swift",
                     "App/Fernlet/World/Household/Page/HouseholdPageParts.swift", "App/Fernlet/PrivacyDataSettingsView.swift"] {
            #expect(try RepoRoot.source(path).contains("WorldPlaqueIcon(sprite: sprite"), "\(path)")
        }
    }

    /// WCAG 2 contrast ratio of two opaque colours.
    private static func contrast(_ first: UIColor, _ second: UIColor) throws -> Double {
        let one = try luminance(first), other = try luminance(second)
        return (max(one, other) + 0.05) / (min(one, other) + 0.05)
    }

    /// WCAG 2 relative luminance.
    private static func luminance(_ color: UIColor) throws -> Double {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        try #require(color.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        let linear = [red, green, blue].map { channel -> Double in
            let value = Double(channel)
            return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
}
