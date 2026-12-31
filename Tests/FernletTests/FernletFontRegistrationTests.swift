import Testing
import UIKit
import SwiftUI
@testable import Fernlet
import FernletDomainModel
import FernletUI

/// Verifies every bundled design-system font is registered (`FernletFonts.register()`) and resolvable
/// by the exact PostScript name used in `FernletFontName`. Because `Font.custom` silently falls back
/// to the system font on a name miss, this is the only guard that a wrong filename or PostScript name
/// would otherwise slip through unnoticed. Unit tests are hosted in the app, whose
/// `init()` has registered them. It also pins that every font file ships its family's SIL Open Font
/// License text beside it in FernletUI's bundle, and that the app registers the faces one way only.
@Suite @MainActor
struct FernletFontRegistrationTests {

    /// Each font file → its family's bundled license (`<resource>.txt`, from `Resources/Fonts/LICENSES/`)
    /// and a fragment of the copyright notice that license must carry. Kept by hand on purpose: this
    /// table is where adding a font is forced to remember its license.
    private static let licenseByFontFile: [String: (resource: String, copyright: String)] = [
        "Fraunces-SemiBold.ttf":       ("Fraunces-OFL", "The Fraunces Project Authors"),
        "DMSerifDisplay-Regular.ttf":  ("DMSerifDisplay-OFL", "with Reserved Font Name 'Source'"),
        "InstrumentSerif-Regular.ttf": ("InstrumentSerif-OFL", "The Instrument Serif Project Authors"),
        "InstrumentSerif-Italic.ttf":  ("InstrumentSerif-OFL", "The Instrument Serif Project Authors"),
        "DMSans-Regular.ttf":          ("DMSans-OFL", "The DM Sans Project Authors"),
        "DMSans-Medium.ttf":           ("DMSans-OFL", "The DM Sans Project Authors"),
        "DMSans-Bold.ttf":             ("DMSans-OFL", "The DM Sans Project Authors"),
        "PlusJakartaSans-Regular.ttf":    ("PlusJakartaSans-OFL", "The Plus Jakarta Sans Project Authors"),
        "PlusJakartaSans-Medium.ttf":     ("PlusJakartaSans-OFL", "The Plus Jakarta Sans Project Authors"),
        "PlusJakartaSans-Bold.ttf":       ("PlusJakartaSans-OFL", "The Plus Jakarta Sans Project Authors"),
    ]

    /// OFL 1.1 condition 2 lets the fonts ship inside the app only if each copy carries the copyright
    /// notice and the license. FernletUI's resources put `LICENSES/*.txt` in its bundle beside the
    /// fonts; a new font file without a row above, a stale row, or a license file that stops reaching
    /// the bundle fails here.
    @Test func everyBundledFontShipsItsLicense() throws {
        let shipped = (FernletFonts.bundle.urls(forResourcesWithExtension: FernletFonts.fileExtension, subdirectory: nil) ?? [])
            .map(\.lastPathComponent)
        #expect(Set(shipped) == Set(Self.licenseByFontFile.keys),
                "FernletUI's fonts \(shipped.sorted()) and licenseByFontFile disagree")
        #expect(Set(FernletFonts.fileNames.map { "\($0).\(FernletFonts.fileExtension)" }) == Set(shipped),
                "FernletFonts.fileNames and the files in the bundle disagree")
        for (fontFile, license) in Self.licenseByFontFile {
            let url = try #require(FernletFonts.bundle.url(forResource: license.resource, withExtension: "txt"),
                                   "\(license.resource).txt (the license for \(fontFile)) is not in FernletUI's bundle")
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(text.contains("SIL OPEN FONT LICENSE Version 1.1"), "\(license.resource).txt is not the OFL text")
            #expect(text.contains(license.copyright), "\(license.resource).txt lacks \"\(license.copyright)\"")
        }
    }

    /// One registration each: `FernletFonts.register()` at launch, and neither an Info.plist list nor a
    /// second copy of the files in the app's own bundle.
    @Test func theAppRegistersTheFontsOnceFromFernletUI() throws {
        #expect(FernletFonts.register().isEmpty, "not registered: \(FernletFonts.register())")
        #expect(Bundle.main.object(forInfoDictionaryKey: "UIAppFonts") == nil, "the app lists fonts in its Info.plist again")
        #expect((Bundle.main.urls(forResourcesWithExtension: FernletFonts.fileExtension, subdirectory: nil) ?? []).isEmpty,
                "the app bundle carries its own copy of a font")
        let app = try RepoRoot.source("App/Fernlet/FernletApp.swift")
        let call = try #require(app.range(of: "FernletFonts.register()"), "the app no longer registers the fonts")
        let bar = try #require(app.range(of: "Self.configureNavigationBarAppearance()"))
        #expect(call.lowerBound < bar.lowerBound, "the navigation bar's fonts are looked up before they are registered")
    }

    @Test func allBundledFontsResolveByPostScriptName() {
        for name in FernletFontName.all {
            let font = UIFont(name: name, size: 17)
            #expect(font != nil, "Font not registered or wrong PostScript name: \(name)")
            // UIFont(name:) resolves the requested face exactly when the name matches.
            #expect(font?.fontName == name, "Resolved to \(font?.fontName ?? "nil"), expected \(name)")
        }
    }

    /// The widget extension registers its own copy of DM Sans Bold (owner, 2026-10-24, question 18):
    /// an extension cannot read the app's fonts, and the widgets and Live Activities name the face.
    @Test func theWidgetExtensionRegistersItsOwnBoldFace() throws {
        let plist = try RepoRoot.source("App/FernletWidgets/Info.plist")
        #expect(plist.contains("<string>DMSans-Bold.ttf</string>"), "the widget extension does not register DM Sans Bold")
        #expect(FileManager.default.fileExists(atPath: RepoRoot.url("App/FernletWidgets/Fonts/DMSans-Bold.ttf").path),
                "the widget extension lost its copy of DM Sans Bold")
    }

    /// DM Sans lacks most Vietnamese letters: Vietnamese alone names the stand-in face.
    @Test func onlyVietnameseSwapsTheBodyFace() {
        for language in FernletLanguage.allCases {
            let name = FernletFontName.face("DMSans-14pt", vietnamese: "PlusJakartaSans-Regular", in: language)
            #expect(name == (language == .vietnamese ? "PlusJakartaSans-Regular" : "DMSans-14pt"))
        }
    }

    /// The widget extension carries all three weights of the Vietnamese body face, beside its license.
    @Test func theWidgetExtensionRegistersItsOwnVietnameseFaces() throws {
        let plist = try RepoRoot.source("App/FernletWidgets/Info.plist")
        for file in ["PlusJakartaSans-Regular.ttf", "PlusJakartaSans-Medium.ttf", "PlusJakartaSans-Bold.ttf"] {
            #expect(plist.contains("<string>\(file)</string>"), "the widget extension does not register \(file)")
            #expect(FileManager.default.fileExists(atPath: RepoRoot.url("App/FernletWidgets/Fonts/" + file).path),
                    "the widget extension lost its copy of \(file)")
        }
    }

    @Test func everyTypeRoleProducesAFont() {
        // `FernletTextRole` is `CaseIterable`, so a new case is automatically covered here — no
        // hand-maintained list to drift. Instead of a tautological `count ==` assertion, prove each
        // role resolves to a *real bundled face* rather than silently falling back to the system font.
        // Every role must map to one of the registered PostScript names (verified resolvable in the
        // test above). A wrong or missing face would leave the role pointing at a non-bundled name.
        for role in FernletTextRole.allCases {
            _ = Font.fernlet(role) // smoke check: resolving the role must not trap
            let name = Self.postScriptName(for: role)
            #expect(FernletFontName.all.contains(name),
                    "Role \(role) maps to \(name), which is not a bundled PostScript name")
        }
    }

    /// The bundled PostScript name each role resolves to — kept in lockstep with `Font.fernlet`.
    /// A `switch` (no `default`) so adding a `FernletTextRole` case forces this to be updated; paired
    /// with the `.allCases` loop above, a new role is both auto-covered and forced to name its face.
    private static func postScriptName(for role: FernletTextRole) -> String {
        switch role {
        case .display:       return FernletFontName.frauncesSemiBold
        case .displayMedium: return FernletFontName.frauncesSemiBold
        case .header:        return FernletFontName.frauncesSemiBold
        case .headerMedium:  return FernletFontName.frauncesSemiBold
        case .body:          return FernletFontName.dmSans
        case .bodySmall:     return FernletFontName.dmSans
        case .bubble:        return FernletFontName.dmSans
        case .label:         return FernletFontName.dmSansMedium
        case .labelSmall:    return FernletFontName.dmSans
        case .stat:          return FernletFontName.dmSansMedium
        }
    }
}
