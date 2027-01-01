//
//  FernletFonts.swift
//  FernletUI
//
//  The design system's font files and the one call that registers them.
//
//  The files ship in this package's own resource bundle, so every host that links FernletUI (Fernlet
//  and the Coach app, on iPhone, iPad and the Mac) carries the same faces without an Info.plist list
//  of its own. A process still has to register them before the first text draws: ``Font/fernlet(_:)``
//  resolves by PostScript name, and a name nobody registered falls back to the system font silently.
//

import CoreText
import Foundation
import os

/// The bundled font files, and the registration call the host app makes once at launch.
///
/// ```swift
/// init() {
///     FernletFonts.register()
/// }
/// ```
///
/// Fernlet calls it in `FernletApp.init()`, before the navigation bar's fonts are looked up. An app
/// extension or the Apple Watch app does not link this module: each registers its own copies with its
/// Info.plist `UIAppFonts`. A host must not list these files in its own `UIAppFonts` as well.
///
/// **Concurrency:** `nonisolated`. The registration is a `static let`, so it runs once per process
/// whichever thread asks first, and a second call only reads its result.
public nonisolated enum FernletFonts {
    /// Every font file this module ships, by name. Adding one means adding its family's license to
    /// `Resources/Fonts/LICENSES` and its PostScript name to ``FernletFontName`` in the same commit.
    public static let fileNames = [
        "Fraunces-SemiBold", "DMSerifDisplay-Regular",
        "InstrumentSerif-Regular", "InstrumentSerif-Italic",
        "DMSans-Regular", "DMSans-Medium", "DMSans-Bold",
        "PlusJakartaSans-Regular", "PlusJakartaSans-Medium", "PlusJakartaSans-Bold",
    ]

    /// The extension every font file carries.
    public static let fileExtension = "ttf"

    /// The bundle that holds the font files and, beside them, each family's SIL Open Font License text
    /// (`<Family>-OFL.txt`), which a host shows in its acknowledgments.
    public static var bundle: Bundle { .module }

    /// The unified-log sink for a face that could not be registered: never fatal, never silent.
    private static let logger = Logger(subsystem: "com.fernlet", category: "fonts")

    /// The files that could not be registered, worked out once per process.
    private static let unregistered: [String] = fileNames.filter { !registers($0) }

    /// Registers every bundled face for this process. Call it before the first view is built; calling
    /// it again does nothing.
    ///
    /// - Returns: The files that could not be registered, each also logged; empty when all are ready.
    @discardableResult
    public static func register() -> [String] {
        unregistered
    }

    /// Registers one file for the life of the process. A failure is logged and leaves that face to the
    /// system font.
    private static func registers(_ file: String) -> Bool {
        guard let url = bundle.url(forResource: file, withExtension: fileExtension) else {
            logger.error("fonts.missing: \(file, privacy: .public)")
            return false
        }
        let registered = CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        if !registered { logger.error("fonts.registerFailed: \(file, privacy: .public)") }
        return registered
    }
}
