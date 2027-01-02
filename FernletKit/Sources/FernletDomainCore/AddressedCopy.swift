// AddressedCopy.swift
// FernletDomainCore
//
// Copy that describes the user agrees with the user (Spanish round, 2026-10-20): the resolver. Why it exists, the traps
// it closes and `BiologicalSex.termOfAddress` are in FernletDomainModel's `AddressedCopy.swift`.
//
// It holds no key and no catalog of its own: every resource comes from the caller, with the caller's bundle.

import Foundation

/// Resolves catalog copy whose translation marks the words that describe the user with
/// `^[…](inflect: true)`, inflected for an explicit term of address instead of the system's.
///
/// Use it for every key whose translation carries a user-agreement mark, with the user's real term
/// (`BiologicalSex.termOfAddress` of the effective body profile, which a view reads from FernletUI's
/// `fernletTermOfAddress` environment value). Copy without such a mark renders identically through
/// it, so a call site never needs to know which languages mark a key. `LocalizationBoundaryTests`
/// part I2 pins every user-gendered key to an addressed reader: its literal must sit inside a
/// ``string(_:addressing:)`` or ``attributed(_:addressing:)`` call (or FernletUI's `AddressedText`,
/// or the announcer's `announce(_:_:addressing:)`), never `String(localized:)`, `Text("…")` or
/// ``plain(_:)``.
///
/// **Concurrency:** nonisolated and stateless. `LocalizedStringResource`, `AttributedString` and
/// `TermOfAddress` are all `Sendable`, so a store, a planner or a background formatter may call it.
public nonisolated enum AddressedCopy {
    /// The resolved, inflected text, keeping any Markdown styling the translation carries.
    ///
    /// - Parameters:
    ///   - resource: The catalog entry. Its `locale` (`.current` unless the caller set one) names
    ///     the language the text resolves and inflects in. Built in a package, it must name the
    ///     module's bundle (`bundle: .module`).
    ///   - address: Usually `BiologicalSex.termOfAddress` of the effective profile.
    public static func attributed(
        _ resource: LocalizedStringResource, addressing address: TermOfAddress
    ) -> AttributedString {
        var options = AttributedString.LocalizationOptions()
        options.inflect = false
        var text = AttributedString(localized: resource, options: options)
        let locale = resource.locale
        if let language = locale.language.languageCode?.identifier {
            text.languageIdentifier = language
        }
        return text.inflected(locale: locale, userTermOfAddress: address)
    }

    /// The resolved, inflected text as a plain `String`: the safe way to read a marked key where a
    /// `String` is required (a notice, an alert message, an accessibility label, a stored note).
    public static func string(
        _ resource: LocalizedStringResource, addressing address: TermOfAddress
    ) -> String {
        String(attributed(resource, addressing: address).characters)
    }

    /// The resolved text of copy that never describes the user, as a plain `String`, for a caller
    /// with no profile to hand (a pure formatter, a background task's title).
    ///
    /// It still consumes any grammar-agreement markup, so a marked translation can never reach the
    /// screen or VoiceOver raw; a word that does describe the user would come out masculine, so such
    /// copy goes through ``string(_:addressing:)`` instead (part I2 fails a user-gendered key read
    /// here). It is not a plural path either: see the file header. `LocalizationBoundaryTests` part I
    /// bans the bare `String(localized: resource)` this replaces.
    public static func plain(_ resource: LocalizedStringResource) -> String {
        string(resource, addressing: .masculine)
    }

    /// `text` escaped so it comes back verbatim from the Markdown parse ``attributed(_:addressing:)``
    /// runs over its resolved text, for an interpolated argument that is data rather than copy (an
    /// exercise's name, which a person may have typed, or a formatted weight).
    ///
    /// Every ASCII punctuation or symbol character gets a backslash, which CommonMark consumes and
    /// any other character is left alone. Measured 2026-10-21 against `*bold* _x_ [a](b)`, backticks,
    /// `<http://…>`, `~~s~~`, HTML and entities, a lone or trailing backslash, an apostrophe and a
    /// percent sign: each came back byte for byte, where the unescaped argument lost its markers.
    public static func argument(_ text: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(text.utf8.count)
        for character in text {
            if character.isASCII, character.isPunctuation || character.isSymbol {
                escaped.append("\\")
            }
            escaped.append(character)
        }
        return escaped
    }
}
