import FernletDomainModel
import SwiftUI

// MARK: - Fernlet Design System (2026-07-08 redesign foundation)
//
// Canonical tokens + type roles from the Claude-design export (`_ds/colors_and_type.css`): the
// two-system serif/sans type scale, the warm token palette (adds lichen, midnight, and the state +
// journal palettes), the 8pt spacing grid, corner radii, warm bark-tinted shadow, and motion tokens.
//
// The bundled fonts (Fraunces / DM Serif Display / Instrument Serif / DM Sans / Plus Jakarta Sans)
// live in this module's `Resources/Fonts`, are registered by the host app's `FernletFonts.register()` at
// launch, and are referenced here by their exact PostScript names. `FernletFontRegistrationTests` asserts every name resolves so a
// wrong filename or PostScript name fails the build's test run rather than silently falling back
// to the system font.

// MARK: - Type roles

/// The two-system type scale: **serif = the companion's world**, **sans = the interface layer**.
///
/// Each case names a semantic role from the design export rather than a raw font; views resolve a
/// role to a bundled font via `Font.fernlet(_:)`, so every text style in the app, the lock UI, and
/// the proximity sheets flows through this one vocabulary. Sizes mirror the design-system
/// `--text-*` tokens; each role scales with Dynamic Type via the `relativeTo:` text style.
///
/// The design export's wordmark role (Playfair Display Italic) is deliberately absent: its face
/// was dropped on 2026-10-01 because the bundled copy broke the font's license. Read the FernletUI
/// landing page before adding it back.
///
/// **World build (branch `world-ui`):** two typefaces only (the approved design language, `b1-language`):
/// Fraunces for titles, DM Sans for everything else. The DM Serif Display headers and the Instrument Serif
/// body and bubble faces are retired; their roles now resolve to Fraunces and DM Sans.
///
/// In Vietnamese every DM Sans role draws Plus Jakarta Sans of the same weight (``FernletFontName``).
nonisolated public enum FernletTextRole: CaseIterable {
    case display         // Fraunces SemiBold 36 — avatar state / hero
    case displayMedium   // Fraunces SemiBold 28 — section display
    case header          // Fraunces SemiBold 24 — section headers (World: was DM Serif Display)
    case headerMedium    // Fraunces SemiBold 20 — sub-headers (World: was DM Serif Display)
    case body            // DM Sans 17 — body / primary UI (World: was Instrument Serif)
    case bodySmall       // DM Sans 15 — compact body (World: was Instrument Serif)
    case bubble          // DM Sans 14 — thought bubbles (World: was Instrument Serif Italic)
    case label           // DM Sans Medium 14 — labels / buttons / toggles
    case labelSmall      // DM Sans 12 — secondary labels
    case stat            // DM Sans Medium 14 tabular — numbers / stats
}

// `nonisolated`, as the palette is (FernletUIComponents.swift says why): a view applies
// `.font(.fernlet(.label))` inside `@Sendable` view-builder closures too.
nonisolated public extension Font {
    /// Resolve a design-system type role to a bundled font at its canonical size, scaling with
    /// Dynamic Type relative to the nearest system text style.
    static func fernlet(_ role: FernletTextRole) -> Font {
        switch role {
        case .display:       return .custom(FernletFontName.frauncesSemiBold, size: 36, relativeTo: .largeTitle)
        case .displayMedium: return .custom(FernletFontName.frauncesSemiBold, size: 28, relativeTo: .title)
        case .header:        return .custom(FernletFontName.frauncesSemiBold, size: 24, relativeTo: .title2)
        case .headerMedium:  return .custom(FernletFontName.frauncesSemiBold, size: 20, relativeTo: .title3)
        case .body:          return .custom(FernletFontName.dmSans, size: 17, relativeTo: .body)
        case .bodySmall:     return .custom(FernletFontName.dmSans, size: 15, relativeTo: .callout)
        case .bubble:        return .custom(FernletFontName.dmSans, size: 14, relativeTo: .footnote)
        case .label:         return .custom(FernletFontName.dmSansMedium, size: 14, relativeTo: .subheadline)
        case .labelSmall:    return .custom(FernletFontName.dmSans, size: 12, relativeTo: .caption)
        case .stat:          return .custom(FernletFontName.dmSansMedium, size: 14, relativeTo: .subheadline).monospacedDigit()
        }
    }

    /// The oversized monospaced-digit face for a live countdown or elapsed-time readout.
    ///
    /// Deliberately not a ``FernletTextRole``: it is the `stat` role at a display size, and the size
    /// varies by surface (a rest timer, a cooking timer, a workout clock). Monospaced digits keep the
    /// readout from twitching as the numbers change. Reach for this rather than SF Rounded — a
    /// system-font timer is the largest text on its screen and reads as another app's.
    ///
    /// ```swift
    /// Text(remaining.formatted()).font(.fernletTimer())
    /// ```
    static func fernletTimer(size: CGFloat = 60) -> Font {
        .custom(FernletFontName.dmSansMedium, size: size, relativeTo: .largeTitle).monospacedDigit()
    }
}

/// Exact PostScript names of the bundled fonts (the files are ``FernletFonts``).
///
/// A caseless namespace enum consumed by `Font.fernlet(_:)`. These are the static faces the app
/// bundles (Fraunces and DM Sans were instanced from their variable fonts) — do not guess; they
/// are verified by a test. The host app registers the font *files* with
/// ``FernletFonts/register()`` and everything else resolves purely by name, so a renamed or missing file
/// fails `FernletFontRegistrationTests` rather than silently falling back to the system font.
///
/// The fonts are under the SIL Open Font License 1.1, not the MPL. Each family's license text
/// lives in `Resources/Fonts/LICENSES/` and must reach the module's bundle beside the font, which the
/// same test checks — adding a font means adding its family's license in the same commit.
nonisolated public enum FernletFontName {
    public static let frauncesSemiBold      = "Fraunces-72ptSemiBoldNonWonky"
    public static let dmSerifDisplay        = face("DMSerifDisplay-Regular", vietnamese: frauncesSemiBold)
    public static let instrumentSerif       = face("InstrumentSerif-Regular", vietnamese: frauncesSemiBold)
    public static let instrumentSerifItalic = face("InstrumentSerif-Italic", vietnamese: frauncesSemiBold)
    public static let dmSans                = face("DMSans-14pt", vietnamese: "PlusJakartaSans-Regular")
    public static let dmSansMedium          = face("DMSans-14ptMedium", vietnamese: "PlusJakartaSans-Medium")
    /// DM Sans Bold (owner, 2026-10-24, question 18): every DM Sans text that asks for bold or
    /// semibold names this face, since a weight asked of the Medium face renders Medium.
    public static let dmSansBold            = face("DMSans-Bold", vietnamese: "PlusJakartaSans-Bold")

    /// The face a role draws in for an app language. DM Sans and the retired serifs lack most
    /// Vietnamese letters, so Vietnamese names a stand-in (Plus Jakarta Sans for DM Sans, Fraunces
    /// for the serifs); every other language keeps the face asked for.
    ///
    /// - Parameters:
    ///   - name: The PostScript name every other language draws.
    ///   - vietnamese: The PostScript name Vietnamese draws instead.
    ///   - language: The language to resolve for; the app's own unless a test says otherwise.
    public static func face(_ name: String, vietnamese: String, in language: FernletLanguage = .app) -> String {
        language == .vietnamese ? vietnamese : name
    }

    /// The space a capital label puts between its lines. Vietnamese capitals carry marks above and below
    /// (Ế, Ộ) that touch the next line without it; every other language keeps the face's own spacing.
    public static let capitalLineSpacing: CGFloat = FernletLanguage.app == .vietnamese ? 4 : 0

    /// Every bundled PostScript name, whatever the app's language, consumed by the registration
    /// self-check test.
    public static let all = [
        frauncesSemiBold, "DMSerifDisplay-Regular",
        "InstrumentSerif-Regular", "InstrumentSerif-Italic",
        "DMSans-14pt", "DMSans-14ptMedium", "DMSans-Bold",
        "PlusJakartaSans-Regular", "PlusJakartaSans-Medium", "PlusJakartaSans-Bold",
    ]
}

// MARK: - Color tokens

nonisolated public extension Color {
    // New tokens added by the redesign. (parchment / cream / bark / slate / moss / fern / goldenrod /
    // terracotta already live in FernletUIComponents; these extend the palette.) Each is built through
    // the app's single `UIColor(hex:)` parser so there is one hex source of truth.
    //
    // Design-export vocabulary (reserved): the `lichen`, `state*`, and `journal*` tokens below are the
    // documented palette from the Claude-design export. Some are already consumed; the rest are the
    // system's intended vocabulary for state/journal surfaces still being built out — keep them even if
    // a given token has no current call site (they are reserved, not dead code — do not re-flag).
    static let lichen   = dsColor("#C8DBC2")   // muted fills, tinted backgrounds
    static let midnight = dsColor("#1A1F2E")   // dark-mode background

    /// Fixed dark-brown for warm shadows (non-adaptive, unlike `bark`).
    static let barkShadow = dsColor("#3D2E1E")

    // Avatar wellness states
    static let stateThriving = dsColor("#5A7A52")
    static let stateOkay     = dsColor("#C9964A")
    static let stateTired    = dsColor("#8B7B9E")
    static let stateFainted  = dsColor("#9BA8B4")
    static let stateSick     = dsColor("#C0674A")

    // Journal tag palette
    static let journalBright  = dsColor("#EDD87A")
    static let journalGood    = dsColor("#A8C89C")
    static let journalNeutral = dsColor("#B8B0A4")
    static let journalQuiet   = dsColor("#94AEBF")
    static let journalTired   = dsColor("#A08898")
    static let journalHard    = dsColor("#C88070")

    /// Build a fixed design-system color from a hex literal via the shared hex initializer.
    private static func dsColor(_ hex: String) -> Color { Color(FernletPlatformColor(hex: hex) ?? .clear) }
}

// MARK: - Metrics (8pt grid + corner radii)

/// Spacing and corner-radius constants for the design system's 8pt layout grid.
///
/// A caseless namespace enum: padding, gaps, and rounded corners across the app, lock UI, and
/// proximity surfaces should come from these tokens (e.g. ``FernletCard`` uses `spaceMd` +
/// `radiusMd`) rather than ad-hoc literals, so layout rhythm stays consistent everywhere.
public enum FernletMetrics {
    // Spacing — 8pt base grid
    public static let spaceXs: CGFloat = 4
    public static let spaceSm: CGFloat = 8
    public static let spaceMd: CGFloat = 16
    public static let spaceLg: CGFloat = 24
    public static let spaceXl: CGFloat = 40
    public static let spaceXxl: CGFloat = 64

    // Corner radii
    public static let radiusSm: CGFloat = 10   // chips, tags
    public static let radiusMd: CGFloat = 18   // cards, modals
    public static let radiusLg: CGFloat = 28   // bottom sheets, floating panels
    public static let radiusXl: CGFloat = 40   // full-bleed cards, avatar container
}

// MARK: - Shadow (warm bark-tinted, never cold gray)

public extension View {
    /// Warm card shadow — the design-system `--shadow-card` (0 2px 8px + 0 6px 24px, bark-tinted).
    func fernletCardShadow() -> some View {
        self
            .shadow(color: Color.barkShadow.opacity(0.08), radius: 4, x: 0, y: 2)
            .shadow(color: Color.barkShadow.opacity(0.05), radius: 12, x: 0, y: 6)
    }

    /// Softer single-layer shadow — `--shadow-sm`.
    func fernletSmallShadow() -> some View {
        shadow(color: Color.barkShadow.opacity(0.10), radius: 2, x: 0, y: 1)
    }
}

// MARK: - Motion tokens

/// The design system's animation vocabulary: easing curves and springs for UI, avatar, loading,
/// and celebration motion.
///
/// A caseless namespace enum of design-export motion tokens (reserved vocabulary). These mirror
/// the export's `--ease-*` / duration tokens; not every one has a call site yet, but they are the
/// system's documented animation vocabulary — keep them even when currently unused (reserved, not
/// dead code — do not re-flag).
public enum FernletMotion {
    public static let ui     = Animation.easeOut(duration: 0.25)   // UI transitions
    public static let avatar = Animation.spring(response: 0.4, dampingFraction: 0.7)   // avatar reactions
    public static let load   = Animation.easeOut(duration: 0.7)    // loading transitions
    public static let fast   = Animation.easeOut(duration: 0.15)   // quick feedback
    /// Gentle overshoot spring matching `--ease-spring` (celebration bounce).
    public static let spring = Animation.spring(response: 0.35, dampingFraction: 0.62)
}
