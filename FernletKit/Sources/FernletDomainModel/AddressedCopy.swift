//
//  AddressedCopy.swift
//  FernletDomainModel
//
//  Copy that describes the user agrees with the user (Spanish round, 2026-10-20).
//
//  Spanish genders the words that describe the person being spoken to: "¿Estás listo?" to a man,
//  "¿Estás lista?" to a woman. The owner's rule is that Fernlet follows the body profile's Sex
//  answer, the one onboarding already asks for the calorie math, and uses masculine forms when it
//  was never answered (which is also `UserNutritionProfile`'s own default). There is deliberately
//  no separate "address me as" setting.
//
//  Translators write the masculine form and mark each such word with Foundation's automatic
//  grammar agreement: `¿Estás ^[listo](inflect: true)?` (Docs/Localization-es-Glossary.md). What
//  this file adds is the one thing Foundation and SwiftUI do not do on their own: inflect with
//  FERNLET'S answer. `Text(LocalizedStringKey)` and `AttributedString(localized:)` both inflect
//  at creation against the system-wide "Form of Address" setting, which most people never set and
//  which can disagree with the profile, and SwiftUI has no environment value for it. So a marked
//  string is created with inflection OFF and inflected here with an explicit term of address.
//
//  It lives in the domain layer, not in FernletUI, because the copy that needs it is not all on a
//  screen: the planner composes session notes that are STORED on a logged workout, the scoring
//  module writes the companion's fallback lines, AppServices writes a notification's body, and
//  every one of those modules sits on FernletDomainModel and none of them on SwiftUI. FernletUI's
//  `AddressedText` and its `fernletTermOfAddress` environment value are the view half, built on this.
//
//  Measured traps the helpers close (macOS 26 Foundation, 2026-10-20 and 2026-10-21):
//  - `String(localized:)` returns the RAW markup ("¿Estás ^[listo](inflect: true)?"), so a marked
//    key must never be read as a plain `String`. `LocalizationBoundaryTests` part I holds that wall;
//    ``AddressedCopy/string(_:addressing:)`` is the `String` path that is safe.
//  - Inflection follows each run's `languageIdentifier` attribute, not the `locale:` argument, and
//    a run can come back tagged with a language other than the one the text was resolved in. The
//    helper sets it from the resource's locale before inflecting.
//  - `AttributedString(localized:)` parses the RESOLVED text as Markdown, interpolated arguments
//    included: a `String(localized:)` that read "Name: *Row* 2" reads "Name: Row 2" through it.
//    An argument that is user data goes in through ``AddressedCopy/argument(_:)``, which escapes it.
//  - The second pass inflects GENDER only. A count marked for plural agreement
//    (`^[\(n) serving](inflect: true)`) loses its agreement once inflection is off at creation —
//    "Made 3 time." where `Text` says "Made 3 times." — and `inflected()` does not restore it. So
//    count-agreed copy stays on `Text` / `AttributedString(localized:)`; none of the keys this file
//    serves carries a count.
//
//  Package callers build the resource with their own module's bundle,
//  `LocalizedStringResource("key", defaultValue: …, bundle: .module, comment: …)`: a resource
//  created in a package defaults to `Bundle.main`, which would silently miss the module's catalog.
//
//  The resolver itself, `AddressedCopy`, is declared in `FernletDomainCore` (re-exported by this module), so the Apple
//  Watch can resolve its own copy without linking the domain model. It holds no key; this file keeps the profile's half.
//

import Foundation

public extension BiologicalSex {
    /// The grammatical form Fernlet's copy takes when it describes the user: feminine for
    /// `.female`, masculine for `.male`. Words such as "listo" in a Spanish translation agree
    /// with it through ``AddressedCopy``.
    var termOfAddress: TermOfAddress {
        switch self {
        case .female: .feminine
        case .male: .masculine
        }
    }
}
