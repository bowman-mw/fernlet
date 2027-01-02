// LocalizationBoundaryTests.swift
// FernletTests
//
// The "localization wall" — sibling of the S3 privacy wall (S3BoundaryTests), the no-tracking wall
// (NoTrackingBoundaryTests), and the Power-of-10 wall (PowerOfTenBoundaryTests).
//
// THE RULE: every string in this codebase is exactly ONE of two things, and never both.
//
//   * a TOKEN — a persisted `rawValue`, a mesh wire byte, an AI prompt word, a dictionary key, a
//     matching input, an accessibility identifier, an export/schema field. Tokens are English
//     FOREVER: they are compared, decoded, signed, and shipped between processes and devices, and a
//     token that changes with the user's language silently stops matching itself.
//   * DISPLAY — text a person reads. Only display localizes.
//
// Where one string does both jobs it must be FORKED: the token keeps its exact characters (so
// already-persisted data still decodes) and a separate display property is added beside it.
//
// Why a wall and not a code review. Every failure mode this file guards is SILENT — nothing crashes,
// no test goes red on its own, and the damage shows up as data loss or wrong behaviour in a language
// nobody on the team reads:
//   - `String(localized:)` without `bundle: .module` inside a package resolves against `Bundle.main`,
//     finds nothing, and returns the English literal. The build is clean and the string is simply
//     never translated (A).
//   - a localized enum `rawValue` re-encodes user data under a translated key; the sealed columns
//     that decode with `compactMap` then drop every row they can no longer match (B).
//   - a drifted widget raw value makes the extension render the neutral companion forever — two
//     processes, no shared type, and no existing test spanning both (C).
//   - a localized derived-signal phrase silently opens or closes the six `==` gates that steer the
//     AI, the gentle offer, and the recommended workout intensity (D).
//
// Every scan DISCOVERS its inputs from the file system via ``RepoRoot`` and carries a hard FLOOR, so
// a moved root or a broken enumerator fails loudly instead of passing vacuously over zero files (the
// S3BoundaryTests house rule). Every pure matcher is exercised by planted fixtures — one snippet that
// MUST trip it and a near-miss that MUST NOT — because part A legitimately finds zero call sites on
// the day it is written, and a matcher nobody has proven is indistinguishable from a matcher that
// never fires.
//
// ─────────────────────────────────────────────────────────────────────────────────────────────
// THE HONEST CEILING. These are GREP WALLS over Swift source, not a compiler, and the difference
// is not academic: an adversarial review of the first draft walked through 8 of 8 planted
// evasions. Every one is fixed and fixtured (`hardenedRulesCatchTheMeasuredEvasions`), but the
// exercise established the shape of what a source scan can and cannot promise, and pretending
// otherwise is how a wall gets trusted past its competence.
//
// What these rules DO catch: a display literal handed to one of the ~25 named SwiftUI heads; a
// `LocalizedStringKey` held in a property, a parameter default, a single- or multi-line collection
// literal, or a function return; an accessibility label/value/hint declared `String`, including
// across a wrapped signature; a `String(localized:)` in package source that does not resolve
// against `.module` — INCLUDING one that passes `bundle: .main`, which is the app→package migration
// typo and reads as compliant to any "is there a bundle argument" test; a bare sentence returned
// from a `LocalizedError`'s `errorDescription` / `failureReason` / `recoverySuggestion`, in either
// root, in every shape the sweep measured — implicit return, explicit return, stored property, or a
// literal laundered through a `let`; a bare literal ASSIGNED to a UIKit display or accessibility
// property, in either root, including through `??` and through a ternary wrapped onto its own
// lines; ANY uncatalogued letter-bearing literal in `App/FernletMessagesExtension`, the one UIKit
// target; and — through the pinned lists — a revert of any member THIS round forked, or of any key
// it put in a catalog.
//
// What they CANNOT catch, and never will:
//   * A HEAD NOT ON THE LIST. `displayInitializers`/`displayModifiers` are enumerations. A literal
//     passed to a SwiftUI API nobody has written down is invisible; the lists grow by someone
//     noticing, which is exactly the fallibility a wall is supposed to remove.
//   * A MEMBER NOT NAMED LIKE ONE. Rule F keys off four name fragments. Rename the member to
//     `spokenName: String` and it matches nothing — the measured evasion (g). `forkedMembers`
//     answers it for this round's work by pinning names; it cannot answer it for code not yet
//     written.
//   * INDIRECTION THROUGH A TYPE. A literal assigned to a `String` and passed through two
//     functions, a struct field, or a dictionary before reaching a display API is a data-flow
//     question. No line-oriented scan resolves it.
//   * COPY A `LocalizedError` BUILDS SOMEWHERE ELSE. Rule G reads the three copy members' own
//     bodies. A conformance whose `errorDescription` returns `Self.copy(for: self)`, or an
//     associated value that arrived as an English literal from its thrower, is the same data-flow
//     question — and `FernletLockError.invalidCredential` is a live example of the second, exempt
//     by design because the pass-through IS its contract. Its throwers in `FernletLock` pass
//     catalog sentences since the Spanish round (pinned in ``settingsLaneForkKeys``), which this
//     rule could not have told you.
//   * WHETHER A KEY IS ANY GOOD. A key can be present, bundled, harvested — and still be spliced
//     into a sentence a translator cannot reorder, or carry an English plural rule. Reviews find
//     those; this file cannot — except the one plural shape it can read off the catalog, a count
//     right before a plural noun with no plural forms (I4).
//   * WHETHER THE STRING ACTUALLY RESOLVES AT RUNTIME. Harvesting is checked here
//     (`everyForkedStringActuallyReachedItsCatalog` reads the committed catalogs); RESOLUTION is
//     not, and today it CANNOT be from inside the test bundle. Every package catalog in this repo
//     is English-only, and an all-English `.xcstrings` compiles to nothing — the module resource
//     bundles ship EMPTY, with `defaultValue` doing the rendering. There is therefore no runtime
//     lookup to assert on yet, which is why the catalog-FILE pins
//     (`theModuleStringCatalogsAddedBySection40StillExist`) are the guard.
//
//     The runtime check is a MANUAL procedure, recorded here so it is repeatable:
//       1. Add an `"fr"` localization with a distinctive value to one key in the module's
//          `Localizable.xcstrings` (e.g. `ui.action.save` → "ENREGISTRER-TEST").
//       2. Build the app scheme. SwiftPM now emits a non-empty `fr.lproj` into that module's
//          resource bundle.
//       3. Run with `-AppleLanguages (fr)` and confirm the string renders as the French value.
//          If it renders English, the lookup is going to `Bundle.main` and the `bundle: .module`
//          is missing or wrong.
//       4. Revert the injected localization.
//     This was performed against `FernletUI` for review §4.0 and resolved correctly through
//     `Bundle.module`; redo it whenever a module gains its first real translation.
//
// UNCATALOGUED DISPLAY COPY — the named deferred class. Several modules ship strings a person reads
// that reach no catalog at all, and they are deferred rather than forgotten. The largest entry this
// list ever carried was never on it: `App/FernletMessagesExtension` shipped 57 uncatalogued
// sentences for a whole round without anyone writing them down, because no rule scanned the target
// and no inventory covered it. Rules H1/H2 closed it, and this paragraph is the reminder that the
// inventory below is only ever as good as the sweep that produced it. None is a bug today
// (no non-English locale ships); each becomes one the day a translation lands, which is when it is
// hardest to find, so the inventory lives here rather than in a status report nobody can grep.
//
// The `LocalizedError` sweep changed the SHAPE of this list. Four modules — `AIProviders`,
// `CloudKitSync`, `FernletFoundation` and `HealthKitGateway` — previously had no
// `Localizable.xcstrings` at all, so their copy was not merely unswept but had nowhere to go. Each
// now owns a catalog and a `TARGETS` line in `Scripts/sync-string-catalogs.sh`, so what is left in
// them is an ordinary `String(localized:bundle:.module)` sweep rather than a blocked one:
//
//   * `FernletScoring` — HAS A CATALOG since the Spanish round's step 2 (2026-10-20): the
//     companion's AI-fallback lines (`FernletVoice`), the AI-free workout suggestion's note and the
//     starter goals (`WorkoutFallbackCopy`) are keys under `fernletVoice.*` / `workoutFallback.*`.
//     The fallback workouts' NAMES are not: they are stored `Workout.name`s, frozen as
//     `WorkoutFallbackName` (FernletDomainModel) and drawn through `Workout.displayedName`
//     (``frozenFallbackWorkoutNames()``). `MealParser`'s "Meal" default name and its
//     rough-estimate note ("A rough estimate from what you typed. …") are stored meal text drawn verbatim by the food log, so they stay
//     English until the food side gives them a draw-time mapping. The derived-signal and readiness
//     phrasing once listed here lives in `LocalPersistence`'s `DerivedSignalFactory`, not in this
//     module: several of those strings are ALSO logic tokens that six call sites compare with `==`
//     (see part D below), so localizing them requires the token/display FORK, not a
//     `String(localized:)` sweep. Part D is what stops a sweep from silently breaking those gates.
//   * `HealthKitGateway` — CLOSED in the Spanish round (2026-10-20). `HealthCapability.title` and
//     `.summary` (the 14 strings this entry listed) are catalog keys, and so is every status line of
//     `HealthKitAuthorizationViewModel`, the readers that used to `.lowercased()` a title mid-sentence
//     (they read `HealthCapability.inSentenceName` now). Left: `HKAuthorizationStatus.fernletLabel`,
//     which nothing reads.
//   * `PrivateHealthStore`-adjacent copy — the Tier-2 memory CATEGORY rendered by `SettingsSheet`.
//     These are sealed modules and deliberately have NO catalog: the fork belongs at the app-target
//     caller. Every drawn word of the sealed cycle vocabulary now has one in `CycleTrackerView.swift`
//     — `PeriodFlowLevel`, `CervicalMucusQuality` and `OvulationTestResult`, then (Spanish round,
//     2026-10-20) `PeriodSymptom.displayName` and `CyclePhase.displayName` / `inSentenceName` — and
//     the sealed `title`s are left in place with no on-screen reader
//     (`theCycleSurfacesNeverDrawTheSealedTitles`). Settings' Core memory categories draw through
//     `MemoryCategoryName`; the Debug page's Tier-2 category is the remaining one.
//
// Part G's allowlist is now EMPTY, and that is the finished state. It held `MessageTransportProbe`'s
// three sentences on the argument that their target owned no catalog; rule H2 gave the Messages
// extension one, which retired the argument rather than answering it. Everything inside `#if DEBUG`
// is still exempt, skipped structurally rather than by list — copy that is not in the shipping
// binary cannot be read in the wrong language. `FernletLockError.invalidCredential`'s pass-through
// carries no literal at all. The one live allowlist is H2's token inventory: symbol names, wire
// strings and bundle names that translating would BREAK, each with that argument attached.
//
// Nothing in this file enforces the deferred list — a grep cannot tell a display string from a token
// without knowing what the string is FOR, which is the whole reason the localization wall is a
// token/display discipline and not a lint rule. Part G is the one slice that IS enforceable, because
// `LocalizedError` names its display members for us.
// ─────────────────────────────────────────────────────────────────────────────────────────────

import Foundation
import Testing
import CloudKitSync
@testable import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletUI
import FernletScoring
import LocalPersistence
import PrivateHealthStore
import PrivateMemoryStore
@testable import FoodCatalog
@testable import AIProviders
@testable import Fernlet

/// Grep-wall enforcing the token/display separation that makes localization safe.
///
/// Five independent enforcement areas, each with its own planted-token fixtures:
/// - ``everyPackageLocalizedStringPassesModuleBundle()`` — the `bundle: .module` rule inside
///   `FernletKit/Sources` (A).
/// - the `frozen…Tokens` tests — literal raw values of every enum whose tokens are persisted,
///   sealed, signed, or fed to a prompt (B).
/// - ``widgetSharedModelsMatchTheAppSideCrossProcessContract()`` — the app ↔ widget-extension
///   contract, which no type system spans (C).
/// - ``derivedSignalValuesAreTheFrozenLogicVocabulary()`` and its gate pins — the derived-signal
///   phrases that six call sites string-compare (D).
/// - ``accessibilityCopyIsNeverTypedString()`` and ``localizedErrorCopyIsNeverABareLiteral()`` — the
///   two display surfaces whose type or shape hides them from every other rule (F, G).
/// - ``uikitDisplayCopyIsNeverABareLiteral()`` and
///   ``everyMessagesExtensionLiteralIsCataloguedOrAnArguedToken()`` — the UIKit surface, which
///   ASSIGNS its copy rather than declaring it and so is invisible to F, and the one UIKit target,
///   held shut whole because an assignment rule reaches only a fifth of it (H).
/// - ``inflectionMarkedKeysNeverReachABareString()`` — a key whose text carries `^[…](inflect:)`
///   grammar-agreement markup is never read by `String(localized:)`, which keeps the markup, and
///   ``addressedCopyInflectsForTheProfilesSex()`` — the profile's Sex, not the system setting,
///   decides the user's grammatical gender (I).
/// - ``userGenderedKeysAreReadOnlyThroughAnAddressedReader()`` — copy that describes the user is
///   read only inside an addressed call that names a term, with every literal `.masculine` pinned
///   (``everyMasculineDefaultIsPinnedWithItsReason()``) and every package-built resource on
///   `bundle: .module` (``packageBuiltResourcesNameTheModuleBundle()``) (I2).
/// - ``everyCountedNounHasItsPluralForms()`` — a number followed by a plural noun ("3 recipes", "3 fotos") has
///   one/other plural forms in every language that writes it, so 1 never reads "1 recipes" (I4).
///
/// Concurrency: the scans are pure functions over `String`s read off disk; the two tests that touch
/// app-target types are `@MainActor` because the app target builds with
/// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`.
struct LocalizationBoundaryTests {

    // MARK: - A. The `bundle: .module` wall

    /// The only root scanned by part A: the SPM package.
    ///
    /// `App/` is deliberately NOT scanned. The app target's own bundle IS `Bundle.main`, so the plain
    /// `String(localized:)` form is the CORRECT one there — scanning it would demand `bundle: .module`
    /// where no `.module` accessor even exists, and a wall that asks for the wrong thing gets
    /// disabled. The two app extensions are likewise their own main bundles.
    ///
    /// ProximityKit is not under this root: it is a package dependency since ProximityKit plan step
    /// A1.3, and its package suite of this name holds its sources to the same rules (A, A2, E, F, G and
    /// H1), so the walls here read Fernlet's own modules.
    static let packageSourceRoot = "FernletKit/Sources"

    /// Floor for the package scan (215 `.swift` files at the time of writing). Set well below the real
    /// count so ordinary churn and the ongoing SPM carve-up never trip it, but a root that stops
    /// resolving does.
    static let minimumPackageFilesScanned = 170

    /// A package call site where `bundle:` is not merely unnecessary but IMPOSSIBLE.
    ///
    /// `String(localized:)` has an overload taking a `LocalizedStringResource` — a value the CALLER
    /// built, carrying the bundle the caller attached to it. That overload has no `bundle:`
    /// parameter, and the file doing the resolving holds no key of its own, so failure mode (A) —
    /// a literal in package source silently falling back to English — cannot occur: there is no
    /// literal to fall back to.
    ///
    /// Matched on path AND exact call text so an entry can never drift onto a different call, and
    /// an entry that stops matching is reported rather than left to rot (the
    /// `Scripts/power-of-10-allowlist.json` house rule: every entry states the invariant that makes
    /// it safe).
    struct BundleFreeResolution: Sendable {
        /// Repo-relative path of the file.
        let path: String
        /// The call's exact flattened text, as ``LocalizedCallSite/report`` renders it.
        let call: String
        /// Why `bundle:` cannot apply here.
        let reason: String
    }

    /// Every allowlisted bundle-free resolution. Keep this list at one or two entries; a third
    /// should prompt the question of whether the rule, not the list, needs to change.
    static let bundleFreeResolutions: [BundleFreeResolution] = [
        // FernletAnnouncer's `String(localized: text)` held the first entry until the Spanish round
        // (2026-10-20) routed it through AddressedCopy, so a marked translation is inflected rather
        // than read aloud as raw markup; the resolution it needed now lives in the entry below. The
        // helper's core moved from FernletUI to FernletDomainModel in the gendered-address lane
        // (2026-10-21), so the planner, scoring and notification copy can reach it without SwiftUI, and from there
        // to FernletDomainCore, which the domain model re-exports (2027-01-01), so the Apple Watch can too.
        BundleFreeResolution(
            path: "FernletKit/Sources/FernletDomainCore/AddressedCopy.swift",
            call: "String(localized: resource, options: options)",
            reason: """
                The head of `AttributedString(localized: resource, options: options)`: `resource` is \
                a caller-supplied `LocalizedStringResource`, which carries its own bundle (a package \
                caller builds it with `bundle: .module`), and the resource-taking overload has no \
                `bundle:` parameter. AddressedCopy holds no key of its own; it only inflects what \
                callers resolve (part I).
                """
        )
    ]

    /// One `String(localized:…)` call site found in package source.
    ///
    /// `text` is the WHOLE call — from `String` through its matching close paren, newlines included —
    /// because the argument that matters is routinely written on a later line than the head. Testing
    /// the span rather than the line is what makes multi-line formatting a non-issue.
    struct LocalizedCallSite: Hashable, Sendable {
        /// Repo-relative path of the file the call lives in.
        let path: String
        /// 1-based line of the `String(` head.
        let line: Int
        /// The full call text, from `String` to its matching `)`.
        let text: String
        /// Whether the call resolves against `.module`.
        ///
        /// Not "passes a `bundle:` argument at all", which is what this asked at first and what an
        /// adversarial review walked through by planting `bundle: .main` in package source. Inside
        /// a package `.main` is the APP's bundle — precisely the wrong one, and precisely the typo
        /// an app→package migration produces — so accepting it made the rule agree with the bug.
        let passesBundle: Bool

        /// `path:line: <call text, single-lined>` — pasteable straight into a search.
        var report: String {
            let flattened = text
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .joined(separator: " ")
            return "\(path):\(line): \(flattened)"
        }
    }

    /// Inside an SPM module, `String(localized:)` resolves its key against `Bundle.main` — the APP's
    /// bundle — unless `bundle: .module` is passed. The package's `Localizable.xcstrings` lives in the
    /// module bundle, so the lookup misses, falls back to the English literal baked into the code, and
    /// returns it. Nothing throws, nothing warns, no test fails: the string is simply never translated
    /// for the life of the product.
    ///
    /// That is why this is a wall and not a lint note. The mistake is invisible in every English build
    /// — which is every build anyone on this project runs — and only shows up as a half-translated
    /// screen in a language the team cannot proofread.
    ///
    /// The FLOOR is on FILES SCANNED, not on call sites found. Call-site count is not a health signal:
    /// it was zero when localization Phase 1 started, 96 a few hours later, and it will keep moving —
    /// while a green run here always means "no violations", which is indistinguishable from "the scan
    /// read nothing" unless the file count is pinned separately. The planted fixtures below carry the
    /// other half of the proof: that the matcher fires at all.
    @Test func everyPackageLocalizedStringPassesModuleBundle() throws {
        let (sites, filesScanned) = try Self.scanPackageForLocalizedCalls()

        #expect(
            filesScanned >= Self.minimumPackageFilesScanned,
            """
            Scanned only \(filesScanned) Swift files under \(Self.packageSourceRoot) (floor \
            \(Self.minimumPackageFilesScanned)) — the root moved or the enumerator broke, and this \
            wall is now passing without looking at anything.
            """
        )

        let bundleless = sites.filter { !$0.passesBundle }
        let offenders = bundleless.filter { !Self.isAllowlistedBundleFree($0) }
        #expect(
            offenders.isEmpty,
            """
            \(offenders.count) `String(localized:)` call(s) inside FernletKit omit `bundle: .module`. \
            Inside a package that resolves against Bundle.main, finds no catalog entry, and silently \
            returns the English literal FOREVER — no error, no warning, no failing test but this one. \
            Add `bundle: .module` to each:
            \(offenders.map(\.report).sorted().joined(separator: "\n"))
            """
        )

        // Allowlist hygiene: an entry that no longer matches anything is an entry nobody is
        // reading, and it would silently cover the next call that happens to land on that text.
        let unused = Self.bundleFreeResolutions.filter { entry in
            !bundleless.contains { Self.matches(entry, $0) }
        }
        #expect(
            unused.isEmpty,
            """
            \(unused.count) allowlisted bundle-free resolution(s) match no call any more. Delete \
            them — a stale entry is a hole nobody is watching:
            \(unused.map { "\($0.path): \($0.call)" }.sorted().joined(separator: "\n"))
            """
        )
    }

    /// Whether a bundle-less call is one of the ``bundleFreeResolutions``.
    static func isAllowlistedBundleFree(_ site: LocalizedCallSite) -> Bool {
        bundleFreeResolutions.contains { matches($0, site) }
    }

    /// Exact path AND exact flattened-call match — never a prefix or a path-only match, so an entry
    /// cannot widen to cover a neighbouring call added later in the same file.
    static func matches(_ entry: BundleFreeResolution, _ site: LocalizedCallSite) -> Bool {
        guard site.path == entry.path else { return false }
        return site.report.hasSuffix(": \(entry.call)")
    }

    /// Fixture: the bundle-free allowlist covers exactly one call in exactly one file.
    ///
    /// An allowlist is only as good as its narrowness. This plants the two ways a well-meaning
    /// entry usually widens — the same call text appearing in a different module, and a genuinely
    /// bad neighbouring call in the allowlisted file — and proves neither is swallowed.
    @Test func bundleFreeAllowlistCoversOnlyItsExactCall() throws {
        let entry = try #require(Self.bundleFreeResolutions.first)

        let exact = LocalizedCallSite(path: entry.path, line: 1, text: entry.call, passesBundle: false)
        #expect(Self.isAllowlistedBundleFree(exact))

        // Same call text, another module — the resource might come from anywhere there.
        let elsewhere = LocalizedCallSite(
            path: "FernletKit/Sources/ProximityKit/SomeOtherFile.swift",
            line: 1, text: entry.call, passesBundle: false)
        #expect(!Self.isAllowlistedBundleFree(elsewhere))

        // The allowlisted file's NEXT bundle-less call, with a real literal in it, stays a
        // violation — an entry must never turn its file into an exempt file.
        let neighbour = LocalizedCallSite(
            path: entry.path, line: 2,
            text: #"String(localized: "Saved")"#, passesBundle: false)
        #expect(!Self.isAllowlistedBundleFree(neighbour))
    }

    /// The pinned package string catalog must keep existing.
    ///
    /// `FernletDomainModel` is the module the `bundle: .module` path is verified against; deleting its
    /// `Localizable.xcstrings` would not break the build (the lookup just falls through to the English
    /// literal, exactly as an un-catalogued module does), so nothing else would notice.
    @Test func theDomainModelStringCatalogStillExists() {
        let catalog = RepoRoot.url("FernletKit/Sources/FernletDomainModel/Localizable.xcstrings")
        #expect(
            FileManager.default.fileExists(atPath: catalog.path),
            """
            FernletKit/Sources/FernletDomainModel/Localizable.xcstrings is gone. Its absence is \
            SILENT — every `String(localized:…, bundle: .module)` in that module keeps compiling and \
            keeps returning the English literal. Restore it (and its `defaultLocalization: "en"` \
            declaration in FernletKit/Package.swift) rather than deleting this pin.
            """
        )
    }

    /// Fixture: the call scanner flags a bundle-less call, accepts a bundled one, and — the case that
    /// actually matters — reads the `bundle:` argument when it sits on a LATER line than the head, or
    /// when the head itself is split across lines.
    ///
    /// Without this the wall is unfalsifiable. Part A is expected to report zero violations forever —
    /// that is what success looks like — so only a planted token can distinguish "nothing is wrong"
    /// from "the matcher never fires".
    @Test func localizedCallScannerSeesBundleAcrossLineBreaks() {
        let bad = #"let greeting = String(localized: "Hello", comment: "greeting")"#
        let badSites = Self.localizedCalls(in: bad)
        #expect(badSites.count == 1)
        #expect(badSites.first?.passesBundle == false)

        let good = #"let greeting = String(localized: "Hello", bundle: .module, comment: "greeting")"#
        #expect(Self.localizedCalls(in: good).first?.passesBundle == true)

        // The argument on a later line — the formatting the wall exists to survive.
        let multiline = """
        let greeting = String(
            localized: "Hello",
            bundle: .module,
            comment: "greeting"
        )
        """
        let multilineSites = Self.localizedCalls(in: multiline)
        #expect(multilineSites.count == 1, "a `String(` head split from `localized:` must still match")
        #expect(multilineSites.first?.passesBundle == true)

        // A nested call and a paren inside the literal must not end the span early.
        let nested = #"String(localized: "Meals (today)", bundle: .module, comment: String(describing: 1))"#
        #expect(Self.localizedCalls(in: nested).first?.passesBundle == true)

        // AttributedString(localized:) has the same Bundle.main default and the same silent failure.
        let attributed = #"AttributedString(localized: "Hello", comment: "x")"#
        #expect(Self.localizedCalls(in: attributed).first?.passesBundle == false)

        // Near-misses that must NOT be treated as call sites.
        #expect(Self.localizedCalls(in: "let s = LocalizedStringResource(\"Hello\")").isEmpty)
        #expect(Self.localizedCalls(in: "func localizedTitle() -> String { \"x\" }").isEmpty)
        #expect(Self.localizedCalls(in: #"let sample = "String(localized: \"x\")""#).isEmpty,
                "a call named inside a string literal is data, not a call site")

        // The real false positives this scan hit on its first run over the tree: doc comments that
        // WARN against localizing at a wire seam. Six of them, all correct, all would have hard-failed
        // CI. A wall that fires on careful documentation is a wall someone deletes.
        let warningComment = """
        /// **DO NOT LOCALIZE ANY STRING THAT REACHES THIS FUNCTION.** A `String(localized:)` anywhere
        /// upstream makes the canonical bytes locale-dependent.
        // nothing here should ever call String(localized:)
        func appendCanonical() {}
        """
        #expect(Self.localizedCalls(in: warningComment).isEmpty,
                "a comment naming String(localized:) is documentation, not a call")
        #expect(Self.localizedCalls(in: "/* String(localized: \"x\") */\nlet y = 1").isEmpty,
                "block comments are skipped too")

        // A comment INSIDE a call must not be able to fake the bundle argument.
        let fakedBundle = """
        String(localized: "Hello",
               // bundle: .module would go here, but nobody added it
               comment: "greeting")
        """
        #expect(Self.localizedCalls(in: fakedBundle).first?.passesBundle == false)
    }

    // MARK: - A2. Retired meanings get new keys (period-data design 2026-09-30, §10.5)

    /// The app-lock loss copy changed MEANING when cycle history started living in Fernlet whether or
    /// not it was copied to Apple Health ("entries remain in Apple Health" stopped being the promise),
    /// so each string moved to a NEW key and its old key is retired: a new meaning under an old key
    /// keeps every translation of the old promise. The same for the period sheet's two "notes need an
    /// app lock" sentences, which stopped being true when notes began saving without a passcode.
    ///
    /// Source half only: no shipping source may name a retired key, and every new key must be named.
    /// The catalog half (new keys present, retired keys pruned from BOTH catalogs) lands with the
    /// catalog sync that follows this round — it is asserted there rather than here because this
    /// round does not edit `.xcstrings` files.
    @Test func theRetiredLossCopyKeysAreGoneFromSourceAndTheirV2KeysArePresent() throws {
        // The period sheet's refusals retired with the cutover (design §10.4): a log is never refused
        // for sharing any more, and the buffer sentences stopped saying "the rest already saved"
        // (the record is kept FIRST now), so those two moved to `.v2` keys. And "Delete everything"
        // stopped naming only "cycle notes" (§9.11, review L-U4-2): it deletes the whole cycle
        // history, which for a user who never shared with Apple Health is the only copy. Its `.v3` (owner's
        // pick AX-milestones, 2026-12-01) also names the milestones and stamps the wipe clears;
        // its `.v4` stops naming the hangout photos nobody has chosen, which now stay (owner, 2026-12-01, Q1).
        let retired = [
            "\"lock.disclosure.forgottenPasscode\"", "\"lock.reset.required.body\"",
            "\"lock.reset.confirm.message\"", "\"lock.hardBinding.message\"",
            "\"logPeriod.refusal.sharingOff.noLock\"", "\"logPeriod.refusal.notesNeedLock\"",
            "\"logPeriod.refusal.sharingOff\"", "\"logPeriod.refusal.sharingOff.edit\"",
            "\"logPeriod.refusal.healthDenied\"", "\"logPeriod.refusal.healthDenied.edit\"",
            "\"logPeriod.error.bufferUnopenable\"", "\"logPeriod.error.bufferFull\"",
            "\"deleteAll.scope.base\"", "\"deleteAll.scope.base.v2\"", "\"deleteAll.scope.base.v3\"", "\"deleteAll.keptOnPurpose\""
        ]
        let required = [
            "\"lock.disclosure.forgottenPasscode.v2\"", "\"lock.reset.required.body.v2\"",
            "\"lock.reset.confirm.message.v2\"", "\"lock.hardBinding.message.v2\"",
            "\"settings.appLock.reset.message.v2\"",
            "\"logPeriod.error.bufferUnopenable.v2\"", "\"logPeriod.error.bufferFull.v2\"",
            "\"deleteAll.scope.base.v4\"", "\"deleteAll.keptOnPurpose.v2\""
        ]
        var sources = ""
        var fileCount = 0
        for root in ["App", "FernletKit/Sources"] {
            let rootURL = RepoRoot.url(root)
            guard let walker = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else {
                Issue.record("could not enumerate \(root)")
                continue
            }
            for case let url as URL in walker where url.pathExtension == "swift" {
                sources += try String(contentsOf: url, encoding: .utf8)
                fileCount += 1
            }
        }
        #expect(fileCount > 300, "scanned only \(fileCount) files — the walk broke and this wall reads nothing")
        for key in retired {
            #expect(!sources.contains(key), "\(key) is retired (its meaning changed); use its .v2 key")
        }
        for key in required {
            #expect(sources.contains(key), "\(key) is missing — the rewritten loss copy was reverted")
        }
    }

    /// Review C-U2-R4: after an app-lock reset every Sealed backup restore waits for the device owner
    /// (`SealedBackupRestoreHold`). While nothing can RELEASE that hold, no reset or forgotten-passcode
    /// copy may promise a restore. Since design unit 5 the owner's "Restore" in Privacy & Data releases
    /// it (`release()`), and the design's restore sentences are back (§10.5) — so the wall now pins
    /// the other direction too: those four sites DO name the restore, and the lockout card (which is
    /// about the deletion only) still does not.
    @Test func theResetCopyPromisesARestoreExactlyWhenTheOwnerHoldCanBeReleased() throws {
        let hold = try String(contentsOf: RepoRoot.url("App/Fernlet/SealedBackupRestoreHold.swift"), encoding: .utf8)
        #expect(hold.contains("struct SealedBackupRestoreHold"), "the hold moved — this wall reads nothing")
        let releasable = hold.contains("func release(")
        let sites: [(file: String, key: String, promises: Bool)] = [
            ("FernletKit/Sources/FernletLockUI/FernletLockGate.swift", "lock.reset.confirm.message.v2", true),
            ("FernletKit/Sources/FernletLockUI/FernletLockView.swift", "lock.disclosure.forgottenPasscode.v2", true),
            ("FernletKit/Sources/FernletLockUI/FernletLockView.swift", "lock.reset.required.body.v2", false),
            ("FernletKit/Sources/FernletLockUI/FernletTapGate.swift", "lock.tapGate.unrecoverable.body", true),
            ("App/Fernlet/SettingsSheet.swift", "settings.appLock.reset.message.v2", true)
        ]
        for site in sites {
            let source = try String(contentsOf: RepoRoot.url(site.file), encoding: .utf8)
            let text = try #require(LockGateAccessibilityBoundaryTests.defaultValue(for: site.key, in: source),
                                    "\(site.key) is gone from \(site.file) — this wall reads nothing")
            let names = text.localizedCaseInsensitiveContains("restore")
            #expect(names == (releasable && site.promises),
                    "\(site.key) \(names ? "promises" : "omits") a restore (hold releasable: \(releasable)): \(text)")
            // Review U5-backup-v2-L-U5-R5: the journal and intimacy restores write only into an empty
            // store, so a promise of the restore must say to restore before adding new entries.
            #expect(!names || text.contains("before you add new entries"),
                    "\(site.key) promises a restore new entries would block: \(text)")
        }
    }

    // MARK: - B. Frozen token canaries

    /// Sealed cycle symptoms. `PeriodSymptom` raw values ride the ChaChaPoly-encrypted
    /// `MenstrualNarrative.symptomFlags` column, and the decode side maps them with `compactMap` — a
    /// token that no longer matches is not an error, it is a row that quietly disappears.
    ///
    /// So a rename here is UNRECOVERABLE data loss on the most sensitive data in the app: the
    /// ciphertext still decrypts, the JSON still parses, and the symptom the user logged is simply
    /// absent from their history with nothing anywhere saying why. Localize a `title`/`displayName`
    /// beside these; never the `rawValue`.
    @Test func frozenPeriodSymptomTokens() {
        #expect(
            PeriodSymptom.allCases.map(\.rawValue) == [
                "cramps", "headache", "breastTenderness", "moodSwings", "fatigue",
                "bloating", "acne", "backPain", "foodCravings"
            ],
            """
            PeriodSymptom raw values changed. These are SEALED column tokens decoded with `compactMap`: \
            every already-logged symptom that no longer matches is silently dropped from the user's \
            cycle history, and the plaintext to recover it from does not exist anywhere else. If you \
            are localizing symptom names, add a display property and leave `rawValue` alone.
            """
        )
    }

    /// Household row kinds and parts (household step 2a). A `HouseholdKnownKind` raw value is the kind
    /// token written into every row: it is inside the bytes an author's phone signs, and inside the
    /// HMAC that names the row's record. A `HouseholdPart` raw value is the token a phone's
    /// part switches are kept under.
    ///
    /// A changed byte in a kind is not an error anywhere: the row still opens and its signature still
    /// holds, but every phone now reads it as a kind it does not know (kept, passed on, never shown),
    /// and a new copy of the same item gets a different record name, so the old one is never replaced.
    /// The order is pinned too, so a case is only ever appended. Localize a title beside these; never
    /// the `rawValue`.
    @Test func frozenHouseholdRowKindAndPartTokens() {
        #expect(
            HouseholdKnownKind.allCases.map(\.rawValue) == [
                "roster", "key-wrap", "member", "recipe", "product", "food",
                "household-name", "sharing-setting", "grocery", "basic", "gym-item", "house-item",
                "plant", "plant-drink", "pet", "walk-line", "departed-removal", "device",
                "member-look"
            ],
            """
            HouseholdKnownKind raw values changed. These tokens are inside signed household rows and \
            inside the HMAC that names a record: a changed token turns every row of that kind, on every \
            shelf, into one no phone shows, and it can never be replaced under its old name. Add a new \
            kind at the end; never respell or reorder one.
            """
        )
        #expect(
            HouseholdPart.allCases.map(\.rawValue) == ["recipes", "products", "groceries", "home-gym", "house"],
            """
            HouseholdPart raw values changed. A part's token is what a phone's switch for that part is \
            kept under, so a changed token loses the switch a person set. Add a display name beside \
            these and leave `rawValue` alone.
            """
        )
    }

    /// The sixteen suggested basics (household step 3c) are saved under these English names, and a basic's item is a digest of
    /// its name: a token that follows the language would make "Leche" and "Milk" two basics of one household, and a changed one
    /// leaves the old basic on the list beside the new. Localize a suggestion's `title`; never its `token`.
    @Test func frozenSuggestedBasics() {
        #expect(HouseholdGrocerySuggestions.all.map(\.token) == [
            "Milk", "Olive oil", "Paper towels", "Eggs", "Butter", "Bread", "Salt", "Pepper", "Sugar", "Flour", "Rice", "Onions", "Garlic",
            "Coffee", "Dish soap", "Toilet paper"
        ])
        #expect(Set(HouseholdGrocerySuggestions.all.map { HouseholdGroceryNames.basicID($0.token) }).count == 16)
        // Told apart by what is in a row, not by what a screen says of it.
        #expect(HouseholdGroceryList.allCases.map(\.rawValue) == ["everyones", "mine"])
    }

    /// The kinds of row that pass only in person, and what a dish's state says (household step 3a). A token is inside the
    /// bytes a device signs and inside the short name two phones compare rows by; a state is one byte of the row. A changed
    /// one is an error nowhere: an older phone would keep the row and show nothing, and the old copy would never be replaced.
    /// Localize a title beside these; never the token.
    @Test func frozenHouseholdTodayTokens() {
        #expect(HouseholdTodayKind.allCases.map(\.rawValue) == ["dish", "dish-state", "walk", "walk-join"])
        #expect(HouseholdTodayDishState.allCases.map(\.rawValue) == [1, 2, 3, 4])
        #expect(Set(HouseholdTodayKind.allCases.map(\.rawValue)).isDisjoint(with: HouseholdKnownKind.allCases.map(\.rawValue)),
                "no token is both a shelf's and one that passes only in person")
    }

    /// The sealed cycle record's at-rest shape (period-data design 2026-09-30, §5.1, §10.7). One
    /// `CycleRecord` is ONE ciphertext blob whose plaintext is this JSON — the same bytes the pending
    /// buffer's v2 payload and the Sealed backup's chunks carry. Every key and every raw value in it is
    /// a TOKEN: a renamed key reads as a missing field (a block goes UNKNOWN, a record goes dead), a
    /// renamed raw value decodes as `nil` (the tolerant decoder drops it). Localize `title`, never these.
    @Test func frozenCycleRecordTokens() throws {
        #expect(PeriodFlowLevel.allCases.map(\.rawValue) == ["none", "light", "medium", "heavy", "unspecified"])
        #expect(CervicalMucusQuality.allCases.map(\.rawValue) == ["dry", "sticky", "creamy", "watery", "eggWhite"])
        #expect(OvulationTestResult.allCases.map(\.rawValue) == ["negative", "positive", "indeterminate"])
        #expect(PeriodTemperatureUnit.allCases.map(\.rawValue) == ["fahrenheit", "celsius"])
        #expect(CycleRecordOrigin.allCases.map(\.rawValue) == ["logged", "importedLegacy", "restored", "adoptedFromHealth"])

        let full = CycleRecord(
            event: UserLoggedCycleEvent(
                date: Date(timeIntervalSinceReferenceDate: 800_000_000), flowLevel: .light, basalBodyTemperature: 97.7,
                cervicalMucusQuality: .creamy, ovulationTestResult: .negative, hasIntermenstrualBleeding: true,
                isCycleStart: true, note: "n", symptoms: [.cramps], customSymptomScales: ["k": 1]
            ),
            now: Date(timeIntervalSinceReferenceDate: 800_000_000)
        )
        let object = try #require(try JSONSerialization.jsonObject(with: full.frozenJSON()) as? [String: Any])
        #expect(Set(object.keys) == ["v", "id", "dayKey", "loggedAt", "clinical", "narrative", "origin", "createdAt", "updatedAt"])
        #expect(object["v"] as? Int == 2)
        let clinical = try #require(object["clinical"] as? [String: Any])
        #expect(Set(clinical.keys) == [
            "flowLevel", "isCycleStart", "hasIntermenstrualBleeding", "basalBodyTemperature", "temperatureUnit",
            "cervicalMucusQuality", "ovulationTestResult", "updatedAt"
        ])
        let narrative = try #require(object["narrative"] as? [String: Any])
        #expect(Set(narrative.keys) == ["note", "symptomFlags", "customSymptomScales", "updatedAt"])
        #expect(narrative["symptomFlags"] as? [String] == ["cramps"], "symptoms are stored as their frozen raw values")
        #expect(clinical["temperatureUnit"] as? String == "fahrenheit")
    }

    /// The cutover's at-rest tokens outside the sealed blob (period-data design 2026-09-30, §10.7): the
    /// Apple Health metadata key every mirror sample carries — a renamed key would make the legacy
    /// import re-adopt every post-cutover mirror as an "unmarked" pre-cutover sample — and the two
    /// legacy-import markers and their value, whose respelling would re-run a finished import (or
    /// re-import the Health copies a user kept through "Delete everything").
    @Test func frozenCycleCutoverTokens() {
        #expect(FernletCycleRecordMirror.recordIDKey == "FernletCycleRecordID")
        #expect(CycleLegacyImportLedger.narrativesKey == "fernlet.cycleRecord.legacyImport.narratives")
        #expect(CycleLegacyImportLedger.samplesKey == "fernlet.cycleRecord.legacyImport.samples")
        #expect(CycleLegacyImportLedger.doneValue == "done")
    }

    /// The Sealed backup v2 at-rest tokens (design 2026-09-30, §5.1, §5.2, §10.2): the chunk
    /// envelope's keys and version — a renamed key makes every set in iCloud unreadable to the next
    /// build — the v1 writer token, the grammars of the accepted head
    /// (`"<acceptor>:<writer>:<generation>:<salt8>"`) and the observed head
    /// (`"<acceptor>:<writer>:<generation>"`) and the in-flight generation (`"<acceptor>:<generation>"`),
    /// the period's four defaults keys (a respelling would reopen a resolved restore, resurrecting
    /// deleted entries, forget the set this install may replace, or forget what this install wrote)
    /// and the set-scoped suffix record name.
    @MainActor
    @Test func frozenSealedBackupV2Tokens() throws {
        let tag = SealedBackupWriterTag.tag(forBinding: Data("w".utf8))
        let head = try SealedBackupV2Format.encode(SealedBackupV2Envelope<CycleRecord>(writer: tag, set: tag, total: 0, records: []))
        let headObject = try #require(try JSONSerialization.jsonObject(with: head) as? [String: Any])
        #expect(Set(headObject.keys) == ["v", "writer", "set", "total", "records"])
        #expect(headObject["v"] as? Int == 2)
        let tail = try SealedBackupV2Format.encode(SealedBackupV2Envelope<CycleRecord>(writer: tag, set: tag, total: nil, records: []))
        let tailObject = try #require(try JSONSerialization.jsonObject(with: tail) as? [String: Any])
        #expect(Set(tailObject.keys) == ["v", "writer", "set", "records"])
        // G9-3: the journal head's private memories sit under their own frozen key, beside the body tallies'.
        let memories = SealedBackupPrivateMemories(memories: [MemoryNote(category: "note", text: "x")])
        let withMemories = try SealedBackupV2Format.encode(SealedBackupV2Envelope<CycleRecord>(writer: tag, set: tag, total: 0, records: [], privateMemories: memories))
        let withMemoriesObject = try #require(try JSONSerialization.jsonObject(with: withMemories) as? [String: Any])
        #expect(Set(withMemoriesObject.keys) == ["v", "writer", "set", "total", "records", "privateMemories"])
        #expect((withMemoriesObject["privateMemories"] as? [String: Any])?["v"] as? Int == 1)
        #expect(SealedBackupHeadStamp.v1Writer == "v1")
        #expect(SealedBackupBookkeeping.periodRestoreResolvedKey == "fernlet.cycleRecord.periodRestoreResolved")
        #expect(SealedBackupBookkeeping.periodAcceptedHeadKey == "fernlet.sealedBackup.periodAcceptedHead")
        #expect(SealedBackupBookkeeping.periodObservedHeadKey == "fernlet.sealedBackup.periodObservedHead")
        #expect(SealedBackupBookkeeping.periodInFlightKey == "fernlet.sealedBackup.periodInFlight")
        let defaults = try #require(UserDefaults(suiteName: "fernlet.tests.v2Grammar.\(UUID().uuidString)"))
        let bookkeeping = SealedBackupBookkeeping(defaults: defaults, legacyLatch: { _ in false })
        let stamp = SealedBackupHeadStamp(writer: "w2", generation: 7)
        bookkeeping.recordAcceptedHead(SealedBackupAcceptedHead(stamp: stamp, saltPrefix: "0a0b"), .periodData, installTag: "me")
        bookkeeping.recordObservedHead(stamp, .periodData, installTag: "me")
        #expect(defaults.string(forKey: SealedBackupBookkeeping.periodAcceptedHeadKey) == "me:w2:7:0a0b")
        #expect(defaults.string(forKey: SealedBackupBookkeeping.periodObservedHeadKey) == "me:w2:7")
        bookkeeping.recordInFlight(7, .periodData, installTag: "me")
        bookkeeping.recordInFlight(5, .periodData, installTag: "me")
        #expect(defaults.string(forKey: SealedBackupBookkeeping.periodInFlightKey) == "me:7", "<acceptor>:<generation>, only ever raised")
        #expect(CloudKitDataService.parseSealedBackupSuffixName("sealed-backup.periodData.chunk.3.\(tag)", base: "sealed-backup.periodData")?.setTag == tag,
                "the set-scoped suffix name: <base>.chunk.<i>.<set>")
    }

    /// Unit B2 (design 2026-09-30, §10.2): the intimate-log backup's four defaults keys (a respelling
    /// would reopen a resolved restore and merge a stale copy back in behind the user's deletes, or
    /// forget the set this install may replace, the iPhone whose set it keeps, or what it wrote), each
    /// in its frozen value grammar, and the `IntimacyLog` coding keys every backup chunk carries (a
    /// renamed key would make every older set unreadable).
    @MainActor
    @Test func frozenIntimacyBackupV2Tokens() throws {
        #expect(SealedBackupBookkeeping.intimacyRestoreResolvedKey == "fernlet.intimacyLog.restoreResolved")
        #expect(SealedBackupBookkeeping.intimacyAcceptedHeadKey == "fernlet.sealedBackup.intimacyAcceptedHead")
        #expect(SealedBackupBookkeeping.intimacyObservedHeadKey == "fernlet.sealedBackup.intimacyObservedHead")
        #expect(SealedBackupBookkeeping.intimacyInFlightKey == "fernlet.sealedBackup.intimacyInFlight")
        let defaults = try #require(UserDefaults(suiteName: "fernlet.tests.v2IntimacyGrammar.\(UUID().uuidString)"))
        let bookkeeping = SealedBackupBookkeeping(defaults: defaults, legacyLatch: { _ in true })
        #expect(bookkeeping.seedRestoreMarkerIfAbsent(.intimacyLogs))
        #expect(defaults.object(forKey: SealedBackupBookkeeping.intimacyRestoreResolvedKey) as? Bool == true)
        let stamp = SealedBackupHeadStamp(writer: "w2", generation: 7)
        bookkeeping.recordAcceptedHead(SealedBackupAcceptedHead(stamp: stamp, saltPrefix: "0a0b"), .intimacyLogs, installTag: "me")
        bookkeeping.recordObservedHead(stamp, .intimacyLogs, installTag: "me")
        bookkeeping.recordInFlight(7, .intimacyLogs, installTag: "me")
        #expect(defaults.string(forKey: SealedBackupBookkeeping.intimacyAcceptedHeadKey) == "me:w2:7:0a0b")
        #expect(defaults.string(forKey: SealedBackupBookkeeping.intimacyObservedHeadKey) == "me:w2:7")
        #expect(defaults.string(forKey: SealedBackupBookkeeping.intimacyInFlightKey) == "me:7")
        let log = IntimacyLog(id: UUID(), dayKey: "2026-01-02", eventDate: Date(timeIntervalSince1970: 0), note: "n",
                              healthKitExternalUUID: "hk", createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0))
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(log)) as? [String: Any])
        #expect(Set(object.keys) == ["id", "dayKey", "eventDate", "note", "healthKitExternalUUID", "createdAt", "updatedAt"])
    }

    /// Unit B3 (design 2026-09-30, §10.2): the journal backup's four defaults keys (a respelling would
    /// reopen a resolved restore and merge a stale copy back in behind the user's deletes, or forget the
    /// set this install may replace, the iPhone whose set it keeps, or what it wrote), each in its frozen
    /// value grammar; the `JournalNarrative` coding keys every backup chunk carries (a renamed key would
    /// make every older set unreadable); and the journal rows' accessibility identifiers, the catch-up
    /// line keeping the pre-v2 deferral line's.
    @MainActor
    @Test func frozenJournalBackupV2Tokens() throws {
        #expect(SealedBackupBookkeeping.journalRestoreResolvedKey == "fernlet.journalNarrative.restoreResolved")
        #expect(SealedBackupBookkeeping.journalAcceptedHeadKey == "fernlet.sealedBackup.journalAcceptedHead")
        #expect(SealedBackupBookkeeping.journalObservedHeadKey == "fernlet.sealedBackup.journalObservedHead")
        #expect(SealedBackupBookkeeping.journalInFlightKey == "fernlet.sealedBackup.journalInFlight")
        let defaults = try #require(UserDefaults(suiteName: "fernlet.tests.v2JournalGrammar.\(UUID().uuidString)"))
        let bookkeeping = SealedBackupBookkeeping(defaults: defaults, legacyLatch: { _ in true })
        #expect(bookkeeping.seedRestoreMarkerIfAbsent(.journalNarratives))
        #expect(defaults.object(forKey: SealedBackupBookkeeping.journalRestoreResolvedKey) as? Bool == true)
        let stamp = SealedBackupHeadStamp(writer: "w3", generation: 9)
        bookkeeping.recordAcceptedHead(SealedBackupAcceptedHead(stamp: stamp, saltPrefix: "0c0d"), .journalNarratives, installTag: "me")
        bookkeeping.recordObservedHead(stamp, .journalNarratives, installTag: "me")
        bookkeeping.recordInFlight(9, .journalNarratives, installTag: "me")
        #expect(defaults.string(forKey: SealedBackupBookkeeping.journalAcceptedHeadKey) == "me:w3:9:0c0d")
        #expect(defaults.string(forKey: SealedBackupBookkeeping.journalObservedHeadKey) == "me:w3:9")
        #expect(defaults.string(forKey: SealedBackupBookkeeping.journalInFlightKey) == "me:9")
        let date = Date(timeIntervalSince1970: 0)
        let entry = JournalNarrative(id: UUID(), dayKey: "2026-01-02", tag: .good, entryDate: date, text: "t",
                                     emotions: ["e"], createdAt: date, updatedAt: date)
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as? [String: Any])
        #expect(Set(object.keys) == ["id", "dayKey", "tag", "entryDate", "text", "emotions", "createdAt", "updatedAt"])
        let copy = SealedBackupV2RowCopy.journal
        #expect(copy.identifier("heldByAnotherDevice") == "privacy.sealedBackup.journal.heldByAnotherDevice")
        #expect(copy.identifier("removeUnopenable") == "privacy.sealedBackup.journal.removeUnopenable")
        #expect(copy.catchUpIdentifier == "privacy.sealedBackup.journalDeferred")
        #expect(SealedBackupV2RowCopy.intimacy.identifier("restoreHere") == "privacy.sealedBackup.intimacy.restoreHere")
        #expect(SealedBackupV2RowCopy.intimacy.catchUpIdentifier == "privacy.sealedBackup.intimacyDeferred")
    }

    /// Round 7: the World passport backup's frozen tokens — its payload rawValue (a record name and part
    /// of the AAD), its four defaults keys in their value grammars, its record's coding keys (a renamed
    /// key would make every earlier set unreadable), its switch's preference key, and its rows'
    /// accessibility identifiers.
    @MainActor
    @Test func frozenPassportBackupV2Tokens() throws {
        #expect(SealedBackupPayloadType.worldPassport.rawValue == "worldPassport")
        #expect(SealedBackupBookkeeping.passportRestoreResolvedKey == "fernlet.worldPassport.restoreResolved")
        #expect(SealedBackupBookkeeping.passportAcceptedHeadKey == "fernlet.sealedBackup.passportAcceptedHead")
        #expect(SealedBackupBookkeeping.passportObservedHeadKey == "fernlet.sealedBackup.passportObservedHead")
        #expect(SealedBackupBookkeeping.passportInFlightKey == "fernlet.sealedBackup.passportInFlight")
        let defaults = try #require(UserDefaults(suiteName: "fernlet.tests.v2PassportGrammar.\(UUID().uuidString)"))
        let bookkeeping = SealedBackupBookkeeping(defaults: defaults, legacyLatch: { _ in false })
        #expect(bookkeeping.seedRestoreMarkerIfAbsent(.worldPassport))
        #expect(defaults.object(forKey: SealedBackupBookkeeping.passportRestoreResolvedKey) as? Bool == false)
        let stamp = SealedBackupHeadStamp(writer: "w3", generation: 9)
        bookkeeping.recordAcceptedHead(SealedBackupAcceptedHead(stamp: stamp, saltPrefix: "0c0d"), .worldPassport, installTag: "me")
        bookkeeping.recordObservedHead(stamp, .worldPassport, installTag: "me")
        bookkeeping.recordInFlight(9, .worldPassport, installTag: "me")
        #expect(defaults.string(forKey: SealedBackupBookkeeping.passportAcceptedHeadKey) == "me:w3:9:0c0d")
        #expect(defaults.string(forKey: SealedBackupBookkeeping.passportObservedHeadKey) == "me:w3:9")
        #expect(defaults.string(forKey: SealedBackupBookkeeping.passportInFlightKey) == "me:9")
        let record = PassportBackupRecord(id: UUID(), kind: "country", token: "US", date: Date(timeIntervalSince1970: 12))
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
        #expect(Set(object.keys) == ["id", "kind", "token", "first"])
        #expect(object["first"] as? Double == 12, "seconds since 1970")
        let prefs = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(StoragePreferences())) as? [String: Any])
        #expect(prefs["sealedBackupPassportEnabled"] as? Bool == false)
        #expect(prefs["sealedBackupPassportReuploadDeferred"] as? Bool == false)
        let copy = SealedBackupV2RowCopy.passport
        #expect(copy.identifier("heldByAnotherDevice") == "privacy.sealedBackup.passport.heldByAnotherDevice")
        #expect(copy.catchUpIdentifier == "privacy.sealedBackup.passportDeferred")
    }

    /// Sealed journal + trainer-export tokens.
    ///
    /// `FeelingTag` is persisted on every `JournalEntry`, is the memory category for `MemoryNote`, and
    /// rides the sealed journal narrative; `SleepQuality` is persisted on `SleepLog` AND emitted as
    /// `quality.rawValue` in the trainer/coach export JSON, where a human coach's tooling parses it.
    /// Both also decode tolerantly with a parked unknown token — which means a renamed case does not
    /// fail, it parks, freezes to the default (`.neutral` / `.ok`), and reports the wrong mood or the
    /// wrong sleep quality until someone notices by eye.
    @Test func frozenJournalAndSleepTokens() {
        #expect(
            FeelingTag.allCases.map(\.rawValue) == ["bright", "good", "neutral", "quiet", "tired", "hard"],
            """
            FeelingTag raw values changed. They are persisted on every journal entry and ride the \
            sealed journal narrative; the tolerant decoder does not fail on an unknown token, it \
            FREEZES the entry to `.neutral` and parks the original — so past entries silently read as \
            neutral instead of how the user actually felt. Localize `label`, not `rawValue`.
            """
        )
        #expect(
            SleepQuality.allCases.map(\.rawValue) == ["poor", "ok", "good", "great"],
            """
            SleepQuality raw values changed. They are persisted on SleepLog and shipped verbatim as \
            `quality` in the trainer/coach export (TrainerExportBuilder emits `$0.quality.rawValue`), \
            so a rename both freezes existing logs to `.ok` via the tolerant decoder AND hands a \
            coach's tooling a value it cannot parse. Localize `label`/`description`, not `rawValue`.
            """
        )
    }

    /// The companion state, which is a token in two directions at once.
    ///
    /// It is byte-mirrored into the widget extension's app-group JSON (`companionStateRaw`, compared
    /// against the extension's hand-copied `WidgetCompanionState` — see part C) and it is emitted as
    /// `state` in the coach/trainer export schema. Note the capitalization: these raw values are
    /// already display-shaped, which is exactly the trap this wall exists for. They are TOKENS.
    ///
    /// `CompanionState` is not `CaseIterable`, so the live check is per-case; the declaration is also
    /// parsed off disk in part C, which is what catches an ADDED case.
    @Test func frozenCompanionStateTokens() {
        let live = [
            CompanionState.thriving, .okay, .tired, .resting, .sick
        ].map(\.rawValue)
        #expect(
            live == Self.frozenCompanionStateRawValues,
            """
            CompanionState raw values changed (now \(live)). They cross a PROCESS boundary as \
            `companionStateRaw` in the app-group snapshot the widget extension reads — the extension \
            deliberately links no FernletKit product, so nothing but this wall connects the two — and \
            they are the `state` field of the coach export schema. A drift renders the neutral \
            companion in the widget forever. Localize a display name beside them; never these.
            """
        )
    }

    /// The companion's emotions (owner decision 2026-09-24): tokens exactly as frozen as the state.
    ///
    /// A widget-publishable raw value crosses into the widget extension as each moment's
    /// `emotionRaw` in the app-group snapshot's `companionEmotionTimeline`, where the hand-copied
    /// `WidgetCompanionEmotion` re-parses it (part C). They are lower-case, unlike the state — which
    /// only makes them look less like display copy. Rename one and the widget quietly stops drawing
    /// that feeling. Localize `displayName` / `feelingPhrase`; never these.
    @Test func frozenCompanionEmotionTokens() {
        #expect(
            CompanionEmotion.allCases.map(\.rawValue) == Self.frozenCompanionEmotionRawValues,
            """
            CompanionEmotion raw values changed (now \(CompanionEmotion.allCases.map(\.rawValue))). The \
            publishable ones cross a PROCESS boundary as `emotionRaw` in the widget snapshot; the \
            widget links no FernletKit product, so nothing but this wall connects the two sides.
            """
        )
        #expect(
            CompanionEmotion.allCases.filter(\.isWidgetPublishable).map(\.rawValue) == Self.frozenWidgetEmotionRawValues,
            """
            The widget-publishable emotions changed. Widening the set puts a body-signal, friend-heart \
            or petting feeling into the app-group file (see `CompanionEmotion.isWidgetPublishable` for \
            why each is kept in the app); it needs a widget face, a `WidgetCompanionEmotion` case and \
            a privacy-policy line in the same commit.
            """
        )
    }

    /// Meal + workout categories: persisted rows AND Foundation Models prompt vocabulary.
    ///
    /// `MealType` raw values are display-shaped ("Breakfast", "Pre-workout") and are round-tripped
    /// through the model in `FoundationFoodSelection` (`MealType(rawValue: mealType)`) — localize them
    /// and the model's answer stops resolving to a case in any non-English locale, so every AI meal
    /// classification silently falls back. `WorkoutType` is persisted on workout rows and exported as
    /// `type` to the coach; its `allCases` is deliberately narrowed to the four current categories
    /// while the legacy cases stay decodable, so the legacy raw values are pinned individually.
    @Test func frozenMealAndWorkoutTypeTokens() {
        #expect(
            MealType.allCases.map(\.rawValue) == [
                "Breakfast", "Lunch", "Dinner", "Snack", "Pre-workout", "Post-workout"
            ],
            """
            MealType raw values changed. They are persisted on every meal AND they are the vocabulary \
            the on-device model answers with — `FoundationFoodSelection` resolves the model's reply via \
            `MealType(rawValue:)`. Localizing them makes that lookup miss in every non-English locale, \
            so AI meal classification silently degrades to the deterministic fallback. Fork a display \
            property instead.
            """
        )

        let workoutRawValues = [
            WorkoutType.upper, .lower, .armsBack, .mixed, .fullBody, .cardio, .run, .hike
        ].map(\.rawValue)
        #expect(
            workoutRawValues == ["Upper", "Lower", "Arms/Back", "Upper/Mixed", "Full Body", "Cardio", "C210K Run", "Hike"],
            """
            WorkoutType raw values changed (now \(workoutRawValues)). They are persisted on workout \
            rows, exported to the coach as `type`, and four of them are LEGACY cases kept decodable \
            purely so old rows still load — renaming one strands that history. Localize a display name.
            """
        )
        #expect(
            WorkoutType.allCases.map(\.rawValue) == ["Upper", "Lower", "Full Body", "Cardio"],
            """
            WorkoutType.allCases changed. It is deliberately narrowed to the four CURRENT categories \
            so pickers never offer the legacy ones while old rows keep decoding; widening it puts \
            retired categories back in front of users.
            """
        )
    }

    /// The name a workout of a given activity type is SAVED under (2026-10-19).
    ///
    /// `WorkoutActivityType.displayName` used to be English literals doing two jobs: the picker's
    /// label and the name stored when the name field is left blank. It is now localized, and the
    /// stored half is forked into `defaultName`, which must keep these exact spellings: they are
    /// sitting in `Workout.name` and `PlannedWorkout.name`/`.exercises` on every synced row, and the
    /// workout row and week calendar file a logged workout under a category by keyword-matching
    /// English words in its name. A respelling changes nothing visible in English and quietly
    /// re-files history; a Health import rebuilt on a device in another language would flip the
    /// row's name back and forth through the day-record merge.
    @Test func frozenWorkoutActivityDefaultNames() {
        let names = WorkoutActivityType.allCases.map(\.defaultName)
        #expect(
            names == [
                "Running", "Walking", "Hiking", "Cycling", "Indoor Cycling",
                "Yoga", "Pilates", "Barre", "Dance", "Social Dance",
                "Pool Swim", "Open Water Swim", "Rowing", "Elliptical", "Stair Climbing", "Stairs",
                "HIIT", "Kickboxing", "Martial Arts", "Boxing", "Wrestling", "Climbing", "Jump Rope",
                "Tennis", "Basketball", "Soccer", "Pickleball", "Badminton", "Table Tennis",
                "Racquetball", "Squash",
                "Volleyball", "American Football", "Baseball", "Softball", "Hockey", "Rugby", "Lacrosse",
                "Golf",
                "Downhill Skiing", "Cross-Country Skiing", "Snowboarding", "Skating", "Surfing",
                "Core Training", "Flexibility", "Mind and Body", "Tai Chi",
                "Functional Strength Training", "Traditional Strength Training",
                "Cross Training", "Mixed Cardio", "Preparation and Recovery", "Cooldown",
                "Other"
            ],
            """
            WorkoutActivityType.defaultName changed (now \(names)). It is the name a blank-named \
            activity is PERSISTED under and the name a foreign Health import takes, and the category \
            inference keyword-matches it in English. Localize `displayName`, never this.
            """
        )
    }

    /// The four sites that SAVE an activity's name read the frozen half of the fork.
    ///
    /// In English `defaultName` and `displayName` are the same string, so pointing one of these
    /// back at `displayName` compiles, passes every other test, and only shows up on a translated
    /// device — as German names in synced rows and a Health import that renames itself.
    @Test func theSavedActivityNameSitesReadTheFrozenName() throws {
        let sites: [(path: String, needle: String, count: Int, what: String)] = [
            ("App/Fernlet/MoveView.swift", "return selectedActivityType.defaultName", 2,
             "WorkoutSheet.workoutName and WorkoutPlanSheet.plannedName, the names a blank-named log or plan is saved under"),
            ("App/Fernlet/MoveView.swift", "return selectedActivityType?.defaultName ?? \"\"", 1,
             "WorkoutPlanSheet.exerciseText, saved as PlannedWorkout.exercises"),
            ("FernletKit/Sources/HealthKitGateway/WorkoutHealthKitSync.swift",
             "?? activityType.defaultName", 1,
             "the name a Health sample from another app is imported under"),
        ]
        for site in sites {
            let source = try RepoRoot.source(site.path)
            let found = source.components(separatedBy: site.needle).count - 1
            #expect(
                found == site.count,
                """
                \(site.path) contains `\(site.needle)` \(found) time(s), expected \(site.count): \(site.what). \
                A persisted name must be `defaultName`; `displayName` is the user's language and differs \
                per device. If the site moved, re-point this pin at it.
                """
            )
        }
    }

    /// The name a plan is SAVED under when the plan sheet's name field is left blank (2026-10-19).
    ///
    /// It was `"\(split.rawValue) workout"` inline in the plan sheet; it is now
    /// `WorkoutSplit.defaultPlanName`, forked from the localized `defaultPlanDisplayName` the
    /// placeholder and the rows draw. These spellings are on every synced blank-named plan and on
    /// the logged row its completion mints, and the category inference keyword-matches them, so they
    /// stay byte-identical to what the inline literal wrote, raw values and all ("fullBody workout").
    @Test func frozenSplitDefaultPlanNames() throws {
        let names = WorkoutSplit.allCases.map(\.defaultPlanName)
        #expect(
            names == [
                "workout workout", "upper workout", "lower workout", "fullBody workout", "push workout",
                "pull workout", "legs workout", "cardio workout", "recovery workout",
            ],
            """
            WorkoutSplit.defaultPlanName changed (now \(names)). It is the name a blank-named plan is \
            PERSISTED under, and the logged row a completion mints carries it. Localize \
            `defaultPlanDisplayName`, never this.
            """
        )
        let source = try RepoRoot.source("App/Fernlet/MoveView.swift")
        let writes = source.components(separatedBy: "return split.defaultPlanName").count - 1
        #expect(
            writes == 1,
            """
            App/Fernlet/MoveView.swift contains `return split.defaultPlanName` \(writes) time(s), expected 1: \
            WorkoutPlanSheet.plannedName, the name a blank-named strength plan is saved under. A \
            persisted name must be the frozen half; `defaultPlanDisplayName` is the user's language.
            """
        )
    }

    /// The names FernletScoring's AI-free fallback workouts are SAVED under (2026-10-20, Spanish
    /// round step 2).
    ///
    /// `WorkoutPlanner.suggestion` wrote `"Suggested \(energy.rawValue.capitalized)"` inline and
    /// `WorkoutSuggestionLibrary` twelve literal names; a taken suggestion stores its name as the
    /// row's `Workout.name`, which is synced, written to Health and keyword-matched by the category
    /// inference. So the spellings are frozen as `WorkoutFallbackName` raw values, byte-identical to
    /// what the literals wrote, and a screen draws them through `Workout.displayedName`.
    @Test func frozenFallbackWorkoutNames() {
        #expect(
            WorkoutFallbackName.allCases.map(\.rawValue) == [
                "Suggested Light", "Suggested Moderate", "Suggested Hard",
                "Steady Care Walk", "Balanced Strength Circuit", "Strength Base", "Hard Strength Day",
                "Low Friction Walk", "Move And Strength", "Mood Reset", "Steady Mind Circuit",
                "Recovery Flow", "Soft Rebuild", "Try Something Small", "Curious Challenge",
                "Travel-day reset",
            ],
            """
            WorkoutFallbackName raw values changed. They are the names a taken fallback suggestion is \
            PERSISTED under. Localize `displayName`, never these.
            """
        )
        for energy in WorkoutIntensity.allCases {
            let workout = WorkoutPlanner.suggestion(energy: energy, goal: "Feel strong", context: "", goals: [])
            #expect(workout.name == "Suggested \(energy.rawValue.capitalized)",
                    "the \(energy) suggestion saves the name the inline literal wrote")
            #expect(workout.displayedName == WorkoutFallbackName.suggested(energy).displayName)
            #expect(workout.savedName(editing: workout.displayedName) == workout.name,
                    "a name left as drawn saves back as the stored English")
        }
        let library = GoalType.allCases.flatMap { goal in
            WorkoutIntensity.allCases.flatMap { WorkoutSuggestionLibrary.suggestions(for: goal, intensity: $0, addressing: .masculine) }
        }
        for suggestion in library {
            let logged = suggestion.workout(intensity: .moderate)
            let frozen = WorkoutFallbackName(rawValue: logged.name)
            #expect(frozen != nil, "\(logged.name) is a library name with no frozen spelling")
            #expect(logged.displayedName == frozen?.displayName)
        }
        // A PLAN the user named like a template stays theirs: only a logged row can carry one.
        let plan = PlannedWorkout(name: WorkoutFallbackName.moodReset.rawValue, split: .workout, source: .user,
                                  notes: "", duration: nil)
        #expect(plan.displayedName == WorkoutFallbackName.moodReset.rawValue)
        #expect(WorkoutFallbackName(rawValue: "mood reset") == nil, "the frozen spelling is matched exactly")
    }

    /// FernletScoring's catalog, added in the Spanish round's step 2, keeps existing and stays wired
    /// into the sync script. Either half missing is silent: `String(localized:…, bundle: .module)`
    /// keeps returning its English `defaultValue` and the catalog stops learning new keys.
    @Test func theFernletScoringCatalogExistsAndIsSynced() throws {
        let catalog = RepoRoot.url("FernletKit/Sources/FernletScoring/Localizable.xcstrings")
        #expect(FileManager.default.fileExists(atPath: catalog.path),
                "FernletKit/Sources/FernletScoring/Localizable.xcstrings is gone; restore it rather than deleting this pin.")
        let script = try RepoRoot.source("Scripts/sync-string-catalogs.sh")
        #expect(script.contains("\"FernletScoring:FernletKit/Sources/FernletScoring/Localizable.xcstrings\""),
                "Scripts/sync-string-catalogs.sh no longer syncs FernletScoring's catalog; add it back to TARGETS.")
    }

    /// A row whose stored name is a frozen default DRAWS it in the user's language, and saves it back
    /// untouched (2026-10-19).
    ///
    /// `Workout.displayedName` and `PlannedWorkout.displayedName` are the one mapping. They must
    /// swap exactly the stored defaults (an activity's `defaultName` under its own type in activity
    /// mode, a split's `defaultPlanName` on a plan or a plan's completion) and leave every other name
    /// alone, and `savedName(editing:)` must hand the stored English back for a field left as drawn,
    /// or opening and saving a row on a translated device rewrites it in that language.
    @Test func storedDefaultNamesDrawThroughTheDisplayHelper() {
        for type in WorkoutActivityType.allCases {
            let logged = Workout(name: type.defaultName, type: type.fernletCategory, mode: .activity,
                                 activityType: type, exercises: "", rpe: nil, notes: "", duration: 30,
                                 intensity: .moderate)
            #expect(logged.displayedName == type.displayName, "a blank-named \(type) row draws its displayName")
            #expect(logged.savedName(editing: logged.displayedName) == type.defaultName,
                    "a \(type) name left as drawn saves back as the stored defaultName")
            let planned = PlannedWorkout(name: type.defaultName, split: .workout, source: .user, mode: .activity,
                                         activityType: type, exercises: type.defaultName, notes: "", duration: 30)
            #expect(planned.displayedName == type.displayName, "a blank-named \(type) plan draws its displayName")
            #expect(planned.completedWorkout.displayedName == planned.displayedName,
                    "a completed \(type) plan draws as the plan did")
            #expect(planned.completedWorkout.name == type.defaultName, "completing a plan stores its name unchanged")
        }

        func activityRow(_ name: String, mode: WorkoutMode, type: WorkoutActivityType?) -> Workout {
            Workout(name: name, type: .cardio, mode: mode, activityType: type, exercises: "", rpe: nil,
                    notes: "", duration: nil, intensity: .moderate)
        }
        // Names the user typed, and defaults that are not this row's own, are drawn as stored.
        #expect(activityRow("Saturday ride", mode: .activity, type: .cycling).displayedName == "Saturday ride")
        #expect(activityRow("Running", mode: .activity, type: .walking).displayedName == "Running")
        #expect(activityRow("Running", mode: .strengthTraining, type: nil).displayedName == "Running")
        #expect(activityRow("Running", mode: .activity, type: nil).displayedName == "Running")
        let renamed = activityRow(WorkoutActivityType.swimmingPool.defaultName, mode: .activity, type: .swimmingPool)
        #expect(renamed.savedName(editing: "Laps with Sam") == "Laps with Sam", "a real rename saves as typed")

        for split in WorkoutSplit.allCases {
            let plan = PlannedWorkout(name: split.defaultPlanName, split: split, source: .user, notes: "", duration: nil)
            #expect(plan.displayedName == split.defaultPlanDisplayName, "a blank-named \(split) plan draws localized")
            #expect(plan.savedName(editing: plan.displayedName) == split.defaultPlanName)
            let completion = plan.completedWorkout
            #expect(completion.displayedName == split.defaultPlanDisplayName, "its completion draws as the plan did")
            #expect(completion.name == split.defaultPlanName, "completing a plan stores its name unchanged")
            // Only a plan's completion carries a split default; a typed log of the same words is the user's.
            var typed = completion
            typed.plannedWorkoutID = nil
            #expect(typed.displayedName == split.defaultPlanName)
        }
        // A plan restored onto a coarser split (push → upper) still draws its own default's form.
        let restored = PlannedWorkout(name: WorkoutSplit.push.defaultPlanName, split: .upper, source: .user,
                                      notes: "", duration: nil)
        #expect(restored.displayedName == WorkoutSplit.push.defaultPlanDisplayName)
        #expect(WorkoutSplit.savingDefaultPlanName("Upper workout") == nil, "the frozen spelling is matched exactly")
    }

    /// An activity plan's one step DRAWS in the user's language and stays stored as the frozen English
    /// default (2026-10-21).
    ///
    /// The plan sheet saves an activity plan's `exercises` as the type's `defaultName`, and completing the
    /// plan copies it onto the logged row. `displayedExerciseLines` swaps exactly that line on an activity
    /// row of that type; another type's default, a typed line and every strength row's lines draw as stored.
    @Test func storedActivityPlanStepsDrawThroughTheDisplayHelper() {
        for type in WorkoutActivityType.allCases {
            let planned = PlannedWorkout(name: type.defaultName, split: .workout, source: .user, mode: .activity,
                                         activityType: type, exercises: type.defaultName, notes: "", duration: 30)
            #expect(planned.displayedExerciseLines == [type.displayName], "a \(type) plan's step draws localized")
            let completion = planned.completedWorkout
            #expect(completion.displayedExerciseLines == [type.displayName], "...and so does its completion's")
            #expect(completion.exercises == type.defaultName, "completing a plan stores its step unchanged")
        }
        let cycling = WorkoutActivityType.cycling, running = WorkoutActivityType.running
        let mixed = PlannedWorkout(name: "Ride", split: .workout, source: .user, mode: .activity, activityType: cycling,
                                   exercises: "\(cycling.defaultName)\n\(running.defaultName)\nEasy spin",
                                   notes: "", duration: nil)
        #expect(mixed.displayedExerciseLines == [cycling.displayName, running.defaultName, "Easy spin"],
                "only the row's own type's default swaps")
        let strength = PlannedWorkout(name: "Legs", split: .lower, source: .user,
                                      exercises: "\(running.defaultName)\nSquat - 3 x 5", notes: "", duration: nil)
        #expect(strength.displayedExerciseLines == strength.exerciseLines, "a strength plan's lines are the user's")
    }

    /// Every site that DRAWS a workout's or plan's name reads `displayedName`, and every name field
    /// seeded from one saves back through `savedName(editing:)` (2026-10-19).
    ///
    /// In English `displayedName` returns the stored activity name unchanged, so pointing one of these
    /// back at `name` compiles, passes every other test, and only shows up on a translated device, as
    /// an English "Pool Swim" in a German history. A seed that loses its `savedName` is worse: it
    /// stores the translation, and the category inference stops matching it.
    @Test func theDrawnWorkoutNameSitesReadTheDisplayHelper() throws {
        let sites: [(path: String, needle: String, count: Int, what: String)] = [
            ("App/Fernlet/MoveView.swift", "· \\(recent.workout.displayedName)\"", 1, "the Log it again card's title"),
            ("App/Fernlet/MoveView.swift", "Text(workout.displayedName)", 1, "WorkoutRow's title, on Move and the week's day detail"),
            ("App/Fernlet/MoveView.swift", "\"Remove \\(workout.displayedName)?\"", 1, "WorkoutRow's remove alert"),
            ("App/Fernlet/MoveView.swift", "Text(plannedWorkout.displayedName)", 1, "PlannedWorkoutRow's title"),
            ("App/Fernlet/MoveView.swift", "\"Mark \\(plannedWorkout.displayedName) complete\"", 1,
             "PlannedWorkoutRow's complete button label"),
            ("App/Fernlet/MoveView.swift", "subtitle: previousWeekPlan.displayedName", 1, "the plan sheet's Copy previous week card"),
            ("App/Fernlet/MoveView.swift", "name = workout.displayedName", 1, "the log sheet's Log again prefill"),
            ("App/Fernlet/MoveView.swift", "prefilledFrom?.savedName(editing: trimmed)", 1, "...and the name it saves"),
            ("App/Fernlet/MoveView.swift", "_name = State(initialValue: workout.displayedName)", 1, "EditWorkoutSheet's name field"),
            ("App/Fernlet/MoveView.swift", "updated.name = workout.savedName(editing: trimmedName)", 1, "...and the name it saves"),
            ("App/Fernlet/MoveView.swift", "editingPlan?.displayedName", 1, "the plan sheet's name field on an edited plan"),
            ("App/Fernlet/MoveView.swift", "name = plan.displayedName", 1, "the plan sheet's name field after Copy previous week"),
            ("App/Fernlet/MoveView.swift", "nameSeedPlan?.savedName(editing: trimmed)", 1, "...and the name both save"),
            ("App/Fernlet/JournalView.swift", "Text(workout.displayedName)", 1, "the Journal day's Movement rows"),
            ("App/Fernlet/AmbientCards.swift", "workout.displayedName.trimmingCharacters", 1, "the Remember this one? card"),
            ("App/Fernlet/CoachPlanReviewView.swift", "resolved.before.displayedName", 4, "the coach-plan diff's workout titles"),
            ("App/Fernlet/MoveView.swift", "plannedWorkout.displayedExerciseLines", 1, "PlannedWorkoutRow's step preview"),
            ("App/Fernlet/MoveView.swift", "workout.displayedExerciseLines", 2, "WorkoutRow's exercise rows"),
            ("App/Fernlet/CoachPlanReviewView.swift", ".displayedExerciseLines", 3, "the coach-plan diff's before and after lines"),
            ("App/Fernlet/CoachPlanImporter.swift", "\\(found.workout.displayedName)\\\"", 2, "the coach-plan review's skipped-change lines"),
            ("App/Fernlet/ExchangeIntentService.swift", "name = workout.displayedName", 1, "the Shortcuts planned-workout picker"),
        ]
        for site in sites {
            let source = try RepoRoot.source(site.path)
            let found = source.components(separatedBy: site.needle).count - 1
            #expect(
                found == site.count,
                """
                \(site.path) contains `\(site.needle)` \(found) time(s), expected \(site.count): \(site.what). \
                A drawn workout or plan name goes through `displayedName`, and a field seeded from it saves \
                through `savedName(editing:)`; exports, prompts, Health metadata and matching keep `name`. \
                If the site moved, re-point this pin at it.
                """
            )
        }
    }

    /// Recipe units (Docs/Ingredient-Search-Deep-Research-2026-09-29.md §6.6, fix F10).
    ///
    /// `RecipeUnit` raw values are the `unit` string on every persisted `RecipeIngredient`, they ride
    /// the recipe share wire, and a receiver rebuilds its line from that string through
    /// `RecipeUnit.normalized` — a token an older peer does not know fails to convert and the recipe
    /// totals zero there. The English spellings `normalized` accepts ("grams", "tablespoons") are
    /// matching inputs of the same kind. Localize `label` (with `bundle: .module`), never these.
    @Test func frozenRecipeUnitTokens() {
        #expect(
            RecipeUnit.allCases.map(\.rawValue) == [
                "mg", "g", "kg", "ml", "oz", "lb", "fl oz", "l", "cup", "tbsp", "tsp", "glass",
                "slice", "piece", "each", "serving"
            ],
            """
            RecipeUnit raw values changed. They are persisted on every recipe ingredient and shared \
            to peers, whose converter re-reads them with `RecipeUnit.normalized`: a renamed or added \
            token does not fail loudly, it stops converting and the recipe totals zero on any build \
            that does not know it. Fork a display label; never the rawValue.
            """
        )
        for unit in RecipeUnit.allCases {
            #expect(RecipeUnit.normalized(unit.rawValue) == unit, "\(unit.rawValue) no longer round-trips")
        }
    }

    /// The catalog's raw FDC serving-unit aliases (ingredient-search round, F1(a)). The keys are
    /// matching inputs — USDA's own unit codes as they sit in the committed SQLite files — and the
    /// values are persisted `RecipeUnit` tokens; neither side is display text.
    @Test func frozenRawServingUnitAliases() {
        #expect(
            BundledRowCorrection.rawServingUnitAliases == ["GRM": "g", "GM": "g", "MLT": "ml"],
            """
            The raw FDC serving-unit alias map changed. Its keys are the codes USDA writes into the \
            catalog files (translating them matches nothing, and every GRM/MLT row fails on tap \
            again); its values are RecipeUnit tokens a recipe line persists.
            """
        )
    }

    /// USDA's SR Legacy table wines, which state no glass and get a five fluid ounce one (2026-11-30):
    /// matched against the English names the catalog file stores.
    @Test func frozenTableWineNames() {
        #expect(
            BundledRowCorrection.srLegacyTableWineNames.prefix == "alcoholic beverage wine table"
                && BundledRowCorrection.srLegacyTableWineNames.whole.sorted()
                    == ["alcoholic beverage wine light", "alcoholic beverages wine rose"],
            """
            The table-wine names changed. They are matching inputs: USDA's own English names as the \
            catalog file stores them. A translated or re-spelled one stops matching, and a glass of \
            that wine goes back to the 12 fl oz drinking glass.
            """
        )
    }

    /// SR Legacy's food-group names (ingredient-search round, F6): matched against the English
    /// category each catalog row stores, to tell an SR food from a branded product filed as one.
    @Test func frozenSRLegacyFoodGroups() {
        #expect(
            BundledRowCorrection.srLegacyFoodGroups.sorted() == [
                "American Indian/Alaska Native Foods", "Baby Foods", "Baked Products", "Beef Products",
                "Beverages", "Breakfast Cereals", "Cereal Grains and Pasta", "Dairy and Egg Products",
                "Fast Foods", "Fats and Oils", "Finfish and Shellfish Products", "Fruits and Fruit Juices",
                "Lamb, Veal, and Game Products", "Legumes and Legume Products",
                "Meals, Entrees, and Side Dishes", "Nut and Seed Products", "Pork Products",
                "Poultry Products", "Restaurant Foods", "Sausages and Luncheon Meats", "Snacks",
                "Soups, Sauces, and Gravies", "Spices and Herbs", "Sweets",
                "Vegetables and Vegetable Products"
            ],
            """
            The SR Legacy food-group set changed. Each name must equal the category string the catalog \\
            files store, byte for byte; a translated or re-spelled name stops matching, and every SR \\
            food in that group is retyped as a branded product and drops a ranking tier.
            """
        )
    }

    /// The portion reader's words (ingredient-search round, F4a). USDA writes its household portions
    /// in English ("medium (7\" to 7-7/8\" long)", "clove", "NLEA serving"), so these are matching
    /// inputs read against the catalog's own text, never display text; the size and noun a line was
    /// chosen as are also persisted as a recipe line's `householdMeasure` label.
    @Test func frozenFoodPortionReaderTokens() throws {
        #expect(FoodPortionReader.sizeWords == ["extra large", "extra small", "large", "medium", "small"])
        #expect(FoodPortionReader.defaultSize == "medium")
        #expect(FoodPortionReader.referenceWords == ["nlea", "portion", "racc", "serving", "servings"])
        #expect(
            FoodPortionReader.countNouns.sorted() == [
                "apple", "apricot", "artichoke", "avocado", "banana", "beet", "carrot", "clove", "cucumber",
                "date", "egg", "eggplant", "fig", "fruit", "kiwifruit", "leek", "lemon", "lime", "mango",
                "mushroom", "nectarine", "olive", "onion", "orange", "parsnip", "peach", "pear", "pepper",
                "plantain", "plum", "potato", "radish", "stalk", "stick", "tomato", "tortilla"
            ],
            """
            The portion reader's count nouns changed. Each is matched against USDA's English portion \
            text ("clove", "fruit (2\" dia)"); a translated or re-spelled noun matches nothing and \
            "1 each" of that food refuses again. Add a noun deliberately (it moves tap defaults and \
            quick-log counts) and measure it; never localize one.
            """
        )
        #expect(FoodPortionReader.partWords == ["half", "halves", "quarter", "quarters", "wedge", "wedges"])
        #expect(
            FoodPortionReader.packagingWords == [
                "bag", "bottle", "box", "can", "carton", "container", "envelope", "jar", "package", "packet",
                "pkg", "pouch", "tub"
            ],
            "matched against USDA's portion text (\"small box (1.5 oz)\"); a translated word lets a box count as one"
        )
        #expect(FoodPortionReader.oneDrinkWords == ["shot", "jigger", "glass", "drink", "cocktail"],
                "matched, in this order, against the portion a drink's source row states for one drink")
        #expect(FoodPortionReader.bottleWord == "bottle", "matched against USDA's \"0.5 bottle\" and \"can or bottle (12 fl oz)\"")
        #expect(FoodPortionReader.oneDrinkContainer == "12 fl oz",
                "matched against USDA's \"can or bottle (12 fl oz)\"; a 16 fl oz can is not one drink")
        #expect(FoodPortionReader.yieldWords == ["yield", "yields"],
                "matched against USDA's \"(yield from 1 lb raw meat)\"; a translated word reads a pound's yield as one piece")
        let measure = RecipeHouseholdMeasure(label: "medium", gramsPerUnit: 118)
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(measure))
        #expect(Set(try #require(object as? [String: Any]).keys) == ["label", "gramsPerUnit"],
                "the household measure's keys are persisted on recipe lines")
        let line = RecipeIngredient(foodItemId: UUID(), quantity: 118, unit: "g", householdMeasure: measure)
        let lineObject = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(line)) as? [String: Any])
        #expect(lineObject["householdMeasure"] != nil, "…under the frozen key householdMeasure")
    }

    /// The curated search aliases (ingredient-search round, F7). Each phrase is matched against the
    /// normalized text a person types into the recipe editor, over a catalog baked in English, and
    /// names a row by its catalog id — so both halves are matching inputs, never display text.
    @Test func frozenCuratedSearchAliases() {
        #expect(
            CuratedSearchAlias.entries.map(\.phrase) == [
                "chocolate chips", "chocolate chip", "choc chips", "choc chip", "semisweet chocolate chips",
                "semisweet chocolate chip", "semisweet chocolate", "garlic cloves", "garlic clove",
                "red pepper flakes", "red pepper flake", "crushed red pepper", "vegetable oil", "nutella", "nutella spread",
                "oreo", "oreos", "oreo cookie", "oreo cookies", "philadelphia", "philadelphia cream cheese", "jif",
                "jif peanut butter", "biscoff spread", "cookie butter", "cool whip", "marmite", "vegemite", "pepsi", "coke",
                "coca cola", "franks red hot", "franks redhot", "cholula", "a1", "a1 sauce", "a1 steak sauce", "jello",
                "hersheys", "kewpie", "kewpie mayo", "kewpie mayonnaise", "best foods", "best foods mayo",
                "best foods mayonnaise", "hellmanns", "hellmans", "hellmanns mayo", "hellmanns mayonnaise", "dukes mayo",
                "dukes mayonnaise", "laughing cow", "the laughing cow", "cup noodles", "cup noodle", "rotel",
                "rice krispies", "rice krispie", "corn flakes", "cornflakes", "nesquik", "reeses", "gatorade"
            ],
            """
            The curated alias phrases changed. Each is compared with the typed English query; a \
            translated or re-spelled phrase matches nothing and "chocolate chips" is back to 24 chip \
            cookies. Add a phrase deliberately (it moves the typed list) and measure it; localize \
            nothing here — an es/fr/de table would be added beside this one.
            """
        )
        #expect(CuratedSearchAlias.spellingFolds.map { "\($0.first) \($0.second)>\($0.folded)" } == [
            "semi sweet>semisweet", "frank s>franks", "hershey s>hersheys", "reese s>reeses", "duke s>dukes",
            "hellmann s>hellmanns", "hellman s>hellmans", "jell o>jello", "ro tel>rotel"
        ])
    }

    /// The ingredient-identity key's word lists (ingredient-search round, F5): matched against the
    /// catalog's English names after `FoodItemSearch.normalized`, never displayed.
    @Test func frozenIngredientIdentityWords() {
        #expect(FoodIngredientIdentity.phraseEndWords == [
            "with", "in", "on", "from", "made", "without", "over", "served", "topped", "containing", "no", "for"
        ], "a translated preposition ends no phrase, and 'Pork with chili and tomatoes' is tomatoes again")
        #expect(FoodIngredientIdentity.partNouns == ["root", "roots", "clove", "cloves"])
        #expect(FoodIngredientIdentity.memberPartNouns == ["seed", "seeds"])
        #expect(FoodIngredientIdentity.coordinators == ["or", "and"])
        #expect(FoodIngredientIdentity.classNames == [
            "alcoholic beverage", "beef", "beverages", "cabbage", "candies", "cereals", "cheese", "chicken",
            "crustaceans", "duck", "egg", "fish", "game meat", "lamb", "leavening agents", "lettuce",
            "melons", "mollusks", "mushroom", "mushrooms", "nuts", "onions", "peppers", "pork", "seaweed", "seeds",
            "spices", "squash", "turkey", "veal"
        ], """
            USDA's English class categories: "Cheese, parmesan" is parmesan only while "cheese" matches \
            the name's first segment. Add a class deliberately (a taxonomic group whose member names the \
            food alone, never a dish or product category) and re-measure the ingredient corpus.
            """)
        #expect(FoodIngredientIdentity.qualifierSegments == [
            "summer", "broilers or fryers", "broiler or fryers", "broiler", "fresh", "cured", "whole",
            "domesticated", "wild", "mixed species", "dark meat", "light meat", "roasting", "stewing", "retail parts"
        ], """
            USDA's English class qualifiers: "Squash, summer, zucchini" is zucchini only while "summer" \
            matches the name's whole second segment. A qualifier only ADDS the third segment's head, so \
            re-measure the ingredient corpus after adding one ("brisket" would make "Beef, brisket, flat \
            half" a half-and-half).
            """)
        #expect(FoodIngredientIdentity.variantDescriptors == [
            "plain", "original", "mild", "medium", "hot", "salted", "unsalted", "semi", "sweet", "semisweet",
            "morsels", "classic", "regular", "natural", "organic", "raw", "roasted", "smooth", "creamy", "chunky"
        ], """
            English variant words read in the catalog's product names: "Salsa, Mild" is salsa only while \
            "mild" matches the name's own token. A variant only KEEPS a first segment's head, so a new one \
            can turn a flavor-first name into the ingredient — re-measure the ingredient corpus and the \
            held-out dumps before adding one.
            """)
    }

    /// The plain-food key's word lists (food search review 2026-11-29, F1): matched against the
    /// catalog's English names and categories after `FoodItemSearch.normalized` (the brand capitals
    /// against the raw name), never displayed. The hand-picked defaults name rows by catalog id.
    @Test func frozenPlainFoodWords() {
        #expect(FoodPlainness.unspecifiedWord == "nfs")
        #expect(FoodPlainness.unspecifiedClauseWords == ["ns", "as", "to"])
        #expect(FoodPlainness.plainStateWords == ["raw", "whole", "plain", "regular", "fresh"])
        #expect(FoodPlainness.cookedWord == "cooked")
        #expect(FoodPlainness.groupLabels == [
            "alcoholic beverage", "beverages", "crustaceans", "fish", "mollusks", "nuts", "seaweed", "seeds", "spices"
        ], """
            USDA's English group labels: "Fish, salmon, NFS" is the bare salmon row only while "fish" \
            matches the name's first segment. Never add a class whose member is a part or a product \
            ("egg" would make a turkey's egg turkey; "cheese" would make cream cheese cream).
            """)
        #expect(FoodPlainness.dishCategoryPhrases == [
            "mixed dishes", "sandwiches", "burgers", "fried rice and lo chow mein", "egg rolls dumplings sushi",
            "burritos and tacos", "nachos", "stir fry and soy based sauce mixtures",
            "turnovers and other grain based items", "macaroni and cheese", "vegetable dishes",
            "bean pea legume dishes", "pizza", "fast foods", "meals entrees and side dishes", "restaurant foods"
        ], "USDA's English category names: fried rice sits beneath plain rice only while its category matches")
        #expect(FoodPlainness.stateNamedFood.word == "toast" && FoodPlainness.stateNamedFood.food == "bread"
                && FoodPlainness.stateNamedFood.state == "toasted" && FoodPlainness.stateNamedFood.otherFood == "french toast")
        #expect(FoodPlainness.compoundSpellings == [
            "burger": ["hamburger", "hamburgers", "cheeseburger", "cheeseburgers"]
        ])
        #expect(FoodPlainness.plainCapitals == ["NFS", "USDA", "DHA", "ARA", "BBQ", "USA"])
        #expect(FoodPlainness.namedDefaults.dropLast(FoodPlainness.drinkNames.count).map(\.word) == [
            "rice", "toast", "white toast", "toasted white bread", "chicken", "tea", "spaghetti", "cereal", "fries", "pizza",
            "cheese pizza", "wine", "gin", "soda", "macaroni cheese", "peanut butter jelly"
        ], """
            The hand-picked plain-food defaults changed. Each word is compared with the typed English \
            query and names one catalog row; adding one moves what an automatic log binds for that \
            word, so it is the owner's call (2026-11-29) and is measured, never translated.
            """)
        #expect(FoodPlainness.recipeDefaults.map(\.word) == [
            "flour", "mozzarella", "mozzarella cheese", "milk", "sugar", "mayonnaise", "sour cream", "yogurt", "ricotta",
            "ricotta cheese", "pasta", "american cheese", "swiss", "swiss cheese", "egg"
        ], """
            The hand-picked recipe defaults changed. Each word is compared with the English food a \
            recipe line names and ranks one catalog row first on the recipe surfaces, so adding one \
            moves what a pasted or shared recipe binds for that word: the owner's call (2026-12-01, \
            2026-12-02), measured, never translated.
            """)
        #expect(FoodPlainness.recipeDefaults.allSatisfy { $0.saidAs == nil }, "each row's own name says its word")
        #expect(FoodPlainness.namedDefaults.dropLast(FoodPlainness.drinkNames.count).compactMap(\.saidAs) == ["cola"],
                "the word a default's own name uses: soda's row says cola")
        #expect(Array(FoodPlainness.namedDefaults.suffix(FoodPlainness.drinkNames.count)) == FoodPlainness.drinkNames)
        #expect(FoodPlainness.drinkNames.map { "\($0.word)==\($0.saidAs ?? "")" } == [
            "bourbon==whiskey", "bourbon whiskey==whiskey", "champagne==sparkling", "prosecco==sparkling",
            "port==dessert", "port wine==dessert", "ruby port==dessert", "tawny port==dessert", "sherry==dessert",
            "cream sherry==dessert", "sweet sherry==dessert", "vermouth==dessert", "sweet vermouth==dessert",
            "marsala==dessert", "marsala wine==dessert", "sweet marsala==dessert", "sweet marsala wine==dessert",
            "dry sherry==dessert", "dry vermouth==dessert", "dry marsala==dessert", "dry marsala wine==dessert",
            "rye whiskey==whiskey", "whisky==whiskey", "cognac==brandy", "triple sec==liqueur", "amaretto==liqueur",
            "cointreau==liqueur", "kahlua==liqueur", "irish cream==liqueur", "bailey==liqueur",
            "bailey irish cream==liqueur"
        ], """
            The drink names changed. Each is a typed English word no catalog row is named for, and the \
            word the USDA row that covers it does say; USDA's own list of a row's other names is the \
            source. Adding one moves what a recipe line and an automatic log bind, so it is the owner's \
            call (2026-11-30) and is measured, never translated.
            """)
    }

    /// The typed-meal amount and short-form rewrite's word lists (food search review 2026-11-29, F7 and
    /// F8): matched against the English a person types into Log meal, never displayed.
    @Test func frozenMealAmountWords() {
        #expect(MealAmountText.gluedUnits == ["tbsp", "tsp", "cups", "cup", "lbs", "lb", "kg", "ml", "oz", "g", "l"])
        #expect(MealAmountText.countWords.keys.sorted() == [
            "eight", "eleven", "five", "four", "nine", "one", "seven", "six", "ten", "three", "twelve", "two"
        ])
        #expect(MealAmountText.nameWordsAfterACount == [
            "bean", "cheese", "spice", "up", "layer", "pot", "grain", "berry", "bite", "alarm", "star", "meat", "pepper"
        ], "a count word before one of these is part of a food's name: \"three bean salad\" is not three salads")
        #expect(MealAmountText.itemStarters == ["and", "with", "plus"])
        #expect(MealAmountText.leadingArticles == ["a", "an", "the", "some"])
        #expect(MealAmountText.countedShotsPattern == #"(?<![\w.])(\d+(?:\.\d+)?)\s+shots?\s+of\s+(?=[A-Za-z])"#)
        #expect(MealAmountText.oneShotPattern == #"(^\s*|\b(?:and|with|plus)\s+|,\s*)(?:an?\s+)?shot\s+of\s+(?=[A-Za-z])"#,
                "typed English: \"a shot of vodka\" is one vodka")
        #expect(MealAmountText.shortForms.map(\.food) == [
            "peanut butter and jelly sandwich", "peanut butter and jelly sandwich", "macaroni and cheese",
            "orange juice", "peanut butter"
        ], "each short form is typed English and names a food the catalog's English names say")
        #expect(FoodPlainness.joinerWords == ["and", "with", "or"])
        #expect(FoodPlainness.analogWords == ["meatless", "imitation", "substitute", "substitutes", "vegetarian", "vegan", "veggie"])
    }

    /// The English words `SavedRecipeMatch` reads around a saved recipe's name (food search review
    /// 2026-11-29, F15): the ones set aside when two names are compared, and the ones that mean a
    /// serving. Typed-text matching inputs; the language packs add their own joiners.
    /// The words that make a row a meat-free stand-in in the recipe order (F15 re-run, 2026-11-30):
    /// compared with USDA's English names, never displayed.
    @Test func frozenMeatFreeWords() {
        #expect(FoodIngredientIdentity.meatFreeWords == ["meatless", "vegetarian", "vegan", "veggie"])
    }

    @Test func frozenSavedRecipeWords() {
        #expect(SavedRecipeMatch.ignoredWords == ["and", "n", "with", "or", "plus", "a", "an", "the", "some", "of"])
        #expect(SavedRecipeMatch.servingWords == [
            "serving", "servings", "portion", "portions", "helping", "helpings", "bowl", "bowls", "plate", "plates"
        ], "a measured unit (cup, g) is never here: a recipe is logged by the serving")
    }

    /// The English words `WebProductServings` reads after a typed number: what a food holds, not how much of
    /// it was eaten ("20 g protein bar", "10 calorie jello"). Typed words, never displayed.
    @Test func frozenWebProductWords() {
        #expect(WebProductServings.nutrientWords == [
            "protein", "fiber", "fibre", "carb", "carbs", "net", "sugar", "sugars", "fat", "collagen", "caffeine"
        ])
        #expect(WebProductServings.calorieWords == ["calorie", "calories", "cal", "cals", "kcal"])
    }

    /// The one spelling pair food search bridges (food search review 2026-11-29, F9): a typed "yoghurt"
    /// searches the catalog's "yogurt", and "yogurt" still reaches the few labels that say "Yoghurt".
    @Test func frozenFoodSpellings() {
        #expect(FoodShortQuery.spellingsForTesting == ["yoghurt": "yogurt", "yoghurts": "yogurts"])
        #expect(FoodItemSearch.labelSpellings == ["yogurt": "yoghurt", "yogurts": "yoghurts"])
    }

    /// The curated USDA typical sizes (ingredient-search round, F4b). A key and its excluded words are
    /// matched against the catalog's English names; a label is saved beside a recipe line's grams as
    /// its `householdMeasure` label and re-opened by matching it — so none of them is display text to
    /// translate. (A spoon the table derives from a stated cup keeps that cup's qualifier: "tbsp,
    /// packed".) The plural nouns are matched against a saved label's last word.
    @Test func frozenTypicalPortionTokens() {
        #expect(TypicalPortionTable.entries.map(\.key) == [
            "roma tomato", "plum tomato", "cherry tomato", "tomato", "sweet potato", "potato", "banana", "apple",
            "egg white", "egg", "garlic", "onion", "lemon", "lime", "orange", "avocado", "carrot", "celery",
            "bell pepper", "jalapeno", "cucumber", "zucchini", "mushroom", "strawberry", "peach", "pear",
            "chicken thigh", "chicken breast", "butter", "all purpose flour", "bread flour", "whole wheat flour",
            "brown sugar", "powdered sugar", "sugar", "white chocolate chips", "milk chocolate chips",
            "chocolate chips", "oats", "brown rice", "rice", "quinoa", "almond milk", "buttermilk", "heavy cream",
            "sour cream", "cream cheese", "milk", "yogurt", "shredded coconut", "cocoa powder", "cornstarch",
            "baking powder", "vanilla extract", "olive oil", "vegetable oil", "canola oil", "coconut oil", "honey",
            "maple syrup", "molasses", "peanut butter", "cinnamon", "ketchup", "mayonnaise", "mustard",
            "balsamic vinegar", "vinegar", "soy sauce", "tomato paste", "chicken broth", "spinach", "chickpeas",
            "lentils", "parmesan", "cheddar", "gouda"
        ], """
            The typical-size keys changed. Each is matched against the catalog's English names ("Avocado, \
            Hass, peeled, raw" is the avocado); a translated or re-spelled key matches nothing and the \
            recipe editor loses its estimate. Order is precedence — the specific before the general.
            """)
        #expect(Set(TypicalPortionTable.entries.flatMap { $0.portions.map(\.label) }) == [
            "Italian tomato", "breast half", "cherry tomato", "clove", "cup", "cup, packed", "cup, shredded",
            "extra large", "fruit", "large", "large fruit", "large stalk", "medium", "medium stalk", "pepper",
            "small", "small stalk", "stick", "sweet potato", "tbsp", "thigh", "tsp", "tsp, packed"
        ], "a label is saved on recipe lines and matched when one re-opens; a renamed label re-opens as the person's own size")
        #expect(TypicalPortionTable.preparedWords == ["boiled", "cooked", "fried", "instant", "mix", "prepared", "steamed"])
        #expect(TypicalPortionTable.processedWords.count == 67 && TypicalPortionTable.processedWords.contains("dehydrated"),
                "matched against USDA's names; a translated word gives a dried banana a fresh banana's weight")
        #expect(TypicalPortionTable.productWords.count == 33 && TypicalPortionTable.productWords.contains("chocolate"),
                "matched against the catalog's names; a translated word gives a chocolate egg an egg's weight")
        #expect(TypicalPortionTable.cutWords == ["bone", "ground", "shaved", "skin", "split"])
        let categories = Set(TypicalPortionTable.entries.flatMap(\.categories))
        #expect(categories.count == 76 && categories.contains("Pre-Packaged Fruit & Vegetables"), """
            The typical-size categories are compared with the catalog's own English category strings \
            (FoodItem.category); a translated or re-spelled one admits no row and the estimate disappears.
            """)
        #expect(RecipePortionPicker.gramsForOneLabel == "item",
                "Rung E's label is saved beside a recipe line's grams and re-opened by matching it")
        #expect(RecipeHouseholdMeasure.pluralNouns == [
            "bag", "ball", "bar", "block", "bottle", "box", "breast", "bulb", "bunch", "can", "carton", "cob", "container", "cracker", "cube", "drumstick", "ear",
            "envelope", "fillet", "floret", "half", "head", "heart", "jar", "knob", "leaf", "link", "loaf", "log", "nest", "package", "packet", "pat", "patty", "rasher",
            "rib", "ring", "scoop", "sheet", "sleeve", "spear", "sprig", "strip", "thigh", "tub", "tube", "wedge", "wheel", "wing"
        ])
    }

    /// The correction memory's origins (ingredient-search round, F9b). A raw value is stored beside each
    /// remembered recipe pick in `fernlet.foodSearchCorrections.v1`, and the memory's keys are the typed
    /// English words — tokens, never display text.
    @Test func frozenFoodSearchCorrectionOriginTokens() throws {
        #expect(FoodSearchCorrection.Origin.allCases.map(\.rawValue) == ["correction", "recipePick"], """
            The correction memory's origin tokens changed. "recipePick" is persisted on every remembered \
            recipe pick; renamed, those picks read as an unknown origin. Fork a display property; never \
            the rawValue.
            """)
        let pick = try #require(FoodSearchCorrection(searchText: "Butter", foodItemID: UUID(), origin: .recipePick))
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(pick)) as? [String: Any])
        #expect(Set(object.keys) == ["query", "foodItemID", "origin"], "the stored keys are frozen")
        #expect(object["origin"] as? String == "recipePick")
        #expect(object["query"] as? String == "butter", "the key is the normalized English words, never localized")
    }

    /// The dish heuristic's carrier-use phrases (ingredient-search round, F3): matched against USDA's
    /// English names ("Oil, olive, salad or cooking"), never display text.
    @Test func frozenCarrierUsePhrases() {
        #expect(PreparedDishHeuristic.carrierUsePhrases == ["salad or cooking"],
                "matched against USDA's oil names; a translated phrase reads every salad or cooking oil as a salad again")
    }

    /// The web importer's ingredient-line unit words (ingredient-search round, F11). They are read out
    /// of the English lines a recipe page publishes, and the count words decide that a line binds
    /// "each" — matching inputs, never display text.
    @Test func frozenRecipeImportUnitWords() {
        // The English unit table both `RecipeUnit.normalized` and the importer's line reader take
        // their words from (localization plan §5.2 consolidated the importer's own regex list and its
        // "tbsps"/"tsps" fold table into it).
        #expect(
            RecipeUnit.englishSpellings.keys.sorted() == [
                "cup", "cups", "each", "fl oz", "floz", "fluid ounce", "fluid ounces", "g", "glass",
                "glasses", "gram", "grams", "item", "items", "kg", "kilogram", "kilograms", "l", "lb", "lbs",
                "liter", "liters", "litre", "litres", "mg", "milligram", "milligrams", "milliliter",
                "milliliters", "millilitre", "millilitres", "ml", "ounce", "ounces", "oz", "piece", "pieces",
                "pound", "pounds", "serving", "servings", "slice", "slices", "tablespoon", "tablespoons",
                "tbsp", "tbsps", "teaspoon", "teaspoons", "tsp", "tsps", "unit", "units",
                "us fluid ounce", "us fluid ounces"
            ],
            """
            The English unit spellings changed. They are matched against the English ingredient lines \
            recipe pages publish and the units USDA prints; a renamed spelling stops reading a unit, \
            and the importer's line reader is built from this same table.
            """
        )
        #expect(RecipeWebImporter.countWords == [
            "clove", "cloves", "extra large", "extra small", "large", "medium", "small", "whole"
        ])
        #expect(RecipeWebImporter.bottleWords == ["bottle", "bottles"] && RecipeWebImporter.bottleUnit == "bottle",
                "matched against the English a recipe line writes; the unit token must read back as a bottle")
        #expect(RecipeWebImporter.bottleNamedFoods == ["gourd", "gourds"])
        #expect(RecipeWebImporter.bottleSizeUnits.keys.sorted() == [
            "fl oz", "l", "liter", "liters", "milliliter", "milliliters", "ml", "ounce", "ounces", "oz"
        ], "the size a recipe line prints on a bottle: \"1 (750 ml) bottle\", \"2 (12-ounce) bottles\"")
        #expect(RecipeWebImporter.wineStyleWords == ["red", "white", "rose", "rosé", "sparkling"])
        // The reader tries LONGEST FIRST — a short unit placed before a longer one that starts the same
        // way ("g" before "grams") takes the wrong word again — and still reads every word the old
        // hand-kept list did.
        let english = RecipeWebImporter.unitAlternatives(languages: .englishOnly)
        let lengths = english.map { $0.replacingOccurrences(of: #"\s+"#, with: " ").count }
        #expect(lengths == lengths.sorted(by: >))
        for word in ["fluid ounces", "extra large", "milliliters", "tablespoons", "fl oz", "floz", "glasses",
                     "pounds", "litres", "cloves", "medium", "whole", "tbsps", "tsps", "cups", "lbs", "g", "l"] {
            #expect(english.contains(NSRegularExpression.escapedPattern(for: word)
                .replacingOccurrences(of: " ", with: #"\s+"#)), "the line reader lost \(word)")
        }
    }

    /// A recipe line's measures by eye, and how it words a range, a choice and a variety (the owner's
    /// picks of 2026-12-02). Matched against folded English and Spanish lines, never shown.
    @Test func frozenSubjectiveMeasureWords() {
        #expect(SubjectiveMeasure.words.keys.sorted() == [
            "bunch", "bunches", "chorrito", "chorritos", "chorro", "chorros", "dash", "dashes", "dollop", "dollops",
            "drizzle", "drizzles", "fistful", "fistfuls", "glug", "glugs", "handful", "handfuls", "knob", "knobs", "manojo", "manojos", "pat", "pats",
            "pinch", "pinches", "pizca", "pizcas", "punado", "punados", "ramita", "ramitas", "splash", "splashes", "sprig",
            "sprigs", "sprinkle", "sprinkles", "sprinkling", "squeeze", "squeezes"
        ])
        #expect(SubjectiveMeasure.verbWords == ["dash", "drizzle", "pat", "pinch", "splash", "sprinkle", "squeeze"])
        #expect(SubjectiveMeasure.joiners == ["of", "de"])
        #expect(SubjectiveMeasure.looseCounts.sorted() == ["more", "so", "three", "two"])
        expectFrozenPatterns([RecipeEyeAmount.lead, RecipeEyeAmount.measures], [
            #"(?:(?:an?|one|another|some|(?:a\s+)?few|a\s+couple(?:\s+of)?)\s+)?(?:(?:small|little|tiny|big|large|huge|generous|good|heaped|heaping|level|scant|light|fine)\s+)?"#,
            #"(?:spoonfuls?|gratings?|scrapings?|grinds?|grindings?|twists?|shavings?|dustings?|scatterings?|smears?|slugs?|lumps?|blobs?)"#
        ], "by eye with no figure")
        #expect(SubjectiveMeasure.allCases.map { "\($0.rawValue)=\($0.weight)" }.count == 13)
        #expect(SubjectiveMeasure.pinch.weight == .volume(1.0 / 16, .teaspoon), "the owner's figures (2026-12-02)")
        #expect(SubjectiveMeasure.dash.weight == .volume(1.0 / 8, .teaspoon))
        #expect(SubjectiveMeasure.drizzle.weight == .volume(1, .teaspoon) && SubjectiveMeasure.glug.weight == .volume(1, .tablespoon))
    }

    @Test func frozenRecipeLineWording() {
        #expect(RecipeFoodWording.varieties.map(\.query) == [
            "paprika", "cheddar cheese", "gouda cheese", "monterey cheese", "monterey cheese", "monterey cheese", "colby cheese",
            "american cheese", "canola oil", "chicken broth", "chicken broth", "cayenne pepper", "olive oil", "canola oil",
            "chicken broth"
        ], "each query is a word the catalog's own English row says; adding one moves what a recipe binds: the owner's call")
        #expect(RecipeFoodWording.cheddarWords == [
            "mild", "medium", "sharp", "extra", "mature", "aged", "white", "yellow", "orange", "cheese", "and", "or"
        ])
        #expect(RecipeAssumedAmount.cheeseCategories == ["Cheese", "Dairy and Egg Products", "Survey (FNDDS) - Cheese"])
        #expect(RecipeAssumedAmount.spiceCategories == ["Herbs & Spices", "Herbs/Spices/Extracts", "Spices and Herbs"])
        #expect(RecipeAssumedAmount.oneOfThem == ["slice", "piece", "single", "each", "item"])
        #expect(RecipeAssumedAmount.countedSliceWords == ["slice", "slices", "single", "singles"])
        #expect(RecipeAssumedAmount.slicedWords == ["slice", "slices", "sliced", "single", "singles"])
    }

    /// What a recipe line says of its food that is not the food (the importer's matcher, 2026-12-02).
    @Test func frozenRecipeFoodLineWords() {
        #expect(RecipeFoodWords.freshSigns.sorted() == [
            "bunch", "chopped", "fresh", "grated", "handful", "leaf", "leaves", "minced", "packed", "picked", "sprig", "sprigs", "stems",
            "torn"
        ])
        #expect(RecipeFoodWords.skinlessWords.sorted() == ["boneless", "skinless"])
        #expect(RecipeFoodWords.liquidContainers.sorted() == ["can", "cans", "jar", "jars", "tin", "tins"])
        #expect(RecipeFoodWords.joiners.sorted() == [
            "an", "and", "as", "for", "from", "in", "my", "of", "on", "or", "plus", "some", "the", "to", "with"
        ])
        #expect(RecipeFoodWords.tailOpeners.sorted() == ["from", "in", "with"])
        #expect(RecipeFoodWords.pairEnds.sorted() == ["bought", "fat", "free", "sodium", "temperature", "virgin"])
        #expect(RecipeFoodWords.descriptors.sorted() == [
            "acting", "action", "authentic", "baby", "beaten", "best", "big", "bite", "blended", "bone", "boneless", "bought", "brand",
            "caught", "center", "centre", "chilled", "chopped", "classic", "coarse", "coarsely", "cold", "cooked", "cooking", "crumbled",
            "crushed", "cubed", "curly", "cut", "deseeded", "deveined", "diced", "dissolved", "divided", "drained", "easy", "eating",
            "everyday", "extra", "fast", "favorite", "favourite", "fed", "fine", "finely", "firmly", "flaky", "flat", "fresh", "freshly",
            "giant", "good", "grade", "grass", "grated", "halved", "himalayan", "homemade", "julienned", "jumbo", "kosher", "large",
            "leftover", "lightly", "loosely", "lukewarm", "mashed", "medium", "melted", "milled", "minced", "mini", "natural", "optional",
            "organic", "original", "overripe", "packed", "pasture", "peeled", "petite", "pitted", "plain", "premium", "pure", "quality",
            "quartered", "raised", "range", "raw", "ready", "real", "regular", "rinsed", "ripe", "roasted", "rolled", "room", "roughly",
            "sea", "seeded", "shaved", "shelled", "shredded", "sifted", "size", "sized", "skin", "skinless", "sliced", "small", "soft",
            "softened", "squeezed", "stale", "store", "style", "table", "temperature", "thawed", "thick", "thickly", "thin", "thinly",
            "tightly", "toasted", "torn", "traditional", "trimmed", "uncooked", "unpeeled", "virgin", "warm", "whisked", "whole", "wild"
        ])
        #expect(RecipeFoodWords.sizeChanging.sorted() == ["baby", "big", "bite", "giant", "jumbo", "mini", "petite"])
        #expect(RecipeFoodWords.changingDescriptors.sorted() == [
            "boiling", "brown", "canned", "dark", "dried", "dry", "fat", "free", "frozen", "full", "high", "instant", "jarred", "light",
            "lite", "low", "neutral", "pink", "quick", "reduced", "salted", "sodium", "unsalted", "unsweetened", "yellow"
        ])
        #expect(RecipeFoodWords.shapes.sorted() == [
            "ball", "bit", "block", "bulb", "bunch", "chunk", "clove", "cob", "crumble", "cube", "ear", "filet", "fillet", "floret", "head",
            "kernel", "leaf", "link", "nest", "piece", "pod", "pouch", "punnet", "rack", "ring", "round", "sheet", "shot", "shred", "slice",
            "spear", "sprig", "stalk", "stick", "strip", "tail", "thread", "tray", "wedge", "wheel", "wrapper"
        ])
        #expect(RecipeFoodWords.spiceForms.sorted() == [
            "cracked", "crushed", "dried", "dry", "flake", "granulated", "ground", "pod", "powder", "powdered", "rubbed", "seed", "thread",
            "whole"
        ])
        #expect(RecipeFoodWords.carriers.sorted() == [
            "bar", "base", "bean", "berry", "blend", "bouillon", "bowl", "bread", "bun", "cake", "candy", "cereal", "cheese", "chip",
            "concentrate", "cookie", "cracker", "dip", "dressing", "drink", "extract", "filling", "fish", "flake", "fruit", "glaze", "gum",
            "ice", "jelly", "juice", "kit", "lettuce", "marinade", "meat", "mix", "noodle", "nut", "oil", "paste", "pepper", "pizza",
            "powder", "protein", "pudding", "roll", "rub", "salad", "sandwich", "sauce", "seasoning", "seed", "shake", "snack", "soup",
            "spice", "spread", "squash", "steak", "substitute", "supplement", "sweetener", "syrup", "tea", "topping", "vegetable", "vinegar",
            "water", "wrap"
        ])
        #expect(RecipeFoodWords.dishNouns.sorted() == [
            "burger", "burrito", "casserole", "cheeseburger", "chili", "coleslaw", "curry", "dumpling", "enchilada", "falafel", "fry",
            "guacamole", "gyro", "hamburger", "hummus", "kimchi", "lasagna", "meatball", "nacho", "pizza", "potsticker", "quesadilla",
            "ramen", "salad", "sandwich", "soup", "stew", "sushi", "taco", "tamale", "tortellini"
        ])
        #expect(RecipeFoodWords.broths.sorted() == ["bouillon", "broth", "consomme", "stock"])
        #expect(RecipeFoodWords.colours.sorted() == ["black", "brown", "golden", "green", "hot", "red", "white", "yellow"])
        #expect(RecipeFoodWords.origins.sorted() == [
            "american", "chinese", "english", "european", "french", "greek", "hawaiian", "indian", "irish", "italian", "japanese", "korean",
            "lebanese", "mexican", "persian", "spanish", "thai", "turkish"
        ])
        #expect(RecipeFoodWords.heapedWords.sorted() == ["generous", "heaped", "heaping", "overflowing", "rounded", "scant"])
        #expect(RecipeFoodWords.powderFlavours.sorted() == [
            "banana", "chocolate", "strawberry", "unflavored", "unflavoured", "unsweetened", "vanilla"
        ])
        #expect(RecipeFoodWords.weighedContainers.sorted() == [
            "bag", "box", "can", "carton", "container", "cup", "cups", "jar", "pack", "package", "ring", "tub", "tubs", "wheel"
        ])
        #expect(RecipeFoodWords.fatWords.sorted() == ["fat", "free", "less", "light", "lite", "low", "reduced", "skinny", "zero"])
        #expect(RecipeFoodWords.dryBroths.sorted() == ["base", "concentrate", "cube", "granule", "pot", "powder"])
        #expect(RecipeFoodWords.madeParts.sorted() == [
            "cream", "crust", "dough", "dressing", "glaze", "marinade", "pastry", "sauce", "soup", "syrup"
        ])
        #expect(RecipeFoodWords.plantWords.sorted() == [
            "beyond", "chikn", "gardein", "impossible", "meatless", "plantbased", "quorn", "soyrizo", "tofurky", "vegan", "vegetarian",
            "veggie"
        ])
        #expect(RecipeFoodWords.animals.sorted() == [
            "beef", "bison", "buffalo", "chicken", "duck", "elk", "goat", "goose", "ham", "lamb", "pork", "turkey", "veal", "venison"
        ])
        #expect(RecipeFoodWords.birds.sorted() == ["chicken", "duck", "goose", "hen", "turkey"])
        #expect(RecipeFoodWords.beefCuts.sorted() == [
            "brisket", "chuck", "denver", "flank", "hanger", "london", "oxtail", "oxtails", "porterhouse", "ribeye", "round", "rump",
            "sirloin", "skirt", "steak", "steaks", "topside", "tri"
        ])
        #expect(RecipeFoodWords.sea.sorted() == [
            "ahi", "cod", "fish", "halibut", "marlin", "monkfish", "salmon", "shark", "snapper", "swordfish", "trout", "tuna"
        ])
        #expect(RecipeFoodWords.curedShapes.sorted() == ["ring", "rings"])
        #expect(RecipeFoodWords.leanLabels.sorted() == ["less", "light", "lite", "low", "reduced", "skinny"])
        #expect(RecipeFoodWords.wholeBirdWords.sorted() == [
            "broiler", "fresh", "fryer", "frying", "large", "medium", "organic", "raw", "roaster", "roasting", "small", "whole", "young"
        ])
        #expect(RecipeFoodWords.animalParts.sorted() == [
            "blood", "brain", "chitterling", "ear", "egg", "feet", "foot", "giblet", "gizzard", "head", "heart", "jowl", "kidney", "liver",
            "lung", "marrow", "neck", "pancrea", "roe", "spleen", "stomach", "tail", "thymus", "tongue", "tripe"
        ])
        #expect(RecipeFoodWords.freshParts.sorted() == ["leaf", "root"])
        #expect(RecipeFoodWords.plantParts.sorted() == ["flour", "flower", "grain", "leaf", "root", "shoot"])
        #expect(RecipeFoodWords.milledParts.sorted() == ["flour", "grain"])
        #expect(RecipeFoodWords.oceans.sorted() == ["atlantic", "pacific"])
        #expect(RecipeFoodWords.cutKinds.sorted() == ["chop", "cutlet", "rib", "roast", "steak"])
        #expect(RecipeFoodWords.groundCuts.sorted() == ["chuck", "round", "sirloin"])
        #expect(RecipeFoodWords.nameless.sorted() == [
            "baked", "boiled", "braised", "broil", "broiled", "fried", "grilled", "ground", "liquid", "minced", "roasted"
        ])
        #expect(RecipeFoodWords.countedShapes.sorted() == ["floret", "leaf", "spear", "sprig", "stalk", "wedge"])
        #expect(RecipeFoodWords.doubtfulShapes.sorted() == [
            "ball", "bit", "head", "leaf", "pod", "ring", "sheet", "steak", "stick", "wrapper"
        ])
        #expect(RecipeFoodWords.boughtWithWaste.sorted() == [
            "clam", "crab", "crawfish", "crayfish", "drumstick", "hock", "mussel", "oxtail", "oyster", "quarter", "rib", "shank", "trotter",
            "wing"
        ])
        #expect(RecipeFoodWords.wasteGone.sorted() == [
            "boneless", "canned", "claw", "cooked", "cubed", "deli", "diced", "eye", "eyes", "fillet", "ground", "imitation", "lump", "meat",
            "minced", "prime", "pulled", "rotisserie", "shelled", "shredded", "shucked", "sliced", "strips", "tenders"
        ])
        #expect(RecipeFoodWords.cutShapes.sorted() == ["chunk", "crumble", "cube", "piece", "ring", "shred", "slice", "strip", "wedge"])
        #expect(RecipeFoodWords.neverCut.sorted() == [
            "broth", "cream", "dressing", "honey", "jam", "jelly", "juice", "ketchup", "mayo", "mayonnaise", "milk", "mustard", "oil",
            "paste", "salsa", "sauce", "soy", "spread", "stock", "syrup", "vinegar", "water"
        ])
        #expect(RecipeFoodWords.chocolateColours.sorted() == [
            "blond", "blonde", "caramelised", "caramelized", "dark", "gold", "golden", "milk", "ruby", "semisweet", "white"
        ])
        #expect(RecipeFoodWords.chocolateKinds.sorted() == ["bittersweet", "roasted", "sweet", "toasted", "unsweetened"])
        #expect(RecipeFoodWords.chocolatePieces.sorted() == ["bar", "block", "chunk", "piece", "square"])
        #expect(RecipeFoodWords.leanMilk.sorted() == ["skim", "skimmed"])
        #expect(RecipeFoodWords.styleWords.sorted() == [
            "aged", "artisan", "artisanal", "blue", "bold", "chunky", "country", "creamy", "crisp", "crunchy", "delicate", "deluxe", "fancy",
            "farmhouse", "firm", "gourmet", "hearty", "heirloom", "homestyle", "juicy", "local", "long", "mature", "mellow", "mild",
            "orange", "pale", "pink", "purple", "rich", "robust", "rustic", "savory", "savoury", "seasonal", "short", "silky", "smoky",
            "smooth", "soft", "spicy", "sticky", "strong", "sweet", "tangy", "tart", "tender", "vintage", "young", "zesty"
        ])
        #expect(RecipeFoodWords.fixedNames == [["half", "and", "half"]])
        #expect(RecipeFoodWords.letterName == (pattern: #"\bm\s?&\s?m(?:['’]?s)?\b"#, word: "mms"))
        #expect(RecipeFoodWords.plantPairs.map { $0.sorted().joined(separator: " ") } == ["based plant", "free meat", "chick n"])
        #expect(RecipeFoodWords.porkCuts.map { $0.sorted().joined(separator: " ") } == ["baby back ribs", "baby back rib"])
        #expect(RecipeFoodWords.leanKinds.map { $0.sorted().joined(separator: " ") } == ["part skim", "fat reduced", "fat low", "lowfat"])
        #expect(RecipeFoodWords.freeKinds.map { $0.sorted().joined(separator: " ") } == ["nonfat", "fat free"])
        #expect(RecipeFoodWords.containerWords.map { "\($0.key) \($0.value.rawValue)" }.sorted() == [
            "nest container", "rack container", "ring container", "shot container", "spray container", "tray container", "wheel container"
        ])
    }

    /// What a catalog row's name says beside the food (2026-12-02): how it is cooked, kept, cut or filed.
    @Test func frozenRecipeFoodRowWords() {
        #expect(RecipeFoodWords.kindSegments.sorted() == [
            "beverage", "bread", "candy", "cream", "fat", "luncheon meat", "noodle", "oil", "pasta", "roll", "salad dressing", "sauce",
            "sausage", "seasoning mix", "snack", "soup", "sweetener", "syrup", "vinegar", "wheat flour"
        ])
        #expect(RecipeFoodWords.classWords.sorted() == [
            "bean", "berry", "beverage", "bread", "bun", "cake", "candy", "cereal", "cheese", "chip", "cookie", "cracker", "crust", "curd",
            "dough", "dressing", "drink", "herb", "juice", "meat", "noodle", "nut", "pastry", "pudding", "roll", "sauce", "seasoning",
            "seed", "snack", "soup", "spice", "sweetener", "syrup", "vegetable"
        ])
        #expect(RecipeFoodWords.colouredClasses.sorted() == ["pudding", "sauce"])
        #expect(RecipeFoodWords.analogs.sorted() == [
            "artificial", "babyfood", "formula", "imitation", "infant", "meatless", "simulated", "substitute", "vegan", "vegetarian",
            "veggie"
        ])
        #expect(RecipeFoodWords.cooked.sorted() == [
            "baked", "barbecue", "barbecued", "battered", "bbq", "blackened", "boiled", "braised", "breaded", "broiled", "browned", "cooked",
            "fried", "glazed", "gratin", "grilled", "heated", "mashed", "microwaved", "omelet", "poached", "reheated", "roasted",
            "rotisserie", "sauteed", "scalloped", "scrambled", "simmered", "steamed", "stewed"
        ])
        #expect(RecipeFoodWords.richlyCooked.sorted() == [
            "barbecue", "barbecued", "battered", "bbq", "blackened", "breaded", "fried", "glazed", "gratin", "omelet", "scalloped",
            "scrambled"
        ])
        #expect(RecipeFoodWords.coated.sorted() == [
            "barbecue", "barbecued", "battered", "bbq", "breaded", "flavored", "glazed", "marinated", "sauced", "stuffed"
        ])
        #expect(RecipeFoodWords.uncooked.sorted() == ["dry", "raw", "unbaked", "uncooked", "unheated", "unprepared"])
        #expect(RecipeFoodWords.dried.sorted() == ["dehydrated", "dried", "dry", "flake", "freeze", "jerky", "powder", "sulfured"])
        #expect(RecipeFoodWords.kept.sorted() == ["bottled", "canned", "dehydrated", "dried", "freeze", "fresh", "frozen"])
        #expect(RecipeFoodWords.canned.sorted() == ["bottled", "canned", "jarred", "pickled"])
        #expect(RecipeFoodWords.skinPhrases == [
            "with skin", "without skin", "and skin", "includes skin", "skin not eaten", "skin eaten", "no skin", "skin on", "skin removed",
            "or skin"
        ])
        #expect(RecipeFoodWords.skinOnCuts.sorted() == ["drumstick", "leg", "wing"])
        #expect(RecipeFoodWords.leafSigns.sorted() == ["fresh", "leaf", "raw", "weed"])
        #expect(RecipeFoodWords.skinlessPhrases == ["raw without skin", "without skin raw", "peeled raw"])
        #expect(RecipeFoodWords.plainWords.sorted() == [
            "a", "added", "all", "and", "approximately", "as", "average", "bleached", "boiled", "bone", "boneless", "bouillon", "broiler",
            "bulb", "choice", "commercial", "commercially", "common", "composite", "cooked", "cooking", "crushed", "cubed", "cured", "cut",
            "d", "diced", "distribution", "domestic", "domesticated", "drained", "dry", "e", "enriched", "fat", "fl", "flesh", "fluid",
            "food", "for", "fortified", "fresh", "from", "frozen", "fryer", "grade", "granulated", "grated", "household", "imported", "in",
            "include", "leaf", "lean", "liquid", "made", "mature", "meat", "mixed", "natural", "nfs", "no", "not", "ns", "of", "only", "or",
            "original", "out", "part", "peel", "peeled", "plain", "portion", "prepared", "program", "raw", "ready", "regular", "retail",
            "ripe", "root", "s", "salad", "salt", "salted", "season", "seed", "select", "separable", "serve", "shredded", "skin", "skinless",
            "sliced", "solid", "species", "summer", "table", "the", "to", "top", "trimmed", "type", "unbleached", "uncooked", "unenriched",
            "unheated", "unprepared", "unsalted", "unspecified", "us", "usda", "variety", "vitamin", "whole", "with", "without", "year"
        ])
        #expect(RecipeFoodWords.flavours.sorted() == [
            "chicory", "chocolate", "flavor", "flavored", "fruit", "honey", "maple", "sodium", "strawberry", "sweetened", "vanilla",
            "vegetable"
        ])
        #expect(RecipeFoodWords.groupSegments.sorted() == [
            "alcoholic beverage", "bean", "beef", "beverage", "cabbage", "candy", "cereal", "cheese", "chicken", "crustacean", "duck", "egg",
            "fish", "game meat", "lamb", "leavening agent", "leavening agents", "lettuce", "melon", "mollusk", "mushroom", "nut", "oil",
            "onion", "pepper", "pork", "sauce", "seaweed", "seed", "soup", "spice", "squash", "sugar", "sweetener", "syrup", "turkey",
            "veal"
        ])
        #expect(RecipeFoodWords.twinWords.sorted() == [
            "added", "clarified", "cob", "creamed", "curd", "dried", "full", "industry", "kernel", "large", "low", "lowfat", "milk",
            "nonfat", "off", "reduced", "refrigerated", "shelf", "shoyu", "skim", "small", "stable", "toasted", "unsweetened", "wheat",
            "whipping", "white"
        ])
        #expect(RecipeFoodWords.cutFollowers.sorted() == [
            "blade", "bone", "boneless", "chop", "crosscut", "cut", "end", "fillet", "for", "meat", "or", "piece", "portion", "raw", "roast",
            "steak"
        ])
        #expect(RecipeFoodWords.notCuts.sorted() == [
            "and", "bone", "center", "cut", "end", "fat", "half", "lean", "part", "piece", "skin", "whole"
        ])
        #expect(RecipeFoodWords.keptTails.sorted() == ["added", "bone", "juice", "liquid", "or", "peel", "rind", "salt", "seeds", "skin"])
        #expect(RecipeFoodWords.madeReady.sorted() == ["prepared"])
        #expect(RecipeFoodWords.fillers.subtracting(RecipeFoodWords.joiners).sorted() == [
            "added", "approximately", "artificial", "assorted", "average", "based", "been", "brand", "chain", "choice", "commodity", "cut",
            "distribution", "fast", "flavor", "flavored", "food", "form", "half", "home", "include", "includes", "kind", "lunch", "made",
            "other", "part", "product", "program", "ready", "recipe", "restaurant", "retail", "school", "select", "separable", "serve",
            "serving", "size", "specified", "style", "than", "trimmed", "type", "unknown", "various", "year"
        ])
        #expect(RecipeFoodWords.namingGroups.map { ([$0.key] + $0.value.sorted()).joined(separator: " ") }.sorted() == [
            "cabbage bok choy kimchi kohlrabi napa savoy", "egg white yolk", "fat",
            "squash acorn butternut crookneck delicata hubbard kabocha pattypan straightneck summer winter zucchini"
        ])
        #expect(RecipeFoodWords.opposites.map { ([$0.key] + $0.value.sorted()).joined(separator: " ") }.sorted() == [
            "black white", "brown white", "dark light white", "dry sweet", "full light low lowfat nonfat reduced skim", "light dark regular",
            "red green white", "sweetened unsweetened", "unsweetened sweetened", "white black brown dark red", "yellow red white"
        ])
    }

    /// Where the catalog files dishes, baby food, meat and spices (2026-12-02), compared with its normalized English categories.
    @Test func frozenRecipeFoodCategories() {
        #expect(RecipeFoodWords.dishCategories == [
            "mixed dishes", "sandwiches", "burgers", "fried rice and lo chow mein", "egg rolls dumplings sushi", "burritos and tacos",
            "nachos", "stir fry and soy based sauce mixtures", "turnovers and other grain based items", "macaroni and cheese",
            "vegetable dishes", "legume dishes", "pizza", "fast foods", "meals entrees and side dishes", "restaurant foods",
            "ramen and asian broth based soups", "smoothies and grain drinks", "chicken patties nuggets and tenders", "fried vegetables",
            "french fries and other fried white potatoes", "coleslaw non lettuce salads", "lettuce and lettuce salads", "soups cream based",
            "stews", "antojitos", "tacos", "tortas", "egg dishes", "dishes", "pancakes waffles french toast", "vegetables on a sandwich"
        ])
        #expect(RecipeFoodWords.infantCategories == ["baby food", "babyfood", "formula", "human milk", "baby juice", "baby water"])
        #expect(RecipeFoodWords.curedMeatCategories == ["sausages", "luncheon", "cold cuts", "frankfurters"])
        #expect(RecipeFoodWords.meatCategories == [
            "poultry", "beef", "pork", "lamb", "veal", "finfish", "shellfish", "chicken", "turkey", "fish", "bacon", "liver", "game"
        ])
        #expect(RecipeFoodWords.alcoholCategories == ["liquor and cocktails", "fndds beer", "fndds wine"])
        #expect(RecipeFoodWords.candyCategories == ["candy not containing chocolate", "gelatins ices sorbets"])
        #expect(RecipeFoodWords.regionalCategories == ["spain", "mexico", "china", "vietnam", "american indian"])
        #expect(RecipeFoodWords.produceCategories == [
            "vegetable", "fruit", "tomatoes", "carrots", "onions", "corn", "cabbage", "broccoli", "spinach", "lettuce", "string beans",
            "potatoes", "apples", "bananas", "berries", "melons", "peaches", "pears", "pineapple", "grapes", "mango"
        ])
        #expect(RecipeFoodWords.spiceCategories.sorted() == ["herbs spices", "herbs spices extracts", "spices and herbs"])
    }

    /// The rest of the importer's matcher (2026-12-02): packaged names, lean meat, sizes, cuts, counted nouns and plurals.
    @Test func frozenRecipeFoodMatching() {
        #expect(RecipePackagedRanking.variantWords.sorted() == [
            "all", "and", "based", "chopped", "classic", "crumbled", "cut", "de", "diced", "everyday", "fed", "fresh", "grass", "grated",
            "ground", "in", "natural", "of", "organic", "original", "patty", "plain", "plant", "premium", "pure", "raw", "regular",
            "shredded", "sliced", "style", "the", "traditional", "whole", "with"
        ])
        #expect(RecipePackagedRanking.meatAisles.sorted() == [
            "Bacon, Sausages & Ribs", "Canned Meat", "Canned Seafood", "Fish  Unprepared/Unprocessed", "Fish & Seafood",
            "Frozen Bacon, Sausages & Ribs", "Frozen Fish & Seafood", "Frozen Poultry, Chicken & Turkey",
            "Meat/Poultry/Other Animals  Prepared/Processed", "Meat/Poultry/Other Animals  Unprepared/Unprocessed",
            "Meat/Poultry/Other Animals - Prepared/Processed", "Other Meats", "Pepperoni, Salami & Cold Cuts", "Poultry, Chicken & Turkey",
            "Sausages, Hotdogs & Brats", "Shellfish Unprepared/Unprocessed"
        ])
        #expect(RecipePackagedRanking.meatWords.sorted() == [
            "added", "boneless", "brand", "breast", "caught", "cluster", "cooked", "cured", "dry", "filet", "fillet", "frozen", "hot",
            "king", "mild", "portuguese", "salt", "skinless", "smoked", "snow", "sweet", "tender", "uncured", "wild", "young"
        ])
        #expect(RecipePackagedRanking.sausageWords.sorted() == ["ham", "pork", "salami", "sausage"])
        #expect(RecipePackagedRanking.flavourAisles.sorted() == [
            "alcohol", "baby infant foods beverages", "biscuits cookies", "butter spread", "cake cookie cupcake mixes",
            "cakes cupcakes snack cakes", "candy", "chewing gum mints", "chips pretzels snacks", "chocolate", "confectionery products",
            "cookies biscuits", "crackers biscotti", "dips salsa", "energy protein muscle recovery drinks", "entrees sides small meals",
            "frozen dinners entrees", "fruit vegetable juice nectars fruit drinks", "gelatin gels pectins desserts",
            "ice cream frozen yogurt", "iced bottle tea", "jam jelly fruit spreads", "liquid water enhancer",
            "non alcoholic beverages ready to drink", "other deli", "other drinks", "other frozen desserts", "other snacks", "pizza",
            "plant based water", "popcorn peanuts seeds related snacks", "powdered drinks", "prepared subs sandwiches", "puddings custards",
            "snack energy granola bars", "snacks", "soda", "sport drinks", "sweet bakery products", "water", "wholesome snacks", "yogurt"
        ])
        #expect(RecipePackagedRanking.aisleWords.mapValues { $0.sorted() } == [
            "Cheese": ["cheese"], "Pasta by Shape & Type": ["pasta"], "All Noodles": ["noodle"], "Herbs & Spices": ["seasoning", "spice"], "Rice": ["rice"],
            "Oriental, Mexican & Ethnic Sauces": ["paste", "sauce"], "Other Cooking Sauces": ["paste", "sauce"],
            "Ketchup, Mustard, BBQ & Cheese Sauce": ["sauce"], "Seasoning Mixes, Salts, Marinades & Tenderizers": ["seasoning"]
        ], "each key is an English catalog category, compared exactly")
        #expect(RecipeLeanRatio.meats.sorted() == [
            "beef", "bison", "chicken", "chuck", "hamburger", "lamb", "meat", "mince", "pork", "round", "sirloin", "turkey", "veal"
        ])
        #expect(RecipeLeanRatio.groundWords.sorted() == ["ground", "mince", "minced"])
        #expect(RecipeLineWeight.wholeNouns.sorted() == ["ear", "head"])
        #expect(RecipeLineWeight.shortSizes == ["lg": "large", "lrg": "large", "med": "medium", "sm": "small", "xl": "extra large"])
        #expect(RecipeAssumedAmount.cutForms.map { $0.sorted().joined(separator: " ") } == [
            "chop chopped", "cubed cubes dice diced", "sliced slices slivered", "ground", "grated shredded", "whole", "halved halves",
            "pieces", "crushed", "mashed", "packed", "unpacked", "sifted", "unsifted", "puree pureed", "melted", "crumbled",
            "julienne julienned", "raw", "cooked", "leaves"
        ])
        #expect(RecipeAssumedAmount.usualCuts == [
            "chopped", "diced", "shredded", "grated", "cubes", "cubed", "ground", "packed", "unsifted", "sliced", "pieces", "whole"
        ])
        #expect(RecipeAssumedAmount.nutCuts == ["whole", "shelled", "halves", "hulled", "pieces", "chopped"])
        let counted = RecipeCountNoun.allCases.filter { $0.portionWords != [$0.rawValue, $0.rawValue + "s"] }
            .map { "\($0.rawValue): \($0.portionWords.sorted().joined(separator: " "))" }
        #expect(counted == [
            "stalk: rib ribs stalk stalks", "rib: rib ribs stalk stalks", "ear: cob cobs ear ears", "cob: cob cobs ear ears",
            "leaf: leaf leaves", "fillet: filet fillet fillets", "strip: rasher slice slices strip strips",
            "rasher: rasher slice slices strip strips", "packet: envelope packet packets", "package: package pkg",
            "envelope: envelope packet packets"
        ], "a counted noun is also the English word USDA's portions say")
        #expect(PastedRecipeReader.servingNumberWords.sorted() == [
            "feeds", "people", "person", "personas", "persone", "personen", "persons", "portion", "portionen", "portions", "porzioni"
        ])
        #expect(FoodWordStem.irregular.map { "\($0.key) \($0.value)" }.sorted() == [
            "anise anise", "asparagus asparagus", "brussels brussel", "cactus cactus", "calves calf", "chile chili", "chiles chili",
            "chilies chili", "chilis chili", "chillies chilli", "citrus citrus", "cookie cookie", "cookies cookie", "couscous couscous",
            "gas gas", "grits grits", "haas haas", "halves half", "hummus hummus", "knives knife", "lasagne lasagna", "lasagnes lasagna",
            "leaves leaf", "loaves loaf", "molasses molasses", "octopus octopus", "schnapps schnapps", "swiss swiss", "veggie veggie",
            "veggies veggie"
        ])
        #expect(FoodWordStem.esEndings == ["ch", "sh", "ss", "x", "z", "o"])
        #expect(FoodReferenceIndex.plainCapitals.sorted() == ["ARA", "BBQ", "DHA", "NFS", "USA", "USDA"])
        #expect(RecipeAgreedWeight.openHeads.sorted() == ["bread", "cheese", "lettuce", "nut"])
        #expect(RecipeBorrowedWeight.kinds.sorted() == [
            "bean", "berry", "breadcrumb", "broth", "butter", "cabbage", "cheese", "cream", "crema", "date", "dressing", "flour", "grape",
            "ham", "honey", "jalapeno", "jam", "lentil", "lettuce", "milk", "mushroom", "mustard", "oat", "oil", "olive", "onion", "pea",
            "pepper", "preserve", "raisin", "salt", "sauce", "stock", "strawberry", "sugar", "syrup", "tomato", "vinegar", "yogurt"
        ])
        #expect(RecipeBorrowedWeight.liquidAisles.sorted() == [
            "canned soup", "coffee", "cooking sauces", "cream", "fruit vegetable juice nectars fruit drinks",
            "ketchup mustard bbq cheese sauce", "milk", "non alcoholic beverages ready to drink", "oriental mexican ethnic sauces",
            "other cooking sauces", "other soups", "plant based milk", "prepared pasta pizza sauces", "salad dressing mayonnaise",
            "syrups molasses", "vegetable cooking oils", "water"
        ])
        #expect(RecipeBorrowedWeight.liquids.sorted() == [
            "broth", "cider", "coffee", "cream", "drink", "juice", "milk", "sauce", "stock", "syrup", "tea", "vinegar", "water", "wine"
        ])
        #expect(RecipeDrainedCan.statedDrained == #"\d\s*(?:g|grams?|oz|ounces?)\s*(?:net\s+)?drained|drained\s+weight"#)
        #expect(RecipeLineDoubts.misspeltPlurals.sorted() == ["potatoe", "potatos", "tomatoe", "tomatos"])
        #expect(RecipeLineDoubts.steakWords.sorted() == ["cube", "cubed", "minute"])
        #expect(RecipeLineDoubts.cartons.sorted() == ["carton", "cartons"])
        #expect(RecipeEdibleShare.shares.map { "\($0.food) \(Int(($0.share * 1000).rounded())) \($0.saying.sorted().joined(separator: "+"))" } == ["mussel 250 ", "clam 170 ", "wing 540 ", "oxtail 500 ", "rib 600 ", "drumstick 600 ", "chicken 608 whole"])
        #expect(RecipeEdibleShare.offTheBone.sorted() == ["country", "jar", "smoked", "tin", "tinned"])
        #expect(RecipeEdibleShare.preparedAisles == ["cooked", "prepared", "entree", "appetizer"])
        #expect(RecipeDryPulses.heads.sorted() == ["bean", "chickpea", "garbanzo", "pea"])
        #expect(RecipeDryPulses.otherwise.sorted() == [
            "baked", "boiled", "can", "canned", "cans", "cooked", "fresh", "frozen", "jar", "jarred", "jars", "leftover", "refried",
            "roasted", "sprouted", "steamed", "tin", "tinned", "tins"
        ])
        #expect(RecipeDryPulses.drained.sorted() == ["drained", "rinsed"])
        #expect(RecipeDryPulses.dry.sorted() == ["dried", "dry"])
        #expect(RecipeDryPulses.aisles.sorted() == ["bean", "lentil"])
        #expect(RecipeDryPulses.cans == [396...440, 793...880])
        #expect(RecipeLineTails.noteOpeners.sorted() == [
            "about", "above", "according", "add", "adjust", "aka", "also", "approx", "approximately", "around", "at", "be", "below",
            "bought", "called", "cut", "depending", "divided", "do", "don", "each", "enough", "equal", "equivalent", "for", "from", "if",
            "in", "into", "it", "less", "make", "making", "more", "no", "not", "note", "on", "optional", "packed", "per", "plus", "recipe",
            "roughly", "see", "so", "store", "that", "then", "these", "they", "this", "to", "total", "until", "up", "when", "which", "will",
            "with", "without"
        ])
        #expect(RecipeLineTails.noteWords.sorted() == [
            "above", "ahead", "apart", "attached", "below", "brand", "cm", "color", "colors", "colour", "colours", "day", "days", "desired",
            "discarded", "garnish", "hour", "hours", "if", "inch", "intact", "into", "link", "minute", "minutes", "month", "needed", "night",
            "not", "note", "notes", "off", "on", "optional", "out", "overnight", "preference", "recipe", "removed", "reserved", "room",
            "second", "seconds", "separated", "serve", "serving", "size", "soak", "taste", "temp", "temperature", "time", "total", "week",
            "you", "your"
        ])
        #expect(RecipeLineTails.asides.sorted() == [
            "am", "e", "eg", "g", "go", "had", "have", "ie", "im", "ive", "love", "mine", "prefer", "recommend", "such", "went"
        ])
        #expect(RecipeLineTails.parts.sorted() == [
            "base", "bite", "bone", "brine", "chunk", "core", "edge", "end", "fat", "green", "half", "halve", "juice", "leaf", "leave",
            "liquid", "long", "membrane", "peel", "piece", "pit", "quarter", "rib", "rind", "root", "seed", "shell", "side", "skin", "stem",
            "tail", "thick", "thin", "tip", "top", "water", "zest"
        ])
        #expect(RecipeLinePieces.signs == ",;()[]{}/|:!?+•*" && RecipeLinePieces.dashes == "-–—")
        #expect(RecipeLineBeside.noteOpeners.sorted() == [
            "about", "according", "adjust", "approx", "as", "at", "depending", "divided", "for", "from", "if", "in", "into", "no", "not",
            "on", "per", "see", "to", "until", "without"
        ])
        #expect(RecipeLineBeside.joints.sorted() == [
            "&", "and", "as", "combined", "like", "mix", "mixed", "or", "plus", "use", "used", "using", "with"
        ])
        #expect(RecipeLineBeside.choices.sorted() == ["or"])
        #expect(RecipeLineBeside.fillers.sorted() == [
            "a", "also", "an", "another", "any", "blend", "brand", "choice", "each", "equivalent", "even", "extra", "favorite", "favourite",
            "herb", "herbs", "i", "just", "more", "my", "of", "only", "optional", "other", "packet", "packets", "powder", "preferred", "rub",
            "seasoning", "seasonings", "similar", "some", "spice", "spices", "such", "taste", "the", "we", "you", "your"
        ])
        #expect(RecipeRowRefusals.starches.sorted() == [
            "bean", "chickpea", "cornmeal", "dal", "grit", "lentil", "oat", "oatmeal", "pea", "polenta", "ramen", "semolina", "soba",
            "somen", "udon"
        ])
        #expect(RecipeRowRefusals.plants.sorted() == [
            "almond", "cashew", "coconut", "flax", "hazelnut", "hemp", "macadamia", "oat", "pistachio", "soy", "soya", "walnut"
        ])
        #expect(RecipeRowRefusals.dairy.sorted() == ["cheese", "cream", "creamer", "kefir", "milk", "yoghurt", "yogurt"])
        #expect(RecipeRowRefusals.freshSigns.sorted() == ["fresh", "frozen", "hulled", "peeled", "pitted", "stemmed", "thawed"])
        #expect(RecipeRowRefusals.driedFruit.sorted() == ["currant", "date", "fig", "prune", "raisin", "sultana"])
        #expect(RecipeRowRefusals.seaweeds.sorted() == [
            "agar", "arame", "dulse", "hijiki", "kelp", "kombu", "laver", "nori", "seaweed", "wakame"
        ])
        #expect(RecipeRowRefusals.rawSigns.sorted() == ["fresh", "frozen", "peeled", "raw", "scrubbed", "unpeeled"])
        #expect(RecipeRowRefusals.pulses.sorted() == ["bean", "chickpea", "dal", "lentil"])
        #expect(RecipeRowRefusals.starchCategories == ["cereal grains", "pasta by shape", "noodles", "pasta dinners", "flours corn meal"])
        #expect(RecipeRowRefusals.cannedAisles == [
            "canned vegetables", "canned fruit", "canned bottled beans", "canned seafood", "canned meat"
        ])
        #expect([RecipeRowRefusals.dryEnergy, RecipeRowRefusals.wetPulseEnergy, RecipeRowRefusals.wetEnergy, RecipeRowRefusals.mostFreeFat, RecipeRowRefusals.mostSugarFreeCarbs, RecipeRowRefusals.roundingGrams, RecipeRowRefusals.thinPulseEnergy] == [210, 200, 150, 4, 0.6, 2, 60] && RecipeRowRefusals.fruitCategory == "fruits and fruit juices")
        #expect(RecipeLineNames.wholeKinds.sorted() == ["grain", "grains", "milk", "wheat", "wheatmeal"])
        #expect(RecipeLineNames.adverbs.sorted() == ["perfectly", "quite", "really", "slightly", "very"])
        #expect(RecipeLineNames.tortillaWords.sorted() == ["burrito", "enchilada", "fajita", "size", "sized", "soft", "style", "taco"])
        #expect(RecipeLineNames.slicedWords.sorted() == ["deli", "shaved", "sliced", "slices", "thinly"])
        #expect(RecipeLineNames.garlicUnits.sorted() == ["bulb", "clove", "head"])
        #expect(RecipeLineNames.notes.sorted() == [
            "about", "above", "adjust", "also", "any", "below", "bought", "brand", "can", "divided", "drained", "each", "extra", "for",
            "from", "homemade", "i", "if", "less", "like", "more", "my", "no", "not", "note", "notes", "optional", "or", "packed", "plus",
            "recipe", "room", "see", "store", "such", "taste", "temperature", "thawed", "to", "total", "use", "used", "we", "works", "your"
        ])
        #expect(RecipeLineNames.aboutPattern == #",\s*(?:about|approx\.?|approximately|roughly|around|~|weighing(?:\s+about)?)\s*(\d+(?:\.\d+)?)\s*(g|grams?|kg|oz|ounces?|lbs?|pounds?)\b(?!\s*each)"#)
        #expect(RecipeLineInches.cuts.sorted() == [
            "chunk", "cube", "dice", "dish", "ginger", "knob", "length", "long", "matchstick", "pan", "piece", "round", "section", "segment",
            "slice", "stalk", "stick", "strip", "thick", "thickness", "tin", "wedge", "wide"
        ])
        #expect(RecipeLineInches.unsaid.sorted() == ["bite", "extra", "giant", "jumbo", "large", "mini", "miniature", "small", "thin"])
        #expect(RecipeLineInches.pattern == #"(?<![\d/.])(\d{1,2})(?:\s*-\s*(\d{1,2}))?\s*[-–]?\s*(?:inch(?:es)?\b|in\.|")"#)
        #expect([RecipeLineInches.leastInches, RecipeLineInches.openSpread] == [3, 4] && RecipeLineWeight.usualSize == "regular")
        #expect(RecipeBorrowedWeight.otherDensities.sorted() == [
            "dehydrated", "dried", "dry", "freeze", "instant", "popped", "powder", "powdered", "puffed"
        ])
        #expect(RecipeBorrowedWeight.bakingAisles.sorted() == [
            "Baking Additives & Extracts", "Baking Decorations & Dessert Toppings", "Baking/Cooking Mixes/Supplies"
        ])
        #expect(RecipeBorrowedWeight.keptCounts.sorted() == ["confit", "grilled", "marinated", "roasted", "rotisserie", "smoked"])
        #expect(RecipeBorrowedWeight.cheeseAisle == "Cheese")
        #expect(RecipeBorrowedWeight.servingPattern == #"serving\s+(\d+)(?:/(\d+))?\s+(cup|cups|tbsp|tablespoons?|tsp|teaspoons?)\b"#)
        #expect(RecipePackagedRanking.starchAisles.sorted() == [
            "All Noodles", "Biscuits/Cookies", "Breads & Buns", "Cake, Cookie & Cupcake Mixes", "Cakes, Cupcakes, Snack Cakes", "Cereal",
            "Cookies & Biscuits", "Crackers & Biscotti", "Crusts & Dough", "Dough Based Products / Meals", "Flours & Corn Meal",
            "Frozen Bread & Dough", "Other Grains & Seeds", "Pasta by Shape & Type", "Processed Cereal Products", "Rice"
        ])
        #expect(RecipePackagedRanking.cheeseForms.sorted() == ["block", "cheese", "chunk", "crumble", "crumbled", "shredded"])
        #expect(RecipePackagedRanking.frozenAisles.sorted() == [
            "Frozen Fish & Seafood", "Frozen Fruit & Fruit Juice Concentrates", "Frozen Vegetables"
        ])
        #expect(RecipePackagedRanking.otherThanCheese.sorted() == ["american", "blue", "cottage", "cream", "goat", "swiss"])
        #expect(RecipeFoodWords.shellWords.sorted() == ["crispy", "crunchy", "hard"])
        #expect(RecipeFoodWords.givesWay == RecipeFoodWords.descriptors.union(["hard", "crunchy", "sticky"]).subtracting(["cooked", "uncooked", "raw", "homemade", "virgin"]))
        #expect(RecipeFoodWords.otherSized.map { "\($0): " + $1.sorted().joined(separator: " ") }.sorted() == [
            "aubergine: chinese fairy graffiti indian japanese thai", "eggplant: chinese fairy graffiti indian japanese thai", "garlic: elephant"
        ])
        #expect(RecipeReferenceRanking.unusualKinds.map { "\($0): " + $1.sorted().joined(separator: " ") }.sorted() == ["chocolate: liquid", "frosting: mix", "rice: black brown red"])
        #expect(PastedRecipeReader.cans.sorted() == ["can", "canned", "cans", "tin", "tinned", "tins"] && PastedRecipeReader.cookedClasses.sorted() == ["bean", "lentil", "noodle", "pasta", "rice"] && RecipeReferenceRanking.madeWithFat.sorted() == ["candied", "creamed", "fried", "gratin", "mashed", "scalloped"])
        #expect(PastedRecipeReader.cookedLater == #"\bcooked\s+(?:al\s+dente|according|per|as|until|and|then|in|to|for|following|separately|just)\b"#)
        #expect(RecipeFoodWording.unitPlurals.sorted() == ["grams", "ounces", "pounds"] && RecipeApprovedFoods.crispyGarlic == "43207441-46EE-55BC-96A7-14BD0570E796")
        #expect(RecipeLineRereading.grains.sorted() == [
            "barley", "buckwheat", "bulgur", "couscous", "farro", "fettuccine", "freekeh", "fusilli", "grain", "linguine", "macaroni",
            "millet", "noodle", "orzo", "pasta", "penne", "quinoa", "rice", "rigatoni", "rotini", "spaghetti", "vermicelli"
        ])
        #expect(RecipeLineRereading.leftover.sorted() == [
            "chilled", "cold", "hot", "leftover", "leftovers", "old", "precooked", "reheated", "warm", "yesterday", "yesterdays"
        ])
        #expect(RecipeLineRereading.besideLeftover.sorted() == [
            "a", "already", "an", "and", "at", "before", "best", "brown", "cooked", "day", "day-old", "days", "fresh", "freshly", "fridge",
            "from", "i", "ideally", "if", "is", "last", "least", "long", "medium", "night", "nights", "one", "or", "overnight", "possible",
            "preferably", "previously", "refrigerated", "short", "steamed", "takeout", "the", "two", "use", "used", "well", "white", "works"
        ])
        #expect(RecipeLineRereading.soaked.sorted() == ["presoaked", "soak", "soaked"])
        #expect(RecipeLineRereading.adjectives.sorted() == [
            "black", "blond", "blonde", "blue", "bottled", "brown", "chunky", "creamy", "crispy", "crunchy", "dark", "english", "fashioned",
            "firm", "french", "golden", "greek", "green", "hot", "instant", "italian", "light", "long", "mild", "mixed", "multicolored",
            "old", "pink", "purple", "quick", "red", "seedless", "sharp", "short", "smoked", "smooth", "soft", "spanish", "spicy", "sweet",
            "sweetened", "tart", "thick", "thin", "white", "yellow"
        ])
        #expect(RecipeLineRereading.noteOpeners.sorted() == ["and", "at", "cut", "for", "from", "if", "in", "plus", "to", "with"])
        #expect(RecipeLineRereading.unpopped == ["unpopped", "kernels", "popcorn"] && RecipeLineRereading.fruitColour == "orange")
        #expect(RecipeLineRereading.sisters.map { "\($0.food): \($0.words)" } == [
            "matcha powder: ceremonial matcha, culinary matcha, matcha green tea powder, green tea powder, matcha en polvo",
            "xanthan gum: xantham gum, goma xantana",
            "vanilla bean: vanilla pod, whole vanilla bean, vanilla stick, vaina de vainilla, rama de vainilla"
        ])
        #expect(RecipeLineRereading.standIns.map { "\($0.food): \($0.words)" } == [
            "crispy fried onions: crispy shallot, fried shallot, crispy fried shallot, fried crispy shallot, crisp fried shallot, crispy fried shallot slice, shallot crisp, crispy shallot piece"
        ])
        #expect(RecipeFractionPack.fraction == #"^(?:(half)\b(?:\s+an?\b|\s+of\s+an?\b)?|(\d+)/(\d+)|(0?\.\d+))\s*(?![\s(\d])"#)
        #expect(RecipeFractionPack.bracket == #"\(\s*(?:about|approx\.?|approximately|~|ca\.?)?\s*(\d+(?:\.\d+)?)\s*-?\s*([a-z]+)\.?[^()]{0,12}\)"#)
        #expect(RecipeAssumedAmount.cheeseCups.map { "\($0.word) \($0.portion)" } == ["diced diced", "cubed diced", "cubes diced", "melted melted"])
        #expect(RecipeFoodWording.choiceOpeners == [
            "your favorite ", "your favourite ", "your preferred ", "your choice of ", "any kind of ", "any type of ", "choice of ",
            "favorite ", "favourite ", "your ", "any ", "tu ", "cualquier "
        ])
        #expect(RecipeFoodWording.choiceEndings == [
            " of your choice", " of your choosing", " of choice", " you like", " you prefer", " you have", " de tu preferencia",
            " de tu eleccion", " que prefieras", " que tengas", " a tu gusto"
        ])
        #expect(PastedRecipeReader.greensCategories.sorted() == [
            "Pre-Packaged Fruit & Vegetables", "Spices and Herbs", "Vegetables and Vegetable Products"
        ])
        #expect(RecipeReferenceRanking.negations.sorted() == ["no", "not", "without"])
        #expect(RecipeFoodWords.fillingTail == "filling")
        #expect(RecipeFoodWords.chocolateForms.subtracting(RecipeFoodWords.chocolatePieces).sorted() == [
            "baking", "button", "callet", "candy", "chip", "disc", "disk", "feve", "melt", "melting", "morsel", "pistole", "wafer"
        ])
        #expect(RecipeLineKinds.kinds == [
            "fat free", "non fat", "nonfat", "low fat", "lowfat", "reduced fat", "full fat", "half fat", "light", "lite", "part skim",
            "skim", "skimmed", "semi skimmed", "0%", "1%", "2%", "4%", "5%", "0% fat", "1% fat", "2% fat", "4% fat", "5% fat", "extra lean",
            "low sodium", "reduced sodium", "no salt added", "sugar free", "no sugar added", "unsweetened", "sweetened", "dairy free",
            "vegan", "plant based", "gluten free", "lactose free", "turkey", "chicken", "pork", "beef", "lamb", "veal", "duck", "goat",
            "sheep", "bison", "venison", "almond", "oat", "soy", "coconut", "cashew", "rice", "hemp", "macadamia", "hazelnut", "peanut",
            "olive", "sesame", "avocado", "canola", "sunflower", "rye", "spelt", "buckwheat", "chickpea", "lentil", "cauliflower", "corn",
            "whole wheat", "wholewheat", "wholemeal", "whole grain", "wholegrain", "brown", "white", "red", "green", "yellow", "black",
            "purple", "orange", "golden", "dark", "milk chocolate", "bittersweet", "semisweet", "sweet", "butternut", "acorn", "spaghetti",
            "napa", "savoy", "portobello", "shiitake", "wild", "farmed", "sockeye", "jasmine", "basmati", "arborio", "smoked", "breaded",
            "battered", "powdered", "creamed", "evaporated", "condensed", "pickled", "cured", "corned", "rotisserie", "ground", "smooth",
            "instant", "quick", "steel cut", "self rising", "greek", "vanilla", "strawberry", "chocolate", "salted", "unsalted", "sharp",
            "mild", "imitation", "zero calorie", "zero sugar", "calorie free", "low calorie", "low carb", "reduced carb", "keto"
        ])
        #expect(RecipeLineKinds.fillers.sorted() == [
            "a", "also", "an", "and", "any", "as", "best", "brand", "can", "fat", "favorite", "favourite", "for", "fresh", "good", "here",
            "i", "ideally", "if", "is", "just", "kind", "like", "my", "of", "only", "or", "organic", "please", "possible", "preferably",
            "quality", "style", "such", "the", "this", "too", "type", "use", "used", "using", "variety", "was", "we", "what", "with",
            "works", "you"
        ])
        #expect(RecipeLineKinds.otherSayings.map { "\($0.key): \($0.value.joined(separator: ", "))" }.sorted() == [
            "0% fat: nonfat, fat free", "0%: nonfat, fat free", "1%: lowfat, low fat", "2%: reduced fat", "dried: dry", "fat free: nonfat",
            "ground: ground", "light: reduced fat, low fat, lowfat, lite", "lite: light, reduced fat, low fat", "low fat: lowfat",
            "non fat: nonfat, fat free", "nonfat: fat free, skim", "powdered: dry, dried, powder", "skim: nonfat, fat free",
            "skimmed: skim, nonfat", "smoked: lox", "whole wheat: whole grain", "wholegrain: whole grain, whole wheat",
            "wholemeal: whole wheat, whole grain", "wholewheat: whole wheat, whole grain"
        ])
        #expect(RecipeFoodSpelling.ownWords.sorted() == [
            "cabrales", "coke", "crisco", "fanta", "fluff", "frisee", "jell", "jello", "jif", "kix", "milo", "ovaltine", "panch", "pastirma",
            "pepsi", "skate", "spam", "sprite", "sticky", "tang", "trix", "wheaties"
        ])
        #expect(RecipeFoodSpelling.variants.map { "\($0.key) \($0.value)" }.sorted() == ["bleu blue", "coco cocoa", "creme cream", "nan naan"])
        #expect(RecipeFoodSpelling.everydayFoods.sorted() == [
            "apple", "apples", "bacon", "banana", "basil", "beans", "bread", "butter", "carrot", "celery", "cheese", "chili", "chilli",
            "cream", "cumin", "egg", "eggs", "flour", "garlic", "ginger", "honey", "lemon", "lemons", "limes", "olive", "olives", "onion",
            "onions", "pasta", "pepper", "potato", "shrimp", "sugar", "thyme", "tomato", "water", "yogurt"
        ])
        #expect(RecipeFoodSpelling.realShortNames.sorted() == [
            "basin", "bream", "choli", "crema", "floor", "limas", "limon", "macon", "oliva", "palta", "pasa", "patta"
        ])
        #expect(RecipeLineWeight.pieceWords.sorted() == [
            "ball", "chunk", "cube", "floret", "half", "leaf", "miniature", "piece", "quarter", "ring", "slice", "spear", "stalk", "stick",
            "strip", "wedge"
        ])
        #expect(RecipeLineWeight.producePieces.sorted() == ["ball", "cube", "floret", "leaf", "ring", "slice", "stalk", "strip", "wedge"])
        #expect(RecipeLineWeight.melons.sorted() == ["cantaloupe", "honeydew", "melon", "watermelon"])
        #expect(RecipeLineWeight.oneServing.sorted() == ["burger", "patty"])
        #expect(RecipeLineWeight.otherServings.sorted() == ["bag", "container", "extra", "giant", "jumbo", "large", "order", "thick", "tray"])
        #expect(RecipeLineWeight.anyServing.sorted() == ["any", "regular"])
        #expect(FoodWordStem.singularsInIs.sorted() == ["basis", "cannabis", "cassis", "chassis", "pastis"])
        #expect(RecipeRowRefusals.driedByName.sorted() == ["prune", "raisin", "sultana"])
        #expect(RecipeFoodAttempt.keptWords.sorted() == ["chilled", "frozen", "refrigerated"])
        #expect(RecipeFoodAttempt.namelessCuts.sorted() == ["cutlet", "escalope", "scallopini", "scaloppine"])
        #expect(RecipeFoodAttempt.powders.sorted() == ["buttermilk", "coconut", "cream", "egg", "goat", "milk", "whey", "white", "yolk"])
        #expect(RecipeFoodAttempt.countedCuts.sorted() == ["filet", "fillet"])
        #expect(RecipeLineWeight.oneBread.sorted() == ["bagel", "bun", "roll"])
        #expect(RecipeLineWeight.breadGrams == 20...160 && RecipeLineWeight.linkGrams == 20...120 && RecipeLineDoubts.maximumBracketName == 2)
        #expect(RecipeReferenceRanking.leanerKinds.map { $0.joined(separator: " ") } == ["fat free", "nonfat", "non fat", "reduced fat", "low fat", "lowfat", "reduced calorie", "low calorie"])
        #expect(RecipeLineNames.grades.map { "\($0.first) \($0.second)" } == ["sushi grade", "sashimi grade", "restaurant grade", "dutch process", "dutch processed", "day old"])
        #expect(RecipeLineNames.dishCuts.sorted() == ["bulgogi", "fajita", "gyro", "kabob", "kebab", "shawarma", "stroganoff"])
        #expect(RecipeReferenceRanking.leanSayings.sorted() == ["calorie", "diet", "lean", "lowfat", "non", "nonfat", "skim", "skimmed"])
        #expect(RecipeFoodAttempt.chocolateNames.sorted() == ["german", "germans"])
        #expect(RecipeLineNames.cutletWords.map { "\($0.key) \($0.value)" }.sorted() == ["schnitzel cutlet", "schnitzels cutlets"])
    }

    /// The owner's approved recipe words and weights (2026-12-03): English matching inputs, pinned whole by a
    /// digest because the tables are long. One that changes is the owner's call; change the digest with it.
    @Test func frozenRecipeApprovedFoods() {
        func digest(_ lines: [String]) -> UInt64 {
            lines.joined(separator: "\n").utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        }
        let foods = RecipeApprovedFoods.all.map { "\($0.row ?? String($0.fdc ?? 0))|\($0.words)|\($0.use)|\($0.isStandIn)" }
        #expect(foods.count == 586 && digest(foods) == 13615001623464378243)
        let weights = RecipeAgreedWeight.table.map { "\($0.nouns)|\($0.foods)|\($0.grams)|\($0.isOwners)|\($0.fdc ?? 0)|\($0.net ?? 0)|\($0.cited ?? 0)" }
        #expect(weights.count == 465 && digest(weights) == 2208560567973217497)
        let rows = RecipeAgreedSizeRows.lines.split(separator: "\n").map(String.init)
        #expect(rows.count == 412 && digest(rows) == 466006481929134019)
        let words = RecipeFoodWording.entries.map(\.words) + RecipeAgreedWeight.table.flatMap { $0.foods.components(separatedBy: ", ") }
        #expect(words.allSatisfy { $0 == $0.lowercased() && $0.allSatisfy(\.isASCII) }, "matched, folded and in English")
    }

    // MARK: - Imported recipe lines (2026-12-03)

    /// The word lists the recipe readers match lines against (2026-12-02/03): English and Spanish inputs compared
    /// folded, never shown. Each is pinned whole, its words between bars; adding one is a reading decision.
    private func expectFrozen(_ live: [String], _ pinned: [String], _ name: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let words = pinned.joined().split(separator: "|", omittingEmptySubsequences: true).map(String.init)
        #expect(live == words, "\(name): \(Set(live).symmetricDifference(words).sorted())", sourceLocation: sourceLocation)
    }

    /// The patterns whose words are matching inputs too: each whole, as it is compiled.
    private func expectFrozenPatterns(_ live: [String], _ pinned: [String], _ name: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(live.count == pinned.count, "\(name)", sourceLocation: sourceLocation)
        for (one, other) in zip(live, pinned) { #expect(one == other, "\(name)", sourceLocation: sourceLocation) }
    }

    // MARK: The two readers redesigned on 2026-12-13 (genpins.py)

    /// What says a printed line goes on, and the words a hyphen stays in.
    @Test func frozenRecipeWrappedLines() {
        expectFrozen(RecipeWrappedLines.openEnds.sorted(), [
            "&|+|a|about|al|an|and|another|any|approx|are|as|at|by|con|de|del|durante|each|el|en|for|from|hasta|if|in|into|is|it|la|las|los|o|of|on|onto|or|over|",
            "para|per|plus|por|roughly|sin|some|than|the|then|through|to|un|una|unas|unos|until|when|while|with|y|your|"
        ], "openEnds")
        expectFrozen(RecipeWrappedLines.keptHalves.sorted(), [
            "air|all|bite|boil|bone|cold|corn|dairy|day|deep|dry|egg|eight|extra|fat|fine|finely|firm|five|five-spice|flat|four|free|freshly|full|gluten|good|half|",
            "hard|heavy|home|hot|long|low|medium|no|non|one|oven|pan|pea|pre|quick|ready|salt|sea|self|semi|short|six|skin|slow|soft|stir|stone|store|sugar|sun|ten|",
            "thick|thin|three|two|well|whole|"
        ], "keptHalves")
        expectFrozen(RecipeWrappedLines.bylines.sorted(), [
            "by|courtesy|de|from|makes|por|receta|recipe|serves|"
        ], "bylines")
        expectFrozenPatterns([RecipeWrappedLines.label, RecipeWrappedLines.pageHead, RecipeWrappedLines.pageFoot, RecipeWrappedLines.bareStep], [
            #"^\p{L}[\p{L} ]{1,24}:\s"#,
            #"^(?:\d{1,3}|(?:[3-9]\d|[1-9]\d\d)\s+\p{Lu}[\p{Lu}&' -]{3,40}|\p{Lu}[\p{Lu}&' -]{3,40}\s+[1-9]\d{1,2})$"#,
            #"^(?:\d{1,3}|\d{1,3}\s+[|•·-]?\s*\p{Lu}[\p{Lu}&' -]{3,40}|\p{Lu}[\p{Lu}&' -]{3,40}\s+[|•·-]?\s*\d{1,3}|(?i:page|p\.)\s*\d{1,3})$"#,
            #"^(\d{1,2})\s+(\p{Lu}\p{Ll}+,?\s.+)$"#
        ], "patterns")
    }

    /// What a recipe told in sentences is told by.
    @Test func frozenRecipeToldText() {
        expectFrozen(RecipeToldText.links.sorted(), [
            "about|also|anade|anades|and|another|are|around|bate|bates|buy|by|con|cueces|de|did|do|echa|echas|en|from|get|go|goes|got|grab|has|have|i|in|into|is|",
            "just|like|lleva|llevan|luego|maybe|mezcla|mezclas|my|necesitas|need|needs|of|on|only|or|over|plus|pon|pones|put|roughly|say|son|take|takes|the|then|",
            "through|to|unas|unos|usa|use|used|using|uso|want|was|with|y|you|"
        ], "links")
        expectFrozen(RecipeToldText.listing.sorted(), [
            "are|buy|dressing|get|go|goes|got|grab|have|is|lleva|llevan|marinade|necesitas|need|needs|sauce|take|takes|use|used|uses|using|uso|want|was|"
        ], "listing")
        expectFrozen(RecipeToldText.countsNoFood.sorted(), [
            "and|another|at|batch|batches|bit|bowl|bowls|by|day|days|de|degrees|direction|fan|gas|go|half|halves|horas|hour|hours|in|inch|inches|is|lados|last|",
            "layer|layers|min|mins|minute|minutes|minutos|more|of|ones|or|pan|pans|part|partes|parts|people|personas|piece|pieces|pot|quarter|quarters|side|sides|",
            "spoonful|stages|tandas|thing|things|time|times|tin|tins|to|veces|ways|weeks|whistle|whistles|with|"
        ], "countsNoFood")
        expectFrozen(RecipeToldText.noNames.sorted(), [
            "base|best|breakfast|dinner|dough|dressing|easy|filling|first|it|lunch|marinade|masa|me|now|one|pov|receta|recipe|rest|salsa|sauce|simple|that|there|",
            "thing|this|topping|us|way|you|"
        ], "noNames")
        expectFrozen(RecipeToldText.toldVerbs.sorted(), [
            "agrega|agregas|anade|anades|bate|bates|blitz|boil|brew|brown|bung|calienta|calientas|chop|chuck|corta|cortas|crack|cubre|cuece|cueces|deja|dejas|dice|",
            "dissolve|dora|doras|dump|echa|echas|echo|freeze|frie|fries|fry|hervir|hierve|hierves|hornea|horneas|incorpora|knead|lava|lob|mash|mete|metes|mezcla|",
            "mezclas|mince|muddle|peel|pela|pelas|pica|picas|poach|pon|pones|remueve|rinse|rub|salpimenta|scatter|scramble|sift|sirve|slice|soak|sofrie|sofries|",
            "soften|spoon|spread|steep|stick|strain|sweat|tip|tritura|trituras|vierte|warm|whizz|wilt|"
        ], "toldVerbs")
        expectFrozen(RecipeToldText.peels.sorted(), [
            "peel|rind|skin|skins|zest|"
        ], "peels")
        expectFrozen(RecipeToldText.pressed.sorted(), [
            "juice|zest|"
        ], "pressed")
        expectFrozen(RecipeToldText.timesAndSides.sorted(), [
            "day|days|dedos|degrees|dias|fan|grados|hora|horas|hour|hours|inches|lados|min|mins|minute|minutes|minuto|minutos|people|personas|sides|times|veces|",
            "whistles|"
        ], "timesAndSides")
        expectFrozen(RecipeToldText.tellers.sorted(), [
            "he|i|i've|she|we|we've|you|you'll|"
        ], "tellers")
        expectFrozen(RecipeToldText.fillers.sorted(), [
            "a|all|also|an|as|base|basically|bit|bueno|chopped|diced|dough|dressing|eh|el|filling|finely|first|for|hey|hi|i|ingredients|it|it's|its|la|ll|marinade|",
            "masa|my|ok|okay|only|para|pues|right|rub|salsa|sauce|sliced|so|some|that|the|then|this|topping|um|we|well|will|you|you'll|your|"
        ], "fillers")
        expectFrozen(RecipeToldText.shortForms.sorted(), [
            "approx|ca|cda|cdta|dr|e.g|hr|hrs|i.e|lb|lbs|min|mins|mr|mrs|no|oz|pkg|st|tbsp|temp|tsp|vs|"
        ], "shortForms")
        expectFrozenPatterns([RecipeToldText.vessels, RecipeToldText.listLabel, RecipeToldText.greeting], [
            #"(?:big |large |small |good |generous |little |whole |nice |heaped |level |scant |fat )?(?:(?:can|tin|jar|bottle|head|bag|packet|pack|package|block|mug|carton|box|tub|bote|vaso|lata)(?=\s+(?:of|de)\b)|bunch|stick|knob|splash|pinch|handful|glug|drizzle|dash|clove|cup|tablespoon|teaspoon|tbsp|tsp|pound|lb|pint|litre|liter|quart|kilo|slice|sprig|squeeze|dollop|thumb|stalk|rasher|pizca|chorrito|chorro|punado|manojo|taza|cucharada|cucharadita|diente)"#,
            #"\p{L}{3,}\)?\s*(?::|=|\s[–—-]|\p{Extended_Pictographic}\x{FE0F}?)\s*(?:about\s+)?[\d½¼¾⅓⅔]"#,
            #"^(?:hey|hi|hiya|hello|dear|morning|hola|querid[oa]s?)\b[^.:]{0,24}[,!]*$"#
        ], "patterns")
        expectFrozenPatterns(RecipeToldText.toldAmounts.map(\.pattern), [
            #"\b(?:three|3)[\s-]quarters\s+(?:of\s+an?\s+)?(?=\p{L})"#,
            #"\b(?:an?|one)\s+(teaspoon|tablespoon|cup|pound|kilo|pint|litre|liter)\s+and\s+a\s+(?:half|quarter)\b"#,
            #"\b(?:an?|one)\s+quarter\s+(?:of\s+an?\s+)?(?=(?:cup|pound|teaspoon|tsp|onion|pint|kilo|lemon|cabbage)\b)"#,
            #"\b(?:un\s+)?cuarto\s+de\s+(?!hora)"#,
            #"\bkilo\s+y\s+medio\b"#,
            #"\b(?:an?|one|un|una)\s+(\d+(?:\.\d+)?)[\s-]?(lb|pounds?|kg|kilo|g|ml|oz|ounces?)\s+(?:(?:pot|tub|carton|bottle)\s+of\s+)?(?!\w*\s?(?:tin|can|jar|packet|bag|block|pan|pot|dish|tray)s?\b|of\b)"#,
            #"\b(?:an?|one|1)\s+(\d+(?:\.\d+)?)[\s-]?(g|ml|oz|ounces?)\s+(tin|can|jar|packet|bag|block)\b"#,
            #"\b(?:two|2)\s+(\d+(?:\.\d+)?)[\s-]?(g|ml|oz|ounces?)\s+(tins|cans|jars|packets|bags|blocks)\b"#,
            #"\b(?:a\s+)?couple\s+(?:of\s+)?(?!min|hour|day|of\s+(?:min|hour|day|time))"#,
            #"\b(?:a\s+)?half\s+(?:a\s+|an\s+)?dozen\b"#,
            #"\ba\s+dozen\b"#,
            #"\b(?:a|one)\s+(cup|pound|teaspoon|tablespoon|tsp|tbsp|litre|liter|pint|lb)\s+and\s+a\s+half\b"#,
            #"\b(\d+)\s+and\s+a\s+half\b"#,
            #"\b(?:a\s+)?half\s+(?:a\s+|an\s+|of\s+an?\s+)(?=\p{L})(?!hour|inch|minute)"#,
            #"\bhalf\s+(?=(?:tsp|tbsp|cup|teaspoon|tablespoon|pint|pound|lb|litre)\b)"#,
            #"\bmedi[oa]\s+(?=\p{L})(?!hora|minuto)"#,
            #"\bun\s+par\s+de\s+(?!min|hora)"#
        ], "toldAmounts")
        expectFrozenPatterns(RecipeToldText.toldAmounts.map(\.template), ["3/4 ", "1 1/2 $1", "1/4 ", "1/4 ", "1 1/2 kg", "$1 $2 ", "1 ($1 $2) $3", "2 ($1 $2) $3", "2 ", "6", "12", "1 1/2 $1", "$1 1/2", "1/2 ", "1/2 ", "1/2 ", "2 "], "templates")
        expectFrozenPatterns(RecipeToldText.sayings, [
            #"^(?:.{0,40}?\b)?(?:how\s+(?:i|you|to|we|my\s+\p{L}+)\s+(?:always\s+)?(?:make|makes|do|does|cook|cooks)|here['’]?s|this\s+is|recipe\s+(?:for|is)|making|receta\s+de(?:l)?|te\s+(?:paso|cuento|dejo)\s+(?:la\s+receta\s+de(?:l)?)?|as[ií]\s+hago)\s+(?:(?:the|my|our|that|this|a|an|some|it|la|el|las|los|mi|mis|unas|unos)\s+)*(?:recipe\s+for\s+(?:the\s+|my\s+)?)?(\p{L}[\p{L}'’& -]{2,44}?)(?=\s*(?:[,.:;!(–—-]\s|$|\s(?:recipe|i|you|we|that|which|from|so|for|like|que|para)\b))"#,
            #"^(?:(?:hey|hi|ok|okay|so|right|well|alright|hola|bueno|vale|oye|pues)[\s,!.]+)*(?:for|para)\s+(?:(?:the|my|that|a|la|el|las|los|mi)\s+)?(\p{L}[\p{L}'’& -]{2,34}?)(?=\s*,|\s+(?:you|i|we|just|it|necesitas|pones|echas|cortas|coges)\b)"#,
            #"^(?:(?:hey|hi|ok|okay|so|right|well|alright)[\s,!.]+)*(?:the|that|my)\s+(\p{L}[\p{L}'’& -]{2,34}?)\s+(?:(?:recipe\s+)?(?:i|you|we)\s|recipe\b)"#,
            #"^(?:(?:right|ok|okay|so|well|hey|hi|alright|now|bueno|pues|vale)[\s,!.]+)+(?:(?:the|my|some|our|el|la|los|las)\s+)?(\p{L}[\p{L}'’& -]{2,34}?)[.!]*$"#,
            #"^(?:(?:the|my|our)\s+)?(\p{L}[\p{L}'’& -]{3,34}?),?\s+(?:because|since|the\s+lazy|the\s+way|is\s+the|is\s+my|for\s+anyone)\b"#
        ], "sayings")
        expectFrozenPatterns([RecipeToldText.methodObjects], ["it|them|all|everything|together|well|until|till|til|for|w|with"], "methodObjects")
        expectFrozen(RecipeToldText.numbers.map { "\($0.key)=\($0.value)" }.sorted(), ["cinco=5|cuatro=4|diez=10|doce=12|dos=2|eight=8|five=5|four=4|nine=9|ocho=8|one=1|seis=6|seven=7|six=6|ten=10|three=3|tres=3|twelve=12|two=2|"], "numbers")
    }
    // MARK: end of the redesigned readers

    /// What a page prints around its recipe: the shop's aisles, its buttons and its end.
    @Test func frozenRecipePageEnds() {
        expectFrozen(RecipePageEnds.aisles.sorted(), [
            "baking & spices|beer, wine & liquor|beer, wine & spirits|bread & baked goods|bread & bakery|canned & jarred|canned goods|chilled|condiments|",
            "condiments & sauces|cupboard|dairy & eggs|deli|despensa|dry goods|eggs & dairy|fresh produce|frozen foods|fruit & veg|fruit & vegetables|",
            "fruits & vegetables|frutas & verduras|fruteria|grains & pasta|herbs & spices|lacteos|meat & fish|meat & poultry|meat & seafood|nuts & seeds|",
            "oils & vinegars|pantry|pantry staples|pasta & grains|produce|refrigerated|spices & seasonings|store cupboard|tins & jars|"
        ], "aisles")
        expectFrozen(RecipePageEnds.sharedAisles.sorted(), [
            "bakery|baking|beverages|bread|carne|carniceria|dairy|desserts|drinks|fish|frozen|grains|liquids|meat|other|pescaderia|seafood|snacks|",
            "spices|"
        ], "sharedAisles")
        expectFrozenPatterns(RecipePageEnds.ends, [
            #"^(?:goes|go|pairs?)\s+(?:well|great|nicely|perfectly)\s+with$"#,
            #"^looking\s+for\s+(?:something\s+else|more)\b.{0,40}$"#,
            #"^(?:(?:get|try|see)\s+)?(?:more|similar|related|popular|latest|recent|other|trending|you\W+ll\s+love)\s+(?:[\p{L}&'-]+\s+){0,3}(?:recipes?|meals?|dinners?|ideas|favou?rites|posts?|articles?|reads|stories)(?:\s+(?:from|to|for|you)\b.{0,40})?$"#,
            #"^(?:you|readers|people)\s+(?:may|might|will|also|\W?ll)\s+(?:also\s+)?(?:like|love|enjoy|liked|loved|made)\b.{0,20}$"#,
            #"^(?:about\s+(?:the\s+author|the\s+cook|me|us)|meet\s+the\s+(?:author|cook|chef)|written\s+by)$"#,
            #"^(?:questions?|q)\s*(?:&|and)\s*(?:repl(?:y|ies)|answers?|as?)$|^(?:faqs?|frequently\s+asked\s+questions)$"#,
            #"^what\s+did\s+you\s+think\W*$|^(?:have\s+you\s+tried|did\s+you\s+try)\s+(?:this|it)\b.{0,20}$"#,
            #"^(?:\d+\s+)?(?:comments?|responses?|replies|thoughts)(?:\s+(?:on|to)\b.{0,80}|\s*\(\s*\d+\s*\))?$|^(?:leave|post|add)\s+a\s+(?:reply|comment|review)$|^rate\s+(?:and|&)\s+(?:comment|review)$|^join\s+the\s+conversation$"#,
            #"^(?:tambien\s+te\s+puede\s+(?:gustar|interesar)|te\s+puede\s+interesar|(?:mas|otras)\s+recetas\b.{0,30}|recetas\s+(?:relacionadas|similares)|comentarios|sobre\s+(?:mi|la\s+autora|el\s+autor)|deja\s+(?:un|tu)\s+comentario)$"#
        ], "ends")
        expectFrozenPatterns(RecipePageEnds.asides, [
            #"^make\W+ahead\s*(?:\+|&|and|/|,)\s*(?:freez|stor)\w*$|^(?:freezing|storing|storage|leftovers)(?:\s*(?:\+|&|and|/)\s*(?:freezing|storing|storage|leftovers|reheating))?$"#,
            #"^(?:easy\s+)?swaps?\s*(?:\+|&|and|/)\s*sub(?:s|stitution|stitutions)?$"#,
            #"^you\W?(?:ll|\s+will)\s+also\s+need$"#,
            #"^(?:\p{L}+\W+){1,2}tips$"#
        ], "asides")
        expectFrozenPatterns(RecipePageEnds.buttons, [
            #"^\W*(?:(?:twitter|facebook|pinterest|whatsapp|instagram|reddit|tumblr|linkedin|youtube|threads|telegram|flipboard|yummly|tiktok|email|print|pocket|more|x)\b\W*){2,}$"#,
            #"^\W*like\s+loading\W*$"#,
            #"^\W*(?:previous|next|older|newer)\s+(?:post|recipe|article|entry)s?\b.{0,80}$"#,
            #"^\W*i\s+made\s+(?:it|this)\W*$"#,
            #"^\W*(?:email|send)\s+(?:this\s+|it\s+)?(?:recipe\s+)?to\s+a\s+friend\W*$"#,
            #"^\W*buy\s+(?:the\s+)?ingredients(?:\s+online)?\W*$"#,
            #"^\W*(?:sign|log)\s+in\s+to\b.{0,60}$"#,
            #"^\W*(?:local\s+offers|change(?:\s+(?:store|location))?)\W*$"#,
            #"^\W*(?:please\s+)?leave\s+(?:a|your)\s+comment\b.{0,80}$"#,
            #"^\W*got\s+a\s+question\W.{0,60}$"#
        ], "buttons")
        expectFrozenPatterns(RecipePageEnds.said, [
            #"^\W*(?:©|\(c\)\s|copyright\b|all\s+rights\s+reserved).{0,80}$"#,
            #"^\W*(?:find\s+(?:it|this\s+recipe)\s+online|read\s+more|recipe\s+(?:url|link|source)|original\s+recipe|source)\s*:.{0,120}$"#,
            #"^\W*(?:\p{L}+\s+)?rating\s*:\s*\d.{0,20}$"#,
            #"^\W*(?:tambien\s+te\s+puede\s+(?:interesar|gustar)|(?:you\s+(?:may|might)\s+also\s+like|more\s+recipes|related))\s*:.{0,150}$"#
        ], "said")
        expectFrozenPatterns(RecipePageEnds.figures, [
            #"^\W*(?:about|approx\.?|around)\s+\d{1,3}\s+(?:cups?|pieces?|cookies|balls|bars|slices|jars?|total)\W*$"#,
            #"^\W*\d{1,3}\s?g?\s?[pcf](?:\s*\([^()]{0,60}\))?\W*$"#
        ], "figures")
    }

    /// How a method in shorthand is told from a list.
    @Test func frozenRecipeTerseMethod() {
        expectFrozenPatterns([RecipeTerseMethod.bareNumber, RecipeTerseMethod.time, RecipeTerseMethod.oven], [
            #"^(\d{1,2})\s+(?=\p{L})"#,
            #"\b\d{1,3}(?:\s*[-–]\s*\d{1,3})?\s*(?:more\s+)?(?:mins?|minutes?|hrs?|hours?|secs?|seconds?)\b"#,
            #"^\W*(?:[1-5]\d{2}\s*(?:°|º|degrees?|deg)?\s*[fc]?\s+oven\b|oven\s+(?:to\s+|at\s+|on\s+)?[1-5]\d{2}\b)"#
        ], "terse")
        expectFrozen(RecipeTerseMethod.goesOn.sorted(), [
            "in|into|microwave|over|then|til|till|until|"
        ], "goesOn")
    }

    /// What the foods of a last line are for, and the words no such line holds.
    @Test func frozenRecipeServedFoods() {
        expectFrozenPatterns([RecipeServedFoods.purpose], [
            #"\s*,?\s*(?:\(\s*)?\b(?:for\s+(?:the\s+)?(?:serving|garnish(?:ing)?|topping|decoration|decorating|table)|to\s+(?:serve|finish|garnish|top|decorate)|para\s+(?:servir|decorar|acompanar))(?:\s*\)|\s*\(optional\)|,?\s+optional)?\W*$"#
        ], "purpose")
        expectFrozen(RecipeServedFoods.excluded.sorted(), [
            "con|extra|from|if|it|mas|more|o|or|plus|than|the|then|until|with|your|"
        ], "excluded")
    }

    /// What was added to the readers of servings, counts, labels and names (2026-12-13).
    @Test func frozenRecipeReadingRoundTen() {
        expectFrozenPatterns([RecipeSectionHeadings.aboutMarks, PastedRecipeReader.servingsSaid, RecipeCardLines.countAlone, RecipeLineSeveral.stateWords, RecipeLineSeveral.juiceFirst, RecipeTextPreparation.servingsThenSize, RecipeLineReading.pouredDishes, RecipeDishSplitter.listed, RecipeCardLines.servedAs, RecipeCardLines.dateAlone, RecipeLineSeveral.onlyColours, RecipeLineSeveral.lastPurpose, RecipePostName.meal, RecipePostName.series, RecipeLineSeveral.dayLabel, RecipeCardLines.sizedVessel], [
            #"(?<=\d)\s?ish\b|^\s*~\s*(?=\d)|(?<=\s)~\s*(?=\d)"#,
            #"^\W*(?:(?:this(?:\s+(?:one|recipe|dish))?|it|recipe)\s+(?:serves|feeds)|(?:(?:it['’]?s|this\s+is|makes|there['’]?s)\s+)?enough\s+for|salen|da\s+para)\s+[^.!?]{1,40}[.!]*$|^\s*~\s*\d{1,2}\s+(?:servings?|portions?)\W*$"#,
            #"^\W*(?:ingredients?|ingredientes)\s*:\s*\d{1,2}\W*$"#,
            #"\b(?:on|off|in|out|free|only|less|optional|any|all|fresh|frozen|dry|ripe|raw|warm|cold|hot$|soft|large|small|medium|thin|thick|fine|whole|kind|type|brand)\b"#,
            #"^(?:the\s+)?(?:juice|zest)\s+(?:of\s+)?[\d½¼¾]"#,
            #"^~?\s?(\d{1,2}\s+servings)[.!,;]\s+([^.!]*\b(?:per|each)\b.*)$"#,
            #"\b(?:sauces?|dressings?|stock|broth|syrups?|jam|jelly|salsa|pesto|marinade|gravy|icing|frosting|glaze|seasoning|rub|mix|paste|butter|vinaigrette|marinara|ketchup|relish|chutney|caldo|salsas?)\b"#,
            #"^(?:(?:la|el|the)\s+)?(?:piel|ralladura|cascara|corteza|zumo|jugo|zest|juice|peel|rind)\s+(?:de|of)\b|\b(?:and|or|of|with|the|y|de|con)$|\b(?:to\s+taste|al\s+gusto)$|,\s+(?:\p{L}+ly\s+)?(?:peeled|chopped|sliced|diced|minced|grated|halved|cut|crushed|beaten|melted|softened|drained|picad[oa]s?|pelad[oa]s?|cortad[oa]s?)\b"#,
            #"(?<=\d)\s+as\s+an?\s+(?:side|starter|main|appeti[sz]er|snack)(?:\s+dish)?(?=\W+(?:prep|cook|total|ready)\b)"#,
            #"^\W*\d{1,2}\s+(?:de\s+)?(?:jan\p{L}*|feb\p{L}*|mar(?:ch|zo)?|apr\p{L}*|abr\p{L}*|may(?:o)?|jun\p{L}*|jul\p{L}*|aug\p{L}*|ago\p{L}*|sept?\p{L}*|oct\p{L}*|nov\p{L}*|dec\p{L}*|dic\p{L}*|ene\p{L}*)\.?,?\s+(?:de\s+)?(?:19|20)\d{2}\W*$"#,
            #"^\s*\d{1,2}\s+(?:red|green|yellow|orange|white|brown)(?:\W+(?:and\s+)?\d{1,2}\s+(?:red|green|yellow|orange|white|brown))+(?:\W+\p{L}+){0,2}\W*$"#,
            #"^\s*\p{L}[\p{L} '’-]{2,30}\s+(?:for\s+(?:dusting|sprinkling|greasing|garnish|decorating|brushing|rolling)|to\s+(?:dust|sprinkle|garnish|decorate))\W*$"#,
            #"^(?:(?:tonight['’]?s|today['’]?s|sunday|weeknight|friday\s+night|easy|quick)\s+)?(?:breakfast|brunch|lunch|dinner|supper|dessert|snack|cena|comida|desayuno)(?:\s+(?:tonight|today|idea|time|is|was|for\s+\p{L}+))?\s*:\s*(\p{L}.+)$"#,
            #"^.{0,60}\b(?:part|pt\.?|ep\.?|episode|day|vol\.?|no\.?)\s*\d{1,3}\s*:\s*(\p{L}.+)$"#,
            #"^(?:(?:mon|tues?|wed|thur?s?|fri|sat|sun)(?:day|nesday|rsday|urday)?|day\s*\d{1,2})(?:\s*(?:/|-|–|&|,|\+|and)\s*(?:(?:mon|tues?|wed|thur?s?|fri|sat|sun)(?:day|nesday|rsday|urday)?|\d{1,2}))*\s*:\s+(?=\S)"#,
            #"^\W*(?:\d{1,2}\s*x?\s+|an?\s+)?\d{1,2}(?:\.\d)?\s?-?(?:cm|in|inch(?:es)?|\"|”)[\s-]+(?:\p{L}+[\s-]+){0,4}(?:tins?|pans?|trays?|dish(?:es)?|moulds?|molds?|skillets?|rings?)\W*$"#
        ], "round ten")
        expectFrozen(RecipeLineKind.byEyeVerbs.sorted(), [
            "drizzle|sprinkle|squeeze|"
        ], "byEyeVerbs")
        expectFrozen(RecipeLineSeveral.moreWords.sorted(), [
            "additional|another|cut|divided|extra|melted|more|plus|some|toasted|torn|warmed|"
        ], "moreWords")
    }

    /// How much of a frying fat is eaten, the fat a food is fried in, and the mint that is no whole leaf (the owner's picks of 2026-12-13).
    @Test func frozenRecipeFriedFat() {
        #expect(RecipeFriedFat.share == 0.15 && RecipeFriedFat.fewestGrams == 200)
        expectFrozen(RecipeFriedFat.fats.sorted(), [
            "butter|dripping|ghee|lard|margarine|oil|shortening|tallow|"
        ], "fats")
        expectFrozenPatterns([RecipeFriedFat.left, RecipeFriedFat.frying], [
            #"\b(?:pour|drain|tip|strain|throw|discard)(?:ed|ing|s)?\s+(?:off\s+|out\s+|away\s+)?(?:most|nearly\s+all|almost\s+all|the\s+(?:rest|excess))\b|\b(?:most|nearly\s+all|almost\s+all)\s+(?:of\s+(?:it|this|the\s+oil)\s+)?(?:(?:is|gets?|will\s+be)\s+)?(?:poured|drained|discarded|thrown|left\s+behind|left\s+in\s+the\s+pan)\b|\b(?:won['’]?t|don['’]?t|do\s+not|will\s+not)\s+(?:eat|absorb)\s+(?:(?:it\s+)?all|most)\b|\bnot\s+all\s+(?:of\s+it\s+)?(?:(?:is|gets?|will\s+be)\s+)?(?:eaten|absorbed)\b"#,
            #"\b(?:for|to)\s+(?:(?:deep|shallow|pan)[\s-]*)?(?:fat[\s-]+)?fry(?:ing)?\b|\bdeep[\s-]?fry(?:ing)?\b"#
        ], "fried")
        expectFrozenPatterns([RecipeLineSeveral.friedIn], [
            #"^(\S.*?[\p{L})]),?\s+\(?((?:(?:gently|lightly|slowly|deep|pan|shallow)[\s-]+)?(?:fried|saut[eé]ed|browned|softened|carameli[sz]ed))\s+in\s+(?:(?:a\s+(?:little|bit\s+of)|some|plenty\s+of)\s+)?((?:[\d½¼¾⅓⅔][^,()]*?\s|an?\s+(?:knob|splash|drizzle|glug)\s+of\s+)?(?:(?:extra|virgin|olive|vegetable|sunflower|rapeseed|canola|coconut|sesame|peanut|neutral|avocado|salted|unsalted|hot|melted)\s+){0,3}(?:butter|oil|ghee|lard|margarine|dripping))\)?(?:,?\s+(?:until|till)\b.*)?\W*$"#
        ], "friedIn")
        expectFrozen(RecipeAgreedWeight.cutLeafWords.sorted(), [
            "chopped|dried|dry|finely|minced|shredded|sliced|torn|"
        ], "cutLeafWords")
    }

    /// What a post says around its recipe.
    @Test func frozenRecipeLineNoise() {
        expectFrozen(RecipeLineNoise.macroWords.sorted(), [
            "cal|calorias|calorie|calories|cals|carb|carbohidratos|carbohydrate|carbohydrates|carbs|fat|fats|fiber|fibre|grasa|grasas|kcal|kcals|kj|protein|",
            "proteina|proteinas|proteins|protien|"
        ], "macroWords")
        expectFrozen(RecipeLineNoise.macroCompanions.sorted(), [
            "a|about|and|approx|approximately|around|bagel|bar|batch|bowl|breakfast|c|cookie|dinner|dish|each|energy|entire|estimated|f|facts|for|g|half|high|if|",
            "in|info|information|is|just|kcal/serving|low|lunch|macro|macros|make|makes|meal|muffin|net|nutrition|nutritional|of|only|p|pancake|per|piece|plate|",
            "portion|portions|prep|recipe|roughly|sat|saturated|serve|serves|serving|servings|slice|sodium|split|sugar|sugars|the|thing|total|value|values|whole|",
            "with|wrap|x|you|"
        ], "macroCompanions")
        expectFrozen(RecipeLineNoise.nutritionHeadings, [
            "macros|macro|nutrition|nutritional|estimated calories|estimated macros|estimated nutrition|calories and macros|calories & macros|calories per|",
            "approx macros|approximate macros|valores nutricionales|informacion nutricional|"
        ], "nutritionHeadings")
        expectFrozen(RecipeLineNoise.nutritionScopes.sorted(), [
            "1 serving|each|entire dish|entire recipe|for half the recipe|for one|for the entire recipe|for the whole recipe|full recipe|half the recipe|per bowl|",
            "per person|per plate|per portion|per serve|per serving|the whole recipe|total|totals|whole dish|whole recipe|"
        ], "nutritionScopes")
        expectFrozen(RecipeLineNoise.requestOpeners, [
            "save this|save for later|save it for later|save and share|save & share|save the recipe|save the post|don't forget to save|dont forget to save|",
            "follow for|follow me|follow @|follow along|follow us|follow my|comment |link in bio|link in my bio|recipe link in|full recipe is|full recipe on|",
            "full recipe in|full recipe at|full written recipe|recipe on my|recipe is on|recipe in my|recipe at |printable recipe|tag a friend|tag a |tag an |",
            "calling all|tag someone|tag your|tag me|send this|send to a|share this|share with|share it with|like and|like & |like, |dm me|dm for|subscribe|",
            "turn on notifications|turn on post|check out my|don't forget to|dont forget to|use code|use my code|ad |#ad|anzeige|recipe credit|credit:|credits:|",
            "credit to|inspired by|recipe inspired by|recipe by|recipe from @|recipe adapted from|let me know|which recipe|which one would|would you try|",
            "would you eat|that's it|thats it|you're welcome|youre welcome|shop my|get my|grab my|my cookbook|my ebook|available now|pre-order|preorder|swipe |",
            "watch the video|watch the full|full video|see you|more recipes|for more recipes|for more easy|save & follow|thank you for|thanks for|guarda esta|",
            "guarda la receta|sigueme|sigue para|comenta |comparte|etiqueta a|dale like|link en|enlace en|seguimi|riposta|stay tuned|new video|new recipe|",
            "next video|what should i|"
        ], "requestOpeners")
        expectFrozen(RecipeLineNoise.signOffs.sorted(), [
            "best|best served with|best with|bon appetit|buen provecho|cheers|delicious|enjoy|enjoy enjoy|follow|full recipe|full recipe below|goes with|",
            "great with|guten appetit|happy cooking|here is the recipe|here's the recipe|heres the recipe|make it|pairs with|provecho|que aproveche|recipe|",
            "recipe below|recipe down below|save|save it|share|so good|that's it|thats it|the recipe|with|xo|xx|you're welcome|yum|"
        ], "signOffs")
        expectFrozen(RecipeLineNoise.foodOfMacros.sorted(), [
            "isolate|powder|scoop|scoops|shake|"
        ], "foodOfMacros")
        expectFrozen(RecipeLineNoise.nutritionFollowers.sorted(), [
            "a|about|and|approx|approximate|approximately|are|based|breakdown|calculated|data|each|entire|estimate|estimated|estimates|exclude|excludes|excluding|",
            "fact|facts|for|in|include|includes|including|info|information|is|label|of|one|per|por|porcion|serving|servings|the|total|totals|using|value|values|",
            "whole|with|without|"
        ], "nutritionFollowers")
        expectFrozen(RecipeTextPreparation.languageNames.map { "\($0.key)=\($0.value)" }.sorted(), [
            "castellano=false|deutsch=false|en espanol=false|eng=true|english recipe=true|english version=true|english=true|espanol=false|francais=false|",
            "in english=true|ingles=true|italiano=false|portugues=false|spanish=false|version en espanol=false|"
        ], "languageNames")
        expectFrozen(RecipeTextPreparation.englishSpoons.sorted(), [
            "clove|cloves|cup|cups|lb|lbs|oz|pinch|slice|slices|tablespoon|tablespoons|tbsp|tbsps|teaspoon|teaspoons|tsp|tsps|"
        ], "englishSpoons")
        expectFrozenPatterns([RecipeLineNoise.gluedMacro, RecipeLineNoise.namedGluedMacro, RecipeLineNoise.countedFood, RecipeLineNoise.macroFigure, RecipeLineNoise.timePattern, RecipeLineNoise.heatPattern, RecipeLineNoise.askedOfReaders, RecipeLineNoise.shopTalk, RecipeLineNoise.commentWord, RecipeLineNoise.trailingRequest, RecipeLineNoise.firstPerson, RecipeLineNoise.talkOpener], [
            #"^\d[\d.,]*(?:g|mg|kcal|kcals|cals?|kj|%)?(?:p|c|f|protein|carbs?|fats?|fib(?:re|er))?$"#,
            #"^\d[\d.,]*(?:(?:g|mg)?(?:p|c|f|protein|carbs?|fats?)|kcals?|cals?|kj)$"#,
            #"^\W*\d+\s+(?:[\p{L}-]+\s+){0,2}(?:wraps?|bagels?|bars?|muffins?|cookies?|pancakes?|tortillas?|slices?|scoops?)\s*\("#,
            #"(?:(?<!\d)\d[\d.,]*+\s*(?:g|mg)?\s*(?:of\s+)?(?:net\s+)?(?:prot(?:ei|ie)n|carb(?:ohydrate)?s?|fats?|fib(?:er|re)|sugars?|k?cals?|calories?|kj|p|c|f)\b|\b(?:prot(?:ei|ie)n|carb(?:ohydrate)?s?|fats?|fib(?:er|re)|k?cals?|calories?|p|c|f)\s*[:=–-]?\s*\d[\d.,]*\s*(?:g|mg)?\b)"#,
            #"^\W*+(?:(?:prep|cook|cooking|total|rest|resting|ready|baking|active|chill|marinat\w+|inactive)\s*+)?(?:time\s*+)?(?:(?:[:\-–]|in|is)\s*+)?(?:about\s+|under\s+)?\d[\d./½¼¾\s]*(?:(?:-|–|to)\s*\d+\s*)?-?(?:mins?|minutes?|minutos?|hours?|horas?|hrs?|hr|h|secs?|seconds?|days?)\b(?:\s*$|\s*[^\p{L}\s]|\s+(?:total|prep|cook\w*|time|max|each|per|plus|to|until|or|and|at|on|in|for|of|overnight|chill\w*|rest\w*|ris\w+|cur\w+|marinat\w+|side|only|ready|active|inactive|bak\w+|left)\b)"#,
            #"^\W*(?:oven\s+|bake\s+(?:at\s+)?|air\s?fry(?:er)?\s+(?:at\s+)?)?(?:\d{2,3}\s*(?:°\s*[cf]?|degrees|º\s*[cf]?)|[1-9]\d{2}\s*[cf])(?![\p{L}\d])|^\W*+(?:oven|bake|preheat|air\s?fry(?:er)?|roast)\s+(?:to\s+|at\s+)?\d{2,3}\s*[cf](?![\p{L}\d])"#,
            #"^(?:so\s+)?(?:which|what|who|would|will|have|are|did|do|how)\b.*?\b(?:you|your|you're|y'all)\b"#,
            #"\b(?:grab|buy|find|get|available|pick\s+up|sold|now)\b.*?\b(?:at|in|from)\s+(?:your|the|any|all)\s+(?:local\s+|nearest\s+)?(?:stores?|shops?|supermarkets?|grocery\s+stores?|grocers?)\b"#,
            #"^comment\s+(?:the word\s+)?["“”'‘’]?[A-Z]{3,}|^comment\s+(?:below|for|if|your|with|and)\b|^comment\s+["“]"#,
            #"(?<=[.!?)\p{Extended_Pictographic}\x{FE0F}])\s+(?=(?:save this(?=\s+(?:one|post|recipe|reel|video|for|so|now|if|and|to|before|immediately|asap)\b|\W*$|\s*[.!])|save for later|follow (?:me|for|@|along|us)|comment ["“A-Z]{4,}|link in (?:my )?bio|tag (?:a friend|someone)|share this|dm me|let me know|(?:which|what|who|would|have|are|did|do)\b[^.!?]*\b(?:you|your|you're)\b[^.!?]*\?|full recipe (?:is )?(?:on|in|at)|would you (?:try|eat)|don['’]?t forget to (?:save|follow|check|like)|thanks for watching)\b).*$"#,
            #"(?<![\p{L}'’])(?:I|I['’](?:m|ve|ll|d))(?![\p{L}'’])"#,
            #"^(?:anyway|anyways|sorry|btw|by the way|p\.?s\.?|hope you|happy \p{L}+ing|cheers|and that['’]?s it|that['’]?s all|enjoy|bon app)\b"#
        ], "N patterns")
        expectFrozenPatterns([RecipeLineNoise.wishes, RecipeLineNoise.recipeTalk, RecipeLineNoise.ovenLine, RecipeLineNoise.panSize], [
            #"^(?:(?:and\s+)?happy\s+\p{L}+ing|(?:and\s+)?enjoy(?!\s+(?:with|over|on|in|warm|hot|cold|chilled|immediately|fresh|straight|right|as|while|for|at|within|or)\b)|bon\s+app[eé]tit|buen\s+provecho|provecho|que\s+aproveche|cheers|xoxo|happy\s+(?:holidays|thanksgiving|easter|christmas|weekend)|merry\s+christmas|love\s+you|lots\s+of\s+love|you['’]re\s+welcome|happy\s+eating)\b"#,
            #"^(?:the\s+|full\s+)?recipe\s*(?:\(.*\)|[-–—:]?\s*(?:is\s+)?(?:below|down\s+below)\b.*)$"#,
            #"^\W*[2-5]\d{2}\s*(?:\*|°|º|degrees?|deg)?\s*(?:f|c)?\s*,?\s*(?:for\s+)?\d{1,3}(?:\s*(?:-|–|to)\s*\d{1,3})?\s*(?:mins?|minutes?|hrs?|hours?|h)\b|^\W*[1-5]\d{2}\s*(?:°|º|degrees?|deg\.?)\s*[fc]?\s+(?:til|till|until|to|for|abt|about|\d{1,3})\b"#,
            #"^\W*\d{1,2}\s?[x×]\s?\d{1,2}(?:\s*(?:inch(?:es)?|in|cm|"|”))?(?:\s+(?:baking\s+)?(?:pan|dish|tin))?\W*$"#
        ], "N morePatterns")
        expectFrozenPatterns([RecipeLineNoise.saveThis], [
            #"^save\s+this(?:\s+(?:one|post|recipe|reel|video|for|so|now|if|and|to|before|immediately|asap)\b|\W*$)"#
        ], "N saveThis")
        expectFrozenPatterns([RecipeLineNoise.creditOpeners], [
            #"^\W*(?:recipe\s+)?(?:credits?\s*(?:to\b|:)|inspired\s+by|adapted\s+from|recipe\s+(?:by|from))"#
        ], "N round8")
        expectFrozenPatterns([RecipeTextPreparation.inlineHeading, RecipeTextPreparation.servingsThenTalk, RecipeTextPreparation.leadingTags, RecipeTextPreparation.oneFigure, RecipeTextPreparation.keeping, RecipeTextPreparation.wrapOpener, RecipeTextPreparation.keepingVerb, RecipeTextPreparation.nutritionRow, RecipeTextPreparation.inlineBullet, RecipeTextPreparation.inlineNumber, RecipeTextPreparation.nutritionFigure, RecipeTextPreparation.dishLabel, RecipeTextSplit.finishing, String(RecipeLineText.noteMark)], [
            #"(?<=\S)\s+(?=(?:ingredients?|ingredientes|ingredienti|zutaten)\s*(?:\([^()]{0,30}\)\s*)?:\s*\S*\d)"#,
            #"^((?:makes|serves|feeds|yields)\s+(?:about\s+)?\d{1,2}(?:\s*[-–]\s*\d{1,2})?(?:\s+\p{L}+){0,3})\s*(?:[\p{Extended_Pictographic}\x{FE0F}]+|[.!])\s+(\p{Lu}.*)$"#,
            #"^(?:#[\p{L}\p{N}_]+\s+)+(?=\p{L})"#,
            #"^\W*+(?:\d[\d.,/]*\s?(?:g|grams?|oz|servings?)\s(?:of\s)?(?:protein|fat|fib(?:re|er)|carbs?)(?:\s\(\d[\d.]*\s?g\))?|(?:protein|fat|fib(?:re|er))\s?[-–—:]?\s?\d[\d.,]*\s?g)\W*$"#,
            #"^(?:it\s+)?(?:freezes|keeps|stores|lasts|reheats)\s+(?:well|great|beautifully|perfectly|fine|for|up|in|about|\d)|^(?:it|they|these|leftovers?)\s+(?:will\s+)?(?:freeze|keep|store|last|reheat)s?\s+(?:well|great|fine|for|up|in|about|\d)"#,
            #"^(?:\d+\s+times\b|(?:and|then|or)\s+\p{Ll})"#,
            #"^(?:store|keep|freeze|refrigerate|reheat|thaw|defrost|substitute|swap|use|serve\s+with|leftovers?|make\s+ahead|conserva|guarda|congela|recalienta|sustituye)\b"#,
            #"^\W*(?:vitamins?\b|calcium|iron|potassium|sodium|cholesterol|sugars?|fib(?:re|er)|saturated|trans|serving\s+size|amount\s+per|%?\s*daily|unsaturated|polyunsaturated|monounsaturated|net\s+carbs?)\b.{0,40}$"#,
            #"\s*[•·▪‣◦●▢□☑✅✔➡👉🔸🔹▫◾◽✳➤►▶→➜★☆✦❖◆🟢🔴🟠🟡🟣⚪⚫🔘☐✓][\x{FE0F}\x{1F3FB}-\x{1F3FF}]*\s+(?=\S)"#,
            #"(?:^|(?<=\s))(?<!\b(?i:gas|mark)\s)(?:(?i:step|paso)\s+)?(\d{1,2})(?:\s?[.):]|-(?=\s))\s*(?=[\p{L}¿¡\d¼½¾⅓⅔⅛])"#,
            #"\b(?:calories|kcal|kj|energy)\b|^\W*(?:of\s+which\s+)?(?:\d[\d.,]*\s*(?:g|mg|mcg|µg|%|iu)?\s*)(?:saturates|saturated|salt|sugars?|fats?|fib(?:re|er)|protein|carbs?|carbohydrates?|sodium|cholesterol|potassium|iron|calcium|ww\s+points?|points?|vitamin\s+\p{L})\b.{0,20}$|^\W*(?:of\s+which\s+)?(?:saturates|saturated(?:\s+fat)?|salt|sugars?|fats?|fib(?:re|er)|protein|carbs?|carbohydrates?|sodium|cholesterol)\s*:?\s*<?\d[\d.,]*\s*(?:g|mg)\W*$|\bww\s+points\b"#,
            #"^(?:(?:recipe|meal|dish|dinner|lunch|breakfast|snack|receta)\s*\d{0,2}|day\s*\d{1,2}|monday|tuesday|wednesday|thursday|friday|saturday|sunday|lunes|martes|miercoles|jueves|viernes|sabado|domingo)\s*[:.–-]\s*(?=\p{Lu})"#,
            #"^\W*(?:to\s+(?:finish|assemble|serve|bake|cook|put\s+(?:it\s+)?together|build|plate)|assembly|assemble(?:\s+and\s+bake)?|putting\s+it\s+(?:all\s+)?together|finish|finishing|bake|para\s+(?:montar|terminar|servir)|montaje)\W*$"#,
            #"⁣"#
        ], "L patterns")
        expectFrozenPatterns([RecipeTextPreparation.servingsSentence, RecipeTextPreparation.servingHeading, RecipeTextPreparation.servingsSeparator, RecipeTextPreparation.madeMeasure, RecipeLineSeveral.servedLabel], [
            #"(?<=[.!?])\s+((?:yields?|serves|servings?|feeds)\s*:?\s*(?:about\s+)?\d{1,2}(?:\s*[-–]\s*\d{1,2})?(?:\s+(?:servings|people|portions))?)\s*(?:[.!]\s*|$)"#,
            #"^(?:to\s+(?:serve|garnish|finish|decorate|top)|(?:serve|top|topped|served)\s+(?:it\s+)?with|for\s+(?:serving|garnish|the\s+topping)|garnish(?:es)?|(?:optional\s+)?toppings|guarnicion|para\s+(?:servir|decorar|acompanar))(?:\s+\(?(?:optional|opcional)\)?)?$"#,
            #"\s+[·|•]\s+"#,
            #"\d\s*(?:cups?|quarts?|pints?|oz|ounces?|lbs?|pounds?|g|kg|ml|l|lit(?:er|re)s?|tbsp|tablespoons?)\b"#,
            #"^to\s+(?:serve|assemble|garnish|finish|top|decorate|fill|coat|glaze|frost|ice)$"#
        ], "L morePatterns")
        expectFrozenPatterns([RecipeTextPreparation.recipeHeading, RecipeTextPreparation.credits, RecipeTextPreparation.creditWords], [
            #"^\W*(?:the\s+|la\s+)?(?:recipe|receta)\s*:\W*$"#,
            #"^\W*(?:my\s+)?(?:(?:resources?|credits?|sources?|references?|inspirations?|shout\s?-?outs?|links?|further\s+reading|products?)(?:\s+(?:i\s+)?used)?(?:\s+(?:&|and)\s+\p{L}+)?|(?:recipe\s+)?(?:inspired\s+by|adapted\s+from|based\s+on)|(?:huge\s+|big\s+|special\s+)?thanks\s+to|fuentes|creditos|recursos|inspirad[oa]\s+en|gracias\s+a)\s*:\W*$"#,
            #"\b(?:creators?|professionals?|accounts?|channels?|blogs?|bloggers?|cookbooks?|videos?|content|articles?|sources?|resources?|inspired|inspiration|creadores|cuentas|canales)\b"#
        ], "L leads")
        expectFrozenPatterns([RecipeTextPreparation.countAlone], [
            #"^[x×]?\s*(?:\d{1,2}(?:\s+\d/\d)?|\d/\d|[½¼¾⅓⅔⅛])\s*$"#
        ], "L countAlone")
    }

    /// The headings a recipe's lines stand under.
    @Test func frozenRecipeSectionHeadings() {
        expectFrozen(RecipeSectionHeadings.ingredientPhrases, [
            "here's what you'll need|heres what youll need|here's what you need|heres what you need|here is what you need|what you'll need|what youll need|",
            "what you will need|what you need|everything you need|all you need is|all you need|you will need|you'll need|youll need|you need|shopping list|",
            "grocery list|ingredients list|ingredient list|the ingredients|what goes in|what u need|what you will need|recipe ingredients|ingredients needed|",
            "ingredients below|ingredient|lista de ingredientes|necesitas|lo que necesitas|"
        ], "ingredientPhrases")
        expectFrozen(RecipeSectionHeadings.stepPhrases, [
            "here's how to make it|heres how to make it|here's how i make it|here's how you make it|here's how to|here's how|heres how|how to make it|",
            "how to make this|how to make|how to cook it|how to cook|how to prepare it|how to prepare|how to prep|how i make it|how to do it|how to assemble|",
            "how to|how it's made|what to do|what you do|what you'll do|what youll do|what you will do|do this|here's what to do|heres what to do|the how|how|get cooking|how it comes together|steps roughly|",
            "order of play|game plan|the game plan|prep order|cook order|cooking order|the plan|plan of attack|the order|to make it|to make|let's cook|lets cook|",
            "let's make it|the method|the steps|the process|the directions|the instructions|instruction|direction|instructions below|directions below|method below|",
            "cooking instructions|cooking directions|cooking method|recipe steps|recipe instructions|recipe method|method of preparation|step by step|process|",
            "procedure|prep|cooking|como hacerlo paso a paso|como hacerlo|como hacerla|como hacerlos|como hacerlas|como hacer|procedimiento|como se hace|como prepararlo|",
            "modo de preparacion|paso a paso|"
        ], "stepPhrases")
        expectFrozen(RecipeSectionHeadings.notePhrases.sorted(), [
            "chef notes|chef tip|chef tips|chef's notes|chef's tip|chef's tips|comentarios|comments|consejo|consejos|conservacion|cook's notes|cook's tips|",
            "do ahead|dunk with|faq|faqs|flavor ideas|flavor variations|flavour ideas|flavour variations|footnotes|frequently asked questions|good to know|",
            "how-to videos|keeps|leave a private comment|leftovers|make ahead|make it ahead|more recipes|my private notes|nota|notas|note|notes|opiniones|options|",
            "private notes|pro tip|pro tips|ratings|ratings & reviews|ratings and reviews|recipe notes|recipe ratings|related recipes|reviews|serving suggestion|",
            "serving suggestions|shopping tip|storage|substitution|substitutions|sugerencia|sugerencias|swap|swap it|swaps|tip|tips|tips & tricks|tips and tricks|",
            "to store|top tip|top tips|topping ideas|troubleshooting|truco|trucos|user ratings|user reviews|variation|variations|video|will it keep|",
            "you may also like|you might also like|your rating|"
        ], "notePhrases")
        expectFrozen(RecipeSectionHeadings.leftOutPhrases.sorted(), [
            "equipment|equipment needed|special equipment|tools|utensilios|utensils|you may also need|"
        ], "leftOutPhrases")
        expectFrozen(RecipeSectionHeadings.plainNotes.sorted(), [
            "chef tip|chef's tip|consejo|consejos|cook's tip|nota|notas|note|notes|pro tip|pro tips|tip|tips|top tip|top tips|trucos|"
        ], "plainNotes")
        expectFrozen(RecipeSectionHeadings.spelledHeadings.map { "\($0.word)=\($0.kind)" }, [
            "ingredients=ingredients|instructions=steps|directions=steps|preparation=steps|"
        ], "spelledHeadings")
        expectFrozenPatterns(RecipeSectionHeadings.servingPatterns, [
            #"^(?:this(?:\s+(?:one|recipe|dish))?|it|recipe)\s+(?:serves|feeds)\s+(?:about|around|up\s+to|roughly)?\s*(\d{1,2}|eleven|twelve|eight|seven|three|five|four|nine|one|six|ten|two)\b"#,
            #"^(?:(?:it['’]?s|this\s+is|makes|there['’]?s)\s+)?enough\s+for\s+(?:about|around|roughly)?\s*(\d{1,2}|eleven|twelve|eight|seven|three|five|four|nine|one|six|ten|two)\b(?!\s+(?:days?|weeks?|batch(?:es)?|jars?|\p{L}+\s+(?:pizzas|trays|loaves|batches)))"#,
            #"^(?:salen|da\s+para)\s+(?:unas?|unos|aprox\.?|como)?\s*(\d{1,2})\b"#,
            #"^(?:serves|servings?|feeds|makes(?:\s+enough\s+for)?|yields?|raciones|porciones|rinde(?:\s+para)?)\b\s*:?\s*(?:about|around|enough\s+for|roughly|approximately|up\s+to|para|unas|unos)?\s*(?:serves\s+)?(\d{1,2}|eleven|twelve|eight|seven|three|five|four|nine|one|six|ten|two)\b"#,
            #"^(?:for|per|para|pour|fur|für)\s+(\d{1,2})(?:\s+(?:people|persons?|servings?|portions?|personas|persone|personnes|personen|portionen))?\W*$"#,
            #"^(\d{1,2})(?:\s*(?:-|–|to)\s*\d{1,2})?\s+(?:servings?|portions?|people|ppl|pax|serves|diners|guests|dine-in\s+customers|raciones|porciones|personas|comensales)\b"#,
            #"\bper\s+serv(?:e|ing)\s*[-–—:]\s*(\d{1,2})\s+total\b"#,
            #"[(,|🍽]\s*(?:serves|feeds|makes|yields|servings?:?)\s+(\d{1,2})\b"#,
            #"\(\s*(\d{1,2})(?:\s*(?:-|–|to)\s*\d{1,2})?\s+(?:servings?|portions?|people)\s*\)"#,
            #"\b(?:dish|recipe|batch)\s+(?:serves|feeds|makes)\s+(\d{1,2})\b"#,
            #"^original\s+recipe\s*\(\s*1x\s*\)\s*(?:yields|makes|serves)\s+(\d{1,2})\b"#,
            #"^comensales\s*:?\s*(\d{1,2})\b"#
        ], "H servingPatterns")
        expectFrozenPatterns([RecipeSectionHeadings.titleServings, RecipeSectionHeadings.titleBracketServings, RecipeSectionHeadings.titleFor, RecipeSectionHeadings.dividedPattern], [
            #"(?:\s+\(?(?:serves|feeds)\s*:?\s+|\s*[-–—|,]\s*makes\s+(?:about\s+|around\s+|~\s*)?|[.,]\s+(?=for\s+\d{1,2}\s+(?:people|persons)\b)for\s+)(\d{1,2})(?:\s?ish\b)?(?:\s*[-–]\s*\d{1,2})?(?:\s+(?!(?:cups?|ml|lit(?:er|re)s?|pints?|quarts?|g|kg|oz|lbs?|pounds?|big|large|inch|x|minutes?|mins?|as|with|and|for)\b)\p{L}+){0,2}\)?\W*$"#,
            #"\S\s*\((?:[^()]*,\s*)?(\d{1,2})\s+(?:servings?|portions?|people|bowls|plates|porciones|raciones|personas)\s*\)$"#,
            #"\sfor\s+(eleven|twelve|eight|seven|three|five|four|nine|one|six|ten|two|[2-9]|1[0-2])\s*(?:people)?\W*$"#,
            #"\b(?:divide|split|portion|separate)\w*(?:\s+\p{L}+){0,6}?\s+(?:into|between|among|over|across)\s+(\d{1,2})\s+(?:\p{L}+\s+){0,2}?(?:containers?|bowls?|plates?|boxes|tupperwares?|meal\s+preps?|servings?)\b"#
        ], "H patterns")
        expectFrozenPatterns([RecipeSectionHeadings.stepGroup, RecipeSectionHeadings.notesNamed], [
            #"^\W*(?:prep\s+work|mise\s+en\s+place|before\s+you\s+(?:start|begin)|(?:the\s+)?(?:night|day)\s+before|in\s+the\s+morning|the\s+next\s+(?:day|morning)|preparacion\s+previa|la\s+noche\s+anterior)\s*:\W*$"#,
            #"^(?:baker['’]?s|cook['’]?s|chef['’]?s|author['’]?s|my|our|expert|helpful|extra|quick|recipe|serving|storage|cooking|baking|important|additional|final)\s(?:recipe\s)?(?:notes?|tips?)$|^(?:tips?|tricks?|secrets?)\s(?:for|to)\s[\p{L} ]{2,40}$|^a\snote\s(?:on|about)\s[\p{L} ]{2,40}$|^how\s(?:to|do\si)\s(?:store|keep|freeze|reheat)\b(?:\s\p{L}+){0,4}$|^why\syou[\x27’]?ll\slove\s(?:it|this|these)(?:\s[\p{L} ]{2,30})?$"#
        ], "H morePatterns")
        expectFrozenPatterns([RecipeSectionHeadings.listedPart, RecipeSectionHeadings.talkedCount], [
            #"^(?:del|de\s+(?:la|los|las)|para\s+(?:la|el|los|las)|of\s+the)\s+(?!(?:receta|recipe|plato|dish)\b)(\p{L}[\p{L} ]{1,28}?)\s*:?$"#,
            #"^\W*(?:all\s+)?(?:you(?:['’]ll|\s+will)?\s+)?(?:only\s+)?need(?:\s+is)?\s+(?:only\s+|just\s+)?\d{1,2}\s+(?:\p{L}+\s+)?(?:things?|items?)\b"#
        ], "H round9")
    }

    /// How a line words its amount, and the units it spells another way.
    @Test func frozenRecipeLineAmounts() {
        expectFrozen(RecipeLineAmounts.numberWords.map { "\($0.key)=\($0.value)" }.sorted(), [
            "eight=8|eleven=11|five=5|four=4|nine=9|one=1|seven=7|six=6|ten=10|three=3|twelve=12|two=2|"
        ], "numberWords")
        expectFrozen(RecipeLineAmounts.notCounted.sorted(), [
            "&|and|bowl|day|days|hour|hours|ingredient|ingredients|min|minute|minutes|more|n|of|pan|percent|pot|pounder|sheet-pan|skillet|spice|step|steps|thing|",
            "things|time|times|tray|way|ways|week|weeks|year|years|"
        ], "notCounted")
        expectFrozen(RecipeLineAmounts.notOne.sorted(), [
            "bit|couple|few|generous|good|great|healthy|hint|little|lot|must|nice|perfect|quick|recipe|simple|touch|whole|"
        ], "notOne")
        expectFrozen(RecipeLineAmounts.fractionOpeners.map(\.fraction), [
            "6 |3/4 |2/3 |1/3 |1/8 |1/4 |1/2 |2 |3 |4 |12 |"
        ], "fractionOpeners")
        expectFrozen(RecipeLineAmounts.spellings.map { "\($0.key)=\(RecipeLineAmounts.text(of: $0.value.factor)) \($0.value.unit)" }.sorted(), [
            "#=1 lb|#s=1 lb|c=1 cup|cloes=1 cloves|cloevs=1 cloves|clvoes=1 cloves|colves=1 cloves|coups=1 cup|cps=1 cup|cpus=1 cup|cupss=1 cup|cus=1 cup|",
            "dessertspoon=2 tsp|dessertspoonful=2 tsp|dessertspoonfuls=2 tsp|dessertspoons=2 tsp|dsp=2 tsp|",
            "fl.oz=1 fl oz|gal=16 cup|gallon=16 cup|gallons=16 cup|garms=1 g|gm=1 g|gms=1 g|gr=1 g|gramme=1 g|grammes=1 g|grm=1 g|grms=1 g|grs=1 g|kgs=1 kg|",
            "kilo=1 kg|kilos=1 kg|lbd=1 lb|lg=1 large|lrg=1 large|ltr=1 l|ltrs=1 l|md=1 medium|med=1 medium|mls=1 ml|onces=1 oz|ouce=1 oz|ouces=1 oz|ounes=1 oz|",
            "ozs=1 oz|pint=2 cup|pints=2 cup|poud=1 lb|pouds=1 lb|pt=2 cup|pts=2 cup|puond=1 lb|puonds=1 lb|qt=4 cup|qts=4 cup|quart=4 cup|quarts=4 cup|",
            "silces=1 slices|slcies=1 slices|sm=1 small|tb=1 tbsp|tbl=1 tbsp|tbls=1 tbsp|tblsp=1 tbsp|tblsps=1 tbsp|tbp=1 tbsp|tbps=1 tbsp|tbs=1 tbsp|tbsb=1 tbsp|",
            "tbslp=1 tbsp|tbspn=1 tbsp|tbspoon=1 tbsp|tbspoons=1 tbsp|thsp=1 tbsp|tosp=1 tbsp|tps=1 tsp|tpsb=1 tbsp|tsb=1 tsp|tspn=1 tsp|tspoon=1 tsp|",
            "wineglass=1 glass|wineglasses=1 glass|wineglassful=1 glass|wineglassfuls=1 glass|xl=1 extra large|"
        ], "spellings")
        expectFrozen(RecipeLineAmounts.caseSpellings.map { "\($0.key)=\($0.value)" }.sorted(), [
            "T=tbsp|Tb=tbsp|t=tsp|"
        ], "caseSpellings")
        expectFrozen(RecipeLineAmounts.slips.map { "\($0.word)=\($0.unit)" }, [
            "tablespoon=tbsp|tablespoons=tbsp|teaspoon=tsp|teaspoons=tsp|milliliter=ml|milliliters=ml|kilogram=kg|kilograms=kg|"
        ], "slips")
        expectFrozen(RecipeLineAmounts.tens.map { "\($0.key)=\($0.value)" }.sorted(), [
            "eighty=80|fifty=50|forty=40|ninety=90|seventy=70|sixty=60|thirty=30|twenty=20|"
        ], "tens")
        expectFrozen(SubjectiveMeasure.listWords.map { "\($0.key)=\($0.value.rawValue)" }.sorted(), [
            "drizzled=drizzle|drop=dash|drops=dash|pinched=pinch|splashed=splash|sprinkled=sprinkle|"
        ], "listWords")
        expectFrozenPatterns(RecipeLineAmounts.fractionOpeners.map(\.pattern), [
            #"^(?:a\s+)?(?:half|½)\s+(?:of\s+)?a\s+dozen\b\s*"#,
            #"^three[\s-]+quarters?(?:\s+of)?(?:\s+an?)?\s+"#,
            #"^two[\s-]+thirds?(?:\s+of)?(?:\s+an?)?\s+"#,
            #"^(?:an?|one)[\s-]+third(?:\s+of)?(?:\s+an?)?\s+"#,
            #"^(?:an?|one)[\s-]+eighth(?:\s+of)?(?:\s+an?)?\s+"#,
            #"^(?:(?:an?|one)[\s-]+)?quarter(?:\s+of)?(?:\s+an?|\s+one)?\s+(?!pounder)"#,
            #"^(?:(?:an?|one)[\s-]+)?half(?:\s+of)?(?:\s+an?|\s+the|\s+one)?\s+(?!and\b|&|n\b|-)"#,
            #"^(?:an?\s+)?couple(?:\s+of)?\s+"#,
            #"^(?:an?\s+)?few(?:\s+of)?\s+(?!of\b)"#,
            #"^several\s+"#,
            #"^(?:an?|one)\s+dozen\s+(?:of\s+)?"#
        ], "A fractionPatterns")
        expectFrozenPatterns([RecipeLineAmounts.glovesOfGarlic, RecipeLineAmounts.sizedPiece, RecipeLineAmounts.bracketedPiece, RecipeLineAmounts.sizedCount, RecipeLineAmounts.imperialPint, RecipeLineAmounts.leadPattern, RecipeLineAmounts.articleBeforeAmount, RecipeLineAmounts.hedge, RecipeLineAmounts.uncountedNoun, RecipeLineAmounts.readPast], [
            #"^((?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?))\s+(?:large\s+|small\s+|fat\s+)?gloves?\s+(?:of\s+)?(?=(?:fresh\s+|minced\s+|chopped\s+)?garl)"#,
            #"^((?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?))\s*-?\s*(?:inch(?:es)?|in\.?|cm|["”″]|thumbs?(?:[\s-]*sized?)?)(?:\s*[/(]\s*\d[\d.]*\s*(?:cm|inch(?:es)?|in)\b\)?)?\s*-?\s*(?:(?:pieces?|chunks?|slices?|lengths?|knobs?)\s+)?(?:of\s+)?(?=(?:fresh\s+|peeled\s+|grated\s+|root\s+)*(?:ginger|galangal|turmeric|horseradish|cinnamon)\b)"#,
            #"^((?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?))\s*\(\s*[\d./\s-]+\s*-?\s*(?:inch(?:es)?|in|cm)\b[^()]*\)\s*(?:pieces?|knobs?|chunks?|thumbs?)\s+(?:of\s+)?(?=\p{L})"#,
            #"^((?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?))\s+(?:large|small|medium|fat|big|plump|thick|thin)\s+(?=(?:cloves?|slices?)\s)"#,
            #"^((?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?)\s*(?:ml|l|litres?|liters?))\s*/\s*[\d./\s]+(?:fl\.?\s*oz|pints?|pt)\b"#,
            #"^(?:the\s+)?(?:meat|flesh|leaves|seeds)\s+(?:from|of)\s+(?:about\s+)?(?=\d)|^(?:\*?\s*optional\s*[:\-–]?\s*|\+\s*|&\s*|plus\s+|and\s+(?=\d)|extra:\s*)(?=\S)"#,
            #"^an?\s+(?=\d)"#,
            #"^(?:about|approx(?:imately|\.)?|around|roughly|nearly|almost|up\s+to|at\s+least|just\s+(?:over|under)|a\s+little\s+(?:over|under)|maybe|~|≈|\+/-)\s*(?=\d|\.\d|an?\b|one\b|two\b|three\b|half\b)"#,
            #"^(?:thumb(?:[\s-]*sized?)?(?:\s+piece)?|can|tin|jar|packet|packets|bag|box|head|bulb|block|tub|scoop|ball|stalk|clove|bottle|cup|tablespoon|teaspoon|tbsp|tsp)\s+of\s+(?=\p{L})"#,
            #"(?:heaping|heaped|scant|level|leveled|levelled|rounded|generous|packed|loosely(?:[\s-]+packed)?|firmly(?:[\s-]+packed)?|lightly(?:[\s-]+packed)?|tightly(?:[\s-]+packed)?|full|good|healthy|big|overflowing|approx\.?|about)"#
        ], "A patterns")
        expectFrozenPatterns([RecipeLineAmounts.spoonLetters, RecipeLineAmounts.thousands], [
            #"^((?:\d+\s+)?\d+/\d+|\d+(?:[.,]\d+)?|[¼½¾⅓⅔⅛])\s*c(?:[./]\s?|)([sc])\.?\s+(de\s+)?(?=\p{L})"#,
            #"^([1-9]\d{0,2})[.,](\d{3})\s?(?=(?:g|gr|grs|grams?|gramos?|ml|millilit(?:er|re)s?|mililitros?)\b)"#
        ], "A spoonLetters")
    }

    /// What a line counts a food by.
    @Test func frozenRecipeCountNouns() {
        expectFrozen(RecipeCountNoun.words.map { "\($0.key)=\($0.value.rawValue)" }.sorted(), [
            "bag=bag|bags=bag|ball=ball|balls=ball|bar=bar|bars=bar|block=block|blocks=block|box=box|boxes=box|boxs=box|bulb=bulb|bulbs=bulb|bunch=bunch|",
            "bunches=bunch|bunchs=bunch|can=can|cans=can|carton=carton|cartons=carton|cob=cob|cobs=cob|container=container|containers=container|crown=head|",
            "crowns=head|cube=cube|cubes=cube|ear=ear|ears=ear|envelope=envelope|envelopes=envelope|filet=fillet|filets=fillet|fillet=fillet|fillets=fillet|",
            "floret=floret|florets=floret|head=head|heads=head|heart=heart|hearts=heart|jar=jar|jars=jar|leaf=leaf|leafs=leaf|leaves=leaf|link=link|links=link|",
            "loaf=loaf|loafs=loaf|loaves=loaf|log=log|logs=log|pack=package|package=package|packages=package|packet=packet|packets=packet|packs=package|",
            "pkg=package|pkgs=package|pkt=packet|pkts=packet|pouch=packet|pouches=packet|punnet=package|punnets=package|rasher=rasher|rashers=rasher|rib=rib|",
            "ribs=rib|sachet=packet|sachets=packet|scoop=scoop|scoops=scoop|sheet=sheet|sheets=sheet|sleeve=sleeve|sleeves=sleeve|spear=spear|spears=spear|",
            "sprig=sprig|sprigs=sprig|stalk=stalk|stalks=stalk|strip=strip|strips=strip|tin=can|tins=can|tub=tub|tube=tube|tubes=tube|tubs=tub|wedge=wedge|",
            "wedges=wedge|"
        ], "words")
        expectFrozen(RecipeCountNoun.followingNouns.map(\.rawValue).sorted(), [
            "bulb|bunch|cob|cube|ear|fillet|floret|head|heart|leaf|link|rasher|rib|sheet|spear|sprig|stalk|strip|wedge|"
        ], "following")
        expectFrozen(RecipeCountNoun.leafFoods.sorted(), [
            "banana|bay|curry|fig|grape|lime|tea|vine|"
        ], "leafFoods")
        expectFrozen(RecipeCountNoun.stalkSticks.sorted(), [
            "carrot|celery|lemongrass|rhubarb|"
        ], "stalkSticks")
        expectFrozen(RecipeCountNoun.ownNames.sorted(), [
            "cake|cakes|cheese|chop|chops|eye|eyes|lettuce|mignon|mix|pan|pans|park|roast|soda|steak|steaks|tip|tips|"
        ], "ownNames")
        expectFrozen(RecipeCountNoun.cannedDrinks.sorted(), [
            "ale|beer|cider|coffee|coke|cola|drink|lager|lemonade|pepsi|seltzer|soda|sprite|tea|tonic|water|"
        ], "cannedDrinks")
        expectFrozen(RecipeCountNoun.otherWords.map { "\($0.key)=\($0.value.rawValue)" }.sorted(), [
            "boxes=box|bunches=bunch|crown=head|crowns=head|filet=fillet|filets=fillet|leafs=leaf|leaves=leaf|loaves=loaf|pack=package|packs=package|pkg=package|",
            "pkgs=package|pkt=packet|pkts=packet|pouch=packet|pouches=packet|punnet=package|punnets=package|sachet=packet|sachets=packet|tin=can|tins=can|"
        ], "otherWords")
    }

    /// What is taken off a food's name, and what is kept.
    @Test func frozenRecipeLineFoods() {
        expectFrozen(RecipeLineFoods.preparation.sorted(), [
            "beaten|bite-sized|bone-in|boneless|canned|chilled|chopped|cleaned|coarsely|cold|cooked|cored|cracked|crumbled|crushed|cubed|defrosted|deseeded|",
            "deveined|diced|divided|drained|dried|finely|finely-chopped|finely-grated|firmly|firmly-packed|fresh|freshly|freshly-grated|frozen|gently|good-quality|",
            "grated|halved|heaped|heaping|heated|hulled|jarred|juiced|julienned|large|large-size|large-sized|leftover|level|lightly|lightly-packed|loosely|",
            "loosely-packed|lukewarm|mashed|medium|medium-large|medium-size|medium-sized|melted|minced|organic|overripe|packed|patted|peeled|picked|pitted|pulled|",
            "quality|quartered|raw|reserved|rinsed|ripe|room-temperature|roughly|roughly-chopped|rounded|scant|seeded|separated|shaved|shredded|sifted|skin-off|",
            "skin-on|skinless|sliced|slit|slivered|small|small-size|small-sized|smashed|softened|spiralized|split|squeezed|stemmed|strained|thawed|thick-cut|",
            "thickly|thin-cut|thinly|thinly-sliced|tightly|tightly-packed|tinned|toasted|torn|trimmed|uncooked|undrained|unpeeled|warm|warmed|washed|well|zested|"
        ], "preparation")
        expectFrozen(RecipeLineFoods.adverbs.sorted(), [
            "coarsely|finely|firmly|freshly|gently|good|lightly|loosely|nicely|roughly|thickly|thinly|tightly|very|well|"
        ], "adverbs")
        expectFrozen(RecipeLineFoods.joins.sorted(), [
            "&|+|-|/|a|an|and|but|extra|for|in|more|my|of|or|some|the|then|to|with|your|–|"
        ], "joins")
        expectFrozen(RecipeLineFoods.openers, [
            "optional:|optional|of |some |a little bit of |a little |a bit of |enough |plus |additional |i added extra |i added |i used |i use |a |an |the |more |",
            "each |your favourite brand of |your favorite brand of |your favourite |your favorite |un poco de |"
        ], "openers")
        expectFrozen(RecipeLineFoods.wholeNames, [
            "strained yogurt|strained yoghurt|strained plain yog|strained whole milk yog|strained greek yog|",
            "crushed tomato|crushed pineapple|crushed red|crushed chil|crushed ice|shredded wheat|shredded coconut|minced beef|minced meat|minced pork|minced lamb|",
            "minced turkey|minced chicken|mashed potato|mashed sweet potato|hot sauce|hot dog|hot chocolate|hot cocoa|hot pepper|hot chil|hot honey|hot paprika|",
            "hot italian|hot mustard|hot smoked|cold brew|cold cut|cold-pressed|cold pressed|small curd|large curd|medium grain|medium-grain|medium firm|",
            "medium roast|medium cheddar|medium sharp|medium salsa|toasted sesame|split pea|split lentil|split chickpea|pulled pork|dried beef|dried minced|",
            "raw sugar|raw cacao|raw honey|cracked wheat|large shell|toasted coconut|cooked ham|slivered almond|"
        ], "wholeNames")
        expectFrozen(RecipeLineFoods.phrases, [
            "room temperature|room temp|thick cut|thin cut|bite sized|bite size|good quality|high quality|freshly squeezed|cold pressed extra|"
        ], "phrases")
        expectFrozen(RecipeLineFoods.stateWords.map { "\($0.key)=\($0.value.rawValue)" }.sorted(), [
            "canned=canned|cooked=cooked|drained=drained|dried=dried|dry=dry|fresh=fresh|frozen=frozen|melted=melted|raw=raw|tinned=canned|uncooked=uncooked|"
        ], "stateWords")
        expectFrozen(RecipeLineFoods.stateBlockers.sorted(), [
            "extra|freeze|not|oven|pat|patted|squeezed|sun|towel|un|until|"
        ], "stateBlockers")
        expectFrozen(RecipeLineFoods.dryKinds.sorted(), [
            "cava|champagne|cider|marsala|mix|mustard|powder|prosecco|riesling|rub|seasoning|sherry|vermouth|wine|yeast|"
        ], "dryKinds")
        expectFrozen(RecipeLineFoods.meats.sorted(), [
            "beef|lamb|meat|pork|turkey|veal|"
        ], "meats")
        expectFrozen(RecipeLineFoods.choiceAdjectives.sorted(), [
            "aged|all-purpose|baby|bittersweet|black|bone-in|boneless|brown|canned|chunky|creamy|crunchy|curly|dark|double|dried|dry|extra-firm|fat-free|firm|",
            "flat-leaf|fresh|frozen|full-fat|golden|greek|green|ground|hard|heavy|hot|large|light|long-grain|low-fat|medium|mild|minced|nonfat|orange|pink|plain|",
            "purple|raw|red|reduced-fat|regular|roasted|salted|self-raising|self-rising|semi-skimmed|semi-sweet|semisweet|sharp|short-grain|silken|single|skim|",
            "skimmed|skin-on|skinless|small|smoked|smooth|soft|strong|sweet|sweetened|toasted|unsalted|unsweetened|whipping|white|whole|whole-wheat|wholemeal|",
            "wholewheat|wild|yellow|"
        ], "choiceAdjectives")
        expectFrozen(RecipeLineFoods.choiceNouns.sorted(), [
            "agave|almond|apple|arborio|asiago|balsamic|basmati|beef|bread|button|cake|cannellini|cashew|cheddar|cherry|chia|chicken|chile|chili|chilli|chocolate|",
            "chuck|cider|coconut|colby|corn|cottage|cream|cremini|curry|duck|fish|flank|flax|fontina|garlic|goat|gouda|grape|gruyere|hanger|hazelnut|italian|jack|",
            "jasmine|kidney|lamb|lemon|lime|macadamia|maple|milk|monterey|mozzarella|navy|oat|olive|onion|oyster|parmesan|peanut|pecan|pecorino|pinto|pistachio|",
            "plum|pork|portobello|potato|provolone|pumpkin|rib-eye|ribeye|rice|ricotta|roma|romano|russet|sesame|sheep|sherry|shiitake|sirloin|skirt|sour|soy|",
            "strip|sunflower|swiss|tomato|tri-tip|turkey|veal|veg|vegetable|veggie|walnut|wine|yukon|"
        ], "choiceNouns")
        expectFrozen(RecipeLineFoods.ownPossessives.sorted(), [
            "baker|bakers|bird|birds|bragg|brewer|brewers|buffalo|butcher|chef|confectioner|confectioners|cow|cows|devil|dog|elephant|ewe|farmer|farmers|frank|general|",
            "goat|goats|grandma|granny|hunter|lady|lamb|mother|nature|pig|pot|reese|sheep|shepherd|"
        ], "ownPossessives")
        expectFrozen(RecipeLineFoods.wholeNameSlips.map { "\($0.key)=\($0.value)" }.sorted(), [
            "ap flower=ap flour|bread crums=bread crumbs|bred=bread|flower=flour|leak=leek|leaks=leeks|pb=peanut butter|"
        ], "wholeNameSlips")
        expectFrozen(RecipeLineFoods.realWordSlips.map(\.meant), [
            "string cheese|ginger|lime|cloves |cloves|powder|flour|"
        ], "realWordSlips")
        expectFrozen(RecipeLineFoods.herbs.sorted(), [
            "arugula|basil|celery|chervil|cilantro|coriander|dill|kale|marjoram|mint|oregano|parsley|rocket|rosemary|sage|savory|spinach|tarragon|thyme|"
        ], "herbs")
        expectFrozen(RecipeLineFoods.howFine.sorted(), [
            "coarse|coarsely|fine|fine-ish|finely|roughly|small|thick|thin|thinly|"
        ], "howFine")
        expectFrozen(RecipeWebImporter.kindDescriptors.sorted(), [
            "and|bone|cooled|cubed|cut|deveined|drained|fat|free|full|halved|in|low|on|organic|peeled|pitted|quartered|range|reduced|rinsed|seedless|skin|thawed|",
            "thick|thin|toasted|trimmed|unsalted|unsweetened|"
        ], "kindDescriptors")
        expectFrozenPatterns(RecipeLineFoods.tails, [
            #"\s+plus\s+[\d½¼¾⅓⅔⅛][\d\s./½¼¾⅓⅔⅛]*\s*(?:tsps?|tbsps?|teaspoons?|tablespoons?|cups?|g|ml|oz|cdas?|cditas?)\.?$"#,
            #"\s+(?:plus|\+|and|&)\s+(?:a\s+(?:little|bit|few|touch)\s+)?(?:more|extra|additional)\b.*$"#,
            #"\s+(?:or|and)\s+(?:as\s+needed|to\s+taste|more(?:\s+to\s+taste)?|less|similar|equivalent|any\s+.*)$"#,
            #"\s+(?:as|if)\s+(?:needed|desired|required|necessary|preferred|you\s+like)\b.*$"#,
            #"\s+to\s+(?:taste|serve|garnish|finish|fry|deglaze|make|loosen|cook|coat|grease|top|drizzle|season|thin|thicken|brush|cover|decorate|bind|dust|sprinkle|bake|spray|roast|saut[eé]|assemble|your|use|go|dip|cut|fill|stir|add|melt)\b.*$"#,
            #"\s+for\s+\p{L}.*$"#,
            #"\s+(?:at\s+)?room\s+temp(?:erature)?\b.*$"#,
            #"\s+(?:cut|sliced|chopped|broken|torn|shredded|separated|divided|halved|split|diced|minced|mashed|cubed|peeled|grated|crushed|pulled|drained|rinsed|melted|softened|mixed|thawed|dissolved|soaked|stirred|whisked|crumbled|blended|combined)\s+(?:in|into|to|from|on|up|with|and|lengthwise|crosswise|thin|thinly|thick|small|finely|roughly|for|off|at|over|through|if)\b.*$"#,
            #"\s+such\s+as\b.*$"#,
            #"\s+like\s+\p{Lu}.*$"#,
            #"\s+on\s+the\s+vine\b.*$"#,
            #"\s+\(?optional\)?\s*$"#,
            #"\s+of\s+course$"#,
            #"\s+(?:i|we)\s+(?:used?|like|love|prefer)\b.*$"#,
            #"\s+from\s+(?:the|a)\s+(?:can|jar|packet|tin|store|freezer)\b.*$"#,
            #"\s+in\s+total\b.*$"#,
            #"\s+about\s+\d.*$"#,
            #"\s+with\s+(?:the\s+)?(?:skin|bone|stem|tops?|rind)s?\b.*$"#,
            #"\s+(?:leaves|leaf)\s+only$"#,
            #"\s+al\s+gusto$"#,
            #"\s+para\s+(?:servir|decorar|adornar)$"#
        ], "F tails")
        expectFrozenPatterns([RecipeLineFoods.cutInto], [
            #"(?<=\p{L})\s+(?:cut\s+)?in(?:to)?\s+(?:(?:thin|thick|small|large|big|long|bite-sized?)\s+)?(?:wedges|slices|strips|chunks|cubes|halves|quarters|rings|rounds|pieces|matchsticks|batons|coins)$"#
        ], "F cutInto")
        expectFrozenPatterns(RecipeLineFoods.realWordSlips.map(\.pattern), [
            #"^sticks?\s+string cheese"#,
            #"^root\s+ginger"#,
            #"\blines?(?= juice\b| zest\b)"#,
            #"\bgloves?\s+(?:of\s+)?(?=garl)"#,
            #"(?<=garlic )gloves?\b"#,
            #"(?<=\b(?:garlic|onion|chili|chilli|baking|cocoa|curry|mustard) )power\b"#,
            #"(?<=\b(?:all-purpose|all purpose|plain|self-rising|self rising|self-raising|bread|cake|wheat|almond|oat|coconut|rice) )flower\b"#
        ], "F slipPatterns")
    }

    /// The foods one line lists.
    @Test func frozenRecipeLineSeveral() {
        expectFrozen(RecipeLineSeveral.compounds, [
            "mac and cheese|mac & cheese|mac n cheese|macaroni and cheese|half and half|half & half|half-and-half|salt and vinegar|salt & vinegar|sweet and sour|",
            "sweet & sour|oil and vinegar dressing|black and white|peanut butter and jelly|cookies and cream|cookies & cream|pork and beans|ham and cheese|",
            "sour cream and onion|sour cream & onion|cheese and onion|fish and chips|beans and rice|rice and beans|surf and turf|bread and butter pickles|",
            "salt and pepper squid|salt and pepper chips|cream and sugar|chicken and rice soup|hot and sour|lemon and pepper|lemon & pepper|garlic and herb|",
            "garlic & herb|tomato and basil|cookie and cream|red and white|salt and pepper seasoning|"
        ], "compounds")
        expectFrozen(RecipeLineSeveral.listHeads.sorted(), [
            "aceite|ajo|allspice|almonds|arugula|avocado|bacon|banana|basil|beans|berries|blueberries|bread|broccoli|broth|butter|cabbage|capers|cardamom|carrot|",
            "carrots|cayenne|celery|cheese|chili|chilli|chips|chives|cilantro|cinnamon|cloves|comino|coriander|corn|cotija|cream|croutons|cucumber|cucumbers|cumin|",
            "dill|egg|eggs|feta|flakes|flour|garlic|ginger|ham|herb|herbs|honey|hummus|jalapeno|jalapenos|juice|kale|ketchup|leaf|leaves|lemon|lettuce|lime|",
            "marjoram|masala|mayo|mayonnaise|milk|mint|mozzarella|mushrooms|mustard|nutmeg|nuts|oil|olives|onion|onions|oregano|oregano seco|paprika|parmesan|",
            "parsley|pasta|peas|pepper|peppers|perejil|pickles|pimienta|potato|potatoes|powder|radish|radishes|rice|rocket|rosemary|sage|sal|salsa|salt|scallion|",
            "scallions|seasoning|seeds|shallot|shallots|shrimp|spices|spinach|sprouts|sriracha|stock|strawberries|sugar|tahini|tarragon|thyme|tofu|tomato|tomatoes|",
            "tortillas|turmeric|vinegar|walnuts|water|wedges|yoghurt|yogurt|zest|zucchini|"
        ], "listHeads")
        expectFrozen(RecipeLineSeveral.pairedSeasonings.sorted(), [
            "black pepper|cayenne|chili powder|cumin|garlic powder|ground black pepper|ground pepper|kosher salt|onion powder|oregano|paprika|pepper|salt|sea salt|",
            "white pepper|"
        ], "pairedSeasonings")
        expectFrozen(RecipeLineSeveral.pairedCheeses.sorted(), [
            "asiago|cheddar|colby|fontina|gouda|gruyere|monterey jack|mozzarella|parmesan|pecorino|pepper jack|provolone|romano|sharp cheddar|swiss|"
        ], "pairedCheeses")
        expectFrozen(RecipeLineSeveral.labels.sorted(), [
            "also|aromatics|condiments|especias|herb|herbs|hierbas|optional|other|plus|seasoned with|seasoning|seasonings|spice|spices|veg|vegetables|veggies|"
        ], "labels")
        expectFrozen(RecipeLineSeveral.noteOpeners.sorted(), [
            "%|and|at|cm|divided|each|for|from|hours|if|in|inch|inches|long|mins|minutes|mm|more|of|or|per|plus|thick|to|total|wide|with|x|"
        ], "noteOpeners")
        expectFrozen(RecipeLineSeveral.colours.sorted(), [
            "black|brown|green|orange|purple|red|white|yellow|"
        ], "colours")
        expectFrozen(RecipeLineSeveral.listLabels.sorted(), [
            "add ins|extras|for garnish|for serving|for topping|garnish|garnishes|mix ins|optional toppings|serve with|to assemble|to build|to decorate|to finish|",
            "to garnish|to plate|to serve|to top|topping|topping ideas|toppings|"
        ], "listLabels")
        expectFrozen(RecipeLineSeveral.countsGarlic.sorted(), [
            "clove|cloves|"
        ], "countsGarlic")
        expectFrozen(RecipeLineSeveral.purposeLeads.sorted(), [
            "a|about|additional|an|and|another|extra|mas|more|plus|un|una|y|"
        ], "purposeLeads")
        expectFrozen(RecipeLineSeveral.purposeWords.sorted(), [
            "for|para|to|"
        ], "purposeWords")
        expectFrozen(RecipeLineSeveral.neverParts.sorted(), [
            "also|optional|other|plus|seasoned with|"
        ], "neverParts")
        expectFrozenPatterns([RecipeLineSeveral.saltAndPepper, RecipeLineSeveral.listSeparator, RecipeLineSeveral.amountSeparator], [
            #"^(?:s\s*[&+]\s*p|s\s*and\s*p|s/p|salt\s*/\s*pepper)\b\W*(?:to taste)?\W*$"#,
            #"\s*(?:,\s*(?:and\s+|&\s*)?|;|\s&\s?|\s\+\s?|\s+and\s+|\s+y\s+|\s+plus\s+)\s*"#,
            #"\s*(?:[,;|·•]|\s\+|\s&|\s/(?=\s)|\band\b|\bplus\b|\by\b)\s*(?:and\s+|&\s*)?(?=(?:about\s+|approx\.?\s+|~\s*)?(?:\d|\.\d|[¼½¾⅓⅔⅛⅜⅝⅞]|half\s+an?\b|an?\s+(?:cup|tbsp|tsp|tablespoon|teaspoon|pinch|dash|handful|drizzle|splash|clove|can|bunch)\b|(?:pinch|dash|handful|squeeze|drizzle|splash|juice|zest)\s+of\b))"#
        ], "S patterns")
        expectFrozenPatterns([RecipeLineSeveral.cutSize, RecipeLineSeveral.score, RecipeLineSeveral.planWords, RecipeLineSeveral.mealCounts], [
            #"^\s*(?:about\s+)?[\d./½¼¾-]+\s?(?:"|”|''|in\.?|inch(?:es)?|cm|mm)(?=[\s,).]|$)"#,
            #"^\d{1,3}(?:[.,]\d)?\s?/\s?(?:5|10|100)\b(?!\s*(?:cups?|c\b|tbsps?|tsps?|tablespoons?|teaspoons?|oz|lbs?|g|kg|ml|l)\b)"#,
            #"\b(?:prep|plan|planning|menu|week|weekly|weekday)\b"#,
            #"^\d+\s+(?:dinners?|lunch(?:es)?|breakfasts?|meals?|suppers?|boxes|containers|portions|days|nights|weeks|recipes|ideas|dishes|plates)\b"#
        ], "S round8")
        expectFrozenPatterns([RecipeLineSeveral.partLabel, RecipeLineSeveral.otherAmounts, RecipeLineSeveral.byEye, RecipeLineSeveral.amountAlone, RecipeBareHeadings.countedSize, RecipeLineNoise.measured, RecipeLineSeveral.tail], [
            #"^(\p{L}[\p{L} '’&]{1,30}?)\s*(:|\s[-–—~=])\s*(\S.*)$"#,
            #"^(?:per|each|for\s+(?:one|1|two|2)|half|double|single|(?:smaller|bigger|small|big|large)\s+batch|total|por)\b"#,
            #"^an?\s+(?:(?:big|small|good|large|generous)\s+)?(?:handful|fistful|pinch|bunch|splash|drizzle|squeeze|knob|glug)\s+of\b"#,
            #"^[\d½¼¾⅓⅔⅛][\d½¼¾⅓⅔⅛./ –-]*(?:(\p{L}+)\.?)?\s*,"#,
            #"^\W*(?i:one|two|three|four|six)\s+\d[\d./ ]*(?:(?:-|–|to)\s*\d[\d./ ]*)?-?\s*(?i:lbs?|pounds?|oz|ounces?|kg|g|inch|cm)\b"#,
            #"\d\s?(?:cups?|tbsps?|tsps?|tablespoons?|teaspoons?|oz|ounces?|lbs?|pounds?|kg|ml|tazas?|cucharad(?:it)?as?|g(?=\s+(?!protein|carb|fat|fib|net|of|sugar)\p{L}))\b"#,
            #"(?:\s?,)?\s(?:to taste|for serving|to serve|for garnish|to garnish|as needed|al gusto)\W*+$"#
        ], "S partLabel")
        expectFrozenPatterns([RecipeLineSeveral.placed], [
            #"\s(?:in|into|on|onto|over)\s+(?:each|every|the|a|your)\s"#
        ], "S round9")
    }

    /// The names parts are headed by.
    @Test func frozenRecipeBareHeadings() {
        expectFrozen(RecipeBareHeadings.sectionWords.sorted(), [
            "aderezo|assembly|base|batter|brine|broth|crumb|crumble|crust|dough|dressing|drizzle|dry ingredients|dry rub|everything else|filling|for serving|",
            "frosting|garnish|garnishes|glaze|gravy|icing|marinade|marinade ingredients|masa|optional toppings|para la salsa|para servir|pickles|relleno|rub|salad|",
            "salsa|salsa verde|sauce|sauce ingredients|side|sides|slaw|soup|spice blend|spice mix|spice rub|streusel|syrup|the base|the chicken|the dough|",
            "the dressing|the filling|the marinade|the sauce|the topping|to assemble|to decorate|to finish|to garnish|to serve|to top|topping|toppings|vinaigrette|",
            "wet ingredients|"
        ], "sectionWords")
        expectFrozen(RecipeBareHeadings.alsoFoods.sorted(), [
            "base|batter|broth|crumble|crust|dough|dressing|drizzle|frosting|garnish|glaze|gravy|icing|marinade ingredients|pickles|salad|salsa|salsa verde|sauce|",
            "side|sides|slaw|soup|syrup|vinaigrette|"
        ], "alsoFoods")
        expectFrozen(RecipeBareHeadings.sectionHeads.sorted(), [
            "batter|broth|cream|croutons|crumb|crust|dough|dressing|filling|frosting|glaze|gravy|layer|marinade|mash|meatballs|patties|pesto|pickles|puree|rub|",
            "salad|salsa|sauce|slaw|syrup|topping|toppings|vinaigrette|"
        ], "sectionHeads")
        expectFrozen(RecipeBareHeadings.plainHeads.sorted(), [
            "layer|marinade|topping|toppings|"
        ], "plainHeads")
        expectFrozen(RecipeBareHeadings.hardlyFoods.sorted(), [
            "base|batter|dough|drizzle|garnish|glaze|sauce|side|sides|"
        ], "hardlyFoods")
    }

    /// The verbs an instruction opens with or takes a food by, and what ends the food.
    @Test func frozenRecipeNarrative() {
        expectFrozen(RecipeNarrative.takingVerbs.sorted(), [
            "add|adding|along|beat|blend|boil|chop|coat|combine|cook|crack|cream|crush|drizzle|fold|fry|grate|heat|marinate|melt|mince|mix|place|pour|put|roast|",
            "saute|sear|season|simmer|sprinkle|squeeze|stir|take|throw|top|toss|use|using|whisk|with|"
        ], "takingVerbs")
        expectFrozen(RecipeNarrative.stopWords.sorted(), [
            "after|again|along|and|around|as|at|back|before|but|by|cut|followed|for|from|give|if|in|into|is|it|let|mixed|now|off|on|once|onto|or|out|over|per|plus|",
            "so|stirring|that|then|through|til|till|to|together|under|until|up|well|when|which|while|with|"
        ], "stopWords")
        expectFrozen(RecipeNarrative.clauseOpeners.sorted(), [
            "after|begin|finally|first|for|in|into|meanwhile|next|now|on|once|over|start|then|to|when|while|with|"
        ], "clauseOpeners")
        expectFrozen(RecipeNarrative.looseVerbs.sorted(), [
            "along|cook|take|top|use|using|with|"
        ], "looseVerbs")
        expectFrozen(RecipeLineKind.moreVerbs.sorted(), [
            "after|air|air-fry|airfry|allow|assembly|begin|blanch|broil|brown|brush|build|carefully|char|coat|combine|continue|cool|crack|cream|crush|deep-fry|",
            "deglaze|devour|dip|discard|dissolve|dunk|dust|eat|emulsify|fill|finally|finish|first|flip|form|gently|give|grate|grease|in|keep|knead|ladle|lay|layer|",
            "line|load|lower|make|mash|massage|meanwhile|measure|melt|microwave|mince|next|now|once|pan-fry|peel|pit|poach|poke|prepare|press|pull|puree|raise|",
            "remove|repeat|rest|return|rinse|roll|rub|saute|scoop|scramble|scrape|sear|season|set|shape|shred|slowly|smash|soften|spread|start|steam|stir-fry|",
            "stuff|swirl|then|thicken|to|toast|top|trim|turn|warm|wash|when|while|whip|wrap|"
        ], "moreVerbs")
        expectFrozen(RecipeLineKind.plainVerbs.sorted(), [
            "add|arrange|assemble|bake|blitz|boil|bring|chop|coat|combine|cook|cover|deglaze|discard|divide|drain|flip|fold|heat|knead|layer|leave|let|marinate|",
            "melt|mix|place|pour|preheat|prepare|put|reduce|refrigerate|remove|repeat|saute|scatter|sear|season|serve|simmer|slice|spread|stir|strain|taste|toss|",
            "transfer|whisk|"
        ], "plainVerbs")
        expectFrozen(RecipeLineKind.foodVerbs.sorted(), [
            "beat|brown|brush|char|chill|cool|crack|cream|crush|cure|cut|dice|dip|dress|drizzle|dust|eat|fill|finish|first|form|freeze|fry|garnish|grate|grill|in|",
            "keep|lay|line|load|lower|make|mash|mince|next|once|pat|peel|pit|plate|press|puree|raise|rest|roast|roll|rub|scoop|season|set|shape|shred|slice|soften|",
            "spoon|sprinkle|squeeze|start|steam|stuff|then|to|toast|top|turn|warm|whip|wrap|"
        ], "foodVerbs")
        expectFrozenPatterns([RecipeLineKind.numberedTitle, RecipeBlockOutline.pieceCount], [
            #"^\d{1,2}-(?:pan|pot|bowl|tray|skillet|sheet)\b[\s-]*\p{L}.*[^.]$|^\d{1,2}[\s-]+(?:ingredients?|minutes?|mins?|min|steps?|ways?|hours?|days?|layer|cheese)\b[\s-]*\p{L}.*[^.]$|^\d{1,3}\s*g\s+protein\s+(?!powder|bar|shake|yogh?urt|milk|granola|oats|mix|blend|water|cookie|isolate|pancake mix)\p{L}"#,
            #"^\W*(?:makes|yields?)\s*:?\s*(?:about\s+|around\s+|approx\.?\s+)?\d{1,2}(?:\s*(?:-|–|to)\s*\d{1,2})?\s+(?!servings?|portions?|people|serves|enough|for\b)\p{L}"#
        ], "V patterns")
        expectFrozenPatterns([RecipeLineKind.seriesTitle, RecipeLineKind.sizedCount, RecipeLineKind.zestOrJuice], [
            #"^\d{1,2}\s+(?:\p{L}+[\s-]+){0,4}(?:breakfasts|lunches|dinners|meals|recipes|snacks|desserts|ideas)\b[^:,]*[^.:,]$|^\d{1,2}\s+(?:\p{L}+[\s-]+){0,3}(?:dips|sauces|salads|soups|smoothies|dressings|marinades|cocktails|mocktails|drinks|sandwiches|pastas|curries|bakes|spreads)\s+(?:for(?!\s+(?:serving|dipping|garnish))|you|that|i|to\s+(?!(?:taste|serve|garnish|finish|top|drizzle)\b)\p{L}+|under|in)\b[^:,]*[^.:,]$"#,
            #"^\d{1,2}(?!\d)\s*(?:\(|x\s*\d|(?<=\s)\d+(?:\.\d+)?[\s-]?(?:g|ml|oz|ounces?|lbs?|cl|l)\b|(?:half[\s-])?(?:pint|quart|cup|litre|liter|ounce|oz)s?[\s-](?:jars?|bottles?|portions?|servings?|pots?|containers?|loaves|rolls?|bowls?|patties)\b)"#,
            #"^(?:(?:finely\s+)?grated\s+)?(?:zest|juice|rind|peel)(?:\s+(?:and|&|\+)\s+(?:zest|juice))?\s+of\s"#
        ], "V series")
        expectFrozenPatterns([RecipeToldParagraph.named, RecipeToldParagraph.foodEnds], [
            #"^([^.!?:]{3,80}?)(?::\s+|\s+[-–—]\s+|[.!]\s+|\s*[\p{Extended_Pictographic}][\p{Extended_Pictographic}\x{FE0F}\x{200D}]*\s+)(\p{L}.+)$"#,
            #"\s+(?:y|con|en|hasta|durante|por|para|al|a\s+fuego)\s+"#
        ], "V told")
    }

    /// What opens a line whose last number is no amount.
    @Test func frozenRecipeTrailingAmount() {
        expectFrozen(RecipeTrailingAmount.notFoods.sorted(), [
            "about|air|at|bake|chapter|cook|cooking|day|days|ep|episode|for|in|just|level|makes|no|number|only|opcional|optional|oven|page|part|parte|phase|",
            "preheat|prep|ready|recipe|step|steps|teil|temp|temperature|time|top|total|under|until|version|vol|volume|week|weeks|"
        ], "notFoods")
        expectFrozen(RecipeLineText.circledRuns.map { "\($0.first)+\($0.count)" }, [
            "9312+20|10102+10|10112+10|10122+10|9461+10|"
        ], "circled")
        expectFrozen(RecipeTrailingAmount.notLast.sorted(), [
            "about|another|around|at|extra|final|for|gas|high|last|low|mark|max|more|off|on|oven|rest|til|till|until|"
        ], "notLast")
        expectFrozenPatterns([RecipeTrailingAmount.timed], [
            #"\d\s*(?:(?:-|–|to)\s*\d{1,3}\s*)?(?:mins?|minutes?|minutos?|hours?|hrs?|horas?|seconds?|secs?|segundos?|days?|dias?)\b|\d\s*[°º˚]\s*[cf]?(?![\p{L}\d])"#
        ], "T patterns")
        expectFrozenPatterns([RecipeTrailingAmount.heldNumber, RecipeTrailingAmount.behindHeld], [
            #"\([^()]*\)|\d+(?:[.,]\d+)?\s?%|\d+\s?°\s?[CF]?|\b\p{L}{1,2}\d{2,3}\b|(?<![\d/])\b0{1,3}\b(?![\d/.,])|\b\d{2,3}/\d{1,3}\b"#,
            #"^([@\p{L}].{1,60}?)(?:\s*[-–—:=,]\s*|\s+)((?:\d+\s+\d+/\d+|\d{1,2}/\d{1,2}|\d+(?:[.,]\d+)?))\s*(\p{L}{1,12})\.?$"#
        ], "T held")
        expectFrozenPatterns([RecipeLineText.keycapUnit], [
            #"^(?:cups?|c\.|tbsps?|tsps?|tablespoons?|teaspoons?|g|grams?|kg|ml|l|litres?|liters?|oz|lbs?|cloves?|cans?|tins?|pinch(?:es)?|handfuls?|slices?|sprigs?)\b"#
        ], "T round8")
        expectFrozenPatterns([RecipeTrailingAmount.measureBehind], [
            #"^,\s*((?:(?:about|around|approx\.?)\s+|~\s*)?\d[\d\s./]*\s?\p{L}+\.?)(?:\s+(\p{L}+))?$"#
        ], "T round9")
    }

    /// What joins and follows a number in a run-on caption.
    @Test func frozenRecipeCaptionBreaks() {
        expectFrozenPatterns(RecipePostCaption.amountJoiners.sorted(), ["&", "+", "-", "/", "=", "a", "about", "aka", "and", "approx", "approximately", "bis", "equals", "o", "or", "plus", "to", "x", "y", "|", "~", "×", "à", "–", "≈"], "P.amountJoiners")
        expectFrozen(RecipePostCaption.notAmountFollowers.sorted(), [
            "c|cal|calories|cals|cm|day|days|degrees|f|grados|hora|horas|hour|hours|hr|hrs|inch|inches|ingredient|ingredients|kcal|min|mins|minute|minuten|minutes|",
            "minuti|minuto|minutos|mm|month|months|of|ore|people|personas|persone|personen|sec|second|seconds|secs|segundos|sekunden|serving|servings|stunden|",
            "times|total|veces|way|ways|week|weeks|year|years|"
        ], "notAmountFollowers")
        expectFrozen(RunOnCaption.properWords.sorted(), [
            "american|asian|bbq|bell|cajun|cheddar|cheese|chinese|colby|cup|cups|dijon|dutch|english|french|gouda|granny|greek|gruyere|himalayan|i|indian|italian|",
            "jack|japanese|kashmiri|kewpie|korean|marzano|medjool|mexican|monterey|mozzarella|nutella|old|oreo|oz|parmesan|parmigiano|parmigiano-reggiano|pecorino|",
            "philadelphia|reggiano|ricotta|roma|romano|russet|san|serrano|shaoxing|spanish|sriracha|swiss|tabasco|tbsp|thai|tsp|turkish|worcestershire|yukon|"
        ], "properWords")
        expectFrozen(RunOnCaption.noteOpeners.sorted(), [
            "about|approx|approximately|as|for|i|if|it|not|optional|or|plus|see|the|this|to|we|you|"
        ], "noteOpeners")
        expectFrozen(RunOnCaption.bindingWords.sorted(), [
            "&|+|and|black|bunch|cold|con|cooked|curly|dark|day-old|de|del|dried|dry|extra|few|flat|fresh|good|green|ground|handful|handfuls|head|holy|hot|in|",
            "italian|large|leaf|leftover|light|medium|mixed|more|of|or|pinch|raw|red|salted|small|some|sprig|sprigs|stalk|stalks|sweet|thai|unsalted|virgin|warm|",
            "white|with|y|"
        ], "bindingWords")
        expectFrozen(RunOnFoodFirst.counters.sorted(), [
            "day|ep|episode|idea|no|nr|number|part|recipe|top|vol|week|"
        ], "counters")
        expectFrozen(RunOnFoodFirst.amountWords.sorted(), [
            "big|heaped|large|level|medium|small|whole|x|"
        ], "amountWords")
        expectFrozen(RunOnFoodFirst.methodOpeners.sorted(), [
            "a|all|everything|in|into|it|the|together|until|up|with|your|"
        ], "methodOpeners")
        expectFrozen(RunOnCaption.peppers.sorted(), [
            "a|black|cracked|fresh|freshly|ground|lots|pepper|some|white|"
        ], "peppers")
        expectFrozen(RunOnCaption.sayingWords.sorted(), [
            "a|about|add|another|at|by|every|extra|first|for|from|in|into|last|least|minimum|of|on|only|other|over|per|remaining|reserved|than|the|to|under|until|",
            "use|with|your|"
        ], "sayingWords")
        expectFrozenPatterns(RecipePostCaption.joinsAmounts.sorted(), ["&", "+", "-", "=", "about", "aka", "and", "approx", "approximately", "equals", "plus", "y", "|", "~", "–", "≈"], "P.joinsAmounts")
        expectFrozen(RunOnCaption.partWords.sorted(), [
            "da|de|del|di|less|menos|minus|"
        ], "partWords")
        expectFrozen(RunOnFoodFirst.joiners.sorted(), [
            "&|+|and|con|o|or|plus|with|y|"
        ], "joiners")
        expectFrozen(RunOnFoodFirst.notAmountOpeners.sorted(), [
            "at|by|cal|calories|cals|carbs|fat|feeds|for|in|kcal|makes|protein|rated|serves|since|to|until|yields|"
        ], "notAmountOpeners")
        expectFrozenPatterns([RunOnCaption.sectionOpeners, RunOnCaption.trailingFoods, RunOnCaption.toppingFoods, RunOnCaption.writersWords, RecipePostCaption.headingWords, RecipePostCaption.ingredientOpeners, RecipePostCaption.stepOpeners, RecipePostCaption.timeBehind, RecipePostCaption.dashStepStart], [
            #"MARINADE|SAUCE|DRESSING|TOPPINGS?|FILLING|CRUST|DOUGH|GLAZE|SLAW|GRAVY|GARNISH|BATTER|FROSTING|SALAD|Marinade|Dressing|Toppings?|Filling|Crust|Dough|Glaze|Slaw|Gravy|Garnish|Batter|Frosting|To serve|To assemble|For serving|The (?:sauce|chicken|marinade|dressing|filling|topping|beef|salad)"#,
            #"(?:sesame seeds?|cilantro|green onions?|spring onions?|scallions?|chives|parsley|(?:thai )?basil(?: leaves)?|dill|mint(?: leaves)?|(?:lime|lemon) wedges|chill?i flakes|red pepper flakes|salt (?:and|&|\+) pepper|cooking spray)"#,
            #"(?:salsa|hot sauce|sour cream|avocado|cilantro|cheese|lettuce|tomato(?:es)?|onions?|guacamole|guac|limes?|olive oil|parsley|basil|sesame seeds|soy sauce|ketchup|mustard|mayo|pickles|jalape[nñ]os?|sriracha|green onions?|chives)"#,
            #"\s+(?=Also,? I (?:added|used|wanted|usually)\b)|(?<!Also)(?<!Also,)\s+(?=I (?:added|used|usually)\b)"#,
            #"ingredients?(?:\s+(?:list|needed|below))?|ingrediants|ingredents|ingridients|directons|instuctions|intructions|ingredientes|ingredienti|zutaten|what\s+you(?:['’]ll|\s+will)?\s+need|you(?:['’]ll|\s+will)?\s+need|shopping\s+list|method|instructions|directions|steps|preparation|how\s+to(?:\s+(?:make|cook|prepare)(?:\s+it|\s+this)?)?|here['’]?s\s+how(?:\s+to\s+make\s+it)?|what\s+to\s+do|modo\s+de\s+preparaci[oó]n|preparaci[oó]n|elaboraci[oó]n|instrucciones|pasos|procedimento|preparazione|zubereitung|for\s+the\s+(?!entire\b|whole\b|full\b)[\p{L}][\p{L} '’&-]{1,40}|para\s+(?:la|el|los|las)\s+[\p{L}][\p{L} ]{1,28}|per\s+(?:il|la|lo|l['’])\s*[\p{L}][\p{L} ]{1,28}|f[uü]r\s+(?:die|den|das)\s+[\p{L}][\p{L} -]{1,28}"#,
            #"Ingredients|INGREDIENTS|Ingredientes|INGREDIENTES|Ingredienti|INGREDIENTI|Zutaten|ZUTATEN|What you['’]ll need|WHAT YOU['’]LL NEED|What You['’]ll Need|What you need|WHAT YOU NEED|What You Need|You will need|YOU WILL NEED|You['’]ll need|YOU['’]LL NEED|Here['’]s what you need|Shopping list|Shopping List|SHOPPING LIST|Ingrediants"#,
            #"The method|The Method|THE METHOD|Method|METHOD|Instructions|INSTRUCTIONS|Directions|DIRECTIONS|Directons|Preparation|PREPARATION|Steps|STEPS|How to make it|HOW TO MAKE IT|How To Make It|How to make|HOW TO MAKE|How to cook|HOW TO COOK|What to do|WHAT TO DO|What To Do|Here['’]s how to make it|Let['’]s cook|LET['’]S COOK|Instrucciones|INSTRUCCIONES|Preparación|PREPARACIÓN|Elaboración|ELABORACIÓN|Pasos|PASOS|Procedimento|PROCEDIMENTO|Preparazione|PREPARAZIONE|Zubereitung|ZUBEREITUNG"#,
            #"\s*\d[\d.,/]*(?:\s*(?:-|–|to|a)\s*\d+)?\s*(?:mins?\b|minut|hours?\b|hrs?\b|hr\b|horas?\b|h\b)"#,
            #"(?:^|\s+)-(?=\p{L})"#
        ], "P patterns")
        expectFrozenPatterns(RunOnCaption.breakRules.map(\.pattern), [
            #"[ \t]{2,}"#,
            #"\s*(\d)\x{FE0F}?\x{20E3}\s*"#,
            #"(?<![\p{L}\p{N}])(~\s?\p{L}[\p{L} '’&-]{2,28}?\s?~|[*_=]{1,2}\p{L}[\p{L} '’&-]{2,28}?[*_=]{1,2}|➕\s?\p{L}[\p{L} ]{2,28}?\s?➕)(?![\p{L}\p{N}])"#,
            #"(?i)(?<![\p{L}\p{N}])(ingredients|ingredientes)\s*[/|]\s*(?:ingredients|ingredientes)\s*:?\s*"#,
            #"(?i)(?<![\p{L}\p{N}])(instructions|instrucciones|directions|preparaci[oó]n)\s*[/|]\s*(?:instructions|instrucciones|directions|preparaci[oó]n)\s*:?\s*"#,
            #"(?i)(?<![\p{L}\p{N}])((?:ingredients|directions|instructions|method)\s+for\s+the\s+\p{L}[\p{L} ]{1,28}\s*:)\s*"#,
            #"(?i)(?<![\p{L}\p{N}])((?:ingredients?(?:\s+(?:list|needed|below))?|ingrediants|ingredents|ingridients|directons|instuctions|intructions|ingredientes|ingredienti|zutaten|what\s+you(?:['’]ll|\s+will)?\s+need|you(?:['’]ll|\s+will)?\s+need|shopping\s+list|method|instructions|directions|steps|preparation|how\s+to(?:\s+(?:make|cook|prepare)(?:\s+it|\s+this)?)?|here['’]?s\s+how(?:\s+to\s+make\s+it)?|what\s+to\s+do|modo\s+de\s+preparaci[oó]n|preparaci[oó]n|elaboraci[oó]n|instrucciones|pasos|procedimento|preparazione|zubereitung|for\s+the\s+(?!entire\b|whole\b|full\b)[\p{L}][\p{L} '’&-]{1,40}|para\s+(?:la|el|los|las)\s+[\p{L}][\p{L} ]{1,28}|per\s+(?:il|la|lo|l['’])\s*[\p{L}][\p{L} ]{1,28}|f[uü]r\s+(?:die|den|das)\s+[\p{L}][\p{L} -]{1,28})\s*(?:\([^()\n]{0,40}\)\s*)?:)(?!\s*\d[\d.,/]*(?:\s*(?:-|–|to|a)\s*\d+)?\s*(?:mins?\b|minut|hours?\b|hrs?\b|hr\b|horas?\b|h\b))\s*"#,
            #"(?<![\p{L}\p{N}])((?:Ingredients|INGREDIENTS|Ingredientes|INGREDIENTES|Ingredienti|INGREDIENTI|Zutaten|ZUTATEN|What you['’]ll need|WHAT YOU['’]LL NEED|What You['’]ll Need|What you need|WHAT YOU NEED|What You Need|You will need|YOU WILL NEED|You['’]ll need|YOU['’]LL NEED|Here['’]s what you need|Shopping list|Shopping List|SHOPPING LIST|Ingrediants)(?:\s+below|\s*\([^()\n]{0,40}\)|,?\s+(?:serves|makes|feeds|for|per)\s+(?:about\s+)?\d+(?:\s+(?!for\b)\p{Ll}+){0,3})?)\s*+(?:[-–—]\s++|[\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}][\x{FE0F}\x{200D}\x{1F3FB}-\x{1F3FF}\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}]*+\s*+)*(?=[\p{Lu}\d¼½¾⅓⅔⅛•✅*✳~-])(?![\p{Lu}][\p{L}]*\s+(?:is|are|and|you|to)\b)"#,
            #"(?<![\p{L}\p{N}])((?:The method|The Method|THE METHOD|Method|METHOD|Instructions|INSTRUCTIONS|Directions|DIRECTIONS|Directons|Preparation|PREPARATION|Steps|STEPS|How to make it|HOW TO MAKE IT|How To Make It|How to make|HOW TO MAKE|How to cook|HOW TO COOK|What to do|WHAT TO DO|What To Do|Here['’]s how to make it|Let['’]s cook|LET['’]S COOK|Instrucciones|INSTRUCCIONES|Preparación|PREPARACIÓN|Elaboración|ELABORACIÓN|Pasos|PASOS|Procedimento|PROCEDIMENTO|Preparazione|PREPARAZIONE|Zubereitung|ZUBEREITUNG)(?:\s+below|\s*\([^()\n]{0,30}\))?)\s*+(?:[-–—]\s*+(?=\p{L})|[\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}][\x{FE0F}\x{200D}\x{1F3FB}-\x{1F3FF}\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}]*+\s*+)+(?=[\p{L}\d\n-])"#,
            #"(?<![\p{L}\p{N}])((?:The method|The Method|THE METHOD|Method|METHOD|Instructions|INSTRUCTIONS|Directions|DIRECTIONS|Directons|Preparation|PREPARATION|Steps|STEPS|How to make it|HOW TO MAKE IT|How To Make It|How to make|HOW TO MAKE|How to cook|HOW TO COOK|What to do|WHAT TO DO|What To Do|Here['’]s how to make it|Let['’]s cook|LET['’]S COOK|Instrucciones|INSTRUCCIONES|Preparación|PREPARACIÓN|Elaboración|ELABORACIÓN|Pasos|PASOS|Procedimento|PROCEDIMENTO|Preparazione|PREPARAZIONE|Zubereitung|ZUBEREITUNG)(?:\s*\([^()\n]{0,30}\))?)(?!\s+(?:IT|It|it|THIS|This)\b)\s+(?=\d{1,2}[.)]\s|(?!Time\b|For\b|On\b|To\b|And\b)\p{Lu})"#,
            #"(?<![\p{L}\p{N}])(For the (?:\p{Lu}[\p{L}'’&-]*+\s+){0,4}?\p{Lu}[\p{L}'’&-]*+)\s*+(?=\n|[\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}][\x{FE0F}\x{200D}\x{1F3FB}-\x{1F3FF}\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}]*+|[\d¼½¾⅓⅔⅛⅜⅝⅞]|[•·▪✅*~-]\s)"#,
            #"(?<![\p{L}\p{N}])(\p{Lu}[\p{L}'’&-]*+(?:[ ]\p{Lu}[\p{L}'’&-]*+){0,3})\s?[\x{1F447}\x{2B07}][\x{FE0F}\x{1F3FB}-\x{1F3FF}]*+\s*+(?=[\d¼½¾⅓⅔⅛⅜⅝⅞])"#,
            #"(?<=[\p{Ll})])\s+(\p{Lu}{2,}(?:\s+\p{Lu}{2,}){1,3}|\p{Lu}{4,})\s+(?=[-•·▪✅]\s)"#,
            #"\s+(?=(?:FULL\s+|THE\s+)?RECIPE\s*(?:\(|BELOW\b))"#,
            #"(?<![\p{L}\p{N}])(METHOD|INSTRUCTIONS|DIRECTIONS|HOW TO MAKE IT|HOW TO MAKE)\s+(?=\p{Ll})"#,
            #"(?<=\S)\s+((?i:prep\s+work|mise\s+en\s+place|before\s+you\s+(?:start|begin)|(?:the\s+)?(?:night|day)\s+before)\s*:)\s*(?=\p{Lu})"#,
            #"\s+(S\s?[&+]\s?P)\s+(?=\p{Lu}\p{Ll})"#,
            #"\s+(ENGLISH(?:\s+VERSION)?|English\s+version|IN\s+ENGLISH|ESPA[ÑN]OL|EN\s+ESPA[ÑN]OL)\b\s*(?:[\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}][\x{FE0F}\x{200D}\x{1F3FB}-\x{1F3FF}\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}]*+)?\s*:?\s*(?=\p{L})"#,
            #"((?i:Serves|Feeds)\s+\d{1,2}(?:\s*[-–]\s*\d{1,2})?)\s+(?=(?!People\b|Persons\b|Adults\b|Servings\b)\p{Lu}\p{Ll}+\s)"#,
            #"\s+(?=(?:[\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}][\x{FE0F}\x{200D}\x{1F3FB}-\x{1F3FF}\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}]*+\s*)?(?:MACROS\b|Macros\s*(?:\(|:|per\b|for\b|exclude)|Nutrition\b|NUTRITION\b|Estimated (?:Calories|Macros)|Tips?\s*:|TIPS?\s*:|Notes?\s*:|NOTES?\s*:|Storage\s*:|HALF THE RECIPE|Recipe Credit|Recipe (?:by|inspired by|from) @|Save this|Save for later|Follow (?:me|for|@|along)|Comment ["“A-Z]{3}|Full [Rr]ecipe (?:is )?(?:on|in|at)|Link in bio|Tag a friend|DM me|Let me know in|Don['’]?t forget to (?:check|save|follow)|Which recipe should|Per (?:serving|portion|bowl|wrap|slice|cup)\b|Whole (?:thing|batch)\s*:))"#,
            #"((?:Makes|Serves|Feeds|Yields)\s+(?:about\s+)?\d{1,2}(?:\s*[-–]\s*\d{1,2})?(?:\s+\p{Ll}+){0,3})\s*[\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}][\x{FE0F}\x{200D}\x{1F3FB}-\x{1F3FF}\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}]*+\s+(?=\p{Lu})"#,
            #"\s+(?=(?:Calories|Protein|Carbs|Fat)\s*:\s*\d)"#,
            #"\s*[•·▪‣◦●▢□☑✅✔➡👉🔸🔹▫◾◽✳➤►▶→➜★☆✦❖◆🟢🔴🟠🟡🟣⚪⚫🔘☐✓➖][\x{FE0F}\x{1F3FB}-\x{1F3FF}]*\s*"#,
            #"(?<![\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}])[ \t]*[\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}][\x{FE0F}\x{200D}\x{1F3FB}-\x{1F3FF}\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}]*+[ \t]*(?=[\d¼½¾⅓⅔⅛⅜⅝⅞])"#,
            #"\s+(?=(?i:step|paso)\s+\d{1,2}\b)"#,
            #",?\s+(?=(?:makes|yields)\s+(?:about\s+|around\s+)?\d{1,2}(?:\s+\p{Ll}{3,})?\s*(?:[.!]|$|\n|#))"#,
            #"(?<!dish)(?<!recipe)(?<!batch)\s+(?=(?i:serves|feeds|servings?\s*:)\s*:?\s*(?:about\s+|around\s+)?\d|(?:Makes|Yields|Yield|Raciones|Porciones|Rinde)\b(?:\s+(?:about|around|enough|for|roughly|approximately|para|unas|unos))*:?\s+\d)"#,
            #"((?i:Serves|Makes|Feeds|Servings|Yields|Yield|Raciones|Porciones|Rinde)\b(?:\s+(?:about|around|enough|for|roughly|approximately|para|unas|unos))*:?\s+\d{1,2}(?:\s*[-–]\s*\d{1,2})?(?:(?:\s+\d/\d|\s?[¼½¾⅓⅔⅛])?\s+(?:cups?|quarts?|pints?|jars?|tazas?)(?=\s+[\d¼½¾⅓⅔⅛]))?)\s*:?\s+(?=[\d¼½¾⅓⅔⅛]|[-•]\s|Ingredients)"#,
            #"(?<=[\p{Ll})])\.(?=\p{Lu}\p{Ll})"#
        ], "P breakRules")
        expectFrozenPatterns(RecipePostCaption.linedRules.map(\.pattern), [
            #"(?i)(?<![\p{L}\p{N}])((?:ingredients?(?:\s+(?:list|needed|below))?|ingrediants|ingredents|ingridients|directons|instuctions|intructions|ingredientes|ingredienti|zutaten|what\s+you(?:['’]ll|\s+will)?\s+need|you(?:['’]ll|\s+will)?\s+need|shopping\s+list|method|instructions|directions|steps|preparation|how\s+to(?:\s+(?:make|cook|prepare)(?:\s+it|\s+this)?)?|here['’]?s\s+how(?:\s+to\s+make\s+it)?|what\s+to\s+do|modo\s+de\s+preparaci[oó]n|preparaci[oó]n|elaboraci[oó]n|instrucciones|pasos|procedimento|preparazione|zubereitung|for\s+the\s+(?!entire\b|whole\b|full\b)[\p{L}][\p{L} '’&-]{1,40}|para\s+(?:la|el|los|las)\s+[\p{L}][\p{L} ]{1,28}|per\s+(?:il|la|lo|l['’])\s*[\p{L}][\p{L} ]{1,28}|f[uü]r\s+(?:die|den|das)\s+[\p{L}][\p{L} -]{1,28})\s*:)(?!\s*\d[\d.,/]*(?:\s*(?:-|–|to|a)\s*\d+)?\s*(?:mins?\b|minut|hours?\b|hrs?\b|hr\b|horas?\b|h\b))\s*(?=\S)"#,
            #"(?<=[\p{Ll})])\.(?=\p{Lu}\p{Ll})"#,
            #"\s+(?=(?:[🍏-🫕][\x{FE0F}\x{1F3FB}-\x{1F3FF}]*\s*){1}[\d¼½¾⅓⅔⅛]+[^.]{2,40}[🍏-🫕]\s*[\d¼½¾⅓⅔⅛])"#
        ], "P linedRules")
        expectFrozenPatterns(RecipePostCaption.listMarks, [
            #" / "#,
            #" | "#,
            #" · "#,
            #" • "#
        ], "P listMarks")
    }

    /// Words no dish is named by alone, and what a name is cut at.
    @Test func frozenRecipePostNames() {
        expectFrozen(RecipePostName.notNames.sorted(), [
            "about|air|at|autumn|bites|boy|bucks|budget|college|cooker|copycat|dad|dairy|dollars|eats|fall|for|free|friendly|fryer|game|girl|gluten|home|instant|",
            "keto|kid|kids|less|life|lover|lovers|mom|over|recreating|season|sheet|slow|spring|story|student|style|summer|than|time|toddler|two|under|vegan|",
            "vegetarian|winter|"
        ], "notNames")
        expectFrozen(RecipePostName.dishTags.sorted(), [
            "bagels|birria|biscuits|bizcocho|blondies|bread|brownie|brownies|burger|burgers|burritos|cake|calzone|carbonara|cheesecake|chilaquiles|chili|chilli|",
            "chowder|churros|cinnamonrolls|cobbler|cookie|cookies|crepes|croquetas|crumble|cupcakes|curry|dal|donuts|doughnuts|dumplings|empanadas|enchiladas|",
            "ensalada|fajitas|flan|focaccia|friedrice|frittata|fudge|galette|galletas|gazpacho|gnocchi|granola|guacamole|gyoza|hummus|icecream|lasagna|lasagne|",
            "lemonade|macarons|margarita|meatballs|meatloaf|muffins|naan|nachos|noodles|omelette|paella|pancakes|pasta|pastel|pho|pie|pizza|quesadillas|quiche|",
            "ramen|risotto|salad|salsa|sandwich|scones|shakshuka|smoothie|sopa|sorbet|soup|sourdough|stew|stirfry|sushi|tacos|tart|tarta|tiramisu|tortilla|waffles|"
        ], "dishTags")
        expectFrozenPatterns(RecipePostName.endings, [
            #"\s*[,.!:;]?\s+(?:ready\s+|done\s+|made\s+)?(?:in|under|at|with|over|for)\s+(?:only\s+|just\s+|about\s+|under\s+|over\s+|less\s+than\s+)*\d{1,3}\s*(?:(?:-|–|to)\s*\d{1,3}\s*)?(?:mins?|minutes?|hours?|hrs?|kcal|cals?|calories|g\s+(?:of\s+)?(?:p|protein|carbs?))\b.*$"#,
            #"\s+[—–-]\s+.*$"#,
            #"\s*(?:\?\?+|\?!|!\?|\|\||//).*$"#,
            #"\s+[|/•·]\s+.*$"#,
            #"\s*[(\[][^()\[\]]*[)\]]?\s*$"#,
            #"\s*[,.!:;]*\s+(?:serves|feeds|makes|serving)\s+\d.*$"#,
            #"\s*[,.!:;]?\s+\d{1,3}\s*(?:-|–)?\s*(?:mins?|minutes?|hours?|hrs?|kcal|cals?|calories)\b.*$"#,
            #"\s*[,.!:;]?\s+\d{1,3}\s*g\s+(?:of\s+)?(?:p|protein|carbs?)\b.*$"#,
            #"\s+(?:in|under)\s+(?:only\s+|just\s+|about\s+)?\d{1,3}\s*(?:mins?|minutes?|calories|cals?)\b.*$"#,
            #"\s*,?\s+no\s+[\p{L}-]+\s+(?:needed|required|necessary)\b.*$"#,
            #"\s*,\s+(?:the|a)\s+(?:only|best|perfect|ultimate|\p{L}+est)\b.*$"#,
            #"\s+for\s+(?:my|all|you|your|rainy|busy|cold|lazy|chilly|cozy|fall|winter|summer|sick|hungry|date|game|weeknights?|meal\s+prep)\b.*$"#,
            #"\s+@.*$"#,
            #"\s*[,:]?\s+(?:part|pt\.?|ep\.?|episode|day|vol\.?)\s*\d+.*$"#,
            #"\s+at\s+home$"#,
            #"\s+recipe$"#
        ], "Y endings")
        expectFrozenPatterns(RecipePostName.hooks, [
            #"\bthe\s+(?:best|easiest|creamiest|fluffiest|crispiest|juiciest|quickest|simplest|viral|famous|perfect|ultimate|\p{L}+iest)\s+((?:[\p{L}'’&-]+\s+){0,4}?[\p{L}'’&-]+?)\s+(?:recipes?|ever|you['’]?ll|you['’]?ve|you\s+will|you\s+can|i['’]?ve|on\s+the|in\s+the|out\s+there|of\s+your)\b"#,
            #"^(?:who|anyone|anybody)\s+(?:else\s+)?(?:wants?|needs?|loves?|is\s+craving|craving)\s+(.+?)\W*$"#,
            #"^(?:let['’]?s|we['’]?re|i['’]?m|today\s+(?:we['’]?re|i['’]?m))\s+(?:make|making|cook|cooking)\s+(.+?)(?:\s+(?:at\s+home|together|tonight|today|with\s+me).*)?\W*$"#,
            #"^(?:ok(?:ay)?|omg|so|wow|guys|y['’]?all)?,?\s*(?:this|these)\s+((?:[\p{L}'’&-]+\s+){0,4}?[\p{L}'’&-]+)\s+(?:is|are|was|were|will|has|have|had|lives?|changed|saved|broke|hits?|tastes?|deserves?|came|went|got|just|might)\b"#,
            #"\b(?:try|need|needs|make|love|crave|craving)\s+(?:this|these|my|our)\s+((?:[\p{L}'’&-]+\s+){0,4}?[\p{L}'’&-]+)(?:\s+(?:in\s+your|on\s+repeat|right\s+now|asap|tonight|this\s+week|every|all|so|it['’]?s|before|and|for)\b.*|\W*)$"#
        ], "Y hooks")
        expectFrozenPatterns([RecipePostName.clause, RecipePostName.hookOpening, RecipePostName.hookWords], [
            #"\s+(?:that|which|made\s+with|like\s+(?:my|mom|mum|grandma|nonna)|you\s+(?:need|have|will|can)|i\s+(?:make|made|can|could|eat))\b.*$"#,
            #"^(?:the\s+(?:best|\p{L}+est)|run\s+don|stop\s+scrolling|pov|wait\s+(?:for|till|until))\b"#,
            #"^(?:(?:a|an|the|my|our|some|more|big|huge|full|whole|giant|another|easy|best|easiest|simple|viral|famous|homemade|plate|bowl|batch|pan|tray|pot|slice|of|new|favou?rite|absolute)\s+)+"#
        ], "Y patterns")
        expectFrozenPatterns([RecipePostName.hanging, RecipePostName.menu], [
            #"(?<!\bmade)\s+(?:in|under|at|with|for|only|just|about|and|or|of|by|on|from|ready|the|a|an)$"#,
            #"\b(?:meal\s+prep|dinners|lunches|breakfasts|recipes|ideas|sides|desserts|for\s+the\s+week|what\s+i\s+eat)\b"#
        ], "Y morePatterns")
    }

    /// How a line is typed, put the way the readers take it.
    @Test func frozenRecipeLineForms() {
        expectFrozen(RecipeLineForms.tagLeads.sorted(), [
            "con|de|el|la|las|los|of|some|the|with|your|"
        ], "tagLeads")
        expectFrozen(RecipeLineForms.describers.sorted(), [
            "big|black|boneless|brown|chocolate|chopped|cooked|dark|diced|dried|dry|extra|fat-free|fresh|frozen|grated|greek|green|ground|large|light|low-fat|",
            "medium|melted|minced|organic|plain|raw|red|ripe|salted|shredded|skinless|sliced|small|smoked|softened|strong|unsalted|vanilla|virgin|white|whole|",
            "yellow|"
        ], "describers")
        expectFrozenPatterns([RecipeLineForms.tag, RecipeLineForms.link, RecipeLineForms.bracketed, RecipeLineForms.leaders, RecipeLineForms.pictured, RecipeLineForms.bold, RecipeLineForms.picturedByEye, RecipeLineForms.lettered], [
            #"^#(\p{L}[\p{L}\p{N}_]*)([.,;:)!]*)$"#,
            #"\[([^\[\]\n]{1,80})\]\([^()\s]{0,300}\)"#,
            #"^(\W{0,3}[\d½¼¾⅓⅔⅛][^\[\]]{0,40})\[(\p{L}[^\[\]]{1,40})\]"#,
            #"^(\W{0,3}\p{L}[^.…\d]{0,40}?)\s?:?(?:(?:\s?[.…]){2,}|…|\s\.)\s?((?:\d|[½¼¾⅓⅔⅛])[^.…]{0,24})$"#,
            #"^\W{0,2}?([\x{1F300}-\x{1FAFF}]\x{FE0F}?)\s?[-–—:]?\s?(?:[x×]\s?)?((?:\d|[½¼¾⅓⅔⅛])[\d\s./½¼¾⅓⅔⅛]*)\s?(\p{L}{0,12})\.?$"#,
            #"(?:\*\*|__|`)([\d½¼¾⅓⅔⅛][^*_`\n]{0,40}?)(?:\*\*|__|`)(?=\s*\p{L})"#,
            #"^\W{0,2}?([\x{1F300}-\x{1FAFF}]\x{FE0F}?)\s?[-–—:]?\s?((?:an?\s)?(?:pinch|dash|handful|splash|drizzle|knob|squeeze|sprinkle|pizca|chorrito|puñado))$"#,
            #"^\(?[a-z]\)\s+(?=[\d½¼¾⅓⅔⅛])"#
        ], "FM patterns")
        expectFrozenPatterns([RecipeLineForms.wideGap, RecipeLineForms.field], [
            #"(?<=\S)(?:[ \x{00A0}]{5,}|\t+)(?=\S)"#,
            #"^[\p{L}][\p{L} ]{1,24}:\s*\S|^(?:from|by)\s"#
        ], "FM fields")
    }

    /// What a site's page says around a post.
    @Test func frozenRecipeSiteLines() {
        expectFrozen(RecipeSiteLines.buttons.sorted(), [
            "about|activity|add a comment|add comment|careers|comentarios|comment|comments|company|compartir|copy link|download|explorar|explore|follow|followers|",
            "following|for you|friends|get app|help|home|iniciar sesion|instagram|keyboard shortcuts|like|likes|live|log in|log in to comment|",
            "log in to follow creators|log in to see posts|login|me gusta|messages|more videos|newsroom|open app|original audio|para ti|privacy|profile|program|",
            "reels|registrarse|replies|reply|report|save|search|see more|seguir|send|share|shop|show more|sign up|siguiendo|sponsored|terms|terms & policies|",
            "tiktok|upload|use app|view all comments|view more|view replies|watch in app|you may like|"
        ], "buttons")
        expectFrozenPatterns([RecipeSiteLines.counts, RecipeSiteLines.handle, RecipeSiteLines.sound], [
            #"^\d[\d.,]*\s*[KMkm]?$"#,
            #"^@?[A-Za-z0-9]+(?:[._][A-Za-z0-9]+)+$"#,
            #"^(?:original\s+(?:sound|audio)|sonido\s+original)\b.*$"#
        ], "X patterns")
    }

    /// The shapes of a sized package, and the foods a noun counts.
    @Test func frozenRecipeLineMeasures() {
        expectFrozen(RecipeLineMeasures.nounFoods.map { "\($0.key.rawValue)=\($0.value.sorted().joined(separator: ","))" }.sorted(), [
            "cob=corn|cube=bouillon,broth,ice,stock|ear=corn|head=broccoli,cabbage,cauliflower,garlic,lettuce|heart=celery,lettuce,romaine|rib=celery|",
            "strip=bacon,jerky,nori,pepper|"
        ], "nounFoods")
        expectFrozen(RecipeLineMeasures.citrusSlips.map { "\($0.key)=\($0.value)" }.sorted(), [
            "lemin=lemon|lemmon=lemon|line=lime|"
        ], "citrusSlips")
        expectFrozen(RecipeLineMeasures.piecesWithNoLabel.map(\.rawValue).sorted(), [
            "ball|bar|cube|loaf|log|sheet|"
        ], "piecesWithNoLabel")
        expectFrozenPatterns([RecipeLineMeasures.size, RecipeLineMeasures.sizeUnits, RecipeLineMeasures.otherSize, RecipeLineMeasures.sizeWord, RecipeLineMeasures.citrus], [
            #"(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*\d+(?:\.\d+)?)?"#,
            #"(fl\.?\s*oz|fluid\s+ounces?|ounces?|oz|grams?|g|kg|kilograms?|pounds?|lbs?|ml|milliliters?|millilitres?|l|liters?|litres?)"#,
            #"(?:\s*/\s*[\d./\s]+(?:fl\s*oz|oz|g|kg|ml|lbs?|l|pints?)\b(?:\s*\d+\s*oz\b)?)?"#,
            #"(?:(?:small|large|medium|big|standard|regular|whole|full)\s+)?"#,
            #"(lemm?ons?|lemins?|limes?|lines?|oranges?|grapefruits?|clementines?|mandarins?)"#
        ], "Q patterns")
        expectFrozenPatterns(RecipeLineMeasures.shapes.map(\.pattern), [
            #"^((?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?))\s*[x×]?\s*\(\s*(?:about|approx\.?|approximately|~)?\s*(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*\d+(?:\.\d+)?)?\s*-?\s*(fl\.?\s*oz|fluid\s+ounces?|ounces?|oz|grams?|g|kg|kilograms?|pounds?|lbs?|ml|milliliters?|millilitres?|l|liters?|litres?)\b\.?[^()]{0,24}\)\s*(?:(?:small|large|medium|big|standard|regular|whole|full)\s+)?(?:(containers|container|envelopes|envelope|packages|cartons|package|packets|pouches|punnets|sachets|sleeves|blocks|carton|loaves|packet|punnet|sachet|scoops|sheets|sleeve|balls|block|boxes|cubes|loafs|packs|pouch|scoop|sheet|tubes|bags|ball|bars|boxs|cans|cube|jars|loaf|logs|pack|pkgs|pkts|tins|tube|tubs|bag|bar|box|can|jar|log|pkg|pkt|tin|tub)\b\.?\s*)?(?:of\s+)?(.+)$"#,
            #"^(\d+)\s*[x×]\s*(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*\d+(?:\.\d+)?)?\s*-?\s*(fl\.?\s*oz|fluid\s+ounces?|ounces?|oz|grams?|g|kg|kilograms?|pounds?|lbs?|ml|milliliters?|millilitres?|l|liters?|litres?)\b\.?(?:\s*/\s*[\d./\s]+(?:fl\s*oz|oz|g|kg|ml|lbs?|l|pints?)\b(?:\s*\d+\s*oz\b)?)?\s+(?:(?:small|large|medium|big|standard|regular|whole|full)\s+)?(?:(containers|container|envelopes|envelope|packages|cartons|package|packets|pouches|punnets|sachets|sleeves|blocks|carton|loaves|packet|punnet|sachet|scoops|sheets|sleeve|balls|block|boxes|cubes|loafs|packs|pouch|scoop|sheet|tubes|bags|ball|bars|boxs|cans|cube|jars|loaf|logs|pack|pkgs|pkts|tins|tube|tubs|bag|bar|box|can|jar|log|pkg|pkt|tin|tub)\b\.?\s+)?(?:of\s+)?(.+)$"#,
            #"^(\d+)\s+(?:[-–]\s*)?(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*\d+(?:\.\d+)?)?\s*-?\s*(fl\.?\s*oz|fluid\s+ounces?|ounces?|oz|grams?|g|kg|kilograms?|pounds?|lbs?|ml|milliliters?|millilitres?|l|liters?|litres?)\b\.?(?:\s*/\s*[\d./\s]+(?:fl\s*oz|oz|g|kg|ml|lbs?|l|pints?)\b(?:\s*\d+\s*oz\b)?)?\s*-?\s*(?:(?:small|large|medium|big|standard|regular|whole|full)\s+)?(containers|container|envelopes|envelope|packages|cartons|package|packets|pouches|punnets|sachets|sleeves|blocks|carton|loaves|packet|punnet|sachet|scoops|sheets|sleeve|balls|block|boxes|cubes|loafs|packs|pouch|scoop|sheet|tubes|bags|ball|bars|boxs|cans|cube|jars|loaf|logs|pack|pkgs|pkts|tins|tube|tubs|bag|bar|box|can|jar|log|pkg|pkt|tin|tub)\b\.?\s+(?:of\s+)?(.+)$"#,
            #"^(\d+)\s+(\d+(?:\.\d+)?)(?:-\s*|)(fl\.?\s*oz|fluid\s+ounces?|ounces?|oz|grams?|g|kg|kilograms?|pounds?|lbs?|ml|milliliters?|millilitres?|l|liters?|litres?)\b\.?(?=\s)()\s+(?:of\s+)?(.+)$"#,
            #"^()(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*\d+(?:\.\d+)?)?\s*-?\s*(fl\.?\s*oz|fluid\s+ounces?|ounces?|oz|grams?|g|kg|kilograms?|pounds?|lbs?|ml|milliliters?|millilitres?|l|liters?|litres?)\b\.?(?:\s*/\s*[\d./\s]+(?:fl\s*oz|oz|g|kg|ml|lbs?|l|pints?)\b(?:\s*\d+\s*oz\b)?)?\s*-?\s*(?:(?:small|large|medium|big|standard|regular|whole|full)\s+)?(containers|container|envelopes|envelope|packages|cartons|package|packets|pouches|punnets|sachets|sleeves|blocks|carton|loaves|packet|punnet|sachet|scoops|sheets|sleeve|balls|block|boxes|cubes|loafs|packs|pouch|scoop|sheet|tubes|bags|ball|bars|boxs|cans|cube|jars|loaf|logs|pack|pkgs|pkts|tins|tube|tubs|bag|bar|box|can|jar|log|pkg|pkt|tin|tub)\b\.?\s+(?:of\s+)?(.+)$"#,
            #"^((?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?))\s+(?:(?:small|large|medium|big|standard|regular|whole|full)\s+)?(containers|container|envelopes|envelope|packages|cartons|package|packets|pouches|punnets|sachets|sleeves|blocks|carton|loaves|packet|punnet|sachet|scoops|sheets|sleeve|balls|block|boxes|cubes|loafs|packs|pouch|scoop|sheet|tubes|bags|ball|bars|boxs|cans|cube|jars|loaf|logs|pack|pkgs|pkts|tins|tube|tubs|bag|bar|box|can|jar|log|pkg|pkt|tin|tub)\b\.?\s*\(\s*(?:about|approx\.?|approximately|~)?\s*(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*\d+(?:\.\d+)?)?\s*-?\s*(fl\.?\s*oz|fluid\s+ounces?|ounces?|oz|grams?|g|kg|kilograms?|pounds?|lbs?|ml|milliliters?|millilitres?|l|liters?|litres?)\b\.?[^()]{0,24}\)\s*(?:of\s+)?(.+)$"#,
            #"^((?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?))\s+(?:(?:small|large|medium|big|standard|regular|whole|full)\s+)?(containers|container|envelopes|envelope|packages|cartons|package|packets|pouches|punnets|sachets|sleeves|blocks|carton|loaves|packet|punnet|sachet|scoops|sheets|sleeve|balls|block|boxes|cubes|loafs|packs|pouch|scoop|sheet|tubes|bags|ball|bars|boxs|cans|cube|jars|loaf|logs|pack|pkgs|pkts|tins|tube|tubs|bag|bar|box|can|jar|log|pkg|pkt|tin|tub)\b\.?\s+(?:of\s+)?([^(),]+?)\s*(?:\(|,)\s*(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*\d+(?:\.\d+)?)?\s*-?\s*(fl\.?\s*oz|fluid\s+ounces?|ounces?|oz|grams?|g|kg|kilograms?|pounds?|lbs?|ml|milliliters?|millilitres?|l|liters?|litres?)\b\.?\s*(?:each)?\)?([^()]{0,40})$"#
        ], "Q shapes")
        expectFrozenPatterns([RecipeLineMeasures.pieceNouns, RecipeLineMeasures.ofAll, RecipeLineMeasures.ofEach], [
            #"\b(?:fill?ets?|steaks?|breasts?|chops?|cutlets?|patt(?:y|ies)|portions?|escalopes?|medallions?|loins?|burgers?|filetes?|pechugas?)\b"#,
            #"\b(?:total|in\s+all|altogether|combined|in\s+total|en\s+total)\b"#,
            #"\b(?:each|per|apiece|cada\s+un[oa])\b"#
        ], "Q pieces")
        expectFrozenPatterns([RecipeLineMeasures.labelledBlocks], [
            #"\b(?:tofu|tempeh|cheese|cheddar|feta|halloumi|paneer|mozzarella|butter|seitan|queso|mantequilla)\b"#
        ], "Q labelled")
    }

    /// Foods a list with no heading opens on.
    @Test func frozenRecipeLineReading() {
        expectFrozen(PastedRecipeReader.bracketSizes.sorted(), [
            "about|approx|approximately|big|cooked|drained|each|half|heaped|large|level|medium|rounded|small|uncooked|whole|x|"
        ], "bracketSizes")
        expectFrozen(RecipeLineReading.plainFirstFoods.sorted(), [
            "bread|butter|cooking spray|eggs|ice|oil|olive oil|pepper|rice|salt|salt and pepper|water|"
        ], "plainFirstFoods")
        expectFrozenPatterns([RecipeLineReading.foodHeadings, RecipeNameLine.seriesNumber, RecipeLineReading.timeHeading, RecipeNameLine.asked], [
            #"^\W*(?:(?:optional\s+)?toppings?(?:\s+ideas)?|topping\s+options|garnish(?:es)?|serve\s+(?:it\s+)?with|to\s+serve|to\s+finish|for\s+serving|guarnicion|acompanamiento)\W*$"#,
            #"\b(?:no\.|number|part|day|week|ep\.?|episode|vol\.?|#)\s*\d{1,3}$"#,
            #"^\W*(?:the\s+)?(?:night|day)\s+before\W*$|^\W*(?:in\s+the\s+(?:morning|evening)|the\s+next\s+(?:day|morning)|(?:the\s+)?day\s+of|to\s+bake|to\s+cook|when\s+ready\s+to\s+(?:bake|cook|eat|serve))\W*$"#,
            #"\b(?:let\s+me\s+know|tell\s+me\s+(?:if|what|how|in)|send\s+me\s+(?:a|your)|tag\s+me|dm\s+me|would\s+you\s+(?:make|try|eat)|who(?:['’]s|\s+is)\s+making)\b|^(?:if|when)\s+(?:any(?:body|one)|you\s+(?:make|try))\b|\b(?:avisadme|dime\s+si|cu[eé]ntame)\b"#
        ], "Z patterns")
        expectFrozenPatterns([RecipeNameLine.saidOf, RecipeNameLine.greeting], [
            #"^(?:with|without|ready|no|not|made|served|topped|under|only|just|in|for|and|so|but|plus|that|which|heavy|crispy\s+in|con|sin|listo|lista)\b|^\p{L}+(?:ed|ing)\s+(?:with|in|by|from|for)\b"#,
            #"^(?:(?:hey|hi|hiya|hello|howdy|ok|okay|hola|buenas)\b[\s,!.]*)(?:(?:guys|friends|everyone|everybody|all|y['’]?all|there|again|folks|fam|team|foodies|chicos|chicas|amigos|a\s+todos)\b[\s,!.]*)?(?:here['’]?s|here\s+(?:is|are)|aqui\s+(?:va|esta|teneis))?[\s,!.]*$|^here(?:['’]?s|\s+is|\s+are)$"#
        ], "Z saidOf")
        expectFrozenPatterns([PastedRecipeReader.numberedHeading, RecipeTextPreparation.weekday], [
            #"^\W*(?!(?i:step|paso|day)\b)\p{L}{3,}\s+\d{1,2}(?:\s*[-–—]\s+|\s*:\s*)\p{L}[^.!?]*$"#,
            #"^\W*(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|lunes|martes|miercoles|jueves|viernes|sabado|domingo)\b"#
        ], "Z round8")
    }

    /// What a recipe card says of its times.
    @Test func frozenRecipeTimesCard() {
        expectFrozen(RecipeTimesCard.labels, [
            "prep|preparation|cook|cooking|oven|total|rest|resting|chill|chilling|active|inactive|hands-on|hands on|ready in|ready|bake|baking|additional|",
            "marinating|marinate|rise|rising|proofing|soak|soaking|freeze|freezing|cooling|time|duration|takes|preparacion|coccion|elaboracion|tiempo|reposo|",
            "horneado|listo en|"
        ], "labels")
        expectFrozen(RecipeTimesCard.difficulties.sorted(), [
            "a challenge|advanced|beginner|dairy free|dairy-free|difficult|dificil|easy|egg-free|facil|gluten free|gluten-free|hard|intermedia|intermediate|keto|",
            "low carb|low-carb|media|medium|moderate|more effort|muy facil|nut free|nut-free|paleo|simple|sin gluten|super easy|vegan|vegana|vegetarian|",
            "vegetariano|very easy|"
        ], "difficulties")
        expectFrozen(RecipeTimesCard.facts.sorted(), [
            "author|autor|categoria|category|cocina|cost|course|cuisine|diet|difficulty|dificultad|level|skill|skill level|"
        ], "facts")
        expectFrozen(RecipeTimesCard.servingsLabels.sorted(), [
            "makes|porciones|portions|raciones|serves|servings|yield|"
        ], "servingsLabels")
        expectFrozenPatterns([RecipeTimesCard.time], [
            #"(?:about\s|approx\.?\s|around\s|under\s|~\s?)?\d[\d./½¼¾]*(?:\s?(?:-|–|to|a)\s?\d[\d./½¼¾]*)?(?:\s\d/\d)?\s?(?:mins?|minutes?|minutos?|hours?|hrs?|hr|h|horas?|m|days?|dias?)\b\.?(?:\s?(?:,|and|y)?\s?\d{1,2}(?:\s?(?:-|–)\s?\d{1,2})?\s?(?:mins?|minutes?|minutos?|m)\b\.?)?(?:\s?(?:plus|\+|y|and)\s[\p{L}\d\s]{2,40})?"#
        ], "K patterns")
        expectFrozenPatterns([RecipeTimesCard.madeValue, RecipeTimesCard.servingsCount], [
            #"^(?:(?:about|approx\.?|approximately|around|roughly|unos|unas|~)\s*(?:\d|[½¼¾⅓⅔⅛])[\d\s./½¼¾⅓⅔⅛–-]*(?:\s?\p{L}+){0,2}|(?:\d|[½¼¾⅓⅔⅛])[\d\s./½¼¾⅓⅔⅛–-]*\s?(?:cups?|quarts?|pints?|oz|ounces?|lbs?|pounds?|g|kg|ml|l|lit(?:er|re)s?|dozen|doz|tazas?))\W*$"#,
            #"^\d{1,2}(?:\s?[-–]\s?\d{1,2})?(?:\s\p{L}+)?$"#
        ], "K made")
    }

    /// What a dish is cooked in, beside what it is.
    @Test func frozenRecipePartWater() {
        expectFrozen(RecipePartLinker.wateryWords.sorted(), [
            "liquid|water|"
        ], "wateryWords")
    }

    /// What stands between two amounts of one food.
    @Test func frozenRecipeTwoAmounts() {
        expectFrozen(RecipeTwoAmounts.packages.sorted(), [
            "bag|bags|block|blocks|bottle|bottles|box|boxes|brick|bricks|can|cans|carton|cartons|container|containers|jar|jars|log|logs|pack|package|packages|",
            "packet|packets|packs|pkg|pouch|pouches|tin|tins|tub|tubs|"
        ], "packages")
        expectFrozen(RecipeTwoAmounts.shapeWords.sorted(), [
            "knob|knobs|pat|pats|stick|sticks|"
        ], "shapeWords")
        expectFrozen(RecipeTwoAmounts.countsOfFood.sorted(), [
            "bulb|bulbs|bunch|bunches|sprig|sprigs|"
        ], "countsOfFood")
        expectFrozen(RecipeTwoAmounts.doneOpeners.sorted(), [
            "a|apiece|broken|cada|cut|each|en|in|into|kept|left|pelada|pelado|per|picada|picado|torn|total|"
        ], "doneOpeners")
        expectFrozen(RecipeTwoAmounts.doneWords.sorted(), [
            "and|fine|large|off|on|only|or|part|parts|skin|small|thick|thin|white|"
        ], "doneWords")
        expectFrozenPatterns([RecipeTwoAmounts.joiner, RecipeTwoAmounts.adds], [
            #"^\s*([/|=≈~;,–—-]|\b(?:or|o|aka|a\.k\.a\.|equals?|equal\s+to|is)\b)?\s*(\(|\[)?\s*((?:about|approx(?:imately|\.)?|around|roughly|circa|ca\.?|~|≈|=)\s*)?(?=\d)"#,
            #"^\s*(?:\+|&|plus\b|and\b|y\b|m[aá]s\b)"#
        ], "O patterns")
        expectFrozenPatterns([RecipeTwoAmounts.weight], [
            #"(?:about\s+|approx\.?\s+|~\s*)?\d+(?:[.,]\d+)?\s?(?:g|gr|grs|grams?|gramos?|kg|kilos?|oz|ounces?|lbs?|pounds?)\b\.?"#
        ], "O weight")
        expectFrozenPatterns([RecipeTwoAmounts.eachOne], [
            #"^(?:each(?:\s+one)?|apiece|per\s+(?:piece|item|one)|a\s+piece|cada\s+un[oa])\b"#
        ], "O eachPattern")
    }

    /// What ends no sentence of a method, and what is no step of its own.
    @Test func frozenRecipeMethodSteps() {
        expectFrozen(RecipeMethodSteps.unfinished.sorted(), [
            "a|an|and|are|as|at|be|but|by|con|de|el|en|for|from|i|in|into|is|it|la|las|los|of|on|onto|or|para|plus|should|the|then|to|un|una|until|will|with|y|you|",
            "your|"
        ], "unfinished")
        expectFrozen(RecipeMethodSteps.abbreviations.sorted(), [
            "approx|aprox|c|ca|cda|cdas|cdita|cditas|cdta|cdtas|deg|dr|e.g|eg|etc|f|fl|g|gal|gr|h|hr|hrs|i.e|ie|in|incl|kg|l|lb|lbs|lg|med|min|mins|ml|mr|mrs|no|",
            "nr|opt|oz|ozs|pkg|pkt|pt|qt|sec|secs|sm|st|t|tb|tbs|tbsp|tbsps|temp|tsp|tsps|ud|uds|vs|"
        ], "abbreviations")
        expectFrozenPatterns([RecipeMethodSteps.remark, RecipeMethodSteps.hanging, RecipeMethodSteps.leading, RecipeMethodSteps.clause], [
            #"^(?:(?:but|and|so|just|also|again|please)[,\s]+)?(?:be\s+(?:careful|sure|gentle|patient)|careful|carefully\s+not|make\s+sure|don['’]?t|do\s+not|never|avoid|try\s+not|no\s+need|remember|note\s+that|trust\s+me|keep\s+in\s+mind|(?:it|they)(?:['’](?:s|ll|re|d)|\s+(?:should|will|may|might|can|could|must|is|are|won['’]?t|shouldn['’]?t|does|do|looks?|needs?|gets?|tastes?|helps?|makes?|turns?|takes?)\b)|(?:this|that|these|those)(?:['’](?:s|ll)|\s+(?:should|will|may|might|can|is|are|was|helps?|makes?|gives?|keeps?|allows?|prevents?|ensures?|takes?|step|way|part|adds?|brings?)\b)|(?:you|we)(?:['’](?:ll|re|d|ve)|\s+(?:want|should|will|may|might|can|could|don['’]?t|need|know|just)\b)|there\s+(?:should|will|may|might)|when\s+(?:making\s+(?:mine|this|these|it)|i)\b|the\s+[\p{L}-]+(?:\s+[\p{L}-]+)?\s+(?:should|will|may|might|won['’]?t|shouldn['’]?t)\b|i\s|i['’]|my\s|no\s+[\p{L}]+\s+(?:needed|required)|cuidado|ten\s+cuidado|aseg[uú]rate|no\s+(?:lo|la|los|las|te|se)\b|debe(?:n|r[ií]an?)?\b|quedar[aá]n?\b|recuerda\b|procura\b|as[ií]\s+)"#,
            #"^\p{L}+(?:\s\p{L}+){0,3}\s(?:with|in|into|using|con)$|^(?:add|with|frost\s+with|top\s+with|anadir)$"#,
            #"(?:^|\s)(?:add|combine|stir\s+in|toss\s+in|fold\s+in|beat\s+in|whisk\s+in|top\s+with|toss\s+with|mix\s+in|frost\s+with|layer\s+with|(?<!blend\s)(?<!mix\s)together)\s*:$|(?:^|[.!,]\s+|\b(?:meanwhile|then|next|now|and|also|finally|to)\s+)(?<=\S\s)(?:mix|blend|whisk)\s*:$"#,
            #"^(?:at\s+this\s+(?:stage|point)\b|optionally\b|meanwhile\b|afterwards?\b|finally\b,?|once\s+(?:the|it|they|all|your)\b|when\s+(?:the|it|they|your)\b|(?:into|in|on|over|to)\s+(?:the|a|an|your|another)\s[^,.;:]{2,40},\s)"#
        ], "E patterns")
        expectFrozenPatterns([RecipeMethodSteps.servedLast], [
            #"\b(?:for\s+(?:the\s+)?(?:top|topping|serving|garnish|decoration|decorating)|to\s+(?:serve|top|garnish|decorate|finish)|on\s+top|para\s+(?:servir|decorar))\W*$"#
        ], "E round9")
    }

    /// How a line that tells the cook to do something opens.
    @Test func frozenRecipeInstruction() {
        expectFrozen(RecipeLineKind.instructionVerbs.sorted(), [
            "adjust|agrega|amasa|anade|bake|baste|bate|blend|boil|butterfly|calienta|caramelize|check|cocina|coloca|cook|core|corta|crimp|crumble|cubre|decorate|",
            "deja|dock|dredge|drop|echa|ensure|escurre|flatten|fluff|frie|frost|fry|glaze|grill|halve|hierve|hornea|hull|ice|incorpora|invert|licua|lower|mark|mezcla|",
            "monitor|pela|pica|pon|position|pound|precalienta|prick|process|proof|prove|pulse|punch|push|quarter|raise|refrigerate|reheat|rehydrate|remueve|reparte|",
            "reserva|reserve|retira|rise|rub|score|seal|shake|sift|sirve|skewer|smear|smooth|soak|sofrie|spatchcock|split|sprinkle|stack|steep|stretch|stuff|",
            "submerge|take|temper|tenderize|thread|tie|tip|tritura|truss|tuck|turn|twist|uncover|unmold|vierte|wait|watch|"
        ], "instructionVerbs")
        expectFrozen(RecipeLineKind.eitherVerbs.sorted(), [
            "bake|bate|beat|blend|boil|brown|brush|butterfly|char|chill|chop|coat|cocina|combine|cook|cool|core|corta|cover|crack|cream|crumble|crush|cubre|cure|",
            "cut|dice|dip|dock|dress|drizzle|drop|dust|eat|fill|finish|first|form|freeze|frost|fry|garnish|glaze|grate|grill|halve|ice|in|keep|lay|layer|line|load|",
            "lower|make|mark|mash|melt|mezcla|mince|next|once|pat|peel|pica|pit|plate|pound|press|process|proof|puree|quarter|raise|reserva|reserve|rest|rise|",
            "roast|roll|rub|scoop|score|season|set|shake|shape|shred|slice|smooth|soften|split|spoon|spread|sprinkle|squeeze|stack|start|steam|steep|stuff|taste|",
            "then|tip|to|toast|top|turn|warm|whip|wrap|"
        ], "eitherVerbs")
        expectFrozen(RecipeLineKind.instructionFollowers.sorted(), [
            "a|again|all|an|and|another|around|at|between|bien|both|bowl|briefly|by|con|down|durante|each|el|en|everything|for|from|gently|half|hasta|if|in|into|",
            "it|la|las|lightly|los|not|off|on|one|onto|out|over|pan|por|slowly|that|the|them|then|these|this|those|through|til|till|to|todo|together|until|up|w|w/|",
            "well|with|your|"
        ], "instructionFollowers")
        expectFrozen(RecipeLineKind.saltingVerbs.sorted(), [
            "butter|flour|oil|pepper|salt|"
        ], "saltingVerbs")
        expectFrozen(RecipeLineKind.saltingFollowers.sorted(), [
            "all|both|each|generously|it|lightly|the|them|well|your|"
        ], "saltingFollowers")
        expectFrozen(RecipeLineKind.neverFoods.sorted(), [
            "bake|boil|chill|combine|cook|cool|cover|eat|fill|finish|freeze|keep|lower|make|raise|rest|set|start|taste|turn|warm|wrap|"
        ], "neverFoods")
        expectFrozenPatterns([RecipeLineKind.order, RecipeLineKind.served], [
            #"^[^\d:]{2,80}?,\s+then\s+\p{L}"#,
            #"^\p{L}+(?:\s(?:and|&|\+|y)\s\p{L}+(?:\s\p{L}+){0,2}|\s\p{L}+)?\s*(?:,[\p{L}\s,]{0,24}\s*|\(\s*)?(?:to\s+(?:serve|taste|garnish|finish|top|decorate|drizzle|dust|sprinkle|grease|fry|spread)|for\s+(?:the\s+)?(?:top|topping|serving|garnish|dusting|greasing|frying|tin|pan|drizzling|sprinkling|rolling|table|plate)|al\s+gusto|para\s+(?:servir|decorar|acompanar)|optional|opcional)\b[^.]{0,20}$"#
        ], "I patterns")
        expectFrozenPatterns([RecipeLineKind.topping], [
            #"^(?:top(?:\s+(?:it\s+)?(?:up|off))?|finish|float)\s+with\s+(?=\S)"#
        ], "I topping")
    }

    /// How an instruction says what an ingredient is made of.
    @Test func frozenRecipeMadeFoods() {
        expectFrozen(RecipeMadeFoods.verbs.sorted(), [
            "asa|bake|bate|blend|blitz|boil|brown|caramelise|carameliza|caramelize|char|chop|cocina|cook|corta|crumble|crush|cube|cuece|cut|dehydrate|derrite|dice|",
            "fry|funde|grate|grill|grind|heat|hierve|hornea|licua|machaca|mash|melt|mince|muele|peel|pela|pica|process|pulse|puree|ralla|reduce|roast|shred|simmer|",
            "slice|smash|soak|steam|strain|tear|toast|tritura|tuesta|whip|"
        ], "verbs")
        expectFrozen(RecipeMadeFoods.fillers.sorted(), [
            "a|about|an|bag|bags|bar|bars|best|big|block|blocks|box|buen|buena|can|cans|chunk|chunks|coarsely|cup|cups|de|decent|down|el|favorite|favourite|few|",
            "finely|four|fresh|g|gently|good|grams|great|handful|high|kg|la|large|las|lata|latas|lb|los|medium|ml|nice|of|off|one|ounces|out|oz|piece|pieces|",
            "quality|ripe|roughly|small|some|standard|tableta|tabletas|tbsp|the|three|tin|tins|trozo|trozos|tsp|tu|two|un|una|unas|unos|up|whole|your|"
        ], "fillers")
        expectFrozen(RecipeMadeFoods.ends.sorted(), [
            "a|about|after|al|and|as|at|before|between|bien|by|con|despues|durante|en|for|from|gently|hasta|if|in|into|luego|not|o|on|onto|or|over|para|por|slowly|",
            "so|sobre|then|through|till|to|under|until|using|very|well|when|while|with|y|"
        ], "ends")
        expectFrozen(RecipeMadeFoods.notFoods.sorted(), [
            "agua|all|bandeja|blender|bol|bowl|cazo|dish|everything|horno|ingredient|ingredientes|ingredients|it|jar|mezcla|mix|mixture|mold|olla|oven|pan|pot|",
            "processor|remaining|rest|resto|sarten|saucepan|sheet|skillet|them|these|this|todo|todos|tray|water|"
        ], "notFoods")
        expectFrozen(RecipeMadeFoods.articles.sorted(), [
            "a|an|casera|casero|de|el|homemade|la|las|los|my|of|some|the|tu|un|una|your|"
        ], "articles")
        expectFrozenPatterns(RecipeMadeFoods.openings, [
            #"^(?:[\p{L} ]{2,24}:\s+)?(?:first,?\s+|next,?\s+|then,?\s+)?to\s+(?:make|prepare)\s+(.{2,40}?)\s*(?:[,:–]|\s-\s)\s*(?:you\s+(?:will|can|need\s+to)\s+|simply\s+|just\s+|first\s+)?(.+)$"#,
            #"^(?:[\p{L} ]{2,24}:\s+)?for\s+(?:the|your|this)\s+(.{2,40}?)\s*(?:[,:–]|\s-\s)\s*(?:simply\s+|just\s+|first\s+)?(.+)$"#,
            #"^(?:[\p{L} ]{2,24}:\s+)?(?:first,?\s+|next,?\s+|then,?\s+)?(?:make|prepare)\s+(.{2,40}?)\s*(?::|–|\s-\s)\s*(.+)$"#,
            #"^(?:[\p{L} ]{2,24}:\s+)?para\s+(?:hacer|preparar)\s+(.{2,40}?)\s*(?:[,:–]|\s-\s)\s*(?:primero\s+)?(.+)$"#,
            #"^(?:[\p{L} ]{2,24}:\s+)?para\s+(?:el|la|los|las)\s+(.{2,40}?)\s*(?:[,:–]|\s-\s)\s*(?:primero\s+)?(.+)$"#
        ], "U openings")
        expectFrozenPatterns([RecipeMadeFoods.made, RecipeMadeFoods.combining, RecipeMadeFoods.tools], [
            #"\((?:home)?made\s+(?:from|of|with)\s+([^()]{2,60})\)|\(hech[oa]s?\s+(?:de|con)\s+([^()]{2,60})\)"#,
            #"\b(?:add|combine|stir\s+in|whisk\s+in|mix(?:\s+(?:in|with|together))|fold\s+in|beat\s+in|blend\s+in|pour\s+in|toss\s+(?:in|with)|season|sprinkle|together\s+with|along\s+with|anade|agrega|incorpora|mezcla|combina)\b"#,
            #"^(?:a|an|the|your|one|un|una|el|la)?\s*(?:\p{L}+\s+)?(?:fork|knife|spoon|whisk|blender|mixer|spatula|grater|masher|rolling\s+pin|hands?|lid|foil|paper|towel|tongs|processor|tenedor|cuchillo|cuchara|batidora|rallador|tapa|papel)\b"#
        ], "U patterns")
    }

    /// What a page and a card say around a recipe.
    @Test func frozenRecipeCardLines() {
        expectFrozenPatterns(RecipeCardLines.furniture, [
            #"^\W*(?:(?:rating|rated|valoracion|puntuacion)\s*:?\s*)?\d(?:[.,]\d+)?\s*(?:/\s*5|out\s+of\s+5|de\s+5|stars?|estrellas?)?\s*(?:from|de|by|based\s+on)?\W*\d[\d.,]*\s*(?:votes?|reviews?|ratings?|votos?|resenas?|opiniones|valoraciones)\b\W*$"#,
            #"^\W*(?:rating|rated|valoracion|puntuacion)\s*:?\s*\d(?:[.,]\d+)?\s*(?:/\s*5|out\s+of\s+5|de\s+5|stars?|estrellas?)?\s*(?:\(\s*\d[\d.,]*\s*\))?\W*$"#,
            #"^\W*\d[.,]\d\s*\(\s*\d[\d.,]*\s*\)\W*$"#,
            #"^\W*(?:\d(?:[.,]\d)?\s*(?:stars?|estrellas?)\W*)+(?:no\s+reviews|\(\d+\))?\W*$"#,
            #"^\W*(?:no|\d[\d.,]*)\s+(?:(?:user|global|customer|community|reader|total)\s+)?(?:reviews?|ratings?|votes?|comments?|saves|photos?|comentarios|fotos?)\W*$"#,
            #"^\W*\d(?:[.,]\d+)?\s*(?:/\s*5|out\s+of\s+5|de\s+5)(?:\s+(?:stars?|estrellas?))?\W*$"#,
            #"^\W*\d[\d.,]*\s+(?:cooks?|people|users|readers)\s+(?:have\s+)?(?:made|saved|rated|liked|cooked)\b.{0,30}$"#,
            #"^\W*(?:notes\s+)?(?:rate|write|leave|read)\s+(?:this\s+recipe|a\s+(?:review|comment)|(?:all\s+)?(?:reviews|comments)|community\s+notes)\b.{0,30}$"#,
            #"^\W*(?:rated|rating)\W*\d(?:[.,]\d+)?\s*(?:/\s*5|out\s+of\s+5|de\s+5)?(?:\s*stars?)?(?:\W+(?:from|by|based\s+on)?\W*\d[\d.,]*k?\s*(?:ratings?|reviews?|votes?|readers?|users?|people)?)?\W*$"#,
            #"^\W*\d[.,]\d\W*\(\s*\d[\d.,]*k?\s*\)\W*$"#,
            #"^\W*\d[\d.,]*\s+(?:reviews?|ratings?|comments?)\W+(?:write|leave|add|read|see|rate)\b.{0,30}$"#,
            #"^\W*\d(?:[.,]\d+)?\s*(?:stars?|/\s*5)\s*(?:\(\s*\d[\d.,]*k?\s*(?:reviews?|ratings?|votes?)?\s*\))?(?:\s*[|·•]\s*(?:print|rate|save|share|pin|email|reviews?|comments?|jump\s+to\s+recipe))+\W*$"#,
            #"^\W*(?:(?:print|rate|save|share|pin|email|copy|comments?|reviews?|favou?rite|bookmark|like|jump\s+to\s+recipe)\b\W+){1,7}(?:print|rate|save|share|pin|email|copy|comments?|reviews?|favou?rite|bookmark|like|jump\s+to\s+recipe)\W*$"#,
            #"^\W*(?:save|add)\s+(?:this\s+)?(?:recipe\s+)?to\s+(?:my|your)\s+(?:recipes?|recipe\s+box|favou?rites|collections?)\W*$"#,
            #"^\W*units?\s*:?\s*(?:us|metric)\s*/?\s*(?:m|metric|us)\W*$"#, #"^\W*units?\s*:\s*(?:us|metric)\W*$"#,
            #"^\W*recipe\s+(?:details|card|info|information|facts)\W*$"#,
            #"^\W*(?:scale|servings?)?\s*:?\s*(?:(?:\d+(?:/\d+)?|½)\s?x\b\W*)+$"#,
            #"^\W*scale\W*$"#,
            #"^\W*(?:de)?select\s+all\W*$"#,
            #"^\W*units?\s*:\s*us\s*/\s*m(?:etric)?\b(?:\W*scale\s*:.{0,20})?\W*$"#,
            #"^\W*\d+\s*/\s*\d+\s+(?:ingredients|steps)\W*$"#,
            #"^\W*adjust\s+servings?\b.{0,20}$"#,
            #"^\W*(?:us\s+customary|metric)\W*(?:us\s+customary|metric)?\W*$"#,
            #"^\W*(?:print|pin|save|share|email|rate|jump\s+to|go\s+to|skip\s+to|view|copy|download)\s*(?:the\s+|this\s+)?(?:recipe|it|to\s+recipe|recipe\s+card|video|content|main\s+content|primary\s+(?:navigation|sidebar)|footer|ingredients|page)\b.{0,24}$"#,
            #"^\W*(?:print|advertisement|cook\s+mode\b.{0,60}|prevent\s+your\s+screen\b.{0,40}|continue\s+reading|read\s+more|share\s+this.{0,20}|get\s+(?:the\s+)?ingredients|shop\s+(?:the\s+)?ingredients|add\s+to\s+(?:your\s+)?(?:cart|favou?rites|collection|(?:shopping|grocery)\s+list))\W*$"#,
            #"^\W*(?:filed\s+under|tagged(?:\s+(?:with|in|as))?|categorie?s?|posted\s+in|archivado\s+en)\s*:.{0,120}$"#,
            #"^\W*(?:home|inicio)\s*(?:»|>|›|/).{0,120}$"#,
            #"^\W*(?:did\s+you\s+make\s+this(?:\s+recipe)?|tag\s+(?:us|me|@\S+)\b|mention\s+@).{0,120}$"#
        ], "J furniture")
        expectFrozenPatterns(RecipeCardLines.facts, [
            #"^\W*(?:course|cuisine|category|keywords?|author|diet|difficulty|level|skill(?:\s+level)?|cost|occasion|special\s+diet|plato|cocina|autora?|dificultad|coste|categoria|tipo\s+de\s+plato|dieta)\s*:\s*\S.{0,80}$"#,
            #"^\W*(?:recipe\s+)?by\s*:\s*\S.{0,40}$"#,
            #"^\W*(?:submitted|updated|published|posted|written|photographed|tested)\s+(?:by|on)\b.{0,40}$"#,
            #"^\W*time\s+of\s+\p{L}+\s*:?\s*\d.{0,30}$"#,
            #"^\W*tiempo\s+(?:de\s+\p{L}+|total)\s*:?\s*\d.{0,40}$"#,
            #"^\W*(?:difficulty|dificultad)\s+(?:easy|medium|hard|facil|media|dificil)\W*$"#
        ], "J facts")
        expectFrozenPatterns([RecipeCardLines.capitalFacts, RecipeCardLines.ingredientCount, RecipeCardLines.factLabels, RecipeCardLines.price], [
            #"^(?:Course|Cuisine|Author|Keywords?|Diet)\s+\p{Lu}[\p{L} ,&-]{2,50}$|^(?:Recipe\s+)?(?:By|BY)\s+\p{Lu}[\p{L}.'’-]+(?:\s+\p{Lu}[\p{L}.'’-]+){0,2}$|^From\s+the\s+kitchen\s+of\W.{1,40}$"#,
            #"^[\W_]*(?:only\s+|just\s+|solo\s+)?\d{1,2}[\s-](?:ingredients?|ingredientes?)(?:\s+only)?[\W_]*$"#,
            #"\b(?:course|cuisine|category|keywords?|author|diet|difficulty|yields?|servings?|(?:prep|cook|total|active)(?:\s+time)?)\s*:"#,
            #"(?<=[\p{L})])\s+\(?\$\d{1,3}\.\d{2}\)?\*?$"#
        ], "J patterns")
        expectFrozenPatterns([RecipeCardLines.methodTag, RecipeCardLines.vessels, RecipeCardLines.vesselDishes], [
            #"^\W*(?:(?:cooking|cook)\s+)?method\s*:\s*(?:the\s+)?(?:oven|stove[\s-]?top|stove|hob|slow[\s-]?cook(?:er|ed|ing)?|crock[\s-]?pot|pressure[\s-]?cook(?:er|ing)|instant[\s-]?pot|air[\s-]?fry(?:er|ing)?|microwave|skillet|one[\s-]?p(?:ot|an)|sheet[\s-]?pan|no[\s-]?(?:bake|cook)|raw|bak(?:ed?|ing)|roast(?:ed|ing)?|grill(?:ed|ing)?|bbq|barbecue|smok(?:ed?|er|ing)|pan[\s-]?fr(?:y|ied|ying)|deep[\s-]?fr(?:y|ied|ying)|stir[\s-]?fr(?:y|ied|ying)|shallow[\s-]?fr(?:y|ied|ying)|fr(?:y|ied|ying)|saut[eé](?:ed|ing)?|boil(?:ed|ing)?|simmer(?:ed|ing)?|steam(?:ed|ing)?|brais(?:ed?|ing)|poach(?:ed|ing)?|blend(?:ed|er|ing)?|mix(?:ed|ing)?|chill(?:ed|ing)?|fridge|freez(?:er|ing))\W*$"#,
            #"^\W*(?:makes|yields?|rinde)\s*:?\s*(?:about\s+|unos\s+)?(\d{1,2})(?:\s*(?:-|–|to|a)\s*\d{1,2})?\s+(cups?|glass(?:es)?|vasos?|copas?)\W*$"#,
            #"\b(?:cups|pots|jars|glasses|parfaits|shots|vasos|vasitos|copas)\b"#
        ], "J cards")
        expectFrozenPatterns([RecipeCardLines.taglineCount, RecipeCardLines.vesselAlone], [
            #"^\W*(?:(?:one|\d{1,2})[\s-](?:pots?|pans?|bowls?|sheets?(?:[\s-]pans?)?|trays?|skillets?|saucepans?|woks?|dish(?:es)?|ingredients?|steps?)|\d(?:[.,]\d+)?\s*(?:/\s*5|out\s+of\s+5|stars?)(?:\s+stars?)?|\d[\d.,]*k?\s+(?:ratings?|reviews?|votes?|comments?)|(?:serves|servings?|makes|feeds)\s*:?\s*\d{1,2}(?:\s?[-–]\s?\d{1,2})?|\d{1,2}\s+(?:servings?|people|portions?))\W*$"#,
            #"^\W*(?:one|\d{1,2})[\s-](?:pots?|pans?|bowls?|sheet[\s-]pans?|trays?|skillets?|saucepans?|woks?)\W*$"#
        ], "J taglines")
        expectFrozenPatterns([RecipeCardLines.counts], [
            #"^\W*(?:(?:ingredients?|servings?|serves|yields?|dishes|pans|pots|steps|minutes|mins|calories|kcal)\s*:?\s*\d{1,4}\b(?!\s*[/.,½¼¾⅓⅔⅛]?\d)\W*){2,8}$"#
        ], "J counts")
    }

    /// The notes Fernlet itself writes onto a meal or a recipe (Spanish round step 2, 2026-10-20).
    ///
    /// They are stored text — synced, exported and read back — and two are matched as well: `MealRow`
    /// hides a demo meal's provenance tag by its exact note, and reads a legacy row's breakdown out of
    /// the "Matched locally…" prefix. So they keep these English spellings and draw localized through
    /// `StoredFoodNote`. A note localized where it is WRITTEN would sync one device's language into
    /// another's history, and the demo match would stop matching on any device not set to English.
    @Test func frozenStoredFoodNotes() throws {
        #expect(StoredFoodNote.frozenMealNotes == [
            "Logged from saved recipe.", "Logged as one meal from your description.", "Entered by hand.",
            "Corrected manually after quick logging.", "Seeded demo meal.", "Logged from saved product.",
            "Selected from the food catalog.", "Logged from a barcode scan.", "Logged from a nutrition label scan.",
            "Added from a gentle nutrient nudge.", "Logged from URL recipe.", "Logged from URL recipe. Macros not available.",
            "A rough estimate from what you typed. Check the amounts if it looks off.",
        ], "a stored meal note changed spelling: the rows already holding the old one no longer draw localized")
        // A note Fernlet stopped writing stays frozen and draws its replacement's line, so old rows still localize.
        let retired = StoredFoodNote.retiredMealNoteReplacements
        #expect(retired.map(\.frozen) == ["Estimated locally from the description. Add API lookup later for branded meals."],
                "a retired meal note was dropped: rows already holding it would draw the developer wording as stored")
        for (frozen, replacement) in retired {
            #expect(StoredFoodNote.frozenMealNotes.contains(replacement), "\(frozen) is replaced by a note Fernlet does not write")
            #expect(StoredFoodNote.displayKey(forStoredNote: frozen) == StoredFoodNote.displayKey(forStoredNote: replacement))
            #expect(StoredFoodNote.displayedMealNote(frozen) == StoredFoodNote.displayedMealNote(replacement))
        }
        #expect(StoredFoodNote.frozenRecipeNotes == ["Created from meal logging."])
        #expect(StoredFoodNote.seededDemoMeal == "Seeded demo meal.", "MealRow matches the demo seed's note by this")
        #expect(StoredFoodNote.matchedFromFoodSelectionPrefix == "Matched locally from food selection: ",
                "MealRow reads a legacy row's breakdown after this prefix")
        for site in Self.storedFoodNoteWriters {
            let found = try RepoRoot.source(site.path).components(separatedBy: site.needle).count - 1
            #expect(found == site.count, """
                \(site.path) writes `\(site.needle)` \(found) time(s), expected \(site.count). A stored note is \
                written in English and drawn through StoredFoodNote; localizing it here stores a translation. \
                If the writer moved, re-point this pin at it.
                """)
        }
        let strings = try Self.foodCatalogStrings("App/Fernlet/Localizable.xcstrings")
        for note in StoredFoodNote.frozenMealNotes + StoredFoodNote.frozenRecipeNotes {
            let key = try #require(StoredFoodNote.displayKey(forStoredNote: note), "\(note) has no display line")
            #expect(Self.englishCatalogValue(strings, key: key) == note,
                    "\(key) must be in the app catalog with the stored note's exact English")
        }
    }

    /// Every site that WRITES a stored food note, so a localized write cannot slip in at one of them.
    static let storedFoodNoteWriters: [(path: String, needle: String, count: Int)] = [
        ("App/Fernlet/MealBuilder.swift", "note: \"Logged from saved recipe.\"", 1),
        ("App/Fernlet/MealBuilder.swift", "note: \"Matched locally from food selection: \\(ingredientText).\"", 1),
        ("App/Fernlet/MealBuilder.swift", "notes: \"Created from meal logging.\"", 1),
        ("App/Fernlet/MealResolutionService.swift", "note: \"Logged as one meal from your description.\"", 1),
        ("App/Fernlet/FoodPlanning.swift", "note: \"Entered by hand.\"", 1),
        ("App/Fernlet/FernletStore.swift", "\"Corrected manually after quick logging.\"", 2),
        ("App/Fernlet/FernletStore.swift", "\"Corrected components: \\(componentText).\"", 1),
        ("App/Fernlet/FernletStore+DemoSeed.swift", "note: \"Seeded demo meal.\"", 3),
        ("FernletKit/Sources/DiaryStore/DiaryStore.swift", "note: \"Logged from saved product.\"", 1),
        ("FernletKit/Sources/DiaryStore/DiaryStore.swift", "note: \"Selected from the food catalog.\"", 1),
        ("FernletKit/Sources/DiaryStore/DiaryStore.swift", "note: \"Logged from a barcode scan.\"", 1),
        ("FernletKit/Sources/DiaryStore/DiaryStore.swift", "note: \"Logged from a nutrition label scan.\"", 1),
        ("FernletKit/Sources/DiaryStore/DiaryStore.swift", "note: \"Added from a gentle nutrient nudge.\"", 1),
        ("FernletKit/Sources/StoreCore/SavedRecipeService.swift",
         "\"Logged from URL recipe.\" : \"Logged from URL recipe. Macros not available.\"", 1),
        ("FernletKit/Sources/FernletScoring/Scoring.swift",
         "note: \"A rough estimate from what you typed. Check the amounts if it looks off.\"", 1),
    ]

    /// A stored food note draws localized and saves back untouched; anything else draws as stored.
    @Test func storedFoodNotesDrawThroughTheDisplayHelper() throws {
        for note in StoredFoodNote.frozenMealNotes {
            #expect(StoredFoodNote.displayKey(forStoredNote: note)?.hasPrefix("food.mealNote.") == true)
        }
        // The person's own words, and the component-list notes that are never drawn as stored, pass through.
        for typed in ["Leftovers from Sunday", "logged from saved recipe.", "Matched locally from food selection: 2 g salt."] {
            #expect(StoredFoodNote.displayedMealNote(typed) == typed)
            #expect(StoredFoodNote.displayedRecipeNotes(typed) == typed)
        }
        let stored = "Created from meal logging."
        let drawn = StoredFoodNote.displayedRecipeNotes(stored)
        #expect(StoredFoodNote.savedRecipeNotes(editing: drawn, stored: stored) == stored,
                "a recipe's notes left as drawn save back as the stored English")
        #expect(StoredFoodNote.savedRecipeNotes(editing: "Add more lime", stored: stored) == "Add more lime")
        let sites: [(path: String, needle: String, count: Int, what: String)] = [
            ("App/Fernlet/FoodView.swift", "Text(verbatim: StoredFoodNote.displayedMealNote(meal.note))", 1, "MealRow's note line"),
            ("App/Fernlet/FoodView.swift", "meal.note == StoredFoodNote.seededDemoMeal", 1, "MealRow's demo match, on the frozen note"),
            ("App/Fernlet/FoodView.swift", "let prefix = StoredFoodNote.matchedFromFoodSelectionPrefix", 1, "MealRow's legacy breakdown"),
            ("App/Fernlet/FoodView.swift", "RecipeNotesCard(notes: StoredFoodNote.displayedRecipeNotes(recipe.notes)", 1,
             "the recipe page's Notes card (World b3-recipe-notes), edited in place"),
            ("App/Fernlet/FoodView.swift", "StoredFoodNote.savedRecipeNotes(editing: typed, stored: recipe.notes)", 1,
             "...and the notes it saves"),
            ("App/Fernlet/FoodView.swift", "let drawnNotes = StoredFoodNote.displayedRecipeNotes(recipe.notes)", 1, "the recipe editor's notes field"),
            ("App/Fernlet/FoodView.swift", "StoredFoodNote.savedRecipeNotes(editing: notes, stored: recipe.notes)", 1,
             "...and the notes it saves"),
            ("App/Fernlet/RecipeShareText.swift", "StoredFoodNote.displayedRecipeNotes(notes)", 1, "a recipe shared as text"),
        ]
        for site in sites {
            let found = try RepoRoot.source(site.path).components(separatedBy: site.needle).count - 1
            #expect(found == site.count, """
                \(site.path) contains `\(site.needle)` \(found) time(s), expected \(site.count): \(site.what). A drawn \
                note goes through StoredFoodNote and a field seeded from it saves through savedRecipeNotes; a match \
                reads the frozen note. If the site moved, re-point this pin at it.
                """)
        }
    }

    /// The food lane's files pick no English plural by count (Spanish round step 2, 2026-10-20).
    ///
    /// `"\(n) serving\(n == 1 ? "" : "s")"` renders correctly in English, harvests a key, and then
    /// cannot be translated: the "s" is outside the key and the rule is English's. Every one of these is
    /// now `^[\(n) serving](inflect: true)` in a `Text`. The scan reads the files the round converted.
    @Test func theFoodSurfacesSpliceNoEnglishPlural() throws {
        let files = [
            "FoodView", "CookingMode", "GroceryPlannerView", "IngredientSubstitutionSheet", "RecipePortionMenu",
            "NutritionLabelCameraSheet", "BarcodeScanView", "BarcodeServingStepView", "RecipePartsEditor",
        ]
        let splice = try NSRegularExpression(pattern: #"== 1 \? "" : "s"|== 1 \? "s" : ""|!= 1 \? "s" : """#)
        for file in files {
            let path = "App/Fernlet/\(file).swift"
            let source = try RepoRoot.source(path)
            let hits = splice.numberOfMatches(in: source, range: NSRange(source.startIndex..., in: source))
            #expect(hits == 0, "\(path) splices an English plural \(hits) time(s); use `^[\\(n) noun](inflect: true)` in a Text")
        }
    }

    /// One catalog's `strings` table.
    static func foodCatalogStrings(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: RepoRoot.url(path))
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let strings = json?["strings"] as? [String: Any] ?? [:]
        #expect(!strings.isEmpty, "\(path) parsed to zero keys — the catalog moved or broke")
        return strings
    }

    /// Keys the food lane's conversions put into the app catalog (Spanish round step 2, 2026-10-20),
    /// every one measured absent before: the `String(localized:)` lines (each revertible to a bare
    /// literal on its own) and one or more keys behind each member forked off `String`, so a revert
    /// of the member drops its keys here even though it compiles and reads the same in English.
    static let foodCopyKeys: [String] = [
        // String(localized:) lines.
        "food.ingredientRow.summary", "food.ingredientRow.summary.calories", "food.ingredientRow.summary.unconverted",
        "recipeImport.notice.alreadyImported", "recipeImport.notice.fetching", "recipeImport.notice.added",
        "mealComposer.notice.productSaved", "mealComposer.notice.photoNotSaved", "mealComposer.notice.photoNotRecognized",
        "productImport.notice.lookupOff", "productImport.notice.lookupOffWithAI",
        "recipeDetail.reimport.refreshing", "recipeDetail.reimport.refreshing.noHost", "recipeDetail.reimport.refreshed",
        "recipeDetail.reimport.refreshed.noHost", "recipeDetail.reimport.deleted", "recipeDetail.photo.notSaved",
        "recipeBook.notice.added", "recipeEditor.scannedIngredient.defaultName", "scan.itemName.default",
        "scan.itemName.withServing", "recipe.ingredient.unresolvedName", "recipe.substitution.unresolvedOriginal",
        "barcode.notice.cameraOff", "barcode.notice.noBarcodeInPhoto", "barcode.rememberFood.saveFailed",
        "grocery.shareText.title",
        // Behind the forked members and the split sentences.
        "Find product page", "Source URL", "Vitamins & minerals", "Saturated fat",
        "photo recognition is off in Settings — barcode and label still work", "On your other device",
        "This photo lives on the device you took it on. Its details are here; the picture stays where it was snapped.",
        "Start cooking", "Step %lld of %lld", "Was", "cal", "Double-check the items below before logging.",
        "From your recipe.", "Matched from your foods.", "Matched from the food catalog.",
        "Last week", "In ^[%lld week](inflect: true)", "%@ total",
        "Saved web product", "Remove ingredient", "Swap ingredient", "Re-import from the source page?",
        "Replace this ingredient in %@.", "^[%lld serving](inflect: true)",
        "Makes ^[%lld serving](inflect: true): P %lldg · C %lldg · F %lldg · %lld cal",
        "Your protein and fat leave less room than the carb minimum, so the totals come out a little above your calories.",
    ]

    /// The food lane's keys reached the app catalog. A miss means a conversion was reverted (the
    /// string is English-only again, with a clean build) or the catalogs were not re-synced.
    @Test func everyFoodCopyKeyReachedTheAppCatalog() throws {
        let strings = try Self.foodCatalogStrings("App/Fernlet/Localizable.xcstrings")
        let missing = Self.foodCopyKeys.filter { strings[$0] == nil }
        #expect(missing.isEmpty, """
            \(missing.count) food key(s) are not in App/Fernlet/Localizable.xcstrings: \(missing). Either the \
            string went back to a bare literal or a `String` parameter, or Scripts/sync-string-catalogs.sh was \
            not re-run and committed with the code change.
            """)
    }

    /// The tracked nutrients' names stay English; screens draw them by key (Spanish round step 2, 2026-10-20).
    ///
    /// `NutrientReference.name` is copied into every `NutrientGap.nutrientName`, which is persisted with
    /// the derived signals. A localized name would put one device's language into a stored record, so it
    /// is frozen, and `NutrientReference.displayName` / `NutrientGap.displayedName` localize from the key.
    @Test func frozenTrackedNutrientNamesDrawLocalizedByKey() throws {
        let tracked = MicronutrientGapAnalyzer.trackedNutrients
        #expect(tracked.map(\.name) == [
            "Fiber", "Vitamin C", "Vitamin D", "Vitamin B12", "Folate", "Calcium", "Iron", "Magnesium", "Potassium",
            "Zinc", "Omega-3",
        ], "a tracked nutrient's stored name changed: it is persisted in every derived signal's nutrient gaps")
        let strings = try Self.foodCatalogStrings("FernletKit/Sources/FernletDomainModel/Localizable.xcstrings")
        for nutrient in tracked {
            #expect(NutrientReference.displayName(forKey: nutrient.key) != nil, "\(nutrient.key) has no display name")
            #expect(Self.englishCatalogValue(strings, key: "nutrient.\(nutrient.key)") == nutrient.name,
                    "nutrient.\(nutrient.key) must reach the domain catalog with the frozen name as its English")
            let gap = NutrientGap(nutrientKey: nutrient.key, nutrientName: nutrient.name, unit: nutrient.unit, windowDays: 7,
                                  coverageRatio: 0.1, dataCoverageRatio: 1, status: .gap)
            #expect(gap.displayedName == nutrient.displayName)
        }
        let unknown = NutrientGap(nutrientKey: "boron", nutrientName: "Boron", unit: "mg", windowDays: 7,
                                  coverageRatio: 0.1, dataCoverageRatio: 1, status: .gap)
        #expect(unknown.displayedName == "Boron", "a key this build does not track draws its stored name")
    }

    /// The nutrition display labels localized in place reached the domain catalog (2026-10-20). Each
    /// was traced to display readers only: `RecipeUnit.label` (the unit menu), `BiologicalSex.label`
    /// (the Sex pickers) and `FoodItem.dataSourceLabel` (search rows; the swap sheet's per-screen
    /// de-duplication key). Each is a `String(localized:)` line revertible to a bare literal on its own.
    @Test func nutritionDisplayLabelsReachedTheDomainCatalog() throws {
        let strings = try Self.foodCatalogStrings("FernletKit/Sources/FernletDomainModel/Localizable.xcstrings")
        var keys = RecipeUnit.allCases.map { "recipeUnit.\(String(describing: $0))" }
        keys += BiologicalSex.allCases.map { "biologicalSex.\($0.rawValue)" }
        keys += ["manual", "aiEstimate", "branded", "restaurant", "usda", "canadianNutrientFile", "aesan", "fernletEstimate",
                 "taiwanFDA"]
            .map { "foodItem.dataSource.\($0)" }
        let missing = keys.filter { strings[$0] == nil }
        #expect(missing.isEmpty, """
            \(missing.count) nutrition label key(s) are not in the FernletDomainModel catalog: \(missing). A label went \
            back to a bare literal, or the catalogs were not re-synced and committed.
            """)
        #expect(Self.englishCatalogValue(strings, key: "recipeUnit.glass") == RecipeUnit.glass.label)
    }

    /// A key's English `stringUnit` value in a catalog's `strings` table, or nil when it has none.
    static func englishCatalogValue(_ strings: [String: Any], key: String) -> String? {
        let localizations = (strings[key] as? [String: Any])?["localizations"] as? [String: Any]
        let unit = (localizations?["en"] as? [String: Any])?["stringUnit"] as? [String: Any]
        return unit?["value"] as? String
    }

    /// Coach-plan wire tokens.
    ///
    /// `MuscleGroup` and `Equipment` raw values are persisted in day rows, persisted in the
    /// safety-relevant `WorkoutProfile.avoidedMuscles` set, and shipped in the coach/trainer export
    /// (`avoidedMuscles: wp.avoidedMuscles.map(\.rawValue)`). The safety case is the sharp one: an
    /// avoided muscle that fails to decode does not fail loudly, it un-avoids itself, and the planner
    /// then prescribes the exact movement the user marked as injured.
    @Test func frozenCoachPlanWireTokens() {
        #expect(
            MuscleGroup.allCases.map(\.rawValue) == [
                "chest", "upperBack", "lats", "lowerBack", "traps",
                "frontDelts", "sideDelts", "rearDelts", "biceps", "triceps", "forearms",
                "abs", "obliques", "quads", "hamstrings", "glutes", "calves",
                "adductors", "abductors", "fullBody"
            ],
            """
            MuscleGroup raw values changed. They are coach-plan wire tokens AND the persisted \
            `WorkoutProfile.avoidedMuscles` set — an avoided muscle whose token no longer matches \
            silently stops being avoided, and the planner prescribes the movement the user marked as \
            injured. Localize `displayName`, never `rawValue`.
            """
        )
        #expect(
            Equipment.allCases.map(\.rawValue) == [
                "barbell", "dumbbell", "machine", "cable", "bodyweight",
                "kettlebell", "band", "bench", "cardio", "none"
            ],
            """
            Equipment raw values changed. They are coach-plan wire tokens and the capability the \
            safety filter checks a `WorkoutLocation` against before an exercise may be prescribed; a \
            drift makes every capability check miss, so either nothing is prescribable or the wrong \
            things are. Localize `displayName`, never `rawValue`.
            """
        )
    }

    /// The coach-plan importer's provenance stamps (2026-10-20, Spanish round step 2).
    ///
    /// The two lines are written into `PlannedWorkout.notes` (synced, exported, carried onto a guided
    /// run's logged row) and read back by the importer, which strips the previous stamp before it
    /// writes a new one. So they are frozen English, written through `CoachPlanNoteStamp` alone, and
    /// recognised by their exact shape: the bare `hasPrefix("Day ")` the strip used to be also ate a
    /// user's own "Day off, knees sore". A screen draws them through `displayedNotes`.
    @Test func frozenCoachPlanNoteStamps() throws {
        #expect(CoachPlanNoteStamp.imported(dayIndex: 2, planTitle: "Block A", author: "Sam")
                == "Day 2 of \"Block A\", imported from Sam.")
        #expect(CoachPlanNoteStamp.changed(author: "Sam", planTitle: "Block A") == "Changed by Sam from \"Block A\".")
        #expect(CoachPlanNoteStamp.author(named: "") == "an assistant", "the unnamed author is part of the stored stamp")
        #expect(CoachPlanDecodeError.unnamedEditTitle == "an edit")

        let stamps = [CoachPlanNoteStamp.imported(dayIndex: 12, planTitle: "My \"best\" plan", author: "an assistant"),
                      CoachPlanNoteStamp.changed(author: "Coach Kim", planTitle: "Block A")]
        for stamp in stamps {
            #expect(CoachPlanNoteStamp.isStamp(stamp), "\(stamp) is recognised by its exact shape")
            #expect(CoachPlanNoteStamp.displayed(stamp) == stamp, "in English a stamp draws as stored")
        }
        for note in ["Day off, knees sore", "Day 2 felt heavy", "Changed by me: lighter", "Day 3 of \"X\""] {
            #expect(!CoachPlanNoteStamp.isStamp(note), "\(note) is the user's own note, not a stamp")
            #expect(CoachPlanNoteStamp.displayed(note) == nil)
        }
        let notes = "Day off, knees sore\n" + stamps[0]
        #expect(CoachPlanNoteStamp.displayedNotes(notes) == notes)

        let importer = try RepoRoot.source("App/Fernlet/CoachPlanImporter.swift")
        let review = try RepoRoot.source("App/Fernlet/CoachPlanReviewView.swift")
        for (needle, count) in [("CoachPlanNoteStamp.changed(", 1), ("CoachPlanNoteStamp.imported(", 1),
                                ("CoachPlanNoteStamp.isStamp(", 1)] {
            #expect(importer.components(separatedBy: needle).count - 1 == count,
                    "CoachPlanImporter.swift must write and strip stamps through `\(needle)` (\(count)×)")
        }
        #expect(review.contains("CoachPlanNoteStamp.isStamp("), "the review's note preview strips stamps by shape")
        for source in [importer, review] {
            #expect(!source.contains("hasPrefix(\"Day \")"),
                    "a bare \"Day \" prefix match drops the user's own notes; match the stamp's exact shape")
        }
    }

    /// The Move lane's "wrong, not missing" sites stay whole keys (2026-10-20, Spanish round step 2).
    ///
    /// Each of these rendered correct English while being untranslatable: an English plural "s" (or
    /// "it"/"them", "was"/"were") picked by count and spliced into the line, a display name lowercased
    /// and spliced mid-sentence (which also breaks German nouns), and a token's `rawValue` shown in
    /// a sentence. A revert compiles and reads the same in English, so only a source pin notices.
    @Test func theMoveLaneSplicedCopyStaysWholeKeys() throws {
        let sites: [(path: String, needle: String, what: String)] = [
            ("App/Fernlet/CoachPlanReviewView.swift", "== 1 ? \"\" : \"s\"", "an English plural spliced into a review line"),
            ("App/Fernlet/CoachPlanReviewView.swift", "\"it\" : \"them\"", "the new-exercises card's pronoun picked by count"),
            ("App/Fernlet/TrainerExportView.swift", "== 1 ? \"\" : \"s\"", "an English plural spliced into the summary copy"),
            ("App/Fernlet/TrainerExportView.swift", "\"was\" : \"were\"", "the Plan added alert's verb picked by count"),
            ("App/Fernlet/GuidedWorkoutEditorSheet.swift", "displayName.lowercased()", "the goal's name lowercased into the rest note"),
            ("FernletKit/Sources/FernletDomainModel/CoachPlanSafetyCheck.swift", "movementPattern.rawValue) movements", "a movement token shown in a safety reason"),
            ("FernletKit/Sources/FernletDomainModel/CoachPlanSafetyCheck.swift", ".lowercased())\")", "equipment names lowercased into a safety reason"),
            ("App/Fernlet/MoveView.swift", "== 1 ? \"1 plan\"", "the week tile's count picked between two English strings"),
        ]
        for site in sites {
            let source = try RepoRoot.source(site.path)
            #expect(!source.contains(site.needle),
                    "\(site.path) contains `\(site.needle)` again: \(site.what). Use one plural-ruled key (or one whole sentence per case).")
        }
    }

    /// `GoalType`'s legacy persisted-display aliases.
    ///
    /// The sharpest instance of the token/display collision in the tree: early builds persisted the
    /// DISPLAY string ("Weight Management") as the stored goal, so `init(persistedToken:)` still maps
    /// those aliases. The failure is silent and total — `init(from:)` freezes an unrecognized token to
    /// `.wellness`, which means deleting an alias does not throw, it RESETS the user's goal, and every
    /// nutrition target, training split, and rest recommendation quietly changes with it.
    ///
    /// Each alias is round-tripped through the real decoder (not just the initializer) because the
    /// decoder is where the fall-through lives.
    @Test func frozenGoalTypeLegacyAliases() throws {
        let aliases: [(token: String, expected: GoalType)] = [
            ("Weight Management", .weightManagement),
            ("Mental Health", .mentalHealth),
            ("Sports Prep", .sportsPrep),
            ("Short-term", .wellness),
            ("Long-term", .strength),
            ("Wellness", .wellness),
            ("Strength", .strength),
            ("Recovery", .recovery),
            ("Exploring", .exploring),
            ("Sport", .sportsPrep),
            ("Sports", .sportsPrep)
        ]
        for alias in aliases {
            let resolved = GoalType(persistedToken: alias.token)
            #expect(
                resolved == alias.expected,
                """
                GoalType.init(persistedToken:) no longer maps the legacy alias "\(alias.token)" to \
                .\(alias.expected) (got \(String(describing: resolved))). Early builds persisted the \
                DISPLAY string as the stored goal, so this alias IS live user data. Dropping it does \
                not throw — `init(from:)` freezes to `.wellness` — so the user's goal silently resets \
                and their calorie targets, training split, and rest guidance all change with it.
                """
            )

            // The decoder is where the fall-through actually happens, so prove it there too.
            let decoded = try JSONDecoder().decode(GoalType.self, from: Data("\"\(alias.token)\"".utf8))
            #expect(
                decoded == alias.expected,
                "decoding the persisted token \"\(alias.token)\" yielded .\(decoded) — a silent goal reset"
            )
        }

        // The fall-through itself is part of the contract: an unknown token must land on `.wellness`
        // (and be parked by FernletSettings), never trap. This is what makes a deleted alias silent.
        let unknown = try JSONDecoder().decode(GoalType.self, from: Data("\"MintedByANewerBuild\"".utf8))
        #expect(unknown == .wellness, "an unrecognized goal token must freeze to .wellness, not trap")
        #expect(GoalType(persistedToken: "MintedByANewerBuild") == nil)

        #expect(
            GoalType.allCases.map(\.rawValue) == [
                "wellness", "strength", "weightManagement", "mentalHealth", "recovery", "exploring", "sportsPrep",
                "bodybuilding"
            ],
            """
            GoalType raw values changed. They are the CURRENT persisted tokens (exported to the coach \
            as `goal`), distinct from the legacy display aliases above. Localize `displayName`, \
            `tagline`, `nutritionSummary`, and `trainingSummary` — never `rawValue`.
            """
        )
    }

    /// The Group Activities type tokens a host's phone SENDS (Spanish round, 2026-10-20).
    ///
    /// `ActivityTypeOption`'s chip label used to be its raw value ("Walk") and the token the
    /// lowercased label, so the chip could not localize, and the RECEIVING phone drew the sender's
    /// token capitalized — a Spanish phone read "Walk". It is forked: the raw value is the token,
    /// these exact spellings, which every build since Group Activities (2026-07-12) has written into
    /// `ActivityDescriptor.activityTypeToken`. That field rides the descriptor's canonical bytes, so
    /// the signed join tokens and roster snapshots bind it through the `activityParamsHash`, and it is
    /// kept in the hosted and joined sidecars. A respelled token is a word an older phone no longer
    /// recognizes (it would draw the raw English as an unknown type) and a descriptor whose hash no
    /// longer matches what was pinned at join. Localize `displayName`, never the token.
    @MainActor @Test func frozenActivityTypeTokens() {
        let tokens = ActivityTypeOption.allCases.map(\.token)
        #expect(
            tokens == ["walk", "coffee", "meal", "study", "workout", "hangout", "other"],
            """
            ActivityTypeOption tokens changed (now \(tokens)). They are the wire word every activity \
            descriptor carries, inside its canonical bytes and the device-local sidecars. Localize \
            `displayName`; never the token.
            """
        )
        #expect(ActivityTypeOption.allCases.map(\.rawValue) == tokens, "the raw value IS the token")
    }

    /// The receiving side of the activity-type fork: a known token draws this device's word, and an
    /// unknown one (a newer build's type, or any word a peer sends) draws as received, sanitized and
    /// not re-cased — never dropped, never matched loosely.
    @MainActor @Test func receivedActivityTypeTokensDrawThroughTheDisplayName() throws {
        for option in ActivityTypeOption.allCases {
            #expect(ActivityTypeOption.displayName(forToken: option.token) == option.displayName)
        }
        #expect(ActivityTypeOption.displayName(forToken: "boardGames") == "boardGames",
                "an unknown token is drawn as sent")
        #expect(ActivityTypeOption.displayName(forToken: "Walk") == "Walk",
                "matching is exact: the token is the sender's frozen spelling")
        #expect(ActivityTypeOption.displayName(forToken: "bad\u{200B}word") == "badword",
                "an unknown token is still sanitized before it is drawn")
        let source = try RepoRoot.source("App/Fernlet/ActivitiesView.swift")
        #expect(source.contains("ActivityTypeOption.displayName(forToken: type)"),
                "the activity subtitle draws the received type through the fork")
        #expect(!source.contains(".capitalized"),
                "nothing in ActivitiesView re-cases a received word for display")
    }

    // MARK: - C. The widget cross-process contract

    /// The app-side companion-state raw values, frozen here once and reused by parts B and C so the
    /// two checks cannot drift apart into separately-wrong lists.
    static let frozenCompanionStateRawValues = ["Thriving", "Okay", "Tired", "Resting", "Sick"]

    /// The app-side emotion raw values (2026-09-24), frozen once for parts B and C.
    static let frozenCompanionEmotionRawValues = [
        "happy", "sad", "tired", "sleepy", "asleep", "hungry", "thirsty", "loved", "comforted", "playful", "calm", "frazzled"
    ]

    /// The emotions the widget snapshot may carry — the `WidgetCompanionEmotion` mirror, one-for-one.
    static let frozenWidgetEmotionRawValues = ["happy", "sad", "tired", "sleepy", "asleep", "hungry", "thirsty"]

    /// Repo-relative path of the app-side `CompanionEmotion` declaration.
    static let companionEmotionPath = "FernletKit/Sources/FernletDomainModel/CompanionEmotion.swift"

    /// Repo-relative path of the widget extension's hand-copied contract file.
    static let widgetSharedModelsPath = "App/FernletWidgets/WidgetSharedModels.swift"

    /// Repo-relative path of the app-side `CompanionState` declaration.
    static let companionModelsPath = "FernletKit/Sources/FernletDomainModel/CompanionModels.swift"

    /// `App/FernletWidgets/WidgetSharedModels.swift` is the ENTIRE contract between two processes.
    ///
    /// The widget extension deliberately links no FernletKit product (the umbrella product also
    /// carries the sealed `Private*` stores, `AIProviders`, and `CloudKitSync` — an S3-wall regression
    /// vector and a WidgetKit memory hazard), so there is no shared type, no shared constant, and no
    /// compiler check spanning the two sides. Four literals carry everything:
    ///
    ///   - the app-group id, which names the container both processes open;
    ///   - the five `WidgetCompanionState` raw values, matched against `companionStateRaw` in the
    ///     mirrored snapshot;
    ///   - the pending-action discriminator the app dispatches on when draining taps;
    ///   - the `en_US_POSIX` / Gregorian / `yyyy-MM-dd` day-key formatter, which is the join field for
    ///     every app-group file (a locale-following formatter would emit a Buddhist or Hijri year on a
    ///     device configured for one, and no day gate would ever match again).
    ///
    /// A drift in the companion raw values is the quiet one: `WidgetCompanionState(rawValue:)` returns
    /// nil, the widget falls back to the neutral "Fernlet" treatment, and it stays there forever. The
    /// app is fine, the extension does not crash, and nothing else in the suite spans both sides.
    ///
    /// Parsed off disk because the widget's sources cannot be imported here — the same technique
    /// `WidgetBridgeTests.widgetWriterAndAppQueueAgreeOnTheQueueCap` already uses for the queue cap.
    @Test @MainActor func widgetSharedModelsMatchTheAppSideCrossProcessContract() throws {
        let widgetSource = try RepoRoot.source(Self.widgetSharedModelsPath)
        #expect(widgetSource.count > 1_000, "\(Self.widgetSharedModelsPath) is empty or truncated — nothing below is being checked")

        // 1) The app-group id: the container both processes open. A mismatch means the widget writes
        //    taps into a directory the app never drains, and reads a snapshot the app never writes.
        #expect(
            widgetSource.contains("let fernletAppGroupIdentifier = \"\(WidgetBridgeFiles.appGroupIdentifier)\""),
            """
            The widget's `fernletAppGroupIdentifier` no longer literally matches the app's \
            WidgetBridgeFiles.appGroupIdentifier ("\(WidgetBridgeFiles.appGroupIdentifier)"). The two \
            processes would then open DIFFERENT containers: every +1-water tap lands in a file the app \
            never drains, and the widget renders a snapshot that is never republished. Nothing errors.
            """
        )

        // 2) The five companion raw values, one-for-one and in order, on both sides. Parsing the app's
        //    declaration (rather than only listing the live cases) is what catches an ADDED case:
        //    CompanionState is not CaseIterable, so a sixth case would otherwise be invisible here.
        let widgetStates = try #require(
            Self.enumRawValues(in: widgetSource, enumName: "WidgetCompanionState"),
            "`enum WidgetCompanionState` is gone from \(Self.widgetSharedModelsPath) — the widget's half of the contract cannot be read"
        )
        let appSource = try RepoRoot.source(Self.companionModelsPath)
        let appStates = try #require(
            Self.enumRawValues(in: appSource, enumName: "CompanionState"),
            "`enum CompanionState` is gone from \(Self.companionModelsPath) — the app's half of the contract cannot be read"
        )
        #expect(
            appStates == Self.frozenCompanionStateRawValues,
            "CompanionState now declares \(appStates); the frozen contract is \(Self.frozenCompanionStateRawValues)"
        )
        #expect(
            widgetStates == appStates,
            """
            The widget's WidgetCompanionState raw values \(widgetStates) no longer match the app's \
            CompanionState raw values \(appStates), one-for-one. `WidgetCompanionState(rawValue:)` \
            then returns nil for the mirrored `companionStateRaw`, and the widget renders the neutral \
            companion FOREVER — the extension links no FernletKit product, so no other test in this \
            suite spans both sides. Edit both files in the same commit, or fork a display name and \
            leave the raw values alone.
            """
        )

        // 3) The pending-action discriminator the app dispatches on while draining.
        #expect(
            widgetSource.contains("static let waterPlusOne = \"\(PendingWidgetAction.waterPlusOne)\""),
            """
            The widget's pending-action token no longer matches the app's \
            PendingWidgetAction.waterPlusOne ("\(PendingWidgetAction.waterPlusOne)"). The app drains \
            rows with `action.action == PendingWidgetAction.waterPlusOne` and DROPS anything else as \
            unknown — so every tap is written, read, and thrown away in silence.
            """
        )

        try Self.expectWidgetDayKeyFormatterMatchesTheApp(widgetSource)
    }

    /// The emotion half of the cross-process contract: the widget's hand-copied
    /// `WidgetCompanionEmotion` is exactly the app's widget-publishable `CompanionEmotion` cases.
    ///
    /// Parsed off disk on both sides, like the state check above, so an ADDED case on either side
    /// reds here. A widget case the app never publishes is dead art; an app emotion the widget cannot
    /// parse draws the plain state face forever.
    @Test func widgetEmotionMirrorMatchesTheAppsPublishableEmotions() throws {
        let widgetSource = try RepoRoot.source(Self.widgetSharedModelsPath)
        let appSource = try RepoRoot.source(Self.companionEmotionPath)
        let widget = try #require(
            Self.enumRawValues(in: widgetSource, enumName: "WidgetCompanionEmotion"),
            "`enum WidgetCompanionEmotion` is gone from \(Self.widgetSharedModelsPath)")
        let app = try #require(
            Self.enumRawValues(in: appSource, enumName: "CompanionEmotion"),
            "`enum CompanionEmotion` is gone from \(Self.companionEmotionPath)")
        #expect(app == Self.frozenCompanionEmotionRawValues,
                "CompanionEmotion now declares \(app); the frozen contract is \(Self.frozenCompanionEmotionRawValues)")
        #expect(widget == Self.frozenWidgetEmotionRawValues,
                "WidgetCompanionEmotion now declares \(widget); the frozen mirror is \(Self.frozenWidgetEmotionRawValues)")
        #expect(widget == CompanionEmotion.allCases.filter(\.isWidgetPublishable).map(\.rawValue), """
            the widget mirror \(widget) and the app's publishable set disagree — edit \
            `CompanionEmotion.isWidgetPublishable` and `WidgetCompanionEmotion` in the same commit.
            """)
    }

    /// Every emotion's display pair — `displayName` and `feelingPhrase` — is a localized fork keyed
    /// `companionEmotion.<token>` / `companionEmotion.feeling.<token>`, in the domain module's
    /// catalog and, for the publishable seven, in the widget's catalog too.
    ///
    /// The source half proves the fork exists; the catalog half proves the sync harvested it, which
    /// is the step a `String` parameter or a missing `bundle:` silently skips.
    @Test func companionEmotionDisplayForksReachBothCatalogs() throws {
        let appSource = try RepoRoot.source(Self.companionEmotionPath)
        let widgetSource = try RepoRoot.source(Self.widgetSharedModelsPath)
        let appKeys = try Self.catalogKeys(at: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings")
        let widgetKeys = try Self.catalogKeys(at: "App/FernletWidgets/Localizable.xcstrings")
        for emotion in CompanionEmotion.allCases {
            let keys = ["companionEmotion.\(emotion.rawValue)", "companionEmotion.feeling.\(emotion.rawValue)"]
            #expect(!emotion.displayName.isEmpty && !emotion.feelingPhrase.isEmpty, "\(emotion) has an empty display half")
            for key in keys {
                #expect(appSource.contains("String(localized: \"\(key)\""), "the domain enum lost its \(key) fork")
                #expect(appKeys.contains(key), "\(key) never reached the FernletDomainModel catalog")
                guard emotion.isWidgetPublishable else { continue }
                #expect(widgetSource.contains("String(localized: \"\(key)\""), "the widget mirror lost its \(key) fork")
                #expect(widgetKeys.contains(key), "\(key) never reached the widget catalog")
            }
        }
        #expect(appKeys.contains("companionEmotion.stateAndFeeling") && widgetKeys.contains("companionEmotion.stateAndFeeling"),
                "the spoken \"Okay, feeling sleepy\" format is missing from a catalog")
    }

    /// The keys of one string catalog.
    static func catalogKeys(at path: String) throws -> Set<String> {
        let data = try Data(contentsOf: RepoRoot.url(path))
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let strings = json?["strings"] as? [String: Any] ?? [:]
        return Set(strings.keys)
    }

    /// The widget's day-key formatter, rebuilt from the literals in its source and compared against
    /// the app's canonical `FernletDate.dayKey(for:)`.
    ///
    /// Split out of ``widgetSharedModelsMatchTheAppSideCrossProcessContract()`` to keep that body
    /// under the Power-of-10 60-line ceiling. Checking the literals alone would not prove much;
    /// constructing a formatter from them and comparing its OUTPUT is what pins the contract, because
    /// the failure mode is a formatter that follows the device locale and emits a non-Gregorian year.
    static func expectWidgetDayKeyFormatterMatchesTheApp(_ widgetSource: String) throws {
        #expect(
            widgetSource.contains("Calendar(identifier: .gregorian)"),
            """
            The widget's day-key formatter no longer pins the Gregorian calendar. On a device set to a \
            Buddhist or Japanese calendar it would emit a year the app never writes, so `dateKey` \
            never joins and WidgetDayGate treats every snapshot as stale — an empty widget, no error.
            """
        )
        let locale = try #require(
            Self.firstLiteral(in: widgetSource, after: "Locale(identifier: "),
            "the widget's day-key formatter no longer pins a locale identifier"
        )
        let format = try #require(
            Self.firstLiteral(in: widgetSource, after: "f.dateFormat = "),
            "the widget's day-key formatter no longer declares a literal dateFormat"
        )
        #expect(locale == "en_US_POSIX", "widget day-key locale is \"\(locale)\" — only en_US_POSIX is locale-stable")
        #expect(format == "yyyy-MM-dd", "widget day-key format is \"\(format)\" — the app writes yyyy-MM-dd")

        // Rebuild the widget's formatter from its own literals and compare against the app's canonical
        // key. This is the assertion that would actually catch a locale-following formatter.
        let rebuilt = DateFormatter()
        rebuilt.locale = Locale(identifier: locale)
        rebuilt.calendar = Calendar(identifier: .gregorian)
        rebuilt.dateFormat = format
        let fixedDate = Date(timeIntervalSince1970: 1_780_000_000)
        #expect(
            rebuilt.string(from: fixedDate) == FernletDate.dayKey(for: fixedDate),
            """
            A formatter built from the widget's own literals produces \
            "\(rebuilt.string(from: fixedDate))" where the app's FernletDate.dayKey produces \
            "\(FernletDate.dayKey(for: fixedDate))". The day key is the join field for every \
            app-group file; when it diverges, the widget shows an empty day and every queued tap is \
            filed under a day the app will not look at.
            """
        )
    }

    /// Fixture: the enum-raw-value parser reads both raw-valued and bare cases, stops at the enum's
    /// closing brace, and reports a missing enum as nil rather than as an empty (vacuously equal) list.
    @Test func enumRawValueParserReadsDeclarationsAndFailsLoudlyWhenAbsent() {
        let source = """
        enum WidgetCompanionState: String {
            case thriving = "Thriving"
            case okay = "Okay"
        }

        enum Other: String {
            case ignored = "Ignored"
        }
        """
        #expect(Self.enumRawValues(in: source, enumName: "WidgetCompanionState") == ["Thriving", "Okay"])
        #expect(Self.enumRawValues(in: source, enumName: "Other") == ["Ignored"])
        // Absent enum -> nil, never [] — an empty list would compare equal to another empty list and
        // pass vacuously, which is precisely the failure this whole file is built to avoid.
        #expect(Self.enumRawValues(in: source, enumName: "Missing") == nil)

        let bare = "enum Bare: String {\n    case alpha, beta\n    case gamma\n}"
        #expect(Self.enumRawValues(in: bare, enumName: "Bare") == ["alpha", "beta", "gamma"])

        // The regression that made this parser necessary in its current form: these enums are exactly
        // the ones growing a localized `displayName`, and its `switch self` body is full of lines
        // beginning with `case `. Reading those as declarations doubles the parsed list and fails the
        // cross-process comparison for a reason that has nothing to do with the contract.
        let withDisplayProperty = """
        enum Companion: String {
            case thriving = "Thriving"
            case sick = "Sick"

            var displayName: String {
                switch self {
                case .thriving: String(localized: "companionState.thriving", defaultValue: "Thriving", bundle: .module)
                case .sick: String(localized: "companionState.sick", defaultValue: "Sick", bundle: .module)
                }
            }
        }
        """
        #expect(
            Self.enumRawValues(in: withDisplayProperty, enumName: "Companion") == ["Thriving", "Sick"],
            "switch arms inside a display property must not be read as case declarations"
        )
    }

    // MARK: - D. Derived-signal values used as logic tokens

    /// Repo-relative path of the factory that mints every derived-signal value.
    static let derivedSignalFactoryPath = "FernletKit/Sources/LocalPersistence/DerivedSignalFactory.swift"

    /// The complete vocabulary `DerivedSignalFactory` can put in a `DerivedSignalRecord.value`.
    ///
    /// `{}` stands for a string interpolation, so the two counted phrases appear here in the shape the
    /// scanner reports them: `"\(gapCount) possible gap\(…)"` reads as `{} possible gap{}`.
    static let frozenSignalValueVocabulary: Set<String> = [
        "insufficient data",
        // moodTrend
        "needs gentleness", "improving", "declining", "steady",
        // energyTrend
        "low", "rising", "dipping",
        // eatingPattern
        "light", "protein-forward", "inconsistent", "consistent",
        // intensityReadiness ("needs rest" = today marked unwell, spec §6a; added 2026-09-23)
        "needs rest", "ready for light", "ready for moderate", "ready for hard",
        // progressionTrend
        "building", "deloading",
        // micronutrientGaps{7,14}Day
        "{} possible gap{}", "{} covered"
    ]

    /// The seven signal names, which are dictionary-style lookup keys (`first(where: { $0.signalName == … })`).
    static let frozenSignalNames = [
        "moodTrend", "energyTrend", "eatingPattern", "progressionTrend",
        "intensityReadiness", "micronutrientGaps7Day", "micronutrientGaps14Day"
    ]

    /// The derived-signal `value` strings are DISPLAY TEXT AND LOGIC TOKENS AT THE SAME TIME — the
    /// exact collision this wall exists to police, and the only one in the tree that is still
    /// unresolved.
    ///
    /// They are rendered to the user verbatim on Home, and they are also `==`-compared by six gates:
    /// the AI-runs-at-all gate (`LaunchPreparationService` drops every signal equal to "insufficient
    /// data" and skips the model entirely when nothing survives), the gentle-offer gate
    /// (`GentleOfferEngine` opens on "needs gentleness"), the recommended-intensity map
    /// (`FernletStore.recommendedWorkoutIntensity`), two Home copy switches, and Home's tone
    /// classifier. Localize a phrase and every one of those comparisons silently stops matching: the
    /// AI stops running, the gentle offer stops appearing, and the workout card loses its
    /// recommendation — with no error anywhere.
    ///
    /// APPROACH: a source scan of the declaration site, plus one live round-trip. Driving all
    /// twenty values through fixtures would mean reproducing each heuristic's thresholds (protein
    /// totals, RPE-weighted load, HRV recovery) in the test, which couples the wall to the thresholds
    /// rather than to the vocabulary — the wrong invariant, and brittle against every tuning change.
    /// The scan pins the vocabulary; the round-trip below proves the scan describes something the
    /// factory really emits.
    @Test func derivedSignalValuesAreTheFrozenLogicVocabulary() throws {
        let source = try RepoRoot.source(Self.derivedSignalFactoryPath)
        let (values, assignmentSites) = Self.signalValueLiterals(in: source)

        #expect(
            assignmentSites >= 20,
            """
            Found only \(assignmentSites) `value = …` assignments in \(Self.derivedSignalFactoryPath) \
            (expected 23) — the factory was restructured and this scan is no longer reading the \
            values it claims to freeze. Re-point the scan rather than lowering the floor.
            """
        )
        #expect(
            values == Self.frozenSignalValueVocabulary,
            """
            The derived-signal vocabulary changed.
              added:   \(values.subtracting(Self.frozenSignalValueVocabulary).sorted())
              removed: \(Self.frozenSignalValueVocabulary.subtracting(values).sorted())
            These strings are shown to the user AND string-compared by six gates (the AI-runs-at-all \
            gate, the gentle-offer gate, the recommended-intensity map, two Home copy switches, and \
            Home's tone classifier). Changing one silently turns a gate off: no error, no crash, the \
            feature just stops happening. If you are localizing them, FORK them first — keep these \
            exact strings as the token and add a display projection at the render sites.
            """
        )
    }

    /// The live half: a one-day window of an empty day must still produce exactly the seven named
    /// signals, all valued with the literal the AI gate compares against.
    ///
    /// Deliberately the trivial fixture. It pins the two things a scan cannot: that `signalName` really
    /// is the lookup key those `first(where:)` calls use, and that "insufficient data" is a string the
    /// factory genuinely emits rather than one this file merely found in the source.
    @Test func derivedSignalFactoryEmitsTheFrozenNamesAndTheAIGateLiteral() {
        let dayKey = "2026-08-19"
        let records = DerivedSignalFactory.makeSignals(
            from: [(dayKey, FernletDay(date: dayKey))],
            todayKey: dayKey
        )

        #expect(
            records.map(\.signalName) == Self.frozenSignalNames,
            """
            DerivedSignalFactory now emits \(records.map(\.signalName)). These names are LOOKUP KEYS — \
            `FernletStore.recommendedWorkoutIntensity()` and the Home cards find their record with \
            `first(where: { $0.signalName == "…" })` and return nil when it is missing, which reads to \
            the user as "the feature is gone", not as an error.
            """
        )
        for record in records {
            #expect(
                record.value == "insufficient data",
                """
                An empty day produced \(record.signalName) = "\(record.value)" instead of \
                "insufficient data". That exact literal is the AI-runs-at-all gate: \
                LaunchPreparationService filters `$0.value != "insufficient data"` and skips the model \
                when nothing survives. A changed literal makes the gate pass on empty data (the model \
                is asked to comment on nothing) or fail on real data (the model never runs at all).
                """
            )
        }
    }

    /// The six gates that string-compare a derived-signal value, pinned at their call sites.
    ///
    /// Freezing the factory's output is only half the contract — the other half is that the consumers
    /// still compare against those literals. Pinned by source scan because these live in the app
    /// target's view and store layers, where constructing the surrounding state is far more fragile
    /// than reading the comparison itself.
    ///
    /// If one of these gates is refactored to compare against a NAMED CONSTANT instead of a literal,
    /// that is an improvement — re-point the pin at the new call site, do not delete it.
    @Test func theSixSignalValueGatesStillCompareTheFrozenLiterals() throws {
        let gates: [(path: String, needle: String, consequence: String)] = [
            ("App/Fernlet/LaunchPreparationService.swift", #"$0.value != "insufficient data""#,
             "the AI-runs-at-all gate: with no match, every signal survives the filter and the model is asked to comment on an empty day"),
            ("App/Fernlet/GentleOffers.swift", #"moodTrendValue == "needs gentleness""#,
             "the gentle-offer gate: with no match, the offer never appears on the days it exists for"),
            ("App/Fernlet/FernletStore.swift", #"case "ready for hard": return .hard"#,
             "the recommended-intensity map: with no match it returns nil and the workout card loses its recommendation"),
            ("App/Fernlet/FernletStore.swift", #"case "needs rest": return .light"#,
             "the rest-day intensity map: with no match an unwell day recommends nothing and the Move root commits `?? .moderate`"),
            ("App/Fernlet/FernletStore.swift", #"?.value == "needs rest""#,
             "`needsRestToday`: with no match every rest-day surface on Move (light-only chips, the gentle plan, the soft copy) silently switches off"),
            ("App/Fernlet/HomeView.swift", #"?.value == "needs rest""#,
             "Home's rest line: with no match an unwell user is back to hearing the ordinary signal lines"),
            ("App/Fernlet/HomeView.swift", #"mood.value == "needs gentleness""#,
             "Home's mood copy: with no match the card shows the generic line on the days that most need the gentle one"),
            ("App/Fernlet/HomeView.swift", #"readiness.value == "ready for hard""#,
             "Home's readiness copy: with no match the push/restore guidance silently disappears"),
            ("App/Fernlet/HomeView.swift", #"lower.contains("declining")"#,
             "Home's tone classifier: with no match a declining trend is rendered in the upbeat tone")
        ]
        for gate in gates {
            let source = try RepoRoot.source(gate.path)
            #expect(
                source.contains(gate.needle),
                """
                \(gate.path) no longer contains `\(gate.needle)`. That comparison is \(gate.consequence). \
                Either the literal drifted from DerivedSignalFactory (fix the drift) or the gate moved \
                to a named constant (an improvement — re-point this pin at the new call site).
                """
            )
        }
    }

    /// Fixture: the `value = …` literal extractor reads plain literals, the literals passed to
    /// `trendValue(rising:falling:steady:)`, and an interpolated literal whose interpolation itself
    /// contains string literals — the shape `micronutrientTrend` actually writes.
    @Test func signalValueExtractorReadsPlainAndInterpolatedLiterals() {
        let source = #"""
        func f() {
            let value: String
            if a {
                value = "insufficient data"
            } else if b {
                value = trendValue(scores: s, rising: "improving", falling: "declining", steady: "steady")
            } else {
                value = "\(gapCount) possible gap\(gapCount == 1 ? "" : "s")"
            }
            let other = "not a signal value"
        }
        """#
        let (values, sites) = Self.signalValueLiterals(in: source)
        #expect(sites == 3)
        #expect(values == ["insufficient data", "improving", "declining", "steady", "{} possible gap{}"])
        // A literal that is not assigned to `value` must not enter the vocabulary — otherwise the
        // frozen set would churn with every unrelated string in the file.
        #expect(!values.contains("not a signal value"))
    }

    // MARK: - D2. The display half of the derived-signal fork, and Home's other draw-time mappings

    /// Every value `DerivedSignalFactory` can mint draws through its own catalog key.
    ///
    /// Part D freezes the tokens; this is the other half of the fork (Spanish round step 2, Home
    /// lane, 2026-10-20). The Trends card used to draw a value with `.capitalized` on the raw token,
    /// which no translation can survive; ``SignalPresentation/valueLabel(for:addressing:)`` is now an exact-match
    /// table from token to key. The vocabulary is expanded from ``frozenSignalValueVocabulary`` (the
    /// two counted shapes at one and at many, since the factory splices an English plural into the
    /// gap token), and each label is checked in English against the capitalized rendering it
    /// replaced: byte-identical on screen today, and red for a token the table forgot, which falls
    /// through to the raw lowercase token.
    @Test @MainActor func everyFrozenSignalValueDrawsThroughItsDisplayKey() throws {
        let counted = ["1 possible gap", "3 possible gaps", "1 covered", "5 covered"]
        let values = Self.frozenSignalValueVocabulary.filter { !$0.contains("{}") }.sorted() + counted
        #expect(values.count == 22, "the frozen vocabulary changed size; extend this expansion with it")
        // The one value whose words changed on purpose (game feel, owner-approved 2026-12-02):
        // "insufficient data" reads "Not enough days yet", no longer its token in title case.
        let reworded = ["insufficient data": "Not enough days yet"]
        for value in values {
            #expect(SignalPresentation.valueLabel(for: value, addressing: .masculine) == (reworded[value] ?? value.capitalized),
                    "Trends draws \"\(value)\" as \"\(SignalPresentation.valueLabel(for: value, addressing: .masculine))\" — the value has no display key")
        }
        let unknown = "a token from a newer build"
        #expect(SignalPresentation.valueLabel(for: unknown, addressing: .masculine) == unknown, "an unknown token is drawn as it is")
        for name in Self.frozenSignalNames {
            #expect(SignalPresentation.title(for: name) != name, "the \(name) signal has no display title")
        }
        let home = try RepoRoot.source("App/Fernlet/HomeView.swift")
        #expect(!home.contains("value.capitalized"),
                "HomeView capitalizes a signal token in code again — that rendering cannot be translated")
    }

    /// Home's mood thought is one whole sentence per `FeelingTag`.
    ///
    /// It used to lowercase the mood chip's localized label and splice it into an English sentence.
    /// Each sentence must read exactly as the spliced one did in English, and the splice must not
    /// come back.
    @Test @MainActor func homeMoodThoughtIsOneSentencePerFeelingTag() throws {
        for tag in FeelingTag.allCases {
            #expect(HomeCopy.journalMoodThought(tag, addressing: .masculine)
                    == "You marked today as \(tag.rawValue). Let that be enough information for now.")
        }
        let home = try RepoRoot.source("App/Fernlet/HomeView.swift")
        #expect(!home.contains("label.lowercased()"),
                "Home lowercases a localized label into a sentence again; give each case its own key")
    }

    /// The photowall's seeded default captions are resolved where the seeds are built, once.
    ///
    /// Two lanes of the Spanish round fixed them from opposite ends (resolved in
    /// `LaunchPreparationService`; mapped by exact match at draw time in HomeView). Seeds live in
    /// memory only and are rebuilt every launch, so resolving at build time is correct and the draw-
    /// time mapping was retired at integration. This pins that a second mapping does not come back.
    @Test func photowallDefaultCaptionsAreResolvedOnceWhereTheSeedsAreBuilt() throws {
        let producer = try RepoRoot.source("App/Fernlet/LaunchPreparationService.swift")
        for word in ["morning", "meal", "movement", "moment"] {
            #expect(producer.contains("\"photowall.caption.\(word)\""), "LaunchPreparationService no longer resolves the \(word) caption")
        }
        let home = try RepoRoot.source("App/Fernlet/HomeView.swift") + RepoRoot.source("App/Fernlet/HomeCopy.swift")
        #expect(!home.contains("photowallCaption("), "a draw-time caption mapping is back; the seeds already arrive resolved")
    }

    // MARK: - E. The SwiftUI display-literal wall

    /// SwiftUI initializers whose first parameter is a `LocalizedStringKey`.
    ///
    /// A bare literal handed to one of these inside a package module is looked up in `Bundle.main`
    /// — the APP's bundle — which never consults the module's own catalog. Same silent failure as
    /// part A, different door: part A watches `String(localized:)`, this watches the SwiftUI half,
    /// and until this test existed the SwiftUI half was completely unguarded. Eighteen live
    /// violations were sitting in `FernletUI` and `ProximityKit` on the day it was written.
    ///
    /// Matched only when the literal is the FIRST argument, so `Text(verbatim:)`,
    /// `Image(systemName:)` and every already-resolved `FernletUICopy.…` call are non-matches by
    /// construction rather than by exclusion list.
    static let displayInitializers = [
        "Text", "Button", "Label", "Toggle", "TextField", "SecureField", "Picker", "Section",
        "Stepper", "Link", "NavigationLink", "ProgressView", "Menu", "DatePicker",
        "ContentUnavailableView", "LocalizedStringKey", "LocalizedStringResource",
        // FernletUI's shared pieces (Game feel item 2): their titles are `LocalizedStringKey` too.
        "FernletPromptButton", "FernletMenuButton",
    ]

    /// View modifiers whose first parameter is a `LocalizedStringKey`, with the same `Bundle.main`
    /// default and the same silent failure.
    ///
    /// `accessibilityIdentifier` is deliberately ABSENT: an identifier is a token, frozen English
    /// forever, and a wall that demanded a bundle there would be asking for the wrong thing.
    /// `accessibilityLabel`/`Value`/`Hint` have no `bundle:` parameter of their own, so the fix at
    /// those sites is to pass `Text("…", bundle: .module)` — which this scan then sees as a
    /// correct `Text(` call and the modifier as a non-literal first argument.
    static let displayModifiers = [
        "navigationTitle", "navigationBarTitle", "alert", "confirmationDialog",
        "accessibilityLabel", "accessibilityValue", "accessibilityHint",
        "accessibilityAction", "accessibilityInputLabels", "help", "fernletPrompt",
    ]

    /// One SwiftUI display call in package source whose first argument is a string literal.
    struct DisplayLiteralSite: Hashable, Sendable {
        /// Repo-relative path of the file.
        let path: String
        /// 1-based line of the call head.
        let line: Int
        /// The initializer or modifier name, e.g. `Text` or `.alert`.
        let head: String
        /// The literal's text, interpolations collapsed to `{}`.
        let literal: String
        /// Whether a `bundle:` argument appears anywhere in the call span.
        let passesBundle: Bool

        /// `path:line: Head("literal")` — pasteable straight into a search.
        var report: String { "\(path):\(line): \(head)(\"\(literal)\")" }
    }

    /// Inside an SPM module, SwiftUI resolves a `LocalizedStringKey` against `Bundle.main` unless a
    /// `bundle:` argument is passed — and most of these APIs have no `bundle:` parameter at all, so
    /// the only correct form is to resolve first (a copy vault: `FernletUICopy`, `FernletLockCopy`,
    /// `FernletProximityUICopy`, `FernletConnectionsCopy`) or to wrap in `Text(_:bundle:)`.
    ///
    /// This is the exact sibling of ``everyPackageLocalizedStringPassesModuleBundle()`` and exists
    /// because that test could not see SwiftUI. `CLAUDE.md`'s localization-wall paragraph has always
    /// named BOTH doors — "`String(localized:)` **and** SwiftUI's `LocalizedStringKey`" — but only
    /// the first was enforced, which is why `SheetSaveBar`'s `"Save"` default could carry a written
    /// note admitting it was broken and still ship.
    ///
    /// The FLOOR is on files scanned, for the same reason as part A: zero violations is the
    /// intended steady state, and is indistinguishable from a scan that read nothing.
    @Test func packageDisplayLiteralsPassModuleBundle() throws {
        let (sites, filesScanned) = try Self.scanPackageForDisplayLiterals()

        #expect(
            filesScanned >= Self.minimumPackageFilesScanned,
            """
            Scanned only \(filesScanned) Swift files under \(Self.packageSourceRoot) (floor \
            \(Self.minimumPackageFilesScanned)) — the root moved or the enumerator broke, and this \
            wall is now passing without looking at anything.
            """
        )

        let offenders = sites.filter { !$0.passesBundle }
        #expect(
            offenders.isEmpty,
            """
            \(offenders.count) SwiftUI display literal(s) inside FernletKit resolve against \
            Bundle.main and will render untranslated English FOREVER — clean build, no warning, no \
            other failing test. Resolve through the module's copy vault (FernletUICopy, \
            FernletLockCopy, FernletProximityUICopy, FernletConnectionsCopy) with \
            `String(localized:…, bundle: .module)`, or pass `Text("…", bundle: .module)`:
            \(offenders.map(\.report).sorted().joined(separator: "\n"))
            """
        )

        let held = try Self.scanPackageForHeldKeys()
        #expect(
            held.isEmpty,
            """
            \(held.count) `LocalizedStringKey` member(s) inside FernletKit hold a literal of their \
            own. A key carries no bundle, so it resolves against Bundle.main and never sees the \
            module's catalog — moving the literal from a call site into a property hides it from \
            every call-site scan without fixing anything. Resolve through the module's copy vault \
            and type the member `String`. (A LocalizedStringKey PARAMETER is correct — that is a \
            caller's key, and it is FernletUI's whole architecture.)
            \(held.map(\.report).sorted().joined(separator: "\n"))
            """
        )
    }

    /// Scans package source for `LocalizedStringKey` members holding their own literals.
    static func scanPackageForHeldKeys() throws -> [DisplayLiteralSite] {
        let rootURL = RepoRoot.url(packageSourceRoot)
        guard let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else {
            Issue.record("Could not enumerate \(packageSourceRoot) — the held-key wall is unenforced.")
            return []
        }
        var sites: [DisplayLiteralSite] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let source = try String(contentsOf: url, encoding: .utf8)
            let relativePath = url.path.replacingOccurrences(of: RepoRoot.url.path + "/", with: "")
            for found in localizedStringKeyLiteralDeclarations(in: source) {
                sites.append(DisplayLiteralSite(
                    path: relativePath, line: found.line, head: "LocalizedStringKey",
                    literal: found.text, passesBundle: false
                ))
            }
        }
        return sites
    }

    /// Fixture: the display-literal scanner fires on each shape it must catch and stays silent on
    /// each shape it must not.
    ///
    /// Without this the wall is unfalsifiable — it is expected to report zero forever, which looks
    /// exactly like a matcher that never runs.
    @Test func displayLiteralScannerSeparatesKeysFromResolvedText() {
        // The two shapes that were actually shipping in the tree.
        #expect(Self.displayLiterals(in: #"Button("Cancel", action: onCancel)"#).count == 1)
        #expect(Self.displayLiterals(in: #"Text("Keep as friends?")"#).first?.literal == "Keep as friends?")

        // A modifier head needs its leading dot; the same word as a declaration must not match.
        #expect(Self.displayLiterals(in: #".accessibilityLabel("12 coins")"#).count == 1)
        #expect(Self.displayLiterals(in: #"func accessibilityLabel("x")"#).isEmpty)

        // The correct forms.
        #expect(Self.displayLiterals(in: #"Text(verbatim: FernletUICopy.save)"#).isEmpty)
        #expect(Self.displayLiterals(in: #"Button(FernletUICopy.cancel, action: action)"#).isEmpty)
        #expect(Self.displayLiterals(in: #"Text("Hello", bundle: .module)"#).first?.passesBundle == true)

        // A literal that is not the FIRST argument is somebody else's parameter, not a key.
        #expect(Self.displayLiterals(in: #"Label(FernletUICopy.done, systemImage: "checkmark")"#).isEmpty)

        // Substring safety: an identifier ENDING in a head word is not that head.
        #expect(Self.displayLiterals(in: #"SheetText("caption")"#).isEmpty)
        #expect(Self.displayLiterals(in: #"myButton("x")"#).isEmpty)

        // Comments naming a call are documentation, not a call — the lesson part A learned the
        // hard way when six doc comments warning against localizing failed CI.
        #expect(Self.displayLiterals(in: #"// never write Text("Hello") here"#).isEmpty)
        #expect(Self.displayLiterals(in: "/* Text(\"Hello\") */\nlet y = 1").isEmpty)
        #expect(Self.displayLiterals(in: #"let sample = "Text(\"Hello\")""#).isEmpty,
                "a call named inside a string literal is data, not a call site")

        // A `bundle:` written inside a COMMENT in the span must not fake the argument.
        let faked = """
        Text("Hello",
             // bundle: .module was never added
             tableName: nil)
        """
        #expect(Self.displayLiterals(in: faked).first?.passesBundle == false)

        // Multi-line: the literal on a later line than the head still matches, and a paren inside
        // the literal does not end the span early.
        let multiline = """
        Text(
            "Meals (today)",
            bundle: .module
        )
        """
        #expect(Self.displayLiterals(in: multiline).first?.passesBundle == true)

        // THE TERNARY. Six of these were live in ProximityKit and the first draft of this rule —
        // which required the literal to be the first token — saw none of them.
        #expect(Self.displayLiterals(in: #"Button(isKept ? "Keeping" : "Keep") { toggle() }"#).count == 1)
        #expect(Self.displayLiterals(in: #"Button(isKept ? copy.keeping : copy.keep) { toggle() }"#).isEmpty)

        // The held-key form: the literal moved out of the call and into a property.
        let heldKey = """
        private var explainerText: LocalizedStringKey {
            saveToPhotos == nil ? "Choose which to save." : "Choose which to keep."
        }
        """
        #expect(Self.localizedStringKeyLiteralDeclarations(in: heldKey).count == 1)

        let resolvedProperty = """
        private var explainerText: String {
            saveToPhotos == nil ? FernletProximityUICopy.Review.explainerSave : FernletProximityUICopy.Review.explainerKeep
        }
        """
        #expect(Self.localizedStringKeyLiteralDeclarations(in: resolvedProperty).isEmpty)

        // A `LocalizedStringKey` PARAMETER is the correct architecture, not a violation — it is the
        // caller's key, harvested into the caller's catalog.
        let parameter = """
        public init(_ label: LocalizedStringKey, @ViewBuilder content: () -> Content) {
            self.label = Text(label)
        }
        """
        #expect(Self.localizedStringKeyLiteralDeclarations(in: parameter).isEmpty)

        // A stored property fed from such a parameter holds no literal of its own.
        #expect(Self.localizedStringKeyLiteralDeclarations(in: "    var placeholder: LocalizedStringKey").isEmpty)

        // The one-line forms. The first draft of the span reader missed BOTH — it required the
        // literal to be on a later line than the `{` — which the plant-it-and-watch-it-fail run
        // caught and no fixture would have.
        #expect(Self.localizedStringKeyLiteralDeclarations(
            in: #"    private var planted: LocalizedStringKey { "Planted" }"#).count == 1)
        #expect(Self.localizedStringKeyLiteralDeclarations(
            in: #"    let planted: LocalizedStringKey = "Planted""#).count == 1)
    }

    /// Fixture: the eight shapes an adversarial review used to walk straight through the first
    /// draft of these rules. One `#expect` per measured evasion; each was green before the
    /// hardening and is red now.
    @Test func hardenedRulesCatchTheMeasuredEvasions() {
        // (a) A parameter DEFAULT — the shape review §4.0 is literally about, and it carries no
        //     `var`/`let` for the property rule to key off.
        #expect(Self.localizedStringKeyLiteralDeclarations(
            in: #"    public init(label: LocalizedStringKey = "Save", disabled: Bool = false) {"#).count == 1)
        // …while a bare key parameter stays correct: that is the CALLER's key.
        #expect(Self.localizedStringKeyLiteralDeclarations(
            in: "    public init(_ label: LocalizedStringKey, disabled: Bool = false) {").isEmpty)
        // …and a literal default on a DIFFERENT parameter is not blamed on this one.
        #expect(Self.localizedStringKeyLiteralDeclarations(
            in: #"    init(_ label: LocalizedStringKey, identifier: String = "row") {"#).isEmpty)

        // (b) A function RETURNING a key — the property shape one keyword away.
        let returningFunction = """
        private func primaryActionLabel() -> LocalizedStringKey {
            saveToPhotos == nil ? "Save selected" : "Keep selected"
        }
        """
        #expect(Self.localizedStringKeyLiteralDeclarations(in: returningFunction).count == 1)

        // (c) The array spelling, which `": LocalizedStringKey"` could never match.
        #expect(Self.localizedStringKeyLiteralDeclarations(
            in: #"    static let names: [LocalizedStringKey] = ["Hat", "Face"]"#).count == 1)
        #expect(Self.localizedStringKeyLiteralDeclarations(
            in: #"    var title: LocalizedStringKey? = "Untitled""#).count == 1)

        // (d) + (e) Two heads that were simply missing from the lists.
        #expect(Self.displayLiterals(in: #".accessibilityAction(named: "Retry") { retry() }"#).count == 1)
        #expect(Self.displayLiterals(in: #"ContentUnavailableView("No meals yet", systemImage: "fork.knife")"#).count == 1)
        // A label-less action is a closure, not copy.
        #expect(Self.displayLiterals(in: ".accessibilityAction { retry() }").isEmpty)

        // (f) A MULTI-LINE signature. Rule F was line-based, so wrapping the parameter list hid the
        //     name from the return type. Nothing more exotic than a line break was needed.
        let wrappedSignature = """
        private func shutterAccessibilityLabel(
            canShoot: Bool
        ) -> String {
        """
        #expect(Self.stringTypedAccessibilityCopy(in: wrappedSignature).count == 1)
        // The same signature, correctly typed, still passes.
        let wrappedCorrect = """
        private func shutterAccessibilityLabel(
            canShoot: Bool
        ) -> Text {
        """
        #expect(Self.stringTypedAccessibilityCopy(in: wrappedCorrect).isEmpty)

        // (h) The verbatim exemption is now ARGUMENT-LEVEL. A literal that merely contains the
        //     word, or an interpolation of a variable named for it, no longer exempts the call.
        #expect(Self.displayLiterals(in: #"Text("Read this verbatim, please")"#).count == 1)
        #expect(Self.displayLiterals(in: #"Text("Signed \(verbatimFingerprint) today")"#).count == 1)
        // The real label still exempts, and so does a `verbatim`-prefixed one.
        #expect(Self.displayLiterals(in: #"Text(verbatim: "already final")"#).isEmpty)
        #expect(Self.displayLiterals(in: #"SheetTextEditor(verbatimPlaceholder: "already final")"#).isEmpty)

        // (g) is NOT here, and cannot be: a member renamed to `spokenName: String` matches no name
        //     fragment any rule can know in advance. That evasion is answered by the pinned list in
        //     `forkedMembers`, and its residue is stated in this file's header.
    }

    /// Fixture: the MULTI-LINE collection forms of evasion (c).
    ///
    /// The first fix for (c) was verified against a one-line array and declared closed; a second
    /// review pointed out that the fixture had flattened the very thing that made it an evasion.
    /// Wrapped across lines the array escaped twice over: ``logicalLines(in:)`` joined only round
    /// brackets, so the literals were never in the declaration's text, and
    /// ``declarationSpanHoldsLiteral(_:startingAt:)`` bails on a declaration with no `{`.
    @Test func multiLineCollectionsOfKeysAreCaught() {
        let wrappedArray = """
        private static let paletteNames: [LocalizedStringKey] = [
            "Near-black",
            "Bark",
        ]
        """
        #expect(Self.localizedStringKeyLiteralDeclarations(in: wrappedArray).count == 1)

        let wrappedDictionary = """
        static let bySlot: [String: LocalizedStringKey] = [
            "hat": "Hat",
            "face": "Face",
        ]
        """
        #expect(Self.localizedStringKeyLiteralDeclarations(in: wrappedDictionary).count == 1)

        // A wrapped collection of ALREADY-RESOLVED strings is the correct shape and stays clean.
        let wrappedResolved = """
        private static var paletteNames: [String] = [
            FernletUICopy.nearBlack,
            FernletUICopy.bark,
        ]
        """
        #expect(Self.localizedStringKeyLiteralDeclarations(in: wrappedResolved).isEmpty)

        // The joiner itself: square brackets now carry a unit across lines, and braces still do not
        // (a joined function body would make every rule read one enormous string).
        #expect(Self.logicalLines(in: "let a = [\n  1,\n  2\n]").first?.text == "let a = [ 1, 2 ]")
        #expect(Self.logicalLines(in: "func f() {\n  let x = 1\n}").first?.text == "func f() {")
        #expect(Self.delimiterBalance("let a = [") == 1)
        #expect(Self.delimiterBalance("]") == -1)
        #expect(Self.delimiterBalance(#"let s = "a [ b""#) == 0)
    }

    /// Fixture: `bundle: .main` inside a package is a violation, not a pass.
    ///
    /// The rule asked only whether a `bundle:` argument existed, so the one wrong value it will
    /// ever realistically be given — `.main`, the app's bundle, which is what an app→package move
    /// leaves behind — read as compliant. It is the same silent English as passing no bundle at all.
    @Test func onlyTheModuleBundleCountsInsidePackageSource() {
        let main = #"String(localized: "Saved", bundle: .main)"#
        #expect(Self.localizedCalls(in: main).first?.passesBundle == false)
        #expect(Self.localizedCalls(in: #"String(localized: "Saved", bundle: Bundle.main)"#).first?.passesBundle == false)

        // The correct spellings, both of them.
        #expect(Self.localizedCalls(in: #"String(localized: "Saved", bundle: .module)"#).first?.passesBundle == true)
        #expect(Self.localizedCalls(in: #"String(localized: "Saved", bundle: Bundle.module)"#).first?.passesBundle == true)

        // A trailing argument must not swallow the bundle value.
        #expect(Self.localizedCalls(in: #"String(localized: "Saved", bundle: .module, comment: "x")"#)
                .first?.passesBundle == true)
        #expect(Self.localizedCalls(in: #"String(localized: "Saved", bundle: .main, comment: "x")"#)
                .first?.passesBundle == false)

        // The SwiftUI half keys off the same helper.
        #expect(Self.displayLiterals(in: #"Text("Saved", bundle: .main)"#).first?.passesBundle == false)
        #expect(Self.displayLiterals(in: #"Text("Saved", bundle: .module)"#).first?.passesBundle == true)
    }

    /// Fixture: ``logicalLines(in:)`` joins a wrapped signature and leaves everything else alone.
    @Test func logicalLinesJoinWrappedSignaturesOnly() {
        let wrapped = """
        func f(
            a: Int,
            b: Int
        ) -> String {
            return "x"
        }
        """
        let units = Self.logicalLines(in: wrapped)
        #expect(units.first?.text == "func f( a: Int, b: Int ) -> String {")
        #expect(units.first?.line == 1)
        // The body lines are their own units — joining must not swallow the whole declaration.
        #expect(units.contains { $0.text == "return \"x\"" })

        // A balanced line is returned untouched, at its own 1-based number.
        let flat = "let a = 1\nlet b = f(2)"
        #expect(Self.logicalLines(in: flat).map(\.text) == ["let a = 1", "let b = f(2)"])
        #expect(Self.logicalLines(in: flat).map(\.line) == [1, 2])

        // A paren inside a string literal or a trailing comment must not unbalance the count.
        #expect(Self.delimiterBalance(#"let s = "a ( b""#) == 0)
        #expect(Self.delimiterBalance("let a = 1  // note (see above)") == 0)
    }

    /// Every display-literal call in `source`. Pure + testable; comments and nested string literals
    /// are skipped through the same ``skipNonCode(_:from:)`` every other scan in this file uses.
    static func displayLiterals(in source: String) -> [DisplayLiteralSite] {
        let chars = Array(source)
        var sites: [DisplayLiteralSite] = []
        var index = 0
        var line = 1
        while index < chars.count {
            if let skip = skipNonCode(chars, from: index) {
                line += countNewlines(chars, from: index, to: skip)
                index = max(skip, index + 1)
                continue
            }
            if chars[index] == "\n" { line += 1 }
            guard let head = displayCallHead(chars, at: index) else {
                index += 1
                continue
            }
            let end = endOfCall(chars, openParen: head.openParen)
            let literal = readStringLiteral(chars, from: head.quote)
            sites.append(DisplayLiteralSite(
                path: "", line: line, head: head.name, literal: literal.text,
                passesBundle: resolvesAgainstModuleBundle(code(chars, from: index, to: end))
            ))
            line += countNewlines(chars, from: index, to: end)
            index = max(end, index + 1)
        }
        return sites
    }

    /// When a display initializer or modifier head starts at `index` AND its FIRST ARGUMENT contains
    /// a string literal, that head's name plus the offsets of its `(` and of the literal's opening
    /// quote; otherwise nil.
    ///
    /// "The first argument contains a literal" — rather than "begins with one" — is what catches the
    /// shape that got past the first draft of this rule and shipped:
    /// `Button(isKept ? "Keeping" : "Keep")`. Six live literals in `ProximityKit` were hiding inside
    /// ternaries and were only found because adding that module's catalog made the harvester write
    /// them out as valueless keys.
    ///
    /// A first argument mentioning `verbatim` is exempt by construction: that label is this repo's
    /// marker for text that is already final, and it is chosen by typing it.
    static func displayCallHead(
        _ chars: [Character], at index: Int
    ) -> (name: String, openParen: Int, quote: Int)? {
        for name in displayModifiers where matches(chars, at: index, ".\(name)") {
            if let found = literalArgument(chars, after: index + name.count + 1) {
                return (".\(name)", found.openParen, found.quote)
            }
        }
        guard index == 0 || !isIdentifierCharacter(chars[index - 1]) else { return nil }
        for name in displayInitializers where matches(chars, at: index, name) {
            if let found = literalArgument(chars, after: index + name.count) {
                return (name, found.openParen, found.quote)
            }
        }
        return nil
    }

    /// The `(` at or after `index` and the opening quote of the first string literal inside its
    /// FIRST argument, when there is one; otherwise nil.
    static func literalArgument(_ chars: [Character], after index: Int) -> (openParen: Int, quote: Int)? {
        let cursor = skipWhitespace(chars, from: index)
        guard cursor < chars.count, chars[cursor] == "(" else { return nil }
        let openParen = cursor
        let argumentEnd = endOfFirstArgument(chars, openParen: openParen)
        // ARGUMENT-LEVEL exemption, not span-level. The first draft asked whether the word
        // "verbatim" appeared anywhere in the first argument, which any literal could satisfy on
        // its own: `Text("read this verbatim")` exempted itself, and so did an interpolation of a
        // variable that merely happened to be named `verbatimSomething`. Only the argument LABEL
        // counts now, because the label is the thing an author has to type on purpose.
        if let label = firstArgumentLabel(chars, openParen: openParen),
           label.lowercased().hasPrefix("verbatim") {
            return nil
        }
        guard let quote = firstQuote(chars, from: openParen + 1, to: argumentEnd) else { return nil }
        return (openParen, quote)
    }

    /// The first argument's LABEL (the identifier before its `:`), or nil when the first argument is
    /// unlabelled — which a string literal always is.
    static func firstArgumentLabel(_ chars: [Character], openParen: Int) -> String? {
        var cursor = skipWhitespace(chars, from: openParen + 1)
        var label = ""
        while cursor < chars.count, isIdentifierCharacter(chars[cursor]), chars[cursor] != "." {
            label.append(chars[cursor])
            cursor += 1
        }
        guard !label.isEmpty else { return nil }
        cursor = skipWhitespace(chars, from: cursor)
        guard cursor < chars.count, chars[cursor] == ":" else { return nil }
        return label
    }

    /// Index just past the first top-level argument of the call opening at `openParen` — the first
    /// `,` at nesting depth 1, or the closing `)`.
    static func endOfFirstArgument(_ chars: [Character], openParen: Int) -> Int {
        var depth = 0
        var index = openParen
        while index < chars.count {
            if let skip = skipNonCode(chars, from: index) {
                index = max(skip, index + 1)
                continue
            }
            let character = chars[index]
            if character == "(" || character == "[" || character == "{" { depth += 1 }
            if character == ")" || character == "]" || character == "}" {
                depth -= 1
                if depth <= 0 { return index }
            }
            if character == ",", depth == 1 { return index }
            index += 1
        }
        return chars.count
    }

    /// The index of the first string-literal quote in `from..<to`, skipping comments.
    static func firstQuote(_ chars: [Character], from: Int, to: Int) -> Int? {
        var index = from
        let end = min(to, chars.count)
        while index < end {
            if chars[index] == "\"" { return index }
            if chars[index] == "/", let skip = skipNonCode(chars, from: index) {
                index = max(skip, index + 1)
                continue
            }
            index += 1
        }
        return nil
    }

    /// Declarations in package source that HOLD a `LocalizedStringKey` literal of their own, in any
    /// of the three shapes a key can hide in.
    ///
    /// The second half of the ternary lesson, hardened after an adversarial review landed 3 of its
    /// 8 evasions here. `private var explainerText: LocalizedStringKey { … }` moves the literal out
    /// of the call and into a property, where no call-site scan can see it — and a key held in
    /// package source carries no bundle, so it still resolves against `Bundle.main`. The first
    /// draft caught only that one shape. All three are caught now:
    ///
    /// - **S — stored or computed property.** `var x: LocalizedStringKey { "…" }`, and the array,
    ///   optional and dictionary spellings (`[LocalizedStringKey]`, `LocalizedStringKey?`), which
    ///   the old `": LocalizedStringKey"` substring silently missed.
    /// - **P — parameter with a literal DEFAULT.** `init(label: LocalizedStringKey = "Save")` — the
    ///   exact shape review §4.0 exists to fix, and it has no `var`/`let` to key off. Only the
    ///   default is a violation; a bare `LocalizedStringKey` parameter is the opposite of one, and
    ///   is `FernletUI`'s whole architecture (it is the CALLER's key).
    /// - **R — function RETURNING a key.** `func label() -> LocalizedStringKey { cond ? "a" : "b" }`
    ///   is the property shape one keyword away, and evaded the property rule completely.
    ///
    /// Every span scan is bounded (Power of 10 rule 2): a declaration is read for at most
    /// ``maximumDeclarationLines`` lines, so a missing closing brace cannot run to end of file.
    static func localizedStringKeyLiteralDeclarations(in source: String) -> [(line: Int, text: String)] {
        let rawLines = source.components(separatedBy: "\n")
        var found: [(line: Int, text: String)] = []
        for unit in logicalLines(in: source) {
            let trimmed = unit.text
            guard !trimmed.hasPrefix("//"), !trimmed.hasPrefix("*") else { continue }
            guard declaresType(trimmed, named: "LocalizedStringKey") else { continue }
            if parameterHoldsLiteralDefault(trimmed, type: "LocalizedStringKey") {
                found.append((unit.line, trimmed))
                continue
            }
            guard isPropertyOrKeyReturningFunction(trimmed, type: "LocalizedStringKey") else { continue }
            // BOTH halves, because a value can live in either place. The joined logical line holds
            // an `= "…"` or an `= [ … ]` collection (square brackets are joined); the raw brace span
            // holds a multi-line computed body, which is NOT joined. Checking only the span missed
            // every multi-line array and dictionary — the span reader bails when a declaration has
            // no `{` at all.
            if valueHoldsLiteral(trimmed) || declarationSpanHoldsLiteral(rawLines, startingAt: unit.line - 1) {
                found.append((unit.line, trimmed))
            }
        }
        return found
    }

    /// True when `text` mentions `name` in TYPE position — after a `:` or a `->`, through any number
    /// of brackets, optionals and generic braces.
    ///
    /// Written as a token test rather than the old `": \(name)"` substring because `[Type]`,
    /// `Type?` and `[String: Type]` are all the same declaration wearing different punctuation, and
    /// the array spelling was a measured evasion.
    static func declaresType(_ text: String, named name: String) -> Bool {
        let chars = Array(text)
        var index = 0
        while index < chars.count {
            guard matches(chars, at: index, name) else {
                index += 1
                continue
            }
            let after = index + name.count
            let boundedAfter = after >= chars.count || !isIdentifierCharacter(chars[after]) || chars[after] == "."
            if boundedAfter, typePositionPrecedes(chars, before: index) { return true }
            index = after
        }
        return false
    }

    /// True when a `:` or `->` introduces the type starting at `index`, ignoring the brackets and
    /// whitespace a container type puts in between.
    static func typePositionPrecedes(_ chars: [Character], before index: Int) -> Bool {
        var cursor = index - 1
        var steps = 0
        while cursor >= 0, steps < 64 {
            let character = chars[cursor]
            if character == ":" { return true }
            if character == ">", cursor > 0, chars[cursor - 1] == "-" { return true }
            guard character == " " || character == "[" || character == "<" || character == "(" else { return false }
            cursor -= 1
            steps += 1
        }
        return false
    }

    /// True when `text` is a `var`/`let` declaration of `type`, or a function RETURNING it.
    static func isPropertyOrKeyReturningFunction(_ text: String, type: String) -> Bool {
        if text.hasPrefix("var ") || text.hasPrefix("let ")
            || text.contains(" var ") || text.contains(" let ") { return true }
        guard let arrow = text.range(of: "->") else { return false }
        return declaresType(String(text[arrow.lowerBound...]), named: type)
    }

    /// True when a parameter of `type` carries a string-literal DEFAULT.
    ///
    /// Scans forward from the type to the end of that ONE parameter (its top-level `,` or the
    /// closing `)`), so a literal default on a *different* parameter — `Bool = false, name: String
    /// = "x"` beside a clean `LocalizedStringKey` — cannot be blamed on this one.
    static func parameterHoldsLiteralDefault(_ text: String, type: String) -> Bool {
        let chars = Array(text)
        var index = 0
        while index < chars.count {
            guard matches(chars, at: index, type), typePositionPrecedes(chars, before: index) else {
                index += 1
                continue
            }
            let end = endOfParameter(chars, from: index + type.count)
            let slice = String(chars[min(index, end)..<end])
            if slice.contains("="), firstQuote(chars, from: index, to: end) != nil { return true }
            index = max(end, index + 1)
        }
        return false
    }

    /// Index of the `,` or `)` ending the parameter that starts at `index`.
    static func endOfParameter(_ chars: [Character], from index: Int) -> Int {
        var depth = 0
        var cursor = index
        while cursor < chars.count {
            if let skip = skipNonCode(chars, from: cursor) {
                cursor = max(skip, cursor + 1)
                continue
            }
            let character = chars[cursor]
            if character == "(" || character == "[" || character == "<" { depth += 1 }
            if character == ")" || character == "]" || character == ">" {
                if depth <= 0 { return cursor }
                depth -= 1
            }
            if character == ",", depth <= 0 { return cursor }
            cursor += 1
        }
        return chars.count
    }

    /// Source lines with their continuations joined, so a declaration split across lines is ONE unit.
    ///
    /// A line whose round OR SQUARE brackets are unbalanced absorbs the lines after it until they
    /// balance. Round brackets alone were the first version, and they made the multi-line signature
    /// evasion visible — but left the collection literal wide open:
    ///
    /// ```swift
    /// static let names: [LocalizedStringKey] = [
    ///     "Hat",                                  // ← invisible while only `(` counted
    ///     "Face",
    /// ]
    /// ```
    ///
    /// which is the same evasion as the wrapped signature, one bracket shape over. Bounded by
    /// ``maximumDeclarationLines`` per unit.
    ///
    /// Returns 1-based start lines and whitespace-collapsed text.
    static func logicalLines(in source: String) -> [(line: Int, text: String)] {
        let rawLines = source.components(separatedBy: "\n")
        var units: [(line: Int, text: String)] = []
        var index = 0
        while index < rawLines.count {
            var joined = rawLines[index].trimmingCharacters(in: .whitespaces)
            var depth = delimiterBalance(joined)
            var consumed = 0
            while depth > 0, index + consumed + 1 < rawLines.count, consumed < maximumDeclarationLines {
                consumed += 1
                let next = rawLines[index + consumed].trimmingCharacters(in: .whitespaces)
                joined += " " + next
                depth += delimiterBalance(next)
            }
            units.append((index + 1, joined))
            index += consumed + 1
        }
        return units
    }

    /// Round and square brackets opened minus closed on one line, ignoring comments and string
    /// literals.
    ///
    /// Braces are deliberately NOT counted: a `{` opens a body, and joining a whole function body
    /// into its signature would make every rule in this file read one enormous string. Bodies are
    /// reached instead through ``declarationSpanHoldsLiteral(_:startingAt:)``, which brace-balances
    /// on purpose.
    static func delimiterBalance(_ line: String) -> Int {
        let chars = Array(line)
        var depth = 0
        var index = 0
        while index < chars.count {
            if let skip = skipNonCode(chars, from: index) {
                if skip > index, chars[index] == "/" { return depth }
                index = max(skip, index + 1)
                continue
            }
            if chars[index] == "(" || chars[index] == "[" { depth += 1 }
            if chars[index] == ")" || chars[index] == "]" { depth -= 1 }
            index += 1
        }
        return depth
    }

    /// How many lines of a declaration the span scan will read before giving up.
    static let maximumDeclarationLines = 40

    /// True when the declaration starting at `index` holds a string literal in its VALUE — after the
    /// `{` of a computed property or the `=` of a stored one.
    ///
    /// Reading the value rather than the whole line is what keeps a `LocalizedStringKey` parameter
    /// (`_ label: LocalizedStringKey`) and a stored property fed from one (`var placeholder:
    /// LocalizedStringKey`) out of the results: neither has a value of its own here.
    static func declarationSpanHoldsLiteral(_ lines: [String], startingAt index: Int) -> Bool {
        var span = ""
        var depth = 0
        var seenBrace = false
        var cursor = index
        let limit = min(index + maximumDeclarationLines, lines.count)
        while cursor < limit {
            if cursor > index, !seenBrace { break }
            let line = lines[cursor]
            span += line + "\n"
            for character in line where character == "{" || character == "}" {
                seenBrace = true
                depth += character == "{" ? 1 : -1
            }
            if seenBrace, depth <= 0 { break }
            cursor += 1
        }
        return valueHoldsLiteral(span)
    }

    /// True when `text` holds a string literal in its VALUE — after the `{` of a computed property
    /// or the `=` of a stored one (or of a parameter default).
    ///
    /// Reading only the value is what keeps a bare `LocalizedStringKey` parameter — a CALLER's key,
    /// and `FernletUI`'s whole architecture — out of the results.
    static func valueHoldsLiteral(_ text: String) -> Bool {
        let chars = Array(text)
        guard let bodyStart = chars.firstIndex(where: { $0 == "{" || $0 == "=" }) else { return false }
        return firstQuote(chars, from: bodyStart, to: chars.count) != nil
    }

    /// True when `character` can appear inside a Swift identifier — the guard that stops `Text(`
    /// from matching inside `SheetText(`.
    static func isIdentifierCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_" || character == "."
    }

    /// Scans every `.swift` file under ``packageSourceRoot`` for SwiftUI display literals.
    static func scanPackageForDisplayLiterals() throws -> (sites: [DisplayLiteralSite], filesScanned: Int) {
        let rootURL = RepoRoot.url(packageSourceRoot)
        guard let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else {
            Issue.record("Could not enumerate \(packageSourceRoot) — moved or renamed? The display-literal wall is unenforced.")
            return ([], 0)
        }
        var sites: [DisplayLiteralSite] = []
        var filesScanned = 0
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let source = try String(contentsOf: url, encoding: .utf8)
            filesScanned += 1
            let relativePath = url.path.replacingOccurrences(of: RepoRoot.url.path + "/", with: "")
            for site in displayLiterals(in: source) {
                sites.append(DisplayLiteralSite(
                    path: relativePath, line: site.line, head: site.head,
                    literal: site.literal, passesBundle: site.passesBundle
                ))
            }
        }
        return (sites, filesScanned)
    }

    // MARK: - F2. The forked members, pinned by name

    /// One member this round forked off `String`, and the type it must keep.
    struct ForkedMember: Sendable {
        /// Repo-relative path of the file the member lives in.
        let path: String
        /// The declaration's exact trimmed text, as ``logicalLines(in:)`` renders it.
        let declaration: String
        /// What the member is for, so a failure reads as a regression and not a puzzle.
        let role: String
    }

    /// Every member review T2-1 forked, pinned by name AND file.
    ///
    /// **Why a pin and not a pattern.** Rule F keys off four name fragments
    /// (``accessibilityCopyNames``), which covers a member called `accessibilityLabel` and nothing
    /// else. Most of this round's forks are not named that way at all — `albumCellLabel`,
    /// `paletteName(at:)`, `caption`, `deleteMessage(equipmentCount:)` — so reverting any of them
    /// to `String` compiles, renders correctly in English, drops the string out of every catalog,
    /// and passes every other test in this file. The adversarial review demonstrated exactly that
    /// by renaming a member to `spokenName: String` and watching the wall stay green.
    ///
    /// A pin cannot generalize to a member nobody wrote down — that limit is stated in this file's
    /// header — but it does make THIS round's work non-revertible-in-silence, which is the property
    /// the round was for.
    static let forkedMembers: [ForkedMember] = [
        ForkedMember(path: "App/Fernlet/ConnectView.swift",
                     declaration: "private func albumCellLabel(_ post: FriendPhotoWallPost) -> Text {",
                     role: "the friend-photo album cell's spoken description"),
        ForkedMember(path: "App/Fernlet/ConnectView.swift",
                     declaration: "accessibilityLabel: LocalizedStringKey,",
                     role: "circleActionButton's caller-supplied VoiceOver label"),
        ForkedMember(path: "App/Fernlet/CreationStudioView.swift",
                     declaration: "private static func paletteName(at index: Int) -> Text {",
                     role: "the design canvas's 16 spoken colour names"),
        // World build (lane food-log): the scan frame's caption moved to the shared scan window.
        ForkedMember(path: "App/Fernlet/World/Food/FoodCaptureCamera.swift",
                     declaration: "let caption: LocalizedStringKey",
                     role: "the scan window's caption, drawn AND spoken"),
        ForkedMember(path: "App/Fernlet/HomeView.swift",
                     declaration: "private func firstAidChip(_ icon: String, _ label: LocalizedStringKey, tool: FirstAidTool) -> some View {",
                     role: "the First Aid chip's name and hint"),
        ForkedMember(path: "App/Fernlet/HomeView.swift",
                     declaration: "private var accessibilityLabelText: Text {",
                     role: "the Home summary card's spoken label"),
        ForkedMember(path: "App/Fernlet/MealPhotoPolaroid.swift",
                     declaration: "private var accessibilityText: Text {",
                     role: "the meal photo's spoken description, including its unavailable states"),
        ForkedMember(path: "App/Fernlet/JournalView.swift",
                     declaration: "func accessibilityLabel(addressing address: TermOfAddress) -> Text {",
                     role: "the journal calendar cell, including the feeling tag (agreed with the user since the gendered-address lane)"),
        ForkedMember(path: "App/Fernlet/CycleTrackerView.swift",
                     declaration: "var accessibilityLabel: Text {",
                     role: "the cycle calendar cell, including flow and intimacy"),
        ForkedMember(path: "App/Fernlet/MoveView.swift",
                     declaration: "var accessibilityLabel: Text {",
                     role: "the workout week cell — the one that was speaking WorkoutType.rawValue"),
        ForkedMember(path: "App/Fernlet/DisposableCameraView.swift",
                     declaration: "private func shutterAccessibilityLabel(canShoot: Bool) -> Text {",
                     role: "the camera shutter's four states"),
        ForkedMember(path: "App/Fernlet/WorkoutLocationSetupView.swift",
                     declaration: "static func deleteMessage(equipmentCount count: Int) -> LocalizedStringKey {",
                     role: "the location-delete confirmation body"),
        ForkedMember(path: "App/Fernlet/NutritionTargetsEditor.swift",
                     declaration: "let label: LocalizedStringKey",
                     role: "the macro row's drawn word, which is also the field's accessibility name"),
        // The food lane (Spanish round step 2, 2026-10-20): food-surface helpers and members that took
        // their display text as `String`, so every literal behind them was drawn verbatim.
        ForkedMember(path: "App/Fernlet/NutritionTargetsEditor.swift", declaration: "let unit: LocalizedStringKey",
                     role: "the target row's unit ('cal', 'g')"),
        ForkedMember(path: "App/Fernlet/NutritionTargetsEditor.swift", declaration: "private var totalsCaution: LocalizedStringKey? {",
                     role: "the targets card's caution, both variants"),
        ForkedMember(path: "App/Fernlet/NutritionTargetsEditor.swift", declaration: "private var derivationText: LocalizedStringKey {",
                     role: "the targets card's whole footnote behind More, all four variants"),
        ForkedMember(path: "App/Fernlet/NutritionTargetsEditor.swift", declaration: "private var lowTargetNote: LocalizedStringKey? {",
                     role: "the low-target heads-up"),
        ForkedMember(path: "App/Fernlet/FoodView.swift",
                     declaration: "private func actionButton(label: LocalizedStringKey, action: @escaping () -> Void) -> some View {",
                     role: "the Import product screen's Find product page button"),
        ForkedMember(path: "App/Fernlet/FoodView.swift", declaration: "private func detail(label: LocalizedStringKey, value: String) -> some View {",
                     role: "the product review's Product / Website / Source URL captions"),
        ForkedMember(path: "App/Fernlet/World/Recipes/RecipePageSections.swift", declaration: "private func label(_ title: Text, sprite: WorldSprite) -> some View {",
                     role: "the recipe page's Share and Edit buttons (World b2-recipe-detail)"),
        ForkedMember(path: "App/Fernlet/FoodView.swift", declaration: "private var reviewMessage: LocalizedStringKey {",
                     role: "the pre-log review sheet's line under its title"),
        ForkedMember(path: "App/Fernlet/FoodView.swift", declaration: "private var displayNote: Text {",
                     role: "the meal row's note line, and its From your recipe / Matched from your foods / Matched from the food catalog variants"),
        ForkedMember(path: "App/Fernlet/NutritionLabelCameraSheet.swift",
                     declaration: "private func detectedGroup<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {",
                     role: "the label scan's Macros / Label details / Vitamins & minerals headings"),
        ForkedMember(path: "App/Fernlet/NutritionLabelCameraSheet.swift",
                     declaration: "private func detectedRow(_ label: LocalizedStringKey, _ value: String) -> some View {",
                     role: "each detected value's name"),
        ForkedMember(path: "App/Fernlet/NutritionLabelCameraSheet.swift", declaration: "let label: LocalizedStringKey",
                     role: "the twenty-three label-detail and vitamin rows' names"),
        ForkedMember(path: "App/Fernlet/FoodCaptureRouter.swift",
                     declaration: "private func chooserRow(title: LocalizedStringKey, subtitle: LocalizedStringKey,",
                     role: "the fallback chooser's two rows and the AI-off explanation"),
        ForkedMember(path: "App/Fernlet/MealPhotoPolaroid.swift", declaration: "let text: LocalizedStringKey",
                     role: "the polaroid's on-your-other-device / couldn't-open placeholder line"),
        ForkedMember(path: "App/Fernlet/MealPhotoPolaroid.swift", declaration: "let detail: LocalizedStringKey",
                     role: "the meal photo detail's unavailable card"),
        ForkedMember(path: "App/Fernlet/CookingMode.swift", declaration: "private func primaryButtonLabel(_ title: Text) -> some View {",
                     role: "cooking mode's Start cooking / I'm ready / Log this meal"),
        ForkedMember(path: "App/Fernlet/CookingMode.swift", declaration: "private func secondaryLabel(_ title: LocalizedStringKey) -> some View {",
                     role: "cooking mode's Back"),
        ForkedMember(path: "App/Fernlet/CookingMode.swift", declaration: "private var stageTitle: Text {",
                     role: "cooking mode's Step N of M header"),
        ForkedMember(path: "App/Fernlet/BarcodeScanView.swift", declaration: "private var name: LocalizedStringKey {",
                     role: "Remember product's macro tile names, drawn and spoken"),
        ForkedMember(path: "App/Fernlet/IngredientSubstitutionSheet.swift",
                     declaration: "private func changeLine(label: LocalizedStringKey, text: String) -> some View {",
                     role: "the swap preview's Was / Now captions"),
        ForkedMember(path: "App/Fernlet/GroceryPlannerView.swift", declaration: "private var weekLabel: Text {",
                     role: "the meal planner's week heading"),
        ForkedMember(path: "App/Fernlet/DestructiveConfirmation.swift",
                     declaration: "let title: LocalizedStringKey",
                     role: "every irreversible dialog's title"),
        ForkedMember(path: "App/Fernlet/DestructiveConfirmation.swift",
                     declaration: "let message: Text",
                     role: "every irreversible dialog's body"),
        ForkedMember(path: "App/Fernlet/DestructiveConfirmation.swift",
                     declaration: "let confirmLabel: LocalizedStringKey",
                     role: "every irreversible dialog's destructive button"),
        ForkedMember(path: "App/Fernlet/DestructiveConfirmation.swift",
                     declaration: "let label: LocalizedStringKey",
                     role: "the second destructive outcome's button"),
        ForkedMember(path: "App/Fernlet/World/Customize/CustomizeSlotPages.swift",
                     declaration: "var colorTitle: LocalizedStringKey",
                     role: "a slot page's colour caption (the slot rows' captions are `Text(\"Body\")` literals since `b2-customize`)"),
        // Spanish round step 2, Home lane (2026-10-20): the same T2-1 class on Home and the calm
        // tools — `String` members drawn with `Text(x)`, so none of their literals reached a catalog.
        ForkedMember(path: "App/Fernlet/HomeView.swift",
                     declaration: "private var actionSubtitle: Text {",
                     role: "the Home action rows' one-line subtitles (Add food to today., …)"),
        ForkedMember(path: "App/Fernlet/FirstAidView.swift",
                     declaration: "title: LocalizedStringKey, caption: LocalizedStringKey) -> some View {",
                     role: "the First Aid menu's three tool cards, title and caption"),
        ForkedMember(path: "App/Fernlet/GroundingView.swift",
                     declaration: "let prompt: LocalizedStringKey",
                     role: "each grounding sense's prompt (Notice five things you can see, …)"),
        ForkedMember(path: "App/Fernlet/GroundingView.swift",
                     declaration: "let hint: LocalizedStringKey",
                     role: "each grounding sense's hint line"),
        ForkedMember(path: "App/Fernlet/BreathingPattern.swift",
                     declaration: "let name: LocalizedStringResource",
                     role: "a breathing pattern tile's name (Box, Relax); `id` stays the stored token"),
        ForkedMember(path: "App/Fernlet/BreathingPattern.swift",
                     declaration: "let caption: LocalizedStringResource",
                     role: "a breathing pattern tile's rhythm line"),
        ForkedMember(path: "App/FernletWatch/WatchGroundingPage.swift",
                     declaration: "let prompt: LocalizedStringKey",
                     role: "each grounding sense's prompt on the watch"),
        ForkedMember(path: "App/FernletWatch/WatchGroundingPage.swift",
                     declaration: "let hint: LocalizedStringKey",
                     role: "each grounding sense's hint line on the watch"),
        ForkedMember(path: "App/Fernlet/StressExplainerSheet.swift",
                     declaration: "private var currentReadingTitle: Text {",
                     role: "the body-signals explainer's reading title"),
        ForkedMember(path: "App/Fernlet/StressExplainerSheet.swift",
                     declaration: "private var currentReadingBody: LocalizedStringKey {",
                     role: "the body-signals explainer's reading sentence"),
        ForkedMember(path: "FernletKit/Sources/FernletUI/FernletUIComponents.swift",
                     declaration: "public init( color: Color, caption: LocalizedStringKey,",
                     role: "PolaroidTile's caption; runtime captions take `verbatimCaption:`"),
        ForkedMember(path: "FernletKit/Sources/FernletUI/FernletUIComponents.swift",
                     declaration: "public init(text: Binding<String>, placeholder: LocalizedStringKey, minHeight: CGFloat = 120) {",
                     role: "SheetTextEditor's placeholder, which is also the editor's accessibility name"),
        ForkedMember(path: "FernletKit/Sources/FernletUI/FernletUIComponents.swift",
                     declaration: "var placeholder: LocalizedStringKey",
                     role: "SheetGrowingTextField's placeholder, which names the field"),
        // Tracker §2.6 (2026-10-18): the QR scan sheet's heading and aiming line, the same T2-1 class
        // found after the round — `String` parameters drawn with `Text(title)`.
        ForkedMember(path: "App/Fernlet/VerifyQRViews.swift",
                     declaration: "var title: LocalizedStringKey = \"Scan their code\"",
                     role: "VerifyQRScanSheet's heading (friend verification and the duress recovery ceremony)"),
        ForkedMember(path: "App/Fernlet/VerifyQRViews.swift",
                     declaration: "var prompt: LocalizedStringKey = \"Point at the code on your friend's screen.\"",
                     role: "VerifyQRScanSheet's line under the viewfinder"),
        // Field titles (2026-10-18): the Sufficient Contrast field-prompt round mirrored each field's
        // title into its prompt with `fieldPrompt(verbatim:)` where the title was a `String`, which
        // kept these holes. Each title also names its field.
        ForkedMember(path: "App/Fernlet/MoveView.swift",
                     declaration: "var title: LocalizedStringKey = \"Exercise\"",
                     role: "ExerciseSearchPicker's caption"),
        ForkedMember(path: "App/Fernlet/MoveView.swift",
                     declaration: "var placeholder: LocalizedStringKey = \"Search exercise or muscle\"",
                     role: "ExerciseSearchPicker's search-field title and prompt"),
        ForkedMember(path: "App/Fernlet/MoveView.swift",
                     declaration: "var addLabel: LocalizedStringKey = \"Add exercise\"",
                     role: "WorkoutExerciseBuilder's Add button"),
        ForkedMember(path: "App/Fernlet/MoveView.swift",
                     declaration: "private func editableField( _ label: LocalizedStringKey,",
                     role: "EditablePlannedExerciseRow's Sets/Reps/Weight/Speed/Incline/Details captions and field titles"),
        ForkedMember(path: "App/Fernlet/DuressRecoveryCeremonyViews.swift",
                     declaration: "private func credentialField( text: Binding<String>, placeholder: LocalizedStringKey,",
                     role: "the duress recovery ceremony's passcode field title and prompt"),
        ForkedMember(path: "App/Fernlet/OnboardingCoordinator.swift",
                     declaration: "private func subtitle(for pattern: DietaryPattern) -> LocalizedStringKey {",
                     role: "the onboarding eating-pattern rows' one-line descriptions"),
        // Duress recovery ceremony (2026-10-19): the holes the field-title round left in this file.
        // Every caller of each passes a literal; the one resolved line comes in through
        // `CeremonyInstruction(verbatim:)`.
        ForkedMember(path: "App/Fernlet/DuressRecoveryCeremonyViews.swift",
                     declaration: "private func kindPicker(_ kind: FernletLockCredentialKind, title: LocalizedStringKey) -> some View {",
                     role: "the new-passcode kind rows: 4-digit PIN, 6-digit PIN, Password"),
        ForkedMember(path: "App/Fernlet/DuressRecoveryCeremonyViews.swift",
                     declaration: "init(_ key: LocalizedStringKey) { text = Text(key) }",
                     role: "CeremonyInstruction, each step's instruction line in both flows"),
        ForkedMember(path: "App/Fernlet/DuressRecoveryCeremonyViews.swift",
                     declaration: "let instruction: LocalizedStringKey",
                     role: "CeremonyQRCard's line under each code"),
        ForkedMember(path: "App/Fernlet/DuressRecoveryCeremonyViews.swift",
                     declaration: "let title: LocalizedStringKey",
                     role: "CeremonyButton, every step's advance button"),
        // Friends lane, Spanish round (2026-10-20): `String` members drawn with `Text(_:)`, the
        // verbatim overload, so none of their literals reached the catalog.
        ForkedMember(path: "App/Fernlet/FriendListView.swift",
                     declaration: "private var label: LocalizedStringKey {",
                     role: "SendGoodVibesLabel's Send good vibes / Sending... / Sent just now"),
        ForkedMember(path: "App/Fernlet/FriendListView.swift",
                     declaration: "private func detailRow(_ label: LocalizedStringKey, value: String) -> some View {",
                     role: "the friend detail card's Friends since / Last seen / Revoked / Blocked since / Reported"),
        ForkedMember(path: "App/Fernlet/FriendListView.swift",
                     declaration: "private var heartStatusText: Text? {",
                     role: "the Friends list's presence heart status line"),
        ForkedMember(path: "App/Fernlet/World/Friends/SessionInfoSheet.swift",
                     declaration: "private var presenceHeartStatusText: Text? {",
                     role: "the in-person camera's presence heart status line"),
        ForkedMember(path: "App/Fernlet/DisposableCameraView.swift",
                     declaration: "private func shutterCaption(canShoot: Bool) -> LocalizedStringKey {",
                     role: "the caption under the camera's shutter"),
        // World build (Friends lane, 2026-10-24): the header pills are literal `Text` keys in
        // `FriendsHeaderButtons` now; the panel's one handed-down display string is the search prompt.
        ForkedMember(path: "App/Fernlet/World/Friends/FriendsPanelPieces.swift",
                     declaration: "let prompt: LocalizedStringKey",
                     role: "the Friends album's and Friends & Blocks' search prompt"),
        ForkedMember(path: "App/Fernlet/Proximity/UI/ProximityRecipeShareReviewSheet.swift",
                     declaration: "private var recipeKindLabel: LocalizedStringKey {",
                     role: "the shared-recipe review's Fernlet recipe / Saved web recipe label"),
        ForkedMember(path: "FernletKit/Sources/FernletProximityUI/FriendPhotoReviewSheet.swift",
                     declaration: "_ title: LocalizedStringKey,",
                     role: "photoSaveFailureAlert's caller-supplied title (Couldn't Save Photo / Photos)"),
        // Spanish round step 2, move lane (2026-10-20): Move and coach-plan helpers that took their
        // literal copy as `String`, so it never reached the catalog.
        ForkedMember(path: "App/Fernlet/MoveView.swift",
                     declaration: "var label: LocalizedStringKey",
                     role: "MoveContextSegment's uppercase Goal / Space caption"),
        ForkedMember(path: "App/Fernlet/MoveView.swift",
                     declaration: "var emptyPrompt: LocalizedStringKey",
                     role: "MoveContextSegment's Tap to plan / Set up your space invitation"),
        ForkedMember(path: "App/Fernlet/MoveView.swift",
                     declaration: "private func toolbarCapsule(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {",
                     role: "the Move day's Plan and Log toolbar capsules"),
        ForkedMember(path: "App/Fernlet/MoveView.swift",
                     declaration: "private func entryCard(icon: String, title: LocalizedStringKey, subtitle: String, action: @escaping () -> Void) -> some View {",
                     role: "the plan sheet's Copy previous week and Suggest a workout cards"),
        ForkedMember(path: "App/Fernlet/CoachPlanReviewView.swift",
                     declaration: "private func cardTitle(_ text: LocalizedStringKey) -> some View {",
                     role: "every coach-plan review card's caption"),
        ForkedMember(path: "App/Fernlet/CoachPlanReviewView.swift",
                     declaration: "private func changeLine(_ text: LocalizedStringKey) -> some View {",
                     role: "the coach-plan diff's Renamed / Note / Same exercises lines"),
        ForkedMember(path: "App/Fernlet/TrainerExportView.swift",
                     declaration: "private func bullet(_ text: LocalizedStringKey, tint: Color = Color.moss) -> some View {",
                     role: "the Ask an AI card's two bullets"),
        // Spanish round, settings lane (2026-10-20): `String` helpers on the Settings pages whose
        // literal callers never reached the catalog.
        // The background rows moved from Appearance to App colors' Paper card (World build, `b2-colors`).
        ForkedMember(path: "App/Fernlet/World/Customize/AppColorsPage.swift",
                     declaration: "let title: LocalizedStringKey",
                     role: "App colors' Paper rows (formerly Appearance's background rows): the row's name and its Reset Voice Control label"),
        ForkedMember(path: "App/Fernlet/SettingsSheet.swift",
                     declaration: "private var connectionInspectorModeDescription: LocalizedStringKey {",
                     role: "the Connection Inspector mode picker's explanation line"),
        ForkedMember(path: "App/Fernlet/SettingsSheet.swift",
                     declaration: "private func kindLabel(_ kind: FernletLockCredentialKind) -> LocalizedStringKey {",
                     role: "the App lock status card's passcode-type line"),
        ForkedMember(path: "App/Fernlet/SettingsSheet.swift",
                     declaration: "private func changeKindCard(_ kind: FernletLockCredentialKind, title: LocalizedStringKey) -> some View {",
                     role: "Change passcode's lock-type rows"),
        ForkedMember(path: "App/Fernlet/DeleteEverythingFlow.swift",
                     declaration: "successButtonTitle: LocalizedStringKey,",
                     role: "the Everything deleted alert's button on both delete screens"),
    ]

    /// The members this round forked are still forked.
    ///
    /// Each entry names a declaration that used to be `String` and now must not be. Reverting one
    /// is SILENT in every other way — it compiles, it renders in English, and the string simply
    /// leaves the catalog — so this is the only test that would notice. The failure message names
    /// the member and what it is for, because "a fork was reverted" is useless without which one.
    ///
    /// Matching is on the declaration TEXT within its file, so a rename fails here too (loudly, as
    /// a stale pin) rather than quietly ceasing to protect anything.
    @Test func thisRoundsForkedMembersStillCarryLocalizedTypes() throws {
        var missing: [String] = []
        for entry in Self.forkedMembers {
            let url = RepoRoot.url(entry.path)
            let source = try String(contentsOf: url, encoding: .utf8)
            let present = Self.logicalLines(in: source).contains { $0.text.contains(entry.declaration) }
            if !present { missing.append("\(entry.path): \(entry.declaration)  ← \(entry.role)") }
        }
        #expect(
            missing.isEmpty,
            """
            \(missing.count) member(s) forked by accessibility review T2-1 no longer carry their \
            localized type. A revert to `String` binds SwiftUI's verbatim overload: it compiles, it \
            reads correctly in English, and the sentence silently leaves every string catalog. If a \
            member was deliberately RENAMED, update its pin in `forkedMembers` in the same commit:
            \(missing.sorted().joined(separator: "\n"))
            """
        )
    }

    /// One catalog key that a review-T2-1 fork put there, and the file it came from.
    struct HarvestedKey: Sendable {
        /// Repo-relative path of the catalog the key must appear in.
        let catalog: String
        /// The key exactly as the compiler harvested it.
        let key: String
        /// The fork that produced it, for the failure message.
        let source: String
    }

    /// Keys that exist ONLY because a `String` was forked to `LocalizedStringKey`/`Text` or routed
    /// through a copy vault. Every one was measured ABSENT from its catalog before the fork.
    static let harvestedForkKeys: [HarvestedKey] = [
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Delete everything?",
                     source: "DestructiveConfirmation.title, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "This deletes the location and its equipment setup. Your logged workouts are not affected.",
                     source: "WorkoutLocationSetupView.deleteMessage, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Photo of %@",
                     source: "MealPhotoPolaroid.accessibilityText, forked String → Text"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Day %lld, feeling %@",
                     source: "JournalMonthCell.accessibilityLabel, forked String → Text"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Take photo",
                     source: "DisposableCameraView.shutterAccessibilityLabel, forked String → Text"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Opens %@ straight away",
                     source: "HomeView.firstAidChip hint, label forked String → LocalizedStringKey"),
        // Spanish round step 2, Home lane (2026-10-20): one key per fork above.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Add food to today.",
                     source: "HomeActionWidget.actionSubtitle, forked String → Text"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "A quiet minute or three with a slowly swelling circle.",
                     source: "FirstAidView.toolCard caption, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Notice five things you can see",
                     source: "GroundingView.GroundingStep.prompt, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "Anything at all — a corner of the ceiling, the light on your hand.",
                     source: "GroundingView.GroundingStep.hint, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "breathing.preset.box.name",
                     source: "BreathingPreset.name, forked String → LocalizedStringResource"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "breathing.phase.hold",
                     source: "BreathingCopy.hold — its own key, apart from the workout runner's \"Hold\" (a held position)"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Still getting to know you",
                     source: "StressExplainerSheet.currentReadingTitle, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "%@, not equipped",
                     source: "the Customize sheet's custom-item row, whose state word was spliced in as an English String"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "tab.home",
                     source: "FernletTab.title, forked literal → String(localized:)"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletUI/Localizable.xcstrings", key: "ui.action.save",
                     source: "SheetSaveBar's default label, §4.0 — the trap its own doc comment named"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletUI/Localizable.xcstrings",
                     key: "ui.capture.cover.recording",
                     source: "CaptureProtectedModifier.coverText, §4.0"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletProximityUI/Localizable.xcstrings",
                     key: "proximity.keepFriends.keeping",
                     source: "the keep-as-friend chip's ternary literal, §4.0"),
        HarvestedKey(catalog: "FernletKit/Sources/AppServices/Localizable.xcstrings",
                     key: "notification.dailyCheckIn.title",
                     source: "NotificationService's daily check-in title, T2-19"),
        // Tracker §2.6 (2026-10-18). "Scan their code" was already harvested from another call site.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Point at the code on your friend's screen.",
                     source: "VerifyQRScanSheet.prompt's default, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Scan the other phone",
                     source: "the duress recovery ceremony's VerifyQRScanSheet title, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Point at the code on your other phone's screen.",
                     source: "the duress recovery ceremony's VerifyQRScanSheet prompt, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Point at the code on the other phone's screen.",
                     source: "the duress recovery ceremony's VerifyQRScanSheet prompt, forked String → LocalizedStringKey"),
        // Field titles (2026-10-18). "New passcode", "Sets", "Reps", "Weight", "Speed", "Incline" and
        // "Details" were already harvested from other call sites.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "move.workoutName.placeholder.activity",
                     source: "WorkoutSheet/WorkoutPlanSheet name placeholder's activity fallback, literal → String(localized:)"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "move.workoutName.placeholder.strength",
                     source: "WorkoutSheet.namePlaceholder's strength fallback, literal → String(localized:)"),
        // The split placeholder's key moved into the domain catalog as `split.defaultPlanName`
        // (2026-10-19), pinned with the domain keys below.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Exercise",
                     source: "ExerciseSearchPicker.title's default, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Search exercise or muscle",
                     source: "ExerciseSearchPicker.placeholder's default, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Add exercise",
                     source: "WorkoutExerciseBuilder.addLabel and the guided editor's picker title, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Passcode",
                     source: "the duress recovery ceremony's credentialField placeholder, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "A flexible mix of meals and snacks.",
                     source: "OnboardingChoiceRow.subtitle, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "More protein-forward ideas when useful.",
                     source: "OnboardingChoiceRow.subtitle, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "More plants, legumes, grains, and produce.",
                     source: "OnboardingChoiceRow.subtitle, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Lower-carb options without strict tracking.",
                     source: "OnboardingChoiceRow.subtitle, forked String → LocalizedStringKey"),
        // Domain display names (2026-10-19). The `activityType.*` keys (fifty-five since round 2's R5) are checked from
        // `allCases` in `everyActivityTypeNameReachedTheDomainCatalog`.
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings", key: "workoutMode.strengthTraining",
                     source: "WorkoutMode.label, literal → String(localized:bundle: .module)"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings", key: "workoutMode.activity",
                     source: "WorkoutMode.label, literal → String(localized:bundle: .module)"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings", key: "dietaryPattern.balanced",
                     source: "DietaryPattern.label, literal → String(localized:bundle: .module)"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings", key: "dietaryPattern.higherProtein",
                     source: "DietaryPattern.label, literal → String(localized:bundle: .module)"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings", key: "dietaryPattern.plantForward",
                     source: "DietaryPattern.label, literal → String(localized:bundle: .module)"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings", key: "dietaryPattern.lowerCarb",
                     source: "DietaryPattern.label, literal → String(localized:bundle: .module)"),
        // Stored default names drawn localized (2026-10-19): the plan sheet's split placeholder, once
        // the app's `move.plannedName.placeholder.split`, and the rows that draw a plan saved under it.
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings", key: "split.defaultPlanName",
                     source: "WorkoutSplit.defaultPlanDisplayName, the English \" workout\" suffix → String(localized:bundle: .module)"),
        // Duress recovery ceremony (2026-10-19): one key per forked member per flow (a revert drops
        // every caller's key at once), and every `String(localized:)` line, since each of those can
        // go back to a bare literal on its own.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "4-digit PIN",
                     source: "the ceremony's kindPicker title, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "6-digit PIN",
                     source: "the ceremony's kindPicker title, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Password",
                     source: "the ceremony's kindPicker title, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Your other phone is now showing an answer code. Scan it.",
                     source: "CeremonyInstruction in the scanning flow, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Scan the request code the other phone is showing.",
                     source: "CeremonyInstruction in the custodian flow, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Have your other phone scan this code.",
                     source: "CeremonyQRCard.instruction in the scanning flow, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Have the other phone scan this answer.",
                     source: "CeremonyQRCard.instruction in the custodian flow, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "This is the phone I'm protecting",
                     source: "CeremonyButton.title in the enrolment sheet, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "They've scanned it",
                     source: "CeremonyButton.title in both flows, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Return the key",
                     source: "CeremonyButton.title in the custodian flow, forked String → LocalizedStringKey"),
        // Friends lane, Spanish round (2026-10-20): each measured absent before its fork.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Send good vibes",
                     source: "SendGoodVibesLabel.label, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Friends since",
                     source: "FriendListView.detailRow's label, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Tap to shoot",
                     source: "DisposableCameraView.shutterCaption, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Saying hello to %@…",
                     source: "DisposableCameraView.presenceHeartStatusText, forked String → Text"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Fernlet recipe",
                     source: "ProximityRecipeShareReviewSheet.recipeKindLabel, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Couldn't Save Photo",
                     source: "photoSaveFailureAlert's title, forked String → LocalizedStringKey"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Expires in %lld min",
                     source: "ActivitiesView's ExpiryLabel, \"Expires \" + a separately built phrase → one key"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletSocial/Localizable.xcstrings", key: "presence.heart.cooldown",
                     source: "PresenceManager's heart sentences, English literal → FernletSocialCopy.Presence"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletProximityUI/Localizable.xcstrings",
                     key: "proximity.review.deleteConfirm.message",
                     source: "the photo review's Delete all confirmation, English literal → FernletProximityUICopy"),
    ] + ["sedentary", "light", "moderate", "active", "veryActive"].map {
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings", key: "activityLevel.\($0)",
                     source: "ActivityLevel.label, literal → String(localized:bundle: .module) (2026-10-19)")
    } + ["gentle", "steady", "detailed"].map {
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings", key: "guidanceIntensity.\($0)",
                     source: "GuidanceIntensity.label, literal → String(localized:bundle: .module) (2026-10-19)")
    } + ["enrolled", "recovered", "destroyed"].map {
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "duress.ceremony.done.\($0)",
                     source: "the scanning flow's closing message, literal → String(localized:)")
    } + [
        "identityUnavailable", "invalidQRCode", "selfEnrollmentRefused", "notTheEnrolledCustodian",
        "noRoundInProgress", "challengeResponseRejected", "noRecoveryMaterial", "malformedPayload",
        "signatureRejected", "recoveryBlobUnreadable", "cryptoFailed", "enrollmentNotSaved",
    ].map {
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "duress.ceremony.error.\($0)",
                     source: "the ceremony's error copy, literal → String(localized:)")
    }

    /// Idea 16's forks (2026-10-20), kept apart from ``harvestedForkKeys`` so neither list's
    /// concatenation grows past what the type checker resolves quickly.
    static let workoutCopyForkKeys: [HarvestedKey] = {
        var keys: [HarvestedKey] = []
        for key in ["Auto — recommended", "Currently: %@", "Picks the best split for you", "Recommended"] {
            keys.append(HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: key,
                                     source: "WorkoutSetupView.splitOption, forked String → Text"))
        }
        for key in ["Distance (km)", "9 km/h"] {
            keys.append(HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: key,
                                     source: "the metric distance label and treadmill speed placeholder"))
        }
        for gear in GymEquipment.allCases {
            keys.append(HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings",
                                     key: "gymEquipment.\(gear.rawValue)",
                                     source: "GymEquipment.displayName, literal → String(localized:bundle: .module)"))
        }
        return keys
    }()

    /// The Spanish round's settings-lane forks (2026-10-20), kept apart from the other lists for the
    /// same type-checker reason as ``workoutCopyForkKeys``. Every key was measured absent from its
    /// catalog before the fork: a `String` helper, a `String`-returning switch, a `+`-assembled or
    /// English-spliced sentence, or a frozen token drawn raw.
    static let settingsLaneForkKeys: [HarvestedKey] = {
        let app = "App/Fernlet/Localizable.xcstrings"
        let appKeys: [(key: String, source: String)] = [
            ("Light mode", "AppColorsPage's AppPaperRow (was SettingsSheet.themeColorRow), forked String → LocalizedStringKey"),
            ("Dark mode", "AppColorsPage's AppPaperRow (was SettingsSheet.themeColorRow), forked String → LocalizedStringKey"),
            ("No overlay and no saved history.", "SettingsSheet.connectionInspectorModeDescription"),
            ("Records session history without showing the live overlay.", "SettingsSheet.connectionInspectorModeDescription"),
            ("Records session history and shows the live inspector when you open it manually.",
             "SettingsSheet.connectionInspectorModeDescription"),
            ("Alphanumeric password", "AppLockSettingsView.kindLabel"),
            // G9-3 replaced the keyword-only forget prompt with the filters' checklist; its counts
            // agree by inflection too, never by a spliced English plural.
            ("Done. Fernlet has let go of ^[%lld memory](inflect: true).", "the forget checklist's confirmation line (G9-3)"),
            ("Deletes all ^[%lld memory](inflect: true) on this phone and in iCloud. This can't be undone.",
             "Delete all memories' confirmation (G9-3)"),
            ("Forget these (%lld)", "the forget checklist's button (G9-3)"),
            ("Daily target: ^[%lld bottle](inflect: true)", "the hydration stepper, once a fixed 'bottles'"),
            ("Enter your current passcode to enable %@.", "the biometric verify prompt, once an English enable/disable splice"),
            ("Enter your current passcode to disable %@.", "the biometric verify prompt, once an English enable/disable splice"),
            ("settings.goal.overrideFootnote.targetsAndSplit", "the goal override footnote, once assembled from fragments"),
            ("settings.goal.overrideFootnote.targets", "the goal override footnote, once assembled from fragments"),
            ("settings.goal.overrideFootnote.split", "the goal override footnote, once assembled from fragments"),
            ("settings.changePasscode.mismatch", "Change passcode's mismatch line, once a bare String"),
            ("settings.memory.category.other", "MemoryCategoryName, the Core memory category drawn raw"),
            ("appearanceMode.system", "FernletAppearanceMode.label, once bare literals"),
            ("appearanceMode.light", "FernletAppearanceMode.label, once bare literals"),
            ("appearanceMode.dark", "FernletAppearanceMode.label, once bare literals"),
            ("settings.haptics.level.off", "the haptics segmented control's own Off, apart from the status 'Off'"),
            ("Verify to continue", "PrivacyDataSettingsView.verifyButtonTitle, forked String → LocalizedStringKey"),
            ("Verifying", "PrivacyDataSettingsView.verifyButtonTitle, forked String → LocalizedStringKey"),
            ("privacy.verify.reason", "the Privacy & Data Face ID / passcode prompt's reason line"),
            ("privacy.ownPhotos.sizeDisclosure", "the photo backup's size disclosure, once a `+`-built String"),
            ("privacy.ownPhotos.bindingDisclosure", "the photo backup's binding disclosure, once a `+`-built String"),
            ("privacy.sealedBackup.disclosure.encryptedOnly", "the encrypted-backup consent alert, once bare String lines"),
            ("privacy.sealedBackup.disclosure.journal", "the encrypted-backup consent alert, once bare String lines"),
            ("sealedBackup.noun.ownPhotos", "the photo route's restore lines, once the bare English noun 'photo'"),
            ("sealedBackup.restore.deferredKeyNotSynced", "restoreStatusMessage, once English sentences returned as String"),
            ("sealedBackup.restore.rolledBack", "restoreStatusMessage, once English sentences returned as String"),
            ("privacy.sealedBackup.journal.removeThem", "the journal backup's Remove them, apart from the intimate logs' (gender)"),
            ("privacy.sealedBackup.intimacy.removeThem", "the intimate-log backup's Remove them, apart from the journal's (gender)"),
            ("Found ^[%lld meal log](inflect: true), ^[%lld journal entry](inflect: true), ^[%lld workout](inflect: true) in this iCloud account.",
             "the multiple-devices banner's counts, once fixed English plurals"),
        ]
        // The Debug page's derived-signal names (once drawn raw) share Home's `signal.title.*` keys
        // through SignalPresentation.title(for:); the duplicate `signal.name.*` family was retired
        // when the home and settings lanes were integrated (2026-10-21).
        let lock = "FernletKit/Sources/FernletLock/Localizable.xcstrings"
        let lockKeys: [HarvestedKey] = [
            "lock.credential.invalid.pin4", "lock.credential.invalid.pin6", "lock.credential.invalid.password",
            "lock.duress.matchesPasscode", "lock.duress.custodianRequired", "lock.recovery.custodianInUse",
            "lock.recovery.invalidKey", "lock.recovery.keyMismatch", "lock.recovery.notAvailable",
            "lock.duress.sessionRefusal", "lock.duress.unenterable", "lock.duress.custodianSuperseded",
            "lock.biometric.prompt",
        ].map { HarvestedKey(catalog: lock, key: $0, source: "FernletLockService, a refusal or prompt once a bare String") }
        let duressKeys: [HarvestedKey] = [
            "duress.mode.decoy.title", "duress.mode.silentWipe.title", "duress.mode.recoveryLock.title",
            "duress.mode.decoy.detail", "duress.mode.silentWipe.armTitle", "duress.mode.recoveryLock.armTitle",
            "duress.mode.unavailable.noCustodian", "duress.custodian.removalRefused", "duress.entry.mismatch",
            "Your duress code is the same shape as your passcode — a password. If you change your passcode to a different type, set your duress code again so you can still type it.",
        ].map { HarvestedKey(catalog: app, key: $0, source: "DuressPINSetupView, once a String return or a spliced English noun") }
        let health = "FernletKit/Sources/HealthKitGateway/Localizable.xcstrings"
        // The seven `HealthCapability` raw values, spelled out: this file does not import the gateway.
        let capabilities = ["bodyProfile", "cycleTracking", "bodyContext", "workoutLogging",
                            "activityContext", "mindfulness", "intimateLogging"]
        let healthKeys: [HarvestedKey] = capabilities.flatMap { capability in
            ["title", "summary", "inSentence"].map {
                HarvestedKey(catalog: health, key: "healthCapability.\(capability).\($0)",
                             source: "HealthCapability, once bare literals (the deferred 14) plus its mid-sentence name")
            }
        } + ["health.status.accessUpdated", "health.status.revokeInstructions", "health.status.contextUpdated",
             "health.status.contextUnavailable", "health.status.bodyProfilePartial"].map {
            HarvestedKey(catalog: health, key: $0, source: "a HealthKitAuthorizationViewModel status line that lower-cased a title")
        }
        return appKeys.map { HarvestedKey(catalog: app, key: $0.key, source: $0.source) } + lockKeys + duressKeys + healthKeys
    }()

    /// The forks actually reached a catalog.
    ///
    /// This is the half the other tests cannot show. Parts A, E and F prove no *bad* shape is left
    /// in the source; none of them proves a *good* shape produced anything. Harvesting is the step
    /// that was silently missing before — a `String` parameter compiles, renders correctly in
    /// English, and is simply never seen by the extractor, so the key a translator would work on
    /// does not exist. Reading the committed catalog is the only place that is observable.
    ///
    /// Every key below was measured absent from its catalog before this round's fork, so a failure
    /// here means a fork was reverted (or `Scripts/sync-string-catalogs.sh` was not re-run and
    /// committed), not that a string moved.
    @Test func everyForkedStringActuallyReachedItsCatalog() throws {
        var missing: [String] = []
        for entry in Self.harvestedForkKeys + Self.workoutCopyForkKeys + Self.settingsLaneForkKeys {
            let url = RepoRoot.url(entry.catalog)
            let data = try Data(contentsOf: url)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let strings = json?["strings"] as? [String: Any] ?? [:]
            #expect(!strings.isEmpty, "\(entry.catalog) parsed to zero keys — the catalog moved or broke")
            if strings[entry.key] == nil {
                missing.append("\(entry.catalog): \(entry.key)  ← \(entry.source)")
            }
        }
        #expect(
            missing.isEmpty,
            """
            \(missing.count) key(s) that a review-T2-1/§4.0 fork put into a string catalog are gone. \
            Either the fork was reverted — in which case the string is frozen English again, with a \
            clean build and no other failing test — or the catalogs were not re-synced. Run \
            Scripts/sync-string-catalogs.sh and commit the diff with the code change:
            \(missing.sorted().joined(separator: "\n"))
            """
        )
    }

    /// Every activity type's localized name reached the domain catalog (2026-10-19).
    ///
    /// Fifty-five `String(localized:)` lines, each revertible to a bare literal on its own without a
    /// compile error or a visible change in English, so they are checked from `allCases` rather
    /// than pinned one by one in ``harvestedForkKeys``. The key is the case name, which is also the
    /// raw value: the enum declares no custom raw values.
    @Test func everyActivityTypeNameReachedTheDomainCatalog() throws {
        let catalog = "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings"
        let data = try Data(contentsOf: RepoRoot.url(catalog))
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let strings = json?["strings"] as? [String: Any] ?? [:]
        #expect(!strings.isEmpty, "\(catalog) parsed to zero keys — the catalog moved or broke")
        let missing = WorkoutActivityType.allCases
            .map { "activityType.\($0.rawValue)" }
            .filter { strings[$0] == nil }
        #expect(
            missing.isEmpty,
            """
            \(missing.count) activity name(s) are not in \(catalog): \(missing). Either a \
            `displayName` case went back to a bare English literal, or the catalogs were not \
            re-synced. Run Scripts/sync-string-catalogs.sh and commit the diff with the code change.
            """
        )
    }

    /// Keys whose whole point is a COUNT, and the catalog they live in.
    ///
    /// A `%lld` in a `defaultValue` is not a plural rule — it is one string with a number in it.
    /// Without an explicit `variations.plural` block the catalog offers a translator exactly one
    /// form, and every language with more than two (Russian, Polish, Arabic, Welsh) is stuck
    /// agreeing in the wrong number forever. English is already wrong at "1 coins".
    static let pluralRuledKeys: [HarvestedKey] = [
        // Widget redesign (2026-10-21): the water card's target line. Its spoken twin,
        // `widget.water.progress`, carries two numbers and plurals the second through a
        // substitution, which this one-count check does not read.
        HarvestedKey(catalog: "App/FernletWidgets/Localizable.xcstrings", key: "widget.water.ofTarget",
                     source: "the water widget's target line"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletUI/Localizable.xcstrings",
                     key: "ui.coins.balance",
                     source: "the coin pill's spoken balance"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletProximityUI/Localizable.xcstrings",
                     key: "proximity.review.deleteAll",
                     source: "the photo review sheet's destructive button"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "move.goalCount",
                     source: "the Move header's goal count"),
        // Spanish round step 2, Home lane (2026-10-20): every count Home and the milestones screen
        // used to pick between two English literals by `count == 1`, or spliced into a bare `%lld`.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "home.milestones.summary.allTime",
                     source: "the Home milestones card's summary (kinds of care, no coins)"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "home.milestones.summary.keptSoFar",
                     source: "the Home milestones card's kinds-of-care clause"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "home.milestones.summary.coinsGifted",
                     source: "the Home milestones card's coins clause"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "home.milestones.coinsGifted.pill",
                     source: "the Home milestones card's coin pill"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "home.quickLog.meals.count",
                     source: "the Meals quick-log tile's count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "home.quickLog.move.count",
                     source: "the Move quick-log tile's count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "home.quickLog.water.count",
                     source: "the Water quick-log tile's bottle count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "home.quickLog.journal.count",
                     source: "the Journal quick-log tile's entry count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "home.customize.wardrobe.itemCount",
                     source: "the Customize sheet's Wardrobe item count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "signal.value.possibleGaps",
                     source: "Trends: a nutrients signal's gap count, drawn from the frozen '2 possible gaps' token"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "signal.value.covered",
                     source: "Trends: a nutrients signal's covered count, drawn from the frozen '5 covered' token"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "milestones.shelfLink.giftCount",
                     source: "the Milestones screen's keepsake-shelf gift count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "milestones.row.giftsOnShelf",
                     source: "a milestone row's gifts-on-the-shelf line"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "milestones.coins.added",
                     source: "the Milestones screen's coins footer"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "milestones.headline.journal.count",
                     source: "the journal milestone row's lifetime count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "milestones.headline.meal.count",
                     source: "the meals milestone row's lifetime count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "milestones.headline.workout.count",
                     source: "the movement milestone row's lifetime count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "milestones.headline.water.count",
                     source: "the water milestone row's lifetime count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "milestones.headline.breathing.count",
                     source: "the breathing milestone row's lifetime count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "milestones.headline.worry.count",
                     source: "the worries milestone row's lifetime count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "breathing.finished.minutes",
                     source: "the breathing finish screen's session length"),
        // Weekly totals (idea 18, 2026-10-20): a whole set count, spoken after a muscle name.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "weekly.sets.spoken.whole",
                     source: "the Weekly totals screen's spoken set count"),
        // The Messages extension's five counts. All are hand-authored: the recipe subtitle is
        // three INDEPENDENT plurals ("4 servings · 9 ingredients · 6 steps"), which is why they are
        // three keys joined by punctuation rather than one key with three `%lld` slots — a single
        // key offers a translator one plural rule for three different nouns.
        HarvestedKey(catalog: "App/FernletMessagesExtension/Localizable.xcstrings",
                     key: "messages.recipe.servingCount",
                     source: "a Messages recipe card's serving count"),
        HarvestedKey(catalog: "App/FernletMessagesExtension/Localizable.xcstrings",
                     key: "messages.recipe.ingredientCount",
                     source: "a Messages recipe card's ingredient count"),
        HarvestedKey(catalog: "App/FernletMessagesExtension/Localizable.xcstrings",
                     key: "messages.recipe.stepCount",
                     source: "a Messages recipe card's step count"),
        HarvestedKey(catalog: "App/FernletMessagesExtension/Localizable.xcstrings",
                     key: "messages.workout.sessionCount",
                     source: "the session count on a shared workout plan"),
        HarvestedKey(catalog: "App/FernletMessagesExtension/Localizable.xcstrings",
                     key: "messages.workout.exerciseCount",
                     source: "the exercise count on a shared workout (2026-12-12)"),
        // The recipe card's counts are listed ONCE, above, in the extension's catalog, although the
        // app compiles `FernletMessagesCardCopy` too (2026-09-30, "Send in Messages"): the app reads
        // that copy from the embedded extension's catalog (`FernletMessagesCardCopy.catalog`, fix
        // round 2), so there is no second set of plural blocks to hand-author or to lose.
        // Network migration P8 item 4's continued-processing card. The key is a BARE LITERAL —
        // `LocalizedStringResource("\(count) friends connected")` — so the key IS the English
        // default and `xcstringstool sync` harvested it with a `%lld` in it and nothing else.
        // The `one`/`other` block was hand-authored at the P8 close-out's catalog sync; this row
        // is what keeps a later re-sync (or a hand edit of the key's entry) from dropping it.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "%lld friends connected",
                     source: "the mesh continuation card's friend count"),
        // Session photos (2026-09-30): harvested by the round's catalog sync with a bare `%lld`, their
        // English `one`/`other` blocks authored in the same commit.
        HarvestedKey(catalog: "FernletKit/Sources/FernletProximityUI/Localizable.xcstrings",
                     key: "proximity.review.unreadable",
                     source: "the photo review's couldn't-be-opened notice (session photos, 2026-09-30)"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "friends.pendingReview.body",
                     source: "the Friends card's photos-waiting sentence (session photos U3, 2026-09-30)"),
        // Sealed backup v2 (2026-09-30): the Remove confirmation's title counts the entries a backup
        // pass found it cannot open. A bare `%lld` read "Remove 1 entries" in English.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "Remove %lld entries this iPhone can't open?",
                     source: "Privacy & Data's journal-backup Remove confirmation title"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "Remove %lld intimate logs this iPhone can't open?",
                     source: "Privacy & Data's intimate-log-backup Remove confirmation title"),
        // Idea 6 (2026-10-20): a set row's rep count in the set editor (Edit workout, Log set by
        // set). Hand-authored with its key, so English never reads "1 reps".
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "%lld reps",
                     source: "a set row's rep count in the set editor"),
        // Workout copy (2026-10-20, idea 16): the planner notes' count phrases and the split
        // frequency, hand-authored with their English blocks in the commit that added them.
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings",
                     key: "workoutNote.count.reps", source: "a planner note's rep count ('9 reps')"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings",
                     key: "workoutNote.count.sets", source: "a planner note's set count ('2 sets')"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings",
                     key: "workoutNote.count.weeks", source: "the plateau note's week count ('3 weeks')"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings",
                     key: "workoutNote.count.hours", source: "the 48-hour guard note's hour count ('48 hours')"),
        // The plateau story's context line (2026-10-20, G10): "3 of the last 8 sessions came after a
        // short night" counts the trend window's sessions.
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings",
                     key: "workoutNote.count.sessions", source: "the trend story's session count ('8 sessions')"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings",
                     key: "trainingSplit.frequency.daysPerWeek", source: "a split's frequency ('3 days/week')"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings",
                     key: "trainingSplit.frequency.days", source: "a two-session split's day count ('4 days')"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings",
                     key: "trainingSplit.frequency.sessionsPerWeek", source: "a two-session split's session count"),
        // Workout setup's Days-per-week stepper, which spliced an English "s" into its key.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "%lld days a week", source: "Workout setup's days-per-week stepper"),
        // Friends lane, Spanish round (2026-10-20). The two hearts counts, the camera's two session
        // counts and the photos-kept notice were `== 1` branches between two English sentences ("A
        // heart is …" / "%lld hearts are …"); each is now ONE key whose English `one` form keeps the
        // wording it had at one. The rest were bare `%lld`s.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "%lld hearts are tucked away for %@ — delivered when they next open Fernlet.",
                     source: "a friend's heart row: hearts waiting at the drop-off"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "friends.awayHearts.undeliverable",
                     source: "AwayHeartsCopy's undelivered-hearts line (friend row and Settings)"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "%lld people connected", source: "the in-person camera's session count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "%lld shots left", source: "the in-person camera's film count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "%lld photos stayed on this phone. No one else was in the hangout when you took them.",
                     source: "RoutedShareRefusalCopy.photoKeptNotice, the camera's photos-kept notice"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "Expires in %lld days", source: "an activity card's expiry label"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "You're hosting the maximum of %lld activities. End one to start another.",
                     source: "the Start an activity form at the host cap"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletSocial/Localizable.xcstrings",
                     key: "activities.error.hostLimit", source: "Group Activities' host-cap error"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletSocial/Localizable.xcstrings",
                     key: "proximity.camera.photoLimitReached", source: "the in-person camera's photo-cap alert"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletProximityUI/Localizable.xcstrings",
                     key: "proximity.review.deleteConfirm.title",
                     source: "the photo review's delete confirmation title (two or more pictures)"),
        // Spanish round step 2, move lane (2026-10-20): the coach-plan, trainer-summary and Move
        // counts that spliced an English "s" (or picked "it"/"them", "was"/"were") by count.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.count.exercises",
                     source: "a coach plan's exercise count ('5 exercises')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.count.days",
                     source: "a coach plan's day count, in the review subtitle and the Plan added alert"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.count.sessions",
                     source: "the coach-plan review subtitle's session count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.count.changes",
                     source: "the coach-plan review subtitle's change count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.count.workouts",
                     source: "the Plan added alert's workout count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachLink.decide.left",
                     source: "the button under a coach link's plan: how many questions are open"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachLink.decide.intro",
                     source: "the sentence over a coach link's questions"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachLink.decide.daysIntro",
                     source: "the sentence over a coach link's days that are taken"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachLink.decide.chooseThese",
                     source: "the heading over a coach link's exercises and days to decide"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachLink.waiting.choose",
                     source: "the Move card's button for a coach link's plan that waits"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachLink.saved.videos",
                     source: "the saved plan page's line about new videos"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.count.replaced",
                     source: "the coach-plan changes card's replaced count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.count.adjusted",
                     source: "the coach-plan changes card's adjusted count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.count.removed",
                     source: "the coach-plan changes card's removed count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.review.collisionBody",
                     source: "the coach-plan collision card ('1 day … already has')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.review.newExercisesBody",
                     source: "the coach-plan new-exercises card ('check it' / 'check them')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.imported.changed",
                     source: "the Plan added alert's changed count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.imported.removed",
                     source: "the Plan added alert's removed count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.imported.newExercises",
                     source: "the Plan added alert's new-exercise count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "coachPlan.imported.struck",
                     source: "the Plan added alert's struck-exercise count ('was' / 'were')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "trainerExport.preview.dayCount",
                     source: "the trainer summary's day count, which passed the English 's' as an argument"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "move.week.cell.plans",
                     source: "a Move week-strip tile's planned count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "move.week.cell.logs",
                     source: "a Move week-strip tile's logged count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "move.week.cell.a11y.planned",
                     source: "a Move week-strip tile's spoken planned count"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "move.week.cell.a11y.logged",
                     source: "a Move week-strip tile's spoken logged count"),
        HarvestedKey(catalog: "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings", key: "coachPlan.count.sets",
                     source: "a coach-plan review note's set count ('0 sets')"),
        // Spanish round, settings lane (2026-10-20): the photo-verification line, once two English
        // sentences picked by `== 1`. Its one-photo English ("so it may be missing") is the `one` form.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings",
                     key: "privacy.ownPhotos.verifiedUnreadable",
                     source: "Privacy & Data's encrypted photo backup verification line"),
        // World Review Batch 4, lane ext (2026-10-24): Shortcuts' Add this workout plan? card, which
        // read "1 collisions" and "1 … warnings". Its recipe twin reuses the Messages card's counts.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "shortcuts.plan.collisions",
                     source: "Shortcuts' workout plan confirmation: days that already hold workouts"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "shortcuts.plan.safetyWarnings",
                     source: "Shortcuts' workout plan confirmation: the warning line"),
        // World Review Batch 4, lane album (2026-10-24): Friends nearby's open-hangout line. Its
        // friend twin, `friendsNearby.note.hangout`, carries the name first and plurals the count
        // through a substitution, which this one-count check does not read (WorldAlbumTests pins it).
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "friendsNearby.note.theirHangout",
                     source: "Friends nearby: someone new in a hangout with others ('1 other person')"),
        // World step 5c (2026-10-24): Where you've been's counts and the saved run route's card,
        // which would read "1 visits", "1 stops" and "run this route 1 times".
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "privatePlaces.visits",
                     source: "Private, Places: a place's visit count ('1 visit')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "privatePlaces.stops",
                     source: "Private, Places: a day's stop count on the delete list ('1 stop')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "worldQuickStart.note.ranFromHere",
                     source: "World Home quick-start card at a saved run route ('run this route once')"),
        // World round 7, Bodybuilding piece C (2026-10-29): the Day calendar's spoken counts, which would
        // read "1 bathroom visits" and "1 steps". Moved here from the awaiting list by the round 7
        // second integration's catalog commit, which authored their plural blocks.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "bodybuilding.bathroom.spoken",
                     source: "Day calendar, spoken: a day's bathroom visits ('1 bathroom visit')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "bodybuilding.steps.spoken",
                     source: "Day calendar, spoken: a day's steps ('1 step')"),
        // World round 7, airports lane (2026-10-31): the Flighty import's and the Flights page's counts,
        // which would read "1 flights" and "1 repeated rows". Authored by the #115/#116 catalog sync.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "%lld flights · %@",
                     source: "Sprout's passport Flights page: the totals ('1 flight · 812 km')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "%lld layovers · %@. Tap a flight to see its arc on Your world.",
                     source: "Sprout's passport Flights page: the layovers' total ('1 layover')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Add %lld flights",
                     source: "Flighty import sheet: the confirm button ('Add 1 flight')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Added %lld flights from Flighty",
                     source: "Flighty import: the toast after an import ('Added 1 flight')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Removed %lld imported flights",
                     source: "Privacy & data: the toast after removing imported flights ('Removed 1 imported flight')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "%lld cancelled",
                     source: "Flighty import sheet, Skipped: cancelled rows"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "%lld repeated rows",
                     source: "Flighty import sheet, Skipped: repeated rows ('1 repeated row')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "%lld unknown airport code: %@",
                     source: "Flighty import sheet, Skipped: unknown codes ('2 unknown airport codes')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "%lld rows without a date or airports",
                     source: "Flighty import sheet, Skipped: rows without a date or airports ('1 row')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "%lld flights Fernlet saw, kept once",
                     source: "Flighty import sheet, Already in the passport: flights Fernlet saw ('1 flight')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "%lld flights already imported, kept once",
                     source: "Flighty import sheet, Already in the passport: earlier imports ('1 flight')"),
        // World round 7, airports screens (PR 2, 2026-10-31): Flights from Calendar's counts and the passport
        // index's layovers, which would read "1 flights" and "1 layovers". Authored by its integrator commit.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "%lld flight events with no airport codes",
                     source: "Flights from Calendar summary, Skipped: flight events without codes ('1 flight event')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "%lld flights. They'll fill in your ticket on the day.",
                     source: "Flights from Calendar summary, Upcoming: the upcoming flights ('1 flight. It'll fill in')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Added %lld flights from your calendar",
                     source: "Flights from Calendar: the note after adding ('Added 1 flight')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "Deleted %lld airports and flights",
                     source: "Privacy & data: announced after deleting the kept airports and flights ('Deleted 1 airport or flight')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "%lld layovers",
                     source: "Sprout's passport index: the Flights row's layovers ('1 layover')"),
        // World road trip mode, PR 1 (2026-11-10): Trip info's photo row, which would read "1 photos".
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "roadTrip.info.photos",
                     source: "Trip info: the road trip's photos so far ('1 photo')"),
        // World road trip mode, PR 4 (2026-11-10): the summary card's days and towns, and the passport's road trips,
        // which would read "1 days", "1 towns" and "1 road trips".
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "roadTrip.summary.days",
                     source: "The road trip's summary card: the days ('1 day')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "roadTrip.summary.spoken.towns",
                     source: "The road trip's summary card, VoiceOver: the towns passed ('1 town')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "roadTrip.passport.count",
                     source: "Sprout's passport Road trips page: the road trips ('1 road trip')"),
        // Ferry and train paths (2026-11-16): the worn way sheet's header, which would read "used 1 times".
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "wornWay.sheet.used",
                     source: "The worn way sheet's header: the trips along the path ('used 1 time')"),
        // The Log panel's Care tile (2026-12-02): "3 stamped" where it read "3 of 8". English says the
        // same word at one and at many; Spanish agrees the participle with the count.
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "%lld stamped",
                     source: "the Log panel's Care tile, HomeView.careState"),
        // Household step 2c (2026-12-04): the household page's offline notice and the one-person-left button,
        // which would read "1 changes are waiting" and "Copy 1 recipes to my book".
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "household.page.notice.waiting.title",
                     source: "Household page notice while offline ('1 change is waiting')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "household.page.notice.alone.copy",
                     source: "Household page, one person left: the copy button ('Copy 1 recipe to my book')"),
    ]

    /// Every count-bearing key carries real plural variations.
    ///
    /// These are hand-authored: `xcstringstool sync` adds keys and preserves what is already there,
    /// but it will never INVENT a plural rule, so nothing except this test would notice one being
    /// dropped — and the failure mode is a wrong number in a language nobody here reads.
    @Test func countBearingKeysCarryPluralVariations() throws {
        var missing: [String] = []
        for entry in Self.pluralRuledKeys {
            let data = try Data(contentsOf: RepoRoot.url(entry.catalog))
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let strings = json?["strings"] as? [String: Any] ?? [:]
            if !Self.carriesEnglishOneAndOtherPlural(strings, key: entry.key) {
                missing.append("\(entry.catalog): \(entry.key)  ← \(entry.source)")
            }
        }
        #expect(
            missing.isEmpty,
            """
            \(missing.count) count-bearing key(s) have no `one`/`other` plural variation. A bare \
            `%lld` default gives a translator ONE form for a language that may need six, and \
            `xcstringstool sync` will never add the block back:
            \(missing.sorted().joined(separator: "\n"))
            """
        )
    }

    /// Count-bearing keys that shipping code already reads but whose catalog commit has not landed.
    ///
    /// A round that may not touch a `.xcstrings` file lands its code first and leaves the catalog
    /// commit to integration. Until then the key is ABSENT from its catalog, so it cannot be a
    /// ``pluralRuledKeys`` row (that test is red on absence). The gap this closes is the NEXT step:
    /// `Scripts/sync-string-catalogs.sh` harvests the key with a bare `%lld` value and no plural
    /// block, every other test stays green, and English reads "1 photos couldn't be opened". Here an
    /// absent key passes and a PRESENT key without an English `one`/`other` block is red, so that
    /// sync cannot land without the hand-authored block. The catalog commit that authors the block
    /// moves the row into ``pluralRuledKeys``, where absence is red too.
    static let pluralRuledKeysAwaitingTheirCatalog: [HarvestedKey] = []

    /// Whether a catalog's `strings` table carries `key` with an English `one` AND `other` plural form.
    ///
    /// - Parameters:
    ///   - strings: The catalog's top-level `strings` object.
    ///   - key: The key to look up.
    /// - Returns: `true` only when `localizations.en.variations.plural` names both forms.
    static func carriesEnglishOneAndOtherPlural(_ strings: [String: Any], key: String) -> Bool {
        let localizations = (strings[key] as? [String: Any])?["localizations"] as? [String: Any]
        let english = localizations?["en"] as? [String: Any]
        let plural = (english?["variations"] as? [String: Any])?["plural"] as? [String: Any]
        let forms = Set(plural?.keys ?? [:].keys)
        return forms.contains("one") && forms.contains("other")
    }

    /// The keys among `keys` that `strings` carries WITHOUT an English `one`/`other` block.
    ///
    /// - Parameters:
    ///   - strings: The catalog's top-level `strings` object.
    ///   - keys: Count-bearing keys that may not have been synced yet.
    /// - Returns: Every present key lacking the block; a key the catalog does not carry passes.
    static func syncedWithoutPluralBlock(_ strings: [String: Any], keys: [String]) -> [String] {
        keys.filter { strings[$0] != nil && !carriesEnglishOneAndOtherPlural(strings, key: $0) }
    }

    /// A count-bearing key awaiting its catalog commit is either absent or arrives with its plural block.
    @Test func countBearingKeysAwaitingTheirCatalogArriveWithPluralVariations() throws {
        let ruled = Set(Self.pluralRuledKeys.map(\.key))
        var missing: [String] = []
        for entry in Self.pluralRuledKeysAwaitingTheirCatalog {
            #expect(!ruled.contains(entry.key), "\(entry.key) is in both plural lists — drop its awaiting row")
            let data = try Data(contentsOf: RepoRoot.url(entry.catalog))
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let strings = json?["strings"] as? [String: Any] ?? [:]
            #expect(!strings.isEmpty, "\(entry.catalog) parsed to zero keys — the catalog moved or broke")
            for key in Self.syncedWithoutPluralBlock(strings, keys: [entry.key]) {
                missing.append("\(entry.catalog): \(key)  ← \(entry.source)")
            }
        }
        #expect(
            missing.isEmpty,
            """
            \(missing.count) count-bearing key(s) reached their catalog with no `one`/`other` plural \
            variation — a catalog sync harvested a bare `%lld`, which English already gets wrong at \
            one. Hand-author the English block in the same commit as the sync, then move the row \
            from pluralRuledKeysAwaitingTheirCatalog into pluralRuledKeys:
            \(missing.sorted().joined(separator: "\n"))
            """
        )
    }

    /// The awaiting-catalog guard is not vacuous.
    ///
    /// Fed the entry `xcstringstool sync` writes for a `%lld` default (one English `stringUnit`, no
    /// variations; the shape every harvested key in the repo's catalogs has) it flags the key; fed a
    /// hand-authored `one`/`other` block, or a catalog without the key, it passes.
    @Test func theAwaitingCatalogGuardFlagsAHarvestedCountWithNoPluralBlock() {
        let key = "proximity.review.unreadable"
        let value = "%lld photos couldn't be opened and were removed."
        let harvested: [String: Any] = [key: [
            "extractionState": "extracted_with_value",
            "localizations": ["en": ["stringUnit": ["state": "new", "value": value]]],
        ]]
        let form = { (text: String) -> [String: Any] in ["stringUnit": ["state": "translated", "value": text]] }
        let authored: [String: Any] = [key: [
            "localizations": ["en": ["variations": ["plural": [
                "one": form("%lld photo couldn't be opened and was removed."),
                "other": form(value),
            ]]]],
        ]]
        #expect(Self.syncedWithoutPluralBlock(harvested, keys: [key]) == [key])
        #expect(Self.syncedWithoutPluralBlock(authored, keys: [key]).isEmpty)
        #expect(Self.syncedWithoutPluralBlock([:], keys: [key]).isEmpty)
    }

    /// The two package string catalogs added by review §4.0 must keep existing.
    ///
    /// Their absence is SILENT in exactly the way ``theDomainModelStringCatalogStillExists()``
    /// describes: every `String(localized:…, bundle: .module)` in `FernletUI` and `FernletSocial`
    /// keeps compiling and keeps returning its `defaultValue`. Nothing else would notice.
    /// `FernletProximityUI` is pinned with them: ProximityKit's review sheet, keep-friends prompt
    /// and photo-save alert moved there with 28 of its 31 keys (ProximityKit plan step A0.1), so
    /// most of what §4.0 put in ProximityKit's catalog now lives in that module's. So is
    /// `FernletConnections`, whose catalog holds the two name placeholders
    /// `PeerNameDisplay.text(for:)` resolves (`FernletConnectionsCopy.Peer`, keys `proximity.peer.*`),
    /// the rest of what §4.0 put there. ProximityKit has no catalog: the camera's hold-failure line,
    /// its last key, is FernletSocial's, in that module's first catalog (`FernletSocialCopy.Camera`,
    /// key `proximity.camera.holdFailed`, since plan step A0.5.11). `FernletLook` holds the App colors
    /// page's nine wood and accent names, which moved there with the colours they name.
    @Test func theModuleStringCatalogsAddedBySection40StillExist() {
        for module in ["FernletUI", "FernletLook", "FernletSocial", "FernletProximityUI", "FernletConnections", "AppServices"] {
            let catalog = RepoRoot.url("FernletKit/Sources/\(module)/Localizable.xcstrings")
            #expect(
                FileManager.default.fileExists(atPath: catalog.path),
                """
                FernletKit/Sources/\(module)/Localizable.xcstrings is gone. Its absence is SILENT — \
                the module's copy vault keeps compiling and keeps returning English defaultValues. \
                Restore it (and its line in Scripts/sync-string-catalogs.sh) rather than deleting \
                this pin.
                """
            )
        }
    }

    // MARK: - F3. Spanish round, journal lane (2026-10-20)

    /// Keys the Spanish round's journal lane put into a catalog: journal, cycle, onboarding and
    /// companion copy that was a bare English literal (a `String` helper parameter, a `String`
    /// display property, or an English plural spliced in code) before this round.
    ///
    /// Kept apart from ``harvestedForkKeys`` so the lanes of one round do not all append to the
    /// same list. Each key was measured absent from its catalog before the lane's change, so a
    /// failure here means a conversion was reverted or the catalogs were not re-synced.
    static let journalLaneKeys: [HarvestedKey] = {
        let domain = "FernletKit/Sources/FernletDomainModel/Localizable.xcstrings"
        var keys: [HarvestedKey] = []
        let cosmetics: [(prefix: String, tokens: [String])] = [
            ("companionBodyStyle", CompanionBodyStyle.allCases.map(\.rawValue)),
            ("companionPalette", CompanionPalette.allCases.map(\.rawValue)),
            ("companionAccessory", CompanionAccessory.allCases.map(\.rawValue)),
            ("companionClothing", CompanionClothing.allCases.map(\.rawValue)),
            ("companionSideItem", CompanionSideItem.allCases.map(\.rawValue)),
        ]
        for slot in cosmetics {
            for token in slot.tokens {
                keys.append(HarvestedKey(catalog: domain, key: "\(slot.prefix).\(token)",
                                         source: "the wardrobe's \(slot.prefix) label, literal → String(localized:bundle: .module)"))
            }
        }
        for goal in GoalType.allCases {
            for member in ["name", "tagline", "training"] {
                keys.append(HarvestedKey(catalog: domain, key: "goal.\(goal.rawValue).\(member)",
                                         source: "GoalType's \(member) on the preset cards, literal → String(localized:bundle: .module)"))
            }
        }
        for stem in ["strength", "sportsPrep", "recovery", "balanced"] {
            keys.append(HarvestedKey(catalog: domain, key: "goal.\(stem).nutrition",
                                     source: "GoalType.nutritionSummary, literal → String(localized:bundle: .module)"))
        }
        return keys + journalLaneAppKeys + journalLaneCycleKeys + journalLaneOnboardingKeys + journalLaneLaunchKeys
    }()

    /// The journal lane's launch and companion keys: `LaunchPreparationService`'s status lines,
    /// fallback photowall captions and deterministic companion thoughts (every prompt sent to the
    /// on-device model is untouched), and the Worry Box's own undo word.
    static let journalLaneLaunchKeys: [HarvestedKey] = {
        let app = "App/Fernlet/Localizable.xcstrings"
        var names: [String] = ["launch.status.checkingIn", "launch.status.readingPatterns",
                               "launch.status.gettingReady", "worryBox.undo.keep"]
        names += ["morning", "meal", "movement", "moment"].map { "photowall.caption.\($0)" }
        names += ["energyLow", "energyRising", "moodNeedsGentleness", "moodImproving", "readyForLight", "eatingLight", "ordinary"]
            .map { "companion.thought.\($0)" }
        return names.map {
            HarvestedKey(catalog: app, key: $0,
                         source: "launch status lines, fallback captions and thoughts, and the Worry Box undo, literal → String(localized:)")
        }
    }()

    /// The journal lane's onboarding and age-gate keys: copy that reached `Text` as a `String`
    /// helper parameter, and the age-gate sentences that spliced a feature name.
    static let journalLaneOnboardingKeys: [HarvestedKey] = {
        let app = "App/Fernlet/Localizable.xcstrings"
        var names: [String] = [
            "onboarding.step.index", "Private by default", "No shame loops", "You choose what to share",
            "Coarse location", "Asked when you first scan a nutrition label.", "Restore from iCloud",
            "Just on this device", "Sex", "Typical activity",
        ]
        for feature in ["intimacy", "chat"] {
            names.append("ageGate.\(feature).confirmWarning")
            for state in ["communicationLimits", "below", "needsSystemCheck", "unclearAnswer", "unknownAge", "available"] {
                names.append("ageGate.\(feature).\(state)")
            }
        }
        return names.map {
            HarvestedKey(catalog: app, key: $0,
                         source: "onboarding helpers typed String, and AgeGateNotice's spliced feature name")
        }
    }()

    /// The journal lane's cycle keys: the app-target forks over the sealed vocabulary
    /// (`PeriodSymptom`, `CyclePhase`) and the cycle page's assembled or `String`-typed copy.
    static let journalLaneCycleKeys: [HarvestedKey] = {
        let app = "App/Fernlet/Localizable.xcstrings"
        var names: [String] = PeriodSymptom.allCases.map { "cycle.symptom.\($0.rawValue)" }
        names += CyclePhase.allCases.map { "cycle.phase.\($0.rawValue)" }
        names += CyclePhase.allCases.map { "cycle.phase.inSentence.\($0.rawValue)" }
        for metric in ["sleep", "mood", "exercise", "nutrition", "symptoms"] {
            names += ["cycle.trend.\(metric).worse", "cycle.trend.\(metric).better"]
        }
        names += [
            "cycle.prediction.range", "cycle.prediction.confidence.low", "cycle.prediction.confidence.building",
            "cycle.prediction.confidence.high", "cycle.symptom.withIntensity", "logPeriod.validation.temperatureRange",
            "Your period and intimacy data stay on this device, behind your app lock.",
            "Your intimacy data stays on this device, behind your app lock.",
            "Your period data stays on this device, behind your app lock.",
            "^[%lld event](inflect: true) logged in Apple Health",
            "Your cycles vary by about ±^[%lld day](inflect: true).",
        ]
        return names.map {
            HarvestedKey(catalog: app, key: $0,
                         source: "the cycle page, day detail and log sheet: sealed-title reads, assembled sentences and String-typed copy")
        }
    }()

    /// Members the journal lane forked off `String` (the ``forkedMembers`` shape, kept apart for the
    /// same reason as ``journalLaneKeys``).
    static let journalLaneForkedMembers: [ForkedMember] = [
        ForkedMember(path: "App/Fernlet/LogPeriodSheet.swift",
                     declaration: "private func periodToggle(_ title: LocalizedStringKey, isOn: Binding<Bool>) -> some View {",
                     role: "the period log sheet's 'First day of cycle' and 'Intermenstrual bleeding' switches"),
        ForkedMember(path: "App/Fernlet/OnboardingWelcomeView.swift",
                     declaration: "private func privacyRow(_ sprite: WorldSprite, title: LocalizedStringKey, body: LocalizedStringKey) -> some View {",
                     role: "the welcome screen's three privacy pillars"),
        ForkedMember(path: "App/Fernlet/OnboardingPermissionsView.swift",
                     declaration: "private func permissionRow(_ sprite: WorldSprite, title: LocalizedStringKey, body: LocalizedStringKey) -> some View {",
                     role: "the permissions step's Health, Camera and Coarse location cards"),
        ForkedMember(path: "App/Fernlet/OnboardingStorageChoiceView.swift",
                     declaration: "private func storageCard(choice: OnboardingStorageChoice, title: LocalizedStringKey, copy: Text, sprite: WorldSprite, tileFill: Color?) -> some View {",
                     role: "the storage step's two cards and their explanations"),
        ForkedMember(path: "App/Fernlet/OnboardingView.swift",
                     declaration: "init(_ label: LocalizedStringKey, @ViewBuilder content: () -> Content) {",
                     role: "LabeledProfilePicker's caption (Sex, Typical activity, Eating pattern, Guidance style)"),
        ForkedMember(path: "App/Fernlet/OnboardingView.swift",
                     declaration: "static let sex: LocalizedStringKey = \"Sex\"",
                     role: "the body-profile Sex picker's name, shared by Settings and onboarding"),
        ForkedMember(path: "App/Fernlet/OnboardingView.swift",
                     declaration: "static let activity: LocalizedStringKey = \"Typical activity\"",
                     role: "the body-profile activity picker's name, shared by Settings and onboarding"),
        ForkedMember(path: "App/Fernlet/AgeGateNotice.swift",
                     declaration: "let feature: AgeGatedFeature",
                     role: "the age-gate notice's feature, whose sentences are whole per feature (was a spliced `featureName: String`)"),
    ]

    /// The journal lane's forked members still carry their localized types.
    @Test func theJournalLanesForkedMembersStillCarryLocalizedTypes() throws {
        var missing: [String] = []
        for entry in Self.journalLaneForkedMembers {
            let source = try String(contentsOf: RepoRoot.url(entry.path), encoding: .utf8)
            let present = Self.logicalLines(in: source).contains { $0.text.contains(entry.declaration) }
            if !present { missing.append("\(entry.path): \(entry.declaration)  ← \(entry.role)") }
        }
        #expect(
            missing.isEmpty,
            """
            \(missing.count) member(s) the journal lane forked off `String` no longer carry their \
            localized type — a revert compiles, reads correctly in English, and silently leaves \
            the catalog. If a member was deliberately renamed, update its pin:
            \(missing.sorted().joined(separator: "\n"))
            """
        )
    }

    /// The cycle surfaces draw the app-target forks, never the sealed module's `title`s.
    ///
    /// `PeriodSymptom.title` is English literals and the other four sealed `title`s are
    /// `rawValue.capitalized`; every one compiles beside its fork and reads correctly in English, so a
    /// draw that drifts back to `title` is invisible to everything but a scan.
    @Test func theCycleSurfacesNeverDrawTheSealedTitles() throws {
        // The Cycle book's two page files (2026-12-02) draw the flow, symptom and phase words the screen's file drew.
        let files = ["App/Fernlet/CycleTrackerView.swift", "App/Fernlet/CycleDayDetailView.swift", "App/Fernlet/LogPeriodSheet.swift",
                     "App/Fernlet/World/Private/CycleBookPage.swift", "App/Fernlet/World/Private/CycleBookParts.swift"]
        let pattern = try NSRegularExpression(pattern: #"(?i:symptom|phase|level|quality|result)\??\.title\b"#)
        let fires = { (line: String) in pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil }
        // Planted fixtures: the matcher must fire on the shapes it guards, and not on the forks.
        #expect(fires("Text(verbatim: periodStore.currentPhase.title)"))
        #expect(fires("periodToggle(symptom.title, isOn: binding)"))
        #expect(fires("mucusQuality?.title ?? none"))
        #expect(!fires("Text(verbatim: periodStore.currentPhase.displayName)"))
        #expect(!fires("Text(notification.reason.title)"))
        var offenders: [String] = []
        for path in files {
            let source = try String(contentsOf: RepoRoot.url(path), encoding: .utf8)
            for (number, raw) in source.components(separatedBy: "\n").enumerated() {
                let line = raw.trimmingCharacters(in: .whitespaces)
                guard !line.hasPrefix("//") else { continue }
                let range = NSRange(line.startIndex..., in: line)
                if pattern.firstMatch(in: line, range: range) != nil { offenders.append("\(path):\(number + 1): \(line)") }
            }
        }
        #expect(
            offenders.isEmpty,
            """
            \(offenders.count) cycle draw(s) read a sealed `title` (English literals or \
            `rawValue.capitalized`) instead of the app-target `displayName` fork beside it:
            \(offenders.joined(separator: "\n"))
            """
        )
    }

    /// The journal lane's app-catalog keys (see ``journalLaneKeys``).
    static let journalLaneAppKeys: [HarvestedKey] = {
        let app = "App/Fernlet/Localizable.xcstrings"
        var keys: [HarvestedKey] = []
        let promptThemes = [("gratitude", 6), ("emotions", 6), ("body", 6), ("wins", 6), ("pleasures", 6), ("kindness", 10)]
        for (theme, count) in promptThemes {
            for index in 1...count {
                keys.append(HarvestedKey(catalog: app, key: "journal.dailyPrompt.\(theme).\(index)",
                                         source: "JournalPromptLibrary.prompts, a [String] of literals drawn with Text(String)"))
            }
        }
        var day: [String] = [
            "journal.day.blurb.empty", "journal.day.micronutrient.sodium", "journal.day.micronutrient.saturatedFat",
            "journal.day.micronutrient.sugar", "journal.day.micronutrient.limit", "journal.day.micronutrient.target",
            "Today so far", "Yesterday", "Your %@",
        ]
        day += FeelingTag.allCases.map { "journal.day.review.feeling.\($0.rawValue)" }
        day += SleepQuality.allCases.map { "journal.day.review.sleep.\($0.rawValue)" }
        for key in day {
            keys.append(HarvestedKey(catalog: app, key: key,
                                     source: "the day review's line (DayReviewLine) and micronutrient rows, String → catalog key"))
        }
        return keys
    }()

    /// The journal lane's count-bearing keys: each was an English plural spliced in code
    /// ("\(n) \(n == 1 ? "meal" : "meals")"), so its `one`/`other` block is hand-authored.
    static let journalLanePluralKeys: [HarvestedKey] = [
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "journal.day.review.meals",
                     source: "the day review's meal sentence"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "journal.day.review.workouts",
                     source: "the day review's workout sentence ('a workout' / '2 workouts')"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "journal.day.review.water",
                     source: "the day review's water sentence"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "journal.day.review.careTasks",
                     source: "the day review's care-task sentence"),
        HarvestedKey(catalog: "App/Fernlet/Localizable.xcstrings", key: "journal.day.bottleCount",
                     source: "the day page's Water card's bottle count"),
    ]

    /// Every journal-lane count key carries real plural variations (see ``journalLanePluralKeys``).
    @Test func theJournalLanesCountKeysCarryPluralVariations() throws {
        var missing: [String] = []
        for entry in Self.journalLanePluralKeys {
            let data = try Data(contentsOf: RepoRoot.url(entry.catalog))
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let strings = json?["strings"] as? [String: Any] ?? [:]
            if !Self.carriesEnglishOneAndOtherPlural(strings, key: entry.key) {
                missing.append("\(entry.catalog): \(entry.key)  ← \(entry.source)")
            }
        }
        #expect(
            missing.isEmpty,
            """
            \(missing.count) count-bearing key(s) have no `one`/`other` plural variation, and \
            `xcstringstool sync` will never add the block back:
            \(missing.sorted().joined(separator: "\n"))
            """
        )
    }

    /// The journal lane's conversions reached their catalogs (see ``journalLaneKeys``).
    @Test func theJournalLanesStringsReachedTheirCatalogs() throws {
        var missing: [String] = []
        var parsed: [String: [String: Any]] = [:]
        for entry in Self.journalLaneKeys {
            if parsed[entry.catalog] == nil {
                let data = try Data(contentsOf: RepoRoot.url(entry.catalog))
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                parsed[entry.catalog] = json?["strings"] as? [String: Any] ?? [:]
            }
            let strings = parsed[entry.catalog] ?? [:]
            #expect(!strings.isEmpty, "\(entry.catalog) parsed to zero keys — the catalog moved or broke")
            if strings[entry.key] == nil {
                missing.append("\(entry.catalog): \(entry.key)  ← \(entry.source)")
            }
        }
        #expect(
            missing.isEmpty,
            """
            \(missing.count) key(s) the Spanish round's journal lane put into a string catalog are \
            gone. Either the conversion was reverted — the string is frozen English again, with a \
            clean build — or the catalogs were not re-synced. Run Scripts/sync-string-catalogs.sh \
            and commit the diff with the code change:
            \(missing.sorted().joined(separator: "\n"))
            """
        )
    }

    // MARK: - F. Accessibility copy may not be typed `String`

    /// Roots scanned by part F: shipping source in both the app target and the package.
    ///
    /// Unlike part A this scan is NOT package-only, because the failure it guards is not about
    /// bundles at all — it is about which SwiftUI overload the argument's static type selects, and
    /// that is identical in the app target.
    static let accessibilityScanRoots = ["App", "FernletKit/Sources"]

    /// Floor for the part-F scan (385 `.swift` files across both roots at the time of writing). Set
    /// well below the real count so ordinary churn never trips it, but a root that stops resolving
    /// does — the same house rule as ``minimumPackageFilesScanned``.
    static let minimumAccessibilityFilesScanned = 320

    /// Identifier fragments that mark a declaration as *accessibility copy* — text whose only job is
    /// to be spoken.
    static let accessibilityCopyNames = [
        "accessibilitylabel", "accessibilityvalue", "accessibilityhint", "accessibilitytext",
    ]

    /// A declaration of accessibility copy that is typed `String`.
    struct AccessibilityCopyDeclaration: Hashable, Sendable {
        /// Repo-relative path.
        let path: String
        /// 1-based line.
        let line: Int
        /// The declaration's trimmed source line.
        let text: String

        /// `path:line: <declaration>` — pasteable straight into a search.
        var report: String { "\(path):\(line): \(text)" }
    }

    /// A `String`-typed accessibility member that is nonetheless correct, and why.
    struct AccessibilityCopyException: Sendable {
        /// Repo-relative path of the file.
        let path: String
        /// The declaration's exact trimmed text.
        let declaration: String
        /// Why `String` is right here.
        let reason: String
    }

    /// Every allowlisted `String`-typed accessibility member. Keep this list very short: a third or
    /// fourth entry means the rule, not the list, needs rethinking.
    static let accessibilityCopyExceptions: [AccessibilityCopyException] = [
        AccessibilityCopyException(
            path: "FernletKit/Sources/FernletDomainModel/CompanionEmotion.swift",
            declaration: "public static func accessibilityValue(state: CompanionState, emotion: CompanionEmotion?) -> String {",
            reason: """
                Already translated when it returns: its body resolves through `String(localized:bundle: .module)` \
                (the "Okay, feeling sleepy" format and both display forks), inside a domain module that \
                imports no SwiftUI and so cannot return `Text`. It is the same shape as \
                `CompanionState.displayName`, which Home handed to `.accessibilityValue(_:)` before it — \
                a final, localized string, which is exactly what the verbatim overload should render.
                """
        ),
        AccessibilityCopyException(
            path: "App/Fernlet/MoveView.swift",
            declaration: "private var spaceAccessibilityValue: String {",
            reason: """
                Not handed to `.accessibilityValue(_:)` at all — it is spliced into the `%@` slot of \
                the segment's own `.accessibilityLabel("Space, \\(…)")` key, which is where the \
                localization happens. Its own body resolves through `String(localized:)`, so the \
                value in that slot is translated too. A `Text` here could not be interpolated into \
                a `LocalizedStringKey` argument list without becoming a second key.
                """
        ),
    ]

    /// An accessibility label, value or hint whose static type is `String` does not localize —
    /// SwiftUI's `StringProtocol` overload renders it verbatim — and, worse, the compiler never
    /// harvests it, so the string is not even *present* in the catalog for a translator to find.
    ///
    /// This is the rule the review's §4.5 calls "the highest-value single rule available", and it
    /// deliberately lives HERE rather than in an accessibility wall: it is a localization failure
    /// that happens to surface through accessibility APIs, and one home beats two half-rules.
    ///
    /// It is a TYPE check, not a call-site grep, for the reason §4.5 gives: a grep over
    /// `.accessibilityLabel(x)` cannot tell `x: String` (a defect) from `x: Text` (correct), because
    /// the argument's type is exactly what is invisible at the call site. Checking the declaration
    /// is the one place the type is written down.
    ///
    /// A declaration carrying `verbatim` is exempt by construction: that label is this repo's
    /// documented marker for text that is *already final* (`SectionLabel.init(verbatim:)`,
    /// `EmptyState.init(verbatim:)`, `FernletAnnouncer.announce(_:resolved:)`), and it is chosen by
    /// typing it, which is the whole point of the convention.
    @Test func accessibilityCopyIsNeverTypedString() throws {
        let (declarations, filesScanned) = try Self.scanForStringTypedAccessibilityCopy()

        #expect(
            filesScanned >= Self.minimumAccessibilityFilesScanned,
            """
            Scanned only \(filesScanned) Swift files under \(Self.accessibilityScanRoots.joined(separator: ", ")) \
            (floor \(Self.minimumAccessibilityFilesScanned)) — a root moved or the enumerator broke, \
            and this wall is now passing without looking at anything.
            """
        )

        let offenders = declarations.filter { declaration in
            !Self.accessibilityCopyExceptions.contains { Self.matches($0, declaration) }
        }
        #expect(
            offenders.isEmpty,
            """
            \(offenders.count) accessibility label/value/hint member(s) are typed `String`. SwiftUI \
            renders a `String` VERBATIM — it never localizes — and the compiler never harvests it, \
            so the sentence is not in any catalog for a translator to even see. Declare it as \
            `Text` (or `LocalizedStringKey` for a parameter), or, if it really is already-resolved \
            text, give it a `verbatim` label so the choice is one somebody typed:
            \(offenders.map(\.report).sorted().joined(separator: "\n"))
            """
        )

        let unused = Self.accessibilityCopyExceptions.filter { entry in
            !declarations.contains { Self.matches(entry, $0) }
        }
        #expect(
            unused.isEmpty,
            """
            \(unused.count) allowlisted `String`-typed accessibility member(s) match nothing any \
            more. Delete them — a stale entry is a hole nobody is watching:
            \(unused.map { "\($0.path): \($0.declaration)" }.sorted().joined(separator: "\n"))
            """
        )
    }

    /// Exact path AND exact declaration text — never a path-only match, so an entry cannot turn its
    /// file into an exempt file.
    static func matches(_ entry: AccessibilityCopyException, _ declaration: AccessibilityCopyDeclaration) -> Bool {
        declaration.path == entry.path && declaration.text == entry.declaration
    }

    /// Fixture: the type check fires on each shape that must fail and stays silent on each shape
    /// that must pass.
    ///
    /// Part F is expected to report zero forever, so — as everywhere else in this file — only a
    /// planted token distinguishes "nothing is wrong" from "the matcher never runs".
    @Test func accessibilityCopyTypeCheckSeesTheStringForms() {
        // The four shapes that were live in the tree the day this rule was written.
        #expect(Self.stringTypedAccessibilityCopy(in: "    var accessibilityLabel: String {").count == 1)
        #expect(Self.stringTypedAccessibilityCopy(in: "    private var accessibilityText: String {").count == 1)
        #expect(Self.stringTypedAccessibilityCopy(in: "    private func shutterAccessibilityLabel(canShoot: Bool) -> String {").count == 1)
        #expect(Self.stringTypedAccessibilityCopy(in: "        accessibilityLabel: String,").count == 1)
        #expect(Self.stringTypedAccessibilityCopy(in: "    var accessibilityHint: String?").count == 1,
                "an optional is the same defect")

        // The corrected forms.
        #expect(Self.stringTypedAccessibilityCopy(in: "    var accessibilityLabel: Text {").isEmpty)
        #expect(Self.stringTypedAccessibilityCopy(in: "        accessibilityLabel: LocalizedStringKey,").isEmpty)
        #expect(Self.stringTypedAccessibilityCopy(in: "    private func albumCellLabel(_ post: Post) -> Text {").isEmpty)

        // `verbatim` is the documented "already final" marker and is exempt by construction.
        #expect(Self.stringTypedAccessibilityCopy(in: "        verbatim accessibilityLabel: String,").isEmpty)

        // A CALL SITE is not a declaration — the leading dot is the discriminator, and without it
        // this rule would fire on all ~150 correct `.accessibilityLabel(…)` uses in the app.
        #expect(Self.stringTypedAccessibilityCopy(in: "        .accessibilityLabel(name as String)").isEmpty)
        #expect(Self.stringTypedAccessibilityCopy(in: "            .accessibilityValue(String(describing: x))").isEmpty)

        // Documentation naming the pattern is documentation.
        #expect(Self.stringTypedAccessibilityCopy(in: "    /// var accessibilityLabel: String is the defect").isEmpty)
        #expect(Self.stringTypedAccessibilityCopy(in: "    // accessibilityLabel: String").isEmpty)

        // An unrelated `String` member is not accessibility copy.
        #expect(Self.stringTypedAccessibilityCopy(in: "    var summaryText: String {").isEmpty)
    }

    /// The `String`-typed accessibility-copy declarations in `source`, by line. Pure + testable.
    ///
    /// Runs over ``logicalLines(in:)``, not raw lines. The first draft was line-based, and an
    /// adversarial review broke it by doing nothing more exotic than wrapping a signature:
    ///
    /// ```swift
    /// private func shutterAccessibilityLabel(
    ///     canShoot: Bool
    /// ) -> String {          // ← the name and the type are now on different lines
    /// ```
    ///
    /// Joining continuation lines until the round brackets balance puts the name and the return
    /// type back in one string, which is the only form this rule can reason about.
    static func stringTypedAccessibilityCopy(in source: String) -> [(line: Int, text: String)] {
        var found: [(line: Int, text: String)] = []
        for unit in logicalLines(in: source) {
            let trimmed = unit.text
            guard !trimmed.hasPrefix("//"), !trimmed.hasPrefix("*"), !trimmed.contains("verbatim") else { continue }
            if accessibilityCopyTypes(in: trimmed).contains(where: isStringType) {
                found.append((unit.line, trimmed))
            }
        }
        return found
    }

    /// The declared type of every accessibility-copy member named in `text`.
    ///
    /// Reading each member's OWN type — rather than asking whether the string `": String"` occurs
    /// anywhere in it — is what makes the rule survive line-joining. A wrapped signature legitimately
    /// mixes types (`systemName: String` beside `accessibilityLabel: LocalizedStringKey`), and the
    /// first joined version of this rule reported all three such helpers in the tree as violations.
    /// Returns one entry per named member, so a signature carrying two is fully checked.
    static func accessibilityCopyTypes(in text: String) -> [String] {
        let chars = Array(text)
        var types: [String] = []
        var index = 0
        while index < chars.count {
            guard let nameEnd = accessibilityCopyNameEnd(chars, at: index) else {
                index += 1
                continue
            }
            if let type = declaredType(chars, after: nameEnd) { types.append(type) }
            index = nameEnd
        }
        return types
    }

    /// The index just past an accessibility-copy identifier starting at `index`, or nil.
    ///
    /// Whole-identifier matching: the scan finds identifier STARTS (a letter or `_` whose
    /// predecessor is neither an identifier character nor a `.`), reads the identifier out, and asks
    /// whether it contains one of ``accessibilityCopyNames``. That covers both `accessibilityLabel`
    /// and `shutterAccessibilityLabel` without a second code path, and the leading-dot exclusion is
    /// what separates a DECLARATION from the ~150 correct `.accessibilityLabel(…)` call sites.
    static func accessibilityCopyNameEnd(_ chars: [Character], at index: Int) -> Int? {
        guard chars[index].isLetter || chars[index] == "_" else { return nil }
        if index > 0, isIdentifierCharacter(chars[index - 1]) { return nil }
        var cursor = index
        while cursor < chars.count, chars[cursor].isLetter || chars[cursor].isNumber || chars[cursor] == "_" {
            cursor += 1
        }
        let identifier = String(chars[index..<cursor]).lowercased()
        guard accessibilityCopyNames.contains(where: identifier.contains) else { return nil }
        return cursor
    }

    /// The type a declaration gives the member whose identifier ends at `nameEnd`.
    ///
    /// Two shapes, and only two: `name: Type` (property or parameter) and
    /// `name(<params>) -> Type` (function). Anything else — a call, a `case`, prose — yields nil.
    static func declaredType(_ chars: [Character], after nameEnd: Int) -> String? {
        var cursor = skipWhitespace(chars, from: nameEnd)
        guard cursor < chars.count else { return nil }
        if chars[cursor] == ":" {
            let end = endOfParameter(chars, from: cursor + 1)
            return String(chars[(cursor + 1)..<min(end, chars.count)]).trimmingCharacters(in: .whitespaces)
        }
        guard chars[cursor] == "(" else { return nil }
        cursor = endOfCall(chars, openParen: cursor)
        cursor = skipWhitespace(chars, from: cursor)
        guard matches(chars, at: cursor, "->") else { return nil }
        cursor = skipWhitespace(chars, from: cursor + 2)
        var end = cursor
        while end < chars.count, chars[end] != "{" { end += 1 }
        return String(chars[cursor..<end]).trimmingCharacters(in: .whitespaces)
    }

    /// True when a declared type IS `String` (optionals included) rather than merely mentioning it.
    ///
    /// `StringProtocol`, `StringLiteralType` and `[String]` are other types; a bare `String`,
    /// `String?` and `String!` are the defect, and `= "default"` after it is still the same type.
    static func isStringType(_ type: String) -> Bool {
        var head = type
        // A property carries its body brace and a parameter its default; neither is part of the
        // type. Trimming both is what lets `var accessibilityLabel: String {` and
        // `accessibilityHint: String? = nil` resolve to the same answer as a bare `String`.
        if let brace = head.firstIndex(of: "{") { head = String(head[..<brace]) }
        if let equals = head.firstIndex(of: "=") { head = String(head[..<equals]) }
        head = head.trimmingCharacters(in: .whitespaces)
        return head == "String" || head == "String?" || head == "String!"
    }

    /// Scans both shipping roots for `String`-typed accessibility copy.
    static func scanForStringTypedAccessibilityCopy() throws -> (
        declarations: [AccessibilityCopyDeclaration], filesScanned: Int
    ) {
        var declarations: [AccessibilityCopyDeclaration] = []
        var filesScanned = 0
        for root in accessibilityScanRoots {
            let rootURL = RepoRoot.url(root)
            guard let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else {
                Issue.record("Could not enumerate \(root) — moved or renamed? The accessibility-copy wall is unenforced.")
                continue
            }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                let source = try String(contentsOf: url, encoding: .utf8)
                filesScanned += 1
                let relativePath = url.path.replacingOccurrences(of: RepoRoot.url.path + "/", with: "")
                for found in stringTypedAccessibilityCopy(in: source) {
                    declarations.append(AccessibilityCopyDeclaration(
                        path: relativePath, line: found.line, text: found.text
                    ))
                }
            }
        }
        return (declarations, filesScanned)
    }

    // MARK: - G. `LocalizedError` copy may not be a bare literal

    /// Roots scanned by part G: shipping source in both the app target and the package.
    ///
    /// The same two roots as part F, for the same reason — the defect is not about bundles, so the
    /// app target is exactly as exposed as the package.
    static let localizedErrorScanRoots = ["App", "FernletKit/Sources"]

    /// Floor for the part-G scan (406 `.swift` files across both roots at the time of writing). Set
    /// well below the real count so ordinary churn never trips it, but a root that stops resolving
    /// does — the same house rule as ``minimumPackageFilesScanned``.
    static let minimumLocalizedErrorFilesScanned = 320

    /// The `LocalizedError` members whose value a person actually reads.
    ///
    /// `helpAnchor` is deliberately absent: it names a macOS help-book anchor, which is a token.
    static let localizedErrorCopyMembers = ["errorDescription", "failureReason", "recoverySuggestion"]

    /// A user-facing sentence sitting in a `LocalizedError` member as a plain literal.
    struct LocalizedErrorLiteral: Hashable, Sendable {
        /// Repo-relative path.
        let path: String
        /// 1-based line of the literal itself, not of the member that holds it.
        let line: Int
        /// The literal's text, with any interpolation collapsed to `{}`.
        let literal: String

        /// `path:line: "<literal>"` — pasteable straight into a search.
        var report: String { "\(path):\(line): \"\(literal)\"" }
    }

    /// A bare literal in a `LocalizedError` member that is nonetheless correct, and why.
    struct LocalizedErrorException: Sendable {
        /// Repo-relative path of the file.
        let path: String
        /// The literal's exact text.
        let literal: String
        /// Why no key belongs here.
        let reason: String
    }

    /// Every allowlisted bare literal. Keep this list short: entries are copy a person could in
    /// principle read, exempted only because no build that reaches a person contains them.
    ///
    /// `#if DEBUG` copy needs no entry — ``debugOnlyLineFlags(in:)`` skips it structurally, because
    /// a sentence that is not in the shipping binary cannot be read in any language.
    /// Empty, and that is the finished state. It held three `MessageTransportProbe` sentences whose
    /// argument was "its target owns no catalog, so cataloguing them buys a translator nothing".
    /// Rule H2 gave the Messages extension a catalog and a `TARGETS` line, which retired the
    /// argument rather than answering it — the three sentences are now keyed like every other one,
    /// at a cost of nine lines. The probe itself is still dead code with zero call sites; deleting
    /// it remains the right cleanup, and now costs three catalog keys rather than a rule change.
    static let localizedErrorExceptions: [LocalizedErrorException] = []

    /// A sentence returned from `errorDescription` / `failureReason` / `recoverySuggestion` as a
    /// plain literal never reaches a catalog, so it renders English in every language forever.
    ///
    /// This is a BODY rule, and it has to be: parts A and E read only `FernletKit/Sources`, and part
    /// F — the one rule that reads `App/` — asserts that display copy is not typed `String`.
    /// `LocalizedError` mandates `String?`, so F's type signal cannot fire here and its remedy
    /// (declare it `Text`) is not available. `String(localized:)` inside the body is the only form
    /// that reaches a catalog, so the only thing left to check is whether it is there.
    ///
    /// The check is deliberately blunt: after every `String(localized:)` / `AttributedString(localized:)`
    /// call in the body is blanked out — which takes its `defaultValue:` and `comment:` literals with
    /// it — ANY string literal left standing is a violation. Measured over the tree the day it was
    /// written, that produced exactly the two known-and-argued skips and no false positive at all,
    /// so a narrower "is this literal in return position" rule would have bought precision nobody
    /// needed and cost the ability to see a literal spliced in through a `let` or a ternary.
    ///
    /// Empty and whitespace-only literals are ignored: `""` is a sentinel, not a sentence.
    @Test func localizedErrorCopyIsNeverABareLiteral() throws {
        let (literals, filesScanned) = try Self.scanForBareLocalizedErrorLiterals()

        #expect(
            filesScanned >= Self.minimumLocalizedErrorFilesScanned,
            """
            Scanned only \(filesScanned) Swift files under \(Self.localizedErrorScanRoots.joined(separator: ", ")) \
            (floor \(Self.minimumLocalizedErrorFilesScanned)) — a root moved or the enumerator broke, \
            and this wall is now passing without looking at anything.
            """
        )

        let offenders = literals.filter { literal in
            !Self.localizedErrorExceptions.contains { Self.matches($0, literal) }
        }
        #expect(
            offenders.isEmpty,
            """
            \(offenders.count) `LocalizedError` sentence(s) are plain string literals. Nothing \
            harvests them, so they are not in any catalog for a translator to see and they render \
            English in every language — through Shortcuts, the share sheet and system alerts, where \
            nobody on the team will ever notice. Wrap each in `String(localized:defaultValue:comment:)` \
            with a dotted-namespace key (`<domain>.error.<case>`), adding `bundle: .module` if and \
            only if the file is package source:
            \(offenders.map(\.report).sorted().joined(separator: "\n"))
            """
        )

        let unused = Self.localizedErrorExceptions.filter { entry in
            !literals.contains { Self.matches(entry, $0) }
        }
        #expect(
            unused.isEmpty,
            """
            \(unused.count) allowlisted bare `LocalizedError` literal(s) match nothing any more. \
            Delete them — a stale entry is a hole nobody is watching:
            \(unused.map { "\($0.path): \($0.literal)" }.sorted().joined(separator: "\n"))
            """
        )
    }

    /// Exact path AND exact literal — never a path-only match, so an entry cannot turn its file into
    /// an exempt file.
    static func matches(_ entry: LocalizedErrorException, _ literal: LocalizedErrorLiteral) -> Bool {
        literal.path == entry.path && literal.literal == entry.literal
    }

    /// Fixture: the body rule fires on each shape that must fail and stays silent on each shape that
    /// must pass.
    ///
    /// Part G is expected to report zero forever once the sweep lands, so — as everywhere else in
    /// this file — only a planted violation distinguishes "nothing is wrong" from "the matcher never
    /// runs". Both directions are planted, because a matcher that fires on everything is as useless
    /// as one that fires on nothing.
    @Test func localizedErrorBodyScannerSeesTheLiteralForms() {
        // MUST TRIP — the shapes the sweep found in the tree.
        #expect(Self.bareLocalizedErrorLiterals(in: """
            var errorDescription: String? {
                "Could not read that label."
            }
            """).count == 1, "a single implicit return is the commonest shape")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            public var errorDescription: String? {
                switch self {
                case .a: "First."
                case .b: return "Second."
                }
            }
            """).count == 2, "implicit and explicit returns are the same defect")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            var failureReason: String? { "Why it failed." }
            """).count == 1, "failureReason is display copy too")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            var recoverySuggestion: String? { "Try again." }
            """).count == 1, "so is recoverySuggestion")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            var errorDescription: String? {
                let prefix = "Keychain "
                return prefix + operation
            }
            """).count == 1, "a literal laundered through a `let` is still uncatalogued copy")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            var errorDescription: String? = "Stored, not computed."
            """).count == 1, "a stored property satisfies the protocol just as well")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            var errorDescription: String? {
                String(localized: "k", defaultValue: "Fine.", comment: "c") + " and \\("x")"
            }
            """).count == 1, "one localized call does not launder a second bare literal beside it")

        // MUST NOT TRIP — the corrected forms and the near misses.
        #expect(Self.bareLocalizedErrorLiterals(in: """
            var errorDescription: String? {
                String(localized: "camera.error.unavailable",
                       defaultValue: "Camera access is unavailable.",
                       comment: "Shown when the camera cannot be opened.")
            }
            """).isEmpty, "the whole point: defaultValue and comment are INSIDE the call")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            public var errorDescription: String? {
                String(localized: "lock.error.locked",
                       defaultValue: "App lock is locked.",
                       bundle: .module,
                       comment: "Shown when the lock is closed.")
            }
            """).isEmpty, "package form, with the module bundle")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            var errorDescription: String? {
                switch self {
                case .invalidCredential(let message): message
                }
            }
            """).isEmpty, "a pass-through of an already-finished sentence holds no literal")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            var errorDescription: String? { nil }
            """).isEmpty, "no literal, no finding")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            var errorDescription: String? {
                // A note mentioning "a quoted phrase" is documentation.
                String(localized: "k", defaultValue: "Fine.", comment: "c")
            }
            """).isEmpty, "comments are not code — the lesson part A learned the hard way")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            var errorDescription: String? { "" }
            """).isEmpty, "an empty literal is a sentinel, not a sentence")

        // A READ or an ARGUMENT LABEL is not a declaration — without this discriminator the rule
        // fires on every `catch` block in the app that unwraps someone else's errorDescription.
        #expect(Self.bareLocalizedErrorLiterals(in: """
            notice = (error as? LocalizedError)?.errorDescription ?? "Could not import that."
            """).isEmpty, "a leading dot means a read, not a declaration")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            queue.noteFailure(record, errorDescription: "Could not import that.")
            """).isEmpty, "an argument label is not a member declaration")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            init(errorDescription: String? = "Default.") { }
            """).isEmpty, "nor is an initializer parameter")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            /// var errorDescription: String? { "the defect" }
            """).isEmpty, "documentation naming the pattern is documentation")

        // A neighbouring member's body must not be swallowed into this one.
        #expect(Self.bareLocalizedErrorLiterals(in: """
            var errorDescription: String? {
                String(localized: "k", defaultValue: "Fine.", comment: "c")
            }
            var debugSummary: String {
                "Not display copy."
            }
            """).isEmpty, "the scan resumes AFTER the body, and debugSummary is not one of the three")
    }

    /// Fixture: `#if DEBUG` copy is skipped, and only the branch that actually is debug-only.
    ///
    /// The carve-out is structural rather than an allowlist entry because it is mechanically true —
    /// a sentence excluded from the shipping binary cannot be read in the wrong language — and
    /// because the evasion it appears to open is self-defeating: wrapping real copy in `#if DEBUG`
    /// removes it from the app along with the finding.
    @Test func debugOnlyErrorCopyIsSkippedButItsReleaseBranchIsNot() {
        #expect(Self.bareLocalizedErrorLiterals(in: """
            #if DEBUG
            var errorDescription: String? { "A probe diagnostic." }
            #endif
            """).isEmpty, "DEBUG-only copy never reaches a person")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            #if DEBUG
            var errorDescription: String? { "A probe diagnostic." }
            #else
            var errorDescription: String? { "Shipping copy." }
            #endif
            """).count == 1, "the #else of an #if DEBUG is the RELEASE branch and must still be checked")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            #if !DEBUG
            var errorDescription: String? { "Shipping copy." }
            #else
            var errorDescription: String? { "A probe diagnostic." }
            #endif
            """).count == 1, "and the sense inverts with the condition")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            #if canImport(UIKit)
            var errorDescription: String? { "Shipping copy." }
            #else
            var errorDescription: String? { "Also shipping copy." }
            #endif
            """).count == 2, "an unrelated condition exempts neither branch")
        #expect(Self.bareLocalizedErrorLiterals(in: """
            #if DEBUG
            let probe = 1
            #endif
            var errorDescription: String? { "Shipping copy." }
            """).count == 1, "#endif closes the region — code after it is shipping code again")
    }

    /// The four package string catalogs this sweep created must keep existing.
    ///
    /// Same silent failure as ``theModuleStringCatalogsAddedBySection40StillExist()``, and the
    /// reason these four are pinned separately: before the sweep they did not exist at all, so the
    /// 30 keys these four now hold had nowhere to go. Delete one and every
    /// `String(localized:…, bundle: .module)` in that module keeps compiling and keeps returning its
    /// English `defaultValue` — no warning, no failing build, no missing symbol.
    ///
    /// A catalog is only half of it: a module also needs its line in the `TARGETS` array of
    /// `Scripts/sync-string-catalogs.sh`, or it emits `.stringsdata` that nothing ever syncs and the
    /// catalog silently stops tracking the code. That half is checked by
    /// ``everyLocalizedErrorCatalogIsWiredIntoTheSyncScript()``.
    @Test func theStringCatalogsAddedByTheLocalizedErrorSweepStillExist() {
        for module in Self.localizedErrorSweepCatalogModules {
            let catalog = RepoRoot.url("FernletKit/Sources/\(module)/Localizable.xcstrings")
            #expect(
                FileManager.default.fileExists(atPath: catalog.path),
                """
                FernletKit/Sources/\(module)/Localizable.xcstrings is gone. Its absence is SILENT — \
                the module's LocalizedError copy keeps compiling and keeps returning English \
                defaultValues. Restore it (and its line in Scripts/sync-string-catalogs.sh) rather \
                than deleting this pin.
                """
            )
        }
    }

    /// The modules that gained their first catalog in the `LocalizedError` sweep — plus `FernletLock`
    /// (Spanish round, 2026-10-20), whose `invalidCredential` refusals are the thrower's half of the
    /// `FernletLockError` copy that `FernletFoundation`'s catalog cannot hold.
    static let localizedErrorSweepCatalogModules = [
        "AIProviders", "CloudKitSync", "FernletFoundation", "HealthKitGateway", "FernletLock",
    ]

    /// Every module with a catalog is also named in the sync script's `TARGETS` array.
    ///
    /// The catalog and the `TARGETS` line are one change in two files, and the missing half fails
    /// SILENTLY in the direction nobody checks: the module compiles, `String(localized:)` returns
    /// its `defaultValue`, and the catalog simply stops learning about new keys. `--check` cannot
    /// catch it either — a target it was never told about is a target it never looks at.
    @Test func everyLocalizedErrorCatalogIsWiredIntoTheSyncScript() throws {
        let script = try RepoRoot.source("Scripts/sync-string-catalogs.sh")
        var unwired: [String] = []
        for module in Self.localizedErrorSweepCatalogModules {
            let entry = "\"\(module):FernletKit/Sources/\(module)/Localizable.xcstrings\""
            if !script.contains(entry) { unwired.append(entry) }
        }
        #expect(
            unwired.isEmpty,
            """
            \(unwired.count) module(s) own a Localizable.xcstrings that Scripts/sync-string-catalogs.sh \
            never syncs. The module emits .stringsdata nobody reads, so its catalog silently stops \
            tracking the code — and `--check` cannot notice, because it only checks targets it was \
            told about. Add to the TARGETS array:
            \(unwired.sorted().joined(separator: "\n"))
            """
        )
    }

    /// Every bare display literal inside a `LocalizedError` copy member in `source`, by line.
    ///
    /// Pure + testable, and line-oriented at the top so a member's body can be found without a
    /// parser: a declaration line, then a brace-balanced (or `=`-terminated) span, then a character
    /// walk over that span that blanks comments and whole `String(localized:)` calls.
    static func bareLocalizedErrorLiterals(in source: String) -> [(line: Int, literal: String)] {
        let chars = Array(source)
        let lines = source.components(separatedBy: "\n")
        let debugOnly = debugOnlyLineFlags(in: source)
        let starts = lineStartOffsets(in: chars, lineCount: lines.count)
        var found: [(line: Int, literal: String)] = []
        var index = 0
        while index < lines.count {
            guard !debugOnly[index], declaresLocalizedErrorCopy(lines[index]),
                  let span = localizedErrorValueSpan(chars, lineStart: starts[index]) else {
                index += 1
                continue
            }
            found += bareLiterals(chars, from: span.start, to: span.end, startLine: index + 1)
            // Resume AFTER the body, so a member declared inside it is not scanned twice and the
            // next member's own declaration line is still reached.
            while index + 1 < starts.count, starts[index + 1] < span.end { index += 1 }
            index += 1
        }
        return found
    }

    /// Character offset where each 0-based line begins.
    static func lineStartOffsets(in chars: [Character], lineCount: Int) -> [Int] {
        var starts = [0]
        starts.reserveCapacity(lineCount)
        for (offset, character) in chars.enumerated() where character == "\n" { starts.append(offset + 1) }
        while starts.count < lineCount { starts.append(chars.count) }
        return starts
    }

    /// True when a line DECLARES one of ``localizedErrorCopyMembers``.
    ///
    /// The discriminator is the preceding keyword, and it is what separates the ~14 declarations in
    /// the tree from the far more numerous reads (`(error as? LocalizedError)?.errorDescription`),
    /// argument labels (`noteFailure(record, errorDescription:)`) and initializer parameters. A
    /// leading `.` is excluded by ``isIdentifierCharacter(_:)`` counting it as part of an identifier.
    static func declaresLocalizedErrorCopy(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.hasPrefix("//"), !trimmed.hasPrefix("*") else { return false }
        let chars = Array(trimmed)
        var index = 0
        while index < chars.count {
            guard chars[index].isLetter || chars[index] == "_" else { index += 1; continue }
            if index > 0, isIdentifierCharacter(chars[index - 1]) { index += 1; continue }
            var cursor = index
            while cursor < chars.count, chars[cursor].isLetter || chars[cursor].isNumber || chars[cursor] == "_" {
                cursor += 1
            }
            if localizedErrorCopyMembers.contains(String(chars[index..<cursor])),
               declarationKeywordPrecedes(chars, before: index) {
                return true
            }
            index = max(cursor, index + 1)
        }
        return false
    }

    /// True when the identifier starting at `index` is introduced by `var` or `func`.
    static func declarationKeywordPrecedes(_ chars: [Character], before index: Int) -> Bool {
        var cursor = index - 1
        while cursor >= 0, chars[cursor] == " " { cursor -= 1 }
        let end = cursor + 1
        while cursor >= 0, chars[cursor].isLetter { cursor -= 1 }
        let word = String(chars[(cursor + 1)..<max(end, cursor + 1)])
        return word == "var" || word == "func"
    }

    /// The span of a copy member's VALUE: a brace-balanced body, or the rest of the statement after
    /// an `=`.
    ///
    /// Both shapes conform to `LocalizedError`, so both are checked. `nil` when the declaration line
    /// carries neither — a protocol requirement written `{ get }` has a body and simply holds no
    /// literal, which the walk below reports as the zero findings it is.
    static func localizedErrorValueSpan(_ chars: [Character], lineStart: Int) -> (start: Int, end: Int)? {
        var index = lineStart
        while index < chars.count, chars[index] != "\n" {
            if let skip = skipNonCode(chars, from: index), skip > index {
                index = max(skip, index + 1)
                continue
            }
            if chars[index] == "{" { return (index, endOfBody(chars, openBrace: index)) }
            if chars[index] == "=" { return (index, endOfStatement(chars, from: index)) }
            index += 1
        }
        return nil
    }

    /// Index just past the `}` matching `openBrace`, skipping comments and string literals so a brace
    /// inside a sentence cannot end the body early.
    static func endOfBody(_ chars: [Character], openBrace: Int) -> Int {
        var depth = 0
        var index = openBrace
        while index < chars.count {
            if let skip = skipNonCode(chars, from: index), skip > index {
                index = max(skip, index + 1)
                continue
            }
            if chars[index] == "{" { depth += 1 }
            if chars[index] == "}" {
                depth -= 1
                if depth <= 0 { return index + 1 }
            }
            index += 1
        }
        return chars.count
    }

    /// Index of the end of the statement starting at `index` — the next newline outside any literal,
    /// comment or bracket. The stored-property (`= "…"`) counterpart of ``endOfBody(_:openBrace:)``.
    static func endOfStatement(_ chars: [Character], from index: Int) -> Int {
        var depth = 0
        var cursor = index
        while cursor < chars.count {
            if let skip = skipNonCode(chars, from: cursor), skip > cursor {
                cursor = max(skip, cursor + 1)
                continue
            }
            if chars[cursor] == "(" || chars[cursor] == "[" { depth += 1 }
            if chars[cursor] == ")" || chars[cursor] == "]" { depth -= 1 }
            if chars[cursor] == "\n", depth <= 0 { return cursor }
            cursor += 1
        }
        return chars.count
    }

    /// The string literals in `from..<to` that are neither inside a comment nor inside a
    /// `String(localized:)` call — which is exactly the set that reaches no catalog.
    static func bareLiterals(
        _ chars: [Character], from: Int, to: Int, startLine: Int
    ) -> [(line: Int, literal: String)] {
        var found: [(line: Int, literal: String)] = []
        var index = from
        var line = startLine
        let end = min(to, chars.count)
        while index < end {
            if chars[index] == "\n" { line += 1; index += 1; continue }
            if chars[index] == "/", let skip = skipNonCode(chars, from: index), skip > index {
                line += countNewlines(chars, from: index, to: skip)
                index = max(skip, index + 1)
                continue
            }
            // A localized call swallows its own `defaultValue:` and `comment:` literals, which is
            // the whole discriminator: those two ARE the catalogued form.
            if chars[index] == "S", let openParen = localizedCallHead(chars, at: index) {
                let callEnd = endOfCall(chars, openParen: openParen)
                line += countNewlines(chars, from: index, to: callEnd)
                index = max(callEnd, index + 1)
                continue
            }
            guard chars[index] == "\"" else { index += 1; continue }
            let literal = readStringLiteral(chars, from: index)
            if !literal.text.trimmingCharacters(in: .whitespaces).isEmpty {
                found.append((line, literal.text))
            }
            line += countNewlines(chars, from: index, to: literal.end)
            index = max(literal.end, index + 1)
        }
        return found
    }

    /// Whether each 0-based line sits inside a branch that only compiles in DEBUG.
    ///
    /// Tracks `#if` / `#elseif` / `#else` / `#endif` as a stack of frames, so a nested directive
    /// cannot clear an enclosing DEBUG region. `#else` inverts only when the frame's own condition
    /// was about DEBUG: the `#else` of `#if DEBUG` is the release branch, the `#else` of
    /// `#if !DEBUG` is the debug branch, and the `#else` of `#if canImport(UIKit)` is neither.
    static func debugOnlyLineFlags(in source: String) -> [Bool] {
        var flags: [Bool] = []
        var stack: [(isDebugBranch: Bool, isAboutDebug: Bool)] = []
        for raw in source.components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if") {
                let condition = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                stack.append((condition == "DEBUG", condition == "DEBUG" || condition == "!DEBUG"))
            } else if trimmed.hasPrefix("#elseif"), !stack.isEmpty {
                let condition = String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespaces)
                stack[stack.count - 1] = (condition == "DEBUG", condition == "DEBUG" || condition == "!DEBUG")
            } else if trimmed == "#else", !stack.isEmpty {
                let frame = stack[stack.count - 1]
                stack[stack.count - 1] = (frame.isAboutDebug && !frame.isDebugBranch, frame.isAboutDebug)
            } else if trimmed.hasPrefix("#endif"), !stack.isEmpty {
                stack.removeLast()
            }
            flags.append(stack.contains { $0.isDebugBranch })
        }
        return flags
    }

    /// Scans both shipping roots for bare literals in `LocalizedError` copy members.
    static func scanForBareLocalizedErrorLiterals() throws -> (
        literals: [LocalizedErrorLiteral], filesScanned: Int
    ) {
        var literals: [LocalizedErrorLiteral] = []
        var filesScanned = 0
        for root in localizedErrorScanRoots {
            let rootURL = RepoRoot.url(root)
            guard let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else {
                Issue.record("Could not enumerate \(root) — moved or renamed? The LocalizedError-copy wall is unenforced.")
                continue
            }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                let source = try String(contentsOf: url, encoding: .utf8)
                filesScanned += 1
                let relativePath = url.path.replacingOccurrences(of: RepoRoot.url.path + "/", with: "")
                for found in bareLocalizedErrorLiterals(in: source) {
                    literals.append(LocalizedErrorLiteral(
                        path: relativePath, line: found.line, literal: found.literal
                    ))
                }
            }
        }
        return (literals, filesScanned)
    }

    // MARK: - H. UIKit display copy: the assignment shape, and the one UIKit target

    /// Roots scanned by part H1: shipping source in both the app target and the package — the same
    /// two as F and G, for the same reason. The defect is not about bundles.
    static let uikitAssignmentScanRoots = ["App", "FernletKit/Sources"]

    /// Floor for the part-H1 scan (408 `.swift` files across both roots at the time of writing).
    static let minimumUIKitAssignmentFilesScanned = 320

    /// UIKit properties whose value a person reads or hears.
    ///
    /// Deliberately NOT `title`: `UIButton.Configuration.title`, `UINavigationItem.title` and
    /// `MSMessage`'s own layout all use it, but so does every value type in the tree with a `title`
    /// field — a recipe, a workout card, a catalog entry — and those are data, not display copy set
    /// on a view. Including it made the rule report the model layer. The button titles this round
    /// fixed reach their `Configuration` through a function argument, which H1 could not see either
    /// way; H2 is what actually caught them.
    static let uikitDisplayProperties = [
        "text", "attributedText", "placeholder", "summaryText",
        "caption", "subcaption", "trailingCaption",
        "accessibilityLabel", "accessibilityValue", "accessibilityHint",
    ]

    /// A UIKit display or accessibility property assigned a bare literal.
    struct UIKitDisplayAssignment: Hashable, Sendable {
        /// Repo-relative path.
        let path: String
        /// 1-based line of the assignment.
        let line: Int
        /// The property assigned, e.g. `accessibilityHint`.
        let property: String
        /// The literal's text, with any interpolation collapsed to `{}`.
        let literal: String

        /// `path:line: <property> = "<literal>"` — pasteable straight into a search.
        var report: String { "\(path):\(line): \(property) = \"\(literal)\"" }
    }

    /// A UIKit display property set to a bare literal never reaches a catalog.
    ///
    /// This is the shape rule F cannot see. F is a TYPE check over `var` / `func` DECLARATIONS —
    /// `var accessibilityHint: String` — and it is the right rule for SwiftUI, where copy is
    /// declared before it is handed to a modifier. UIKit declares nothing: it ASSIGNS, on an object
    /// it does not own, to a property whose type is fixed by the framework at `String?`. There is no
    /// declaration to check and no `Text` to declare instead, so F's signal cannot fire and F's
    /// remedy is not available. `String(localized:)` is the only form that reaches a catalog here,
    /// exactly as in rule G, so — exactly as in rule G — the check is whether it is there.
    ///
    /// Measured over both roots the day it was written, this found 12 assignments, all in
    /// `FernletMessagesViewController`, and no false positive.
    ///
    /// LIMIT, and it is the load-bearing one: 12 was a small fraction of that file's real surface of
    /// 57. The rest reached the screen as function arguments, `UIButton.Configuration` titles,
    /// initializer arguments and helper returns — the "INDIRECTION THROUGH A TYPE" ceiling this file
    /// documents, which no assignment-shaped rule can close. H1 generalizes to any UIKit file added
    /// later; ``everyMessagesExtensionLiteralIsCataloguedOrAnArguedToken()`` is what actually holds
    /// today's one UIKit target shut. Neither substitutes for the other.
    ///
    /// Literals with no letters are ignored: `""` is a sentinel and `" · "` is punctuation. That is
    /// what lets the fixed code join plural-ruled counts with a separator instead of keying it.
    @Test func uikitDisplayCopyIsNeverABareLiteral() throws {
        let (assignments, filesScanned) = try Self.scanForBareUIKitDisplayAssignments()

        #expect(
            filesScanned >= Self.minimumUIKitAssignmentFilesScanned,
            """
            Scanned only \(filesScanned) Swift files under \(Self.uikitAssignmentScanRoots.joined(separator: ", ")) \
            (floor \(Self.minimumUIKitAssignmentFilesScanned)) — a root moved or the enumerator broke, \
            and this wall is now passing without looking at anything.
            """
        )

        #expect(
            assignments.isEmpty,
            """
            \(assignments.count) UIKit display/accessibility propert(ies) are assigned a bare string \
            literal. Nothing harvests them, so they are in no catalog for a translator to see and \
            they render English in every language. Wrap each in \
            `String(localized:defaultValue:comment:)` with a dotted-namespace key, or — if the \
            target already has a copy vault, as `FernletMessagesExtension` does — add a member there \
            and assign that. App-target source takes NO `bundle:` argument; package source takes \
            `bundle: .module`:
            \(assignments.map(\.report).sorted().joined(separator: "\n"))
            """
        )
    }

    /// Fixture: the assignment rule fires on each shape that must fail and stays silent on each
    /// shape that must pass.
    ///
    /// Both directions are planted, because H1 is expected to report zero forever from the day it
    /// lands — and a matcher nobody has proven is indistinguishable from one that never fires.
    @Test func uikitAssignmentScannerSeesTheDisplayShapes() {
        // MUST TRIP — the shapes measured in FernletMessagesViewController before the fix.
        #expect(Self.bareUIKitDisplayAssignments(in: #"        statusLabel.text = "Fernlet couldn't prepare this item.""#).count == 1,
                "the plain label assignment is the commonest shape")
        #expect(Self.bareUIKitDisplayAssignments(in: #"        browseButton.accessibilityHint = "Shows the catalog.""#).count == 1,
                "an accessibility hint is display copy too")
        #expect(Self.bareUIKitDisplayAssignments(in: #"        message.summaryText = "Fernlet: \(title)""#).count == 1,
                "interpolation does not make a literal catalogued")
        #expect(Self.bareUIKitDisplayAssignments(in: #"        layout.trailingCaption = "Fernlet recipe""#).count == 1,
                "the Messages card captions are display copy")
        #expect(Self.bareUIKitDisplayAssignments(in: #"        label.text = value ?? "Open Fernlet.""#).count == 1,
                "a literal reached through `??` is still the fallback a person reads")
        #expect(Self.bareUIKitDisplayAssignments(in: """
                    searchBar.placeholder = isRecipes
                        ? "Search recipes"
                        : "Search plans"
            """).count == 2, "a ternary wrapped onto its own lines hides two literals, not zero")
        #expect(Self.bareUIKitDisplayAssignments(in: #"        label.accessibilityValue = on ? "Selected" : """#).count == 1,
                "the empty arm is a sentinel; only the spoken arm counts")

        // MUST NOT TRIP.
        #expect(Self.bareUIKitDisplayAssignments(in: """
                label.text = String(localized: "messages.brand", defaultValue: "⌁  FERNLET",
                                    comment: "Wordmark above the composer title.")
            """).isEmpty, "a localized call is the catalogued form — its own literals must not count")
        #expect(Self.bareUIKitDisplayAssignments(in: #"        label.text = FernletMessagesCopy.brand"#).isEmpty,
                "a copy-vault member is already keyed")
        #expect(Self.bareUIKitDisplayAssignments(in: #"        searchBar.text = """#).isEmpty,
                "clearing a field is not copy")
        #expect(Self.bareUIKitDisplayAssignments(in: #"        label.text = [a, b].joined(separator: " · ")"#).isEmpty,
                "a separator carries no letters, so it is punctuation, not a sentence")
        #expect(Self.bareUIKitDisplayAssignments(in: #"        if entry.text == "done" { return }"#).isEmpty,
                "a comparison is not an assignment")
        #expect(Self.bareUIKitDisplayAssignments(in: #"        card.title = "Weeknight pasta""#).isEmpty,
                "`title` is excluded on purpose — it is a model field far more often than a view's")
        #expect(Self.bareUIKitDisplayAssignments(in: #"        // label.text = "an old note about the label""#).isEmpty,
                "a commented-out assignment ships nothing")
        #expect(Self.bareUIKitDisplayAssignments(in: #"        label.text = url ?? "see https://fernlet.com for help""#).count == 1,
                "the `//` inside a URL literal is not a comment — truncating there would hide the sentence")
        #expect(Self.bareUIKitDisplayAssignments(in: """
            #if DEBUG
                    label.text = "seeded"
            #endif
            """).isEmpty, "copy that is not in the shipping binary cannot be read in the wrong language")
    }

    // MARK: - H2. The one UIKit target, held shut whole

    /// The only target in the repo whose views are UIKit rather than SwiftUI.
    ///
    /// `FernletShareExtension` also has a `ShareViewController`. Since 2026-11-30 it draws a small
    /// status card, but every sentence on it is a keyed `String(localized:)` in `ShareStatus` (and
    /// the card's Done), in its own catalog with es and es-MX, so there is no bare literal to hold shut.
    static let uikitTargetRoot = "App/FernletMessagesExtension"

    /// Floor for the part-H2 scan: the target's five Swift files (two of them, the recipe card's
    /// builder and copy, also compiled into the app since 2026-09-30). Small on purpose — this root is
    /// one directory, so the floor's job is to notice the directory moving, not churn.
    static let minimumUIKitTargetFilesScanned = 5

    /// A literal in the UIKit target that is a protocol or system TOKEN rather than copy.
    struct UIKitTargetToken: Sendable {
        /// Repo-relative path of the file.
        let path: String
        /// The literal's exact text.
        let literal: String
        /// Why this is a token and not a sentence.
        let reason: String
    }

    /// Every literal in `App/FernletMessagesExtension` that is not display copy.
    ///
    /// Keep this list honest rather than short: it is the target's complete token inventory, and
    /// each entry is the argument for why translating it would BREAK something.
    static let uikitTargetTokens: [UIKitTargetToken] = [
        // World Review Batch 4 (2026-10-24): the SF Symbols (`fork.knife`, `dumbbell.fill`,
        // `figure.strengthtraining.traditional`) left with the pixel redesign — the sprites' rows are
        // digits and dots, so they carry no letters — and the bundled faces' names arrived.
        UIKitTargetToken(
            path: "App/FernletMessagesExtension/FernletMessagesCard.swift",
            literal: "Fraunces-72ptSemiBoldNonWonky",
            reason: """
                PostScript name of the bundled Fraunces face, resolved by `UIFont(name:size:)` against \
                the fonts the appex registers through `UIAppFonts`. Translated, the lookup returns nil \
                and every title falls back to the system face.
                """
        ),
        UIKitTargetToken(
            path: "App/FernletMessagesExtension/FernletMessagesCard.swift",
            literal: "DMSans-14pt",
            reason: "PostScript name of the bundled DM Sans Regular face — see the Fraunces entry."
        ),
        UIKitTargetToken(
            path: "App/FernletMessagesExtension/FernletMessagesCard.swift",
            literal: "DMSans-14ptMedium",
            reason: "PostScript name of the bundled DM Sans Medium face — see the Fraunces entry."
        ),
        UIKitTargetToken(
            path: "App/FernletMessagesExtension/FernletMessagesCard.swift",
            literal: "PlusJakartaSans-Regular",
            reason: "PostScript name of the bundled Plus Jakarta Sans Regular face, the Vietnamese body face — see the Fraunces entry."
        ),
        UIKitTargetToken(
            path: "App/FernletMessagesExtension/FernletMessagesCard.swift",
            literal: "PlusJakartaSans-Medium",
            reason: "PostScript name of the bundled Plus Jakarta Sans Medium face — see the Fraunces entry."
        ),
        UIKitTargetToken(
            path: "App/FernletMessagesExtension/FernletMessagesCard.swift",
            literal: "vi",
            reason: "The language code prefix matched against the bundle's localization to pick the body face. A token, never display text."
        ),
        UIKitTargetToken(
            path: "App/FernletMessagesExtension/FernletMessagesCardCopy.swift",
            literal: "FernletMessagesExtension.appex",
            reason: """
                The iMessage app's bundle directory name inside the app's `PlugIns` folder — the \
                product name Xcode gives the embedded appex. The app finds the card's catalog by it; \
                translated, the lookup finds no bundle and every card string falls back to English.
                """
        ),
        UIKitTargetToken(
            path: "App/FernletMessagesExtension/FernletMessagesCardCopy.swift",
            literal: "appex",
            reason: "The path extension of an app extension's bundle, compared with `URL.pathExtension`."
        ),
        UIKitTargetToken(
            path: "App/FernletMessagesExtension/MessageTransportProbe.swift",
            literal: "data:application/vnd.fernlet.message-probe;base64,",
            reason: """
                Wire prefix of the probe's data URL. It is written by `url(for:)` and matched with \
                `hasPrefix` by `payload(from:)`, so the two halves stop agreeing the moment it is \
                translated.
                """
        ),
    ]

    /// Every string a person reads in the one UIKit target is catalogued, or is an argued token.
    ///
    /// WHY A WHOLE-TARGET RULE and not just H1. `a814ac4` added a complete user-facing target, and
    /// every wall in this repo looked straight past it: rules A and E read `FernletKit/Sources`;
    /// rule F checks declarations, and UIKit assigns; rule G reads `LocalizedError` members. The
    /// target had no `Localizable.xcstrings` and no `TARGETS` line in
    /// `Scripts/sync-string-catalogs.sh`, so writing `String(localized:)` there would have harvested
    /// nothing either — the surface was not merely unswept, it was unsweepable. Fifty-seven
    /// sentences shipped frozen in English, and no test in the repo could have gone red.
    ///
    /// H1 is the general shape rule and it found 12 of those 57. This is the rule that finds the
    /// other 45, and it can be this blunt precisely because the target is three files: anything with
    /// a letter in it is either keyed or listed above with a reason. It is the same instrument as
    /// `S3BoundaryTests`'s per-file inventories — cheap because the surface is small, and exact
    /// because it does not try to be clever about which shape the string reached the screen through.
    ///
    /// It does NOT generalize: pointed at `App/Fernlet` it would report thousands of legitimate
    /// tokens. It is scoped to the one directory whose entire job is presentation.
    @Test func everyMessagesExtensionLiteralIsCataloguedOrAnArguedToken() throws {
        let (literals, filesScanned) = try Self.scanUIKitTargetForBareLiterals()

        #expect(
            filesScanned >= Self.minimumUIKitTargetFilesScanned,
            """
            Scanned only \(filesScanned) Swift files under \(Self.uikitTargetRoot) \
            (floor \(Self.minimumUIKitTargetFilesScanned)) — the target moved or the enumerator \
            broke, and this wall is now passing without looking at anything.
            """
        )

        let offenders = literals.filter { literal in
            !Self.uikitTargetTokens.contains { Self.matches($0, literal) }
        }
        #expect(
            offenders.isEmpty,
            """
            \(offenders.count) bare string literal(s) in \(Self.uikitTargetRoot) are neither \
            catalogued nor listed as tokens. If a person reads it, add a member to \
            `FernletMessagesCopy` and use that (no `bundle:` argument — an appex's `Bundle.main` is \
            its own bundle). If it is a symbol name, a defaults key or a wire string, add it to \
            `uikitTargetTokens` WITH the argument for why translating it would break something:
            \(offenders.map(\.report).sorted().joined(separator: "\n"))
            """
        )

        let unused = Self.uikitTargetTokens.filter { entry in
            !literals.contains { Self.matches(entry, $0) }
        }
        #expect(
            unused.isEmpty,
            """
            \(unused.count) allowlisted token(s) match nothing any more. Delete them — a stale entry \
            is a hole nobody is watching:
            \(unused.map { "\($0.path): \($0.literal)" }.sorted().joined(separator: "\n"))
            """
        )
    }

    /// Exact path AND exact literal — never a path-only match, so an entry cannot turn its file into
    /// an exempt file.
    static func matches(_ entry: UIKitTargetToken, _ literal: LocalizedErrorLiteral) -> Bool {
        literal.path == entry.path && literal.literal == entry.literal
    }

    /// The Messages extension's catalog and its `TARGETS` line must both keep existing.
    ///
    /// Two files, one change, and the missing half is silent in both directions: without the
    /// catalog every `String(localized:)` in the target quietly returns its `defaultValue`; without
    /// the `TARGETS` line the catalog stops learning about new keys and `--check` cannot notice,
    /// because it only checks targets it was told about. This is the pin that would have failed on
    /// the day `a814ac4` landed.
    @Test func theMessagesExtensionCatalogIsWiredIntoTheSyncScript() throws {
        let catalog = RepoRoot.url("App/FernletMessagesExtension/Localizable.xcstrings")
        #expect(
            FileManager.default.fileExists(atPath: catalog.path),
            """
            App/FernletMessagesExtension/Localizable.xcstrings is gone. Its absence is SILENT — \
            every String(localized:) in the extension keeps compiling and keeps returning its \
            English defaultValue. Restore it rather than deleting this pin.
            """
        )
        let script = try RepoRoot.source("Scripts/sync-string-catalogs.sh")
        #expect(
            script.contains("\"FernletMessagesExtension:App/FernletMessagesExtension/Localizable.xcstrings\""),
            """
            The Messages extension has a Localizable.xcstrings that Scripts/sync-string-catalogs.sh \
            never syncs. The target emits .stringsdata nobody reads, so its catalog silently stops \
            tracking the code. Restore its line in the TARGETS array.
            """
        )
    }

    /// Fixture: the whole-target scan separates catalogued copy from bare copy.
    @Test func uikitTargetScannerSeparatesCataloguedCopyFromBareCopy() {
        #expect(Self.bareLettersBearingLiterals(in: #"    static let prefix = "data:application/probe;base64,""#).count == 1,
                "an un-keyed literal is reported; the allowlist is what argues it away, not the scan")
        #expect(Self.bareLettersBearingLiterals(in: """
                String(localized: "messages.brand", defaultValue: "⌁  FERNLET",
                       comment: "Wordmark above the composer title.")
            """).isEmpty, "a localized call swallows its own defaultValue and comment")
        #expect(Self.bareLettersBearingLiterals(in: #"        [a, b].joined(separator: " · ")"#).isEmpty,
                "punctuation carries no letters")
        #expect(Self.bareLettersBearingLiterals(in: #"        guard !text.isEmpty else { return "" }"#).isEmpty,
                "an empty sentinel is not a sentence")
        #expect(Self.bareLettersBearingLiterals(in: #"        // a note mentioning "some copy" in prose"#).isEmpty,
                "a comment ships nothing")
        #expect(Self.bareLettersBearingLiterals(in: """
            #if DEBUG
                    let seed = "seeded"
            #endif
            """).isEmpty, "debug-only copy is not in the shipping binary")
    }

    // MARK: - H. Discovery and matchers

    /// Scans both shipping roots for UIKit display properties assigned a bare literal.
    static func scanForBareUIKitDisplayAssignments() throws -> (
        assignments: [UIKitDisplayAssignment], filesScanned: Int
    ) {
        var assignments: [UIKitDisplayAssignment] = []
        var filesScanned = 0
        for root in uikitAssignmentScanRoots {
            let rootURL = RepoRoot.url(root)
            guard let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else {
                Issue.record("Could not enumerate \(root) — moved or renamed? The UIKit-assignment wall is unenforced.")
                continue
            }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                let source = try String(contentsOf: url, encoding: .utf8)
                filesScanned += 1
                let relativePath = url.path.replacingOccurrences(of: RepoRoot.url.path + "/", with: "")
                for found in bareUIKitDisplayAssignments(in: source) {
                    assignments.append(UIKitDisplayAssignment(
                        path: relativePath, line: found.line, property: found.property, literal: found.literal
                    ))
                }
            }
        }
        return (assignments, filesScanned)
    }

    /// Scans the one UIKit target for any letter-bearing literal that is not inside a localized call.
    static func scanUIKitTargetForBareLiterals() throws -> (
        literals: [LocalizedErrorLiteral], filesScanned: Int
    ) {
        let rootURL = RepoRoot.url(uikitTargetRoot)
        guard let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else {
            Issue.record("Could not enumerate \(uikitTargetRoot) — moved or renamed? The UIKit-target wall is unenforced.")
            return ([], 0)
        }
        var literals: [LocalizedErrorLiteral] = []
        var filesScanned = 0
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let source = try String(contentsOf: url, encoding: .utf8)
            filesScanned += 1
            let relativePath = url.path.replacingOccurrences(of: RepoRoot.url.path + "/", with: "")
            for found in bareLettersBearingLiterals(in: source) {
                literals.append(LocalizedErrorLiteral(
                    path: relativePath, line: found.line, literal: found.literal
                ))
            }
        }
        return (literals, filesScanned)
    }

    /// Every letter-bearing string literal in `source` that is not part of a `String(localized:)`
    /// call, skipping comments and `#if DEBUG` branches.
    ///
    /// The letter test is what makes a whole-file rule usable: `""`, `" · "` and `"%@"` are
    /// sentinels, punctuation and format, and reporting them would drown the real finding.
    static func bareLettersBearingLiterals(in source: String) -> [(line: Int, literal: String)] {
        let chars = Array(source)
        let debugOnly = debugOnlyLineFlags(in: source)
        return bareLiterals(chars, from: 0, to: chars.count, startLine: 1).filter { found in
            guard found.literal.contains(where: { $0.isLetter }) else { return false }
            let index = found.line - 1
            return index < 0 || index >= debugOnly.count || !debugOnly[index]
        }
    }

    /// Every UIKit display/accessibility property in `source` assigned a bare literal.
    ///
    /// Line-oriented at the top, then a character walk over the assignment's VALUE span — the same
    /// two-stage shape as ``bareLocalizedErrorLiterals(in:)``, and for the same reason: the value is
    /// where the literal is, and reading only the value keeps a comparison (`==`) and a
    /// same-named model field out of the results.
    static func bareUIKitDisplayAssignments(in source: String) -> [(line: Int, property: String, literal: String)] {
        let chars = Array(source)
        let lines = source.components(separatedBy: "\n")
        let debugOnly = debugOnlyLineFlags(in: source)
        let starts = lineStartOffsets(in: chars, lineCount: lines.count)
        var found: [(line: Int, property: String, literal: String)] = []
        for index in lines.indices {
            guard !debugOnly[index],
                  let hit = uikitDisplayAssignment(in: codeOnlyPrefix(of: lines[index])) else { continue }
            let span = uikitAssignmentValueSpan(
                chars: chars, lines: lines, starts: starts, from: index, equalsColumn: hit.equalsColumn
            )
            for literal in bareLiterals(chars, from: span.start, to: span.end, startLine: index + 1)
            where literal.literal.contains(where: { $0.isLetter }) {
                found.append((literal.line, hit.property, literal.literal))
            }
        }
        return found
    }

    /// `line` up to its first comment, so a commented-out assignment is not read as live code.
    ///
    /// Not cosmetic: the value span starts just past the `=`, which for a `// label.text = "…"`
    /// line is already INSIDE the comment — so the span scan's own comment skipping has nothing
    /// left to skip and reports the literal. The planted near-miss fixture caught exactly this.
    /// `skipNonCode` does the walking, so a `//` inside a string literal (`"https://…"`) is not
    /// mistaken for a comment and a block comment is skipped whole.
    static func codeOnlyPrefix(of line: String) -> String {
        let chars = Array(line)
        var index = 0
        while index < chars.count {
            if chars[index] == "/", index + 1 < chars.count, chars[index + 1] == "/" {
                return String(chars[0..<index])
            }
            guard let skip = skipNonCode(chars, from: index) else { index += 1; continue }
            index = max(skip, index + 1)
        }
        return line
    }

    /// The display property assigned on `line`, and the column just past its `=`.
    ///
    /// Requires a `.` before the name (it is a property on something) and rejects `==`, `!=`, `>=`,
    /// `<=` and the compound assignments, so a comparison never reads as an assignment.
    static func uikitDisplayAssignment(in line: String) -> (property: String, equalsColumn: Int)? {
        let chars = Array(line)
        for property in uikitDisplayProperties {
            var index = 0
            while index < chars.count {
                guard matches(chars, at: index, property), index > 0, chars[index - 1] == "." else {
                    index += 1
                    continue
                }
                let after = skipWhitespace(chars, from: index + property.count)
                guard after < chars.count, chars[after] == "=",
                      after + 1 >= chars.count || chars[after + 1] != "=",
                      after == 0 || !"=!<>+-*/?".contains(chars[after - 1]) else {
                    index += 1
                    continue
                }
                return (property, after + 1)
            }
        }
        return nil
    }

    /// Character range of the value assigned on line `index`, absorbing continuation lines.
    ///
    /// A line is absorbed when brackets are still unbalanced (a wrapped call) OR when the next line
    /// opens with a ternary or coalescing operator (a wrapped ternary, whose brackets balance on
    /// every line and which `logicalLines` therefore cannot join). That second case is not
    /// hypothetical: it is how this round's own fixed code formats `searchBar.placeholder`, so a
    /// rule blind to it would certify the exact shape it was written to guard.
    static func uikitAssignmentValueSpan(
        chars: [Character], lines: [String], starts: [Int], from index: Int, equalsColumn: Int
    ) -> (start: Int, end: Int) {
        let start = min(starts[index] + equalsColumn, chars.count)
        var last = index
        var depth = delimiterBalance(String(Array(lines[index]).dropFirst(equalsColumn)))
        while last + 1 < lines.count, last - index < maximumDeclarationLines {
            let next = lines[last + 1].trimmingCharacters(in: .whitespaces)
            let continues = depth > 0 || next.hasPrefix("?") || next.hasPrefix(":") || next.hasPrefix("??")
            guard continues else { break }
            last += 1
            depth += delimiterBalance(lines[last])
        }
        let end = last + 1 < starts.count ? starts[last + 1] : chars.count
        return (start, end)
    }

    // MARK: - Pure matchers

    /// Every `String(localized:…)` / `AttributedString(localized:…)` call in `source`, with whether it
    /// passes a `bundle:` argument.
    ///
    /// Spans the WHOLE call — head through matching close paren — so an argument written on a later
    /// line is still seen, and skips string literals while balancing parens so a `)` inside a message
    /// cannot end the span early.
    ///
    /// COMMENTS ARE SKIPPED, and that is not a nicety. The first run of this scan over the tree
    /// reported six "violations", every one of them a doc comment WARNING future authors never to
    /// call `String(localized:)` at that seam (the canonical signature serializer, the mesh payload
    /// summary, the connection inspector). Hard-failing CI on correct, careful documentation is how a
    /// wall gets switched off — the same false-positive lesson S3BoundaryTests learned at identifier
    /// boundaries (F12). Pure + testable.
    static func localizedCalls(in source: String) -> [LocalizedCallSite] {
        let chars = Array(source)
        var sites: [LocalizedCallSite] = []
        var index = 0
        var line = 1
        while index < chars.count {
            if let skip = skipNonCode(chars, from: index) {
                line += countNewlines(chars, from: index, to: skip)
                index = max(skip, index + 1)
                continue
            }
            if chars[index] == "\n" { line += 1 }
            guard chars[index] == "S", let openParen = localizedCallHead(chars, at: index) else {
                index += 1
                continue
            }
            let end = endOfCall(chars, openParen: openParen)
            let text = String(chars[index..<min(end, chars.count)])
            sites.append(LocalizedCallSite(
                path: "", line: line, text: text,
                passesBundle: resolvesAgainstModuleBundle(code(chars, from: index, to: end))
            ))
            line += countNewlines(chars, from: index, to: end)
            index = max(end, index + 1)
        }
        return sites
    }

    /// When `index` opens a string literal, a `//` comment, or a `/* */` comment, the index just past
    /// it; otherwise nil. One place decides what "not code" means, so every scan agrees.
    static func skipNonCode(_ chars: [Character], from index: Int) -> Int? {
        guard index < chars.count else { return nil }
        if chars[index] == "\"" { return readStringLiteral(chars, from: index).end }
        guard chars[index] == "/", index + 1 < chars.count else { return nil }
        if chars[index + 1] == "/" {
            var cursor = index + 2
            while cursor < chars.count, chars[cursor] != "\n" { cursor += 1 }
            return cursor
        }
        guard chars[index + 1] == "*" else { return nil }
        var depth = 0
        var cursor = index
        while cursor + 1 < chars.count {
            if chars[cursor] == "/", chars[cursor + 1] == "*" { depth += 1; cursor += 2; continue }
            if chars[cursor] == "*", chars[cursor + 1] == "/" {
                depth -= 1
                cursor += 2
                if depth <= 0 { return cursor }
                continue
            }
            cursor += 1
        }
        return chars.count
    }

    /// The `from..<to` span with comments removed (string literals kept — `bundle:` never hides in
    /// one). Used to decide `passesBundle`, so a `// no bundle: here` note inside a multi-line call
    /// cannot fake the argument's presence.
    static func code(_ chars: [Character], from: Int, to: Int) -> String {
        var text = ""
        var index = from
        let end = min(to, chars.count)
        while index < end {
            guard chars[index] == "/" || chars[index] == "\"" else {
                text.append(chars[index])
                index += 1
                continue
            }
            guard let skip = skipNonCode(chars, from: index) else {
                text.append(chars[index])
                index += 1
                continue
            }
            if chars[index] == "\"" { text += String(chars[index..<min(skip, end)]) }
            index = max(skip, index + 1)
        }
        return text
    }

    /// Newlines in `from..<to` — the incremental line counter for the scan above.
    static func countNewlines(_ chars: [Character], from: Int, to: Int) -> Int {
        var count = 0
        var index = max(from, 0)
        let end = min(to, chars.count)
        while index < end {
            if chars[index] == "\n" { count += 1 }
            index += 1
        }
        return count
    }

    /// The index of the `(` when a `String(localized:` head starts at `index`, else nil.
    ///
    /// Whitespace and newlines are tolerated between `String`, `(`, and `localized:` so a call split
    /// across lines at the head still matches. Matching on the bare suffix `String` is deliberate: it
    /// also catches `AttributedString(localized:)`, which carries the identical `Bundle.main` default
    /// and the identical silent failure.
    static func localizedCallHead(_ chars: [Character], at index: Int) -> Int? {
        guard matches(chars, at: index, "String") else { return nil }
        var cursor = skipWhitespace(chars, from: index + 6)
        guard cursor < chars.count, chars[cursor] == "(" else { return nil }
        let openParen = cursor
        cursor = skipWhitespace(chars, from: cursor + 1)
        guard matches(chars, at: cursor, "localized:") else { return nil }
        return openParen
    }

    /// Index just past the `)` matching `openParen`, skipping string literals and comments so a paren
    /// inside a message argument — or inside a `// note` between arguments — cannot unbalance the count.
    static func endOfCall(_ chars: [Character], openParen: Int) -> Int {
        var depth = 0
        var index = openParen
        while index < chars.count {
            let character = chars[index]
            if let skip = skipNonCode(chars, from: index) {
                index = max(skip, index + 1)
                continue
            }
            if character == "(" { depth += 1 }
            if character == ")" {
                depth -= 1
                if depth <= 0 { return index + 1 }
            }
            index += 1
        }
        return chars.count
    }

    /// The string literals assigned to `value` in `source`, plus how many such assignments were seen.
    ///
    /// Only lines whose trimmed form starts with `value = ` contribute, so unrelated strings in the
    /// same file never enter the frozen vocabulary. Interpolations collapse to `{}`.
    static func signalValueLiterals(in source: String) -> (values: Set<String>, sites: Int) {
        var values: Set<String> = []
        var sites = 0
        for line in source.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("value = ") else { continue }
            sites += 1
            let chars = Array(trimmed)
            var index = 0
            while index < chars.count {
                guard chars[index] == "\"" else {
                    index += 1
                    continue
                }
                let literal = readStringLiteral(chars, from: index)
                values.insert(literal.text)
                index = max(literal.end, index + 1)
            }
        }
        return (values, sites)
    }

    /// The first string literal following `marker` in `source` (e.g. the identifier in
    /// `Locale(identifier: "en_US_POSIX")`), or nil when the marker is absent.
    ///
    /// Deliberately naive: it does not skip comments, so a comment quoting the same marker would
    /// shadow the real declaration. That is acceptable HERE because every caller compares the result
    /// against an expected literal — a shadowed match fails loudly with both values in the message,
    /// it never passes on the wrong string.
    static func firstLiteral(in source: String, after marker: String) -> String? {
        guard let markerRange = source.range(of: marker) else { return nil }
        let tail = Array(source[markerRange.upperBound...])
        guard let quote = tail.firstIndex(of: "\"") else { return nil }
        return readStringLiteral(tail, from: quote).text
    }

    /// The declared raw values of `enumName` in `source`, in declaration order, or nil when the enum
    /// is not found.
    ///
    /// Only lines at brace depth 1 — directly inside the enum body — count as case DECLARATIONS. That
    /// exclusion is load-bearing, not cosmetic: these enums are exactly the ones growing localized
    /// display properties right now, and a `switch self { case .thriving: … }` inside such a property
    /// is full of lines that begin with `case `. Reading those as declarations silently doubles the
    /// parsed list, which would make the part-C comparison fail for a reason that has nothing to do
    /// with the contract. ``isCaseDeclaration(_:)`` is the second, independent guard.
    ///
    /// Returning nil rather than `[]` for a missing enum is equally load-bearing: an empty list
    /// compares equal to another empty list, so a renamed enum would make the cross-process
    /// comparison pass while checking nothing.
    static func enumRawValues(in source: String, enumName: String) -> [String]? {
        let lines = source.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.contains("enum \(enumName)") && $0.contains("{") }) else {
            return nil
        }
        var values: [String] = []
        var depth = 0
        for line in lines[start...] {
            depth += line.reduce(0) { $0 + ($1 == "{" ? 1 : 0) } - line.reduce(0) { $0 + ($1 == "}" ? 1 : 0) }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if depth == 1, isCaseDeclaration(trimmed) { values.append(contentsOf: rawValues(fromCaseLine: trimmed)) }
            if depth <= 0 { break }
        }
        return values
    }

    /// True when `trimmed` declares enum cases rather than opening a `switch` arm.
    ///
    /// A declaration names an identifier (`case thriving = "Thriving"`); the switch arms that appear
    /// in these enums' display properties name a member or a value (`case .thriving:`,
    /// `case "ready for hard":`). Checking the first character after `case ` separates those two
    /// without a parser. A binding arm (`case let x`) also starts with a letter — the brace-depth
    /// guard in ``enumRawValues(in:enumName:)`` is what excludes it, which is why both checks exist.
    static func isCaseDeclaration(_ trimmed: String) -> Bool {
        guard trimmed.hasPrefix("case ") else { return false }
        guard let first = trimmed.dropFirst("case ".count).drop(while: { $0 == " " }).first else { return false }
        return first.isLetter || first == "_"
    }

    /// The raw values declared by one `case` line: the literal after `=`, else the bare case names
    /// (which are their own raw values for a `String`-backed enum).
    static func rawValues(fromCaseLine line: String) -> [String] {
        let body = String(line.dropFirst("case ".count))
        guard let equals = body.firstIndex(of: "=") else {
            return body.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        let chars = Array(body[body.index(after: equals)...])
        guard let quote = chars.firstIndex(of: "\"") else {
            return [String(body[body.index(after: equals)...]).trimmingCharacters(in: .whitespaces)]
        }
        return [readStringLiteral(chars, from: quote).text]
    }

    /// Reads the Swift string literal whose opening quote is at `openQuote`.
    ///
    /// Returns the literal's text with every `\(…)` interpolation collapsed to `{}`, and the index just
    /// past the closing quote. Escapes are consumed as a pair so an escaped quote never ends the
    /// literal, and interpolations are skipped wholesale so the quotes INSIDE one (`\(n == 1 ? "" : "s")`)
    /// do not either.
    ///
    /// LIMIT: an interpolation containing a nested literal that itself interpolates is not modelled.
    /// No such literal exists in the scanned files, and if one appeared the scan would over-read and
    /// the frozen-set comparison would fail LOUDLY — never silently pass.
    static func readStringLiteral(_ chars: [Character], from openQuote: Int) -> (text: String, end: Int) {
        var text = ""
        var index = openQuote + 1
        while index < chars.count {
            let character = chars[index]
            if character == "\\", index + 1 < chars.count {
                if chars[index + 1] == "(" {
                    text += "{}"
                    index = skipInterpolation(chars, from: index + 1)
                    continue
                }
                text.append(chars[index + 1])
                index += 2
                continue
            }
            if character == "\"" { return (text, index + 1) }
            text.append(character)
            index += 1
        }
        return (text, chars.count)
    }

    /// Index just past the `)` closing the interpolation whose `(` is at `openParen`.
    ///
    /// Tracks nested parens and skips nested string literals inline rather than recursing (Power of 10
    /// rule 1), which is why the nested-interpolation limit above exists.
    static func skipInterpolation(_ chars: [Character], from openParen: Int) -> Int {
        var depth = 0
        var insideString = false
        var index = openParen
        while index < chars.count {
            let character = chars[index]
            if insideString {
                if character == "\\" { index += 2; continue }
                if character == "\"" { insideString = false }
                index += 1
                continue
            }
            if character == "\"" { insideString = true; index += 1; continue }
            if character == "(" { depth += 1 }
            if character == ")" {
                depth -= 1
                if depth <= 0 { return index + 1 }
            }
            index += 1
        }
        return chars.count
    }

    /// True when a call's code text passes `bundle:` AND the value it passes is the MODULE bundle.
    ///
    /// `.module` and `Bundle.module` both count; `.main`, `Bundle.main` and anything else do not.
    /// The distinction is the entire point inside a package: `.main` resolves against the app's
    /// bundle, which never contains the module's catalog, so the string falls back to its English
    /// literal exactly as if no bundle had been passed. A wall that accepted any `bundle:` argument
    /// was checking that a keyword had been typed, not that the lookup was correct.
    static func resolvesAgainstModuleBundle(_ callText: String) -> Bool {
        guard let marker = callText.range(of: "bundle:") else { return false }
        let chars = Array(callText[marker.upperBound...])
        let end = endOfParameter(chars, from: 0)
        // `.whitespacesAndNewlines`, not `.whitespaces`: this runs over the RAW call text, and the
        // formatting these calls are actually written in puts the bundle argument on its own line.
        // `.whitespaces` leaves the trailing newline attached and every correct multi-line call
        // reads as a violation.
        let value = String(chars[0..<min(end, chars.count)]).trimmingCharacters(in: .whitespacesAndNewlines)
        return value == ".module" || value == "Bundle.module"
    }

    /// True when `token` appears verbatim at `index`.
    static func matches(_ chars: [Character], at index: Int, _ token: String) -> Bool {
        let expected = Array(token)
        guard index >= 0, index + expected.count <= chars.count else { return false }
        for offset in 0..<expected.count where chars[index + offset] != expected[offset] { return false }
        return true
    }

    /// Index of the first non-whitespace character at or after `index`.
    static func skipWhitespace(_ chars: [Character], from index: Int) -> Int {
        var cursor = index
        while cursor < chars.count, chars[cursor].isWhitespace { cursor += 1 }
        return cursor
    }

    // MARK: - I. Inflection markup never reaches a bare `String`

    /// Every root whose Swift may read a catalog key: the app, its extensions, and the package.
    static let inflectionScanRoots = ["App", "FernletKit/Sources"]

    /// Floor for part I's scan (about 690 shipping `.swift` files when it was written), so a root
    /// that stops resolving fails instead of passing over nothing.
    static let minimumInflectionFilesScanned = 500

    /// A `String(localized:)` call (never `AttributedString(localized:)`): one whose key was a
    /// literal, or (``isLiteral`` false) one that resolves a caller-built resource.
    struct BareStringKeySite: Hashable, Sendable {
        /// Repo-relative path, filled in by the discovery pass through ``located(at:)``.
        var path: String
        /// 1-based line of the call's head.
        let line: Int
        /// The key literal's text with each `\(…)` collapsed to `{}`; for a resource resolution
        /// (``isLiteral`` false), the argument's code as written.
        let key: String
        /// The whole call, from `String` to its matching `)`.
        let call: String
        /// Whether the first argument is a string literal (a key). False is a caller-built
        /// `LocalizedStringResource` resolved straight to a `String`.
        var isLiteral = true

        /// This site with its path filled in and every other field as the scanner recorded it.
        ///
        /// The discovery pass must go through here. It used to rebuild each site field by field
        /// and never passed ``isLiteral``, so every resource resolution came back marked as a
        /// literal key and ``noShippingCodeResolvesAResourceStraightToAString()`` had nothing to
        /// see from the day it was written (2026-10-21) until 2026-12-02. A copy cannot drop a field.
        func located(at path: String) -> BareStringKeySite {
            var site = self
            site.path = path
            return site
        }
    }

    /// A catalog key whose text carries automatic-grammar-agreement markup (`](inflect:`) in the
    /// key itself or in any language's value: such a key must be drawn through `Text`,
    /// `AttributedString(localized:)` or `AddressedCopy`, which consume the markup.
    ///
    /// `String(localized:)` does NOT consume it. Measured 2026-10-20 (macOS 26 Foundation, a bundle
    /// holding only `es`): the call returned `^[Bienvenido](inflect: true) a Fernlet` verbatim, markup
    /// and all. The day the Spanish translation marks "listo" for agreement with the user, every key
    /// read that way would put the raw markup on screen in Spanish while English stays clean, and no
    /// English run would ever show it. Plural agreement (`^[%lld pair](inflect: true)`) is the same
    /// trap in English today. `AddressedCopy.string(_:addressing:)` is the safe `String` path.
    @Test func inflectionMarkedKeysNeverReachABareString() throws {
        let marked = try Self.inflectionMarkedCatalogKeys()
        let (sites, filesScanned) = try Self.scanForBareStringKeys()
        #expect(
            filesScanned >= Self.minimumInflectionFilesScanned,
            "Scanned only \(filesScanned) Swift files (floor \(Self.minimumInflectionFilesScanned)): part I is unenforced."
        )
        let offenders = sites.filter { site in
            site.isLiteral
                && (site.call.contains("](inflect:") || marked.contains { Self.literalKey(site.key, matches: $0) })
        }
        #expect(
            offenders.isEmpty,
            """
            \(offenders.count) `String(localized:)` call(s) read a key whose text carries `^[…](inflect: \
            true)` markup. A plain String keeps the markup, so it shows on screen. Draw the key with \
            Text, AttributedString(localized:), or AddressedCopy.string(_:addressing:):
            \(offenders.map { "\($0.path):\($0.line): \($0.key)" }.sorted().joined(separator: "\n"))
            """
        )
    }

    /// Fixture: part I's matchers fire on each shape they must catch and stay silent on the rest.
    @Test func bareStringKeyScannerSeparatesStringFromAttributedString() {
        let source = """
        let a = String(localized: "Made ^[\\(n) time](inflect: true).")
        let b = AttributedString(localized: "Made ^[\\(n) time](inflect: true).")
        // String(localized: "commented out")
        let c = String(
            localized: "welcome.title", defaultValue: "^[Bienvenido](inflect: true)", comment: "x")
        let d = String(localized: resource)
        """
        let all = Self.bareStringKeys(in: source)
        let sites = all.filter(\.isLiteral)
        #expect(sites.map(\.key) == ["Made ^[{} time](inflect: true).", "welcome.title"])
        #expect(sites.map(\.line) == [1, 4])
        #expect(sites.last?.call.contains("](inflect:") == true)
        #expect(all.filter { !$0.isLiteral }.map(\.key) == ["resource"], "a resource resolution is recorded as one")
        let located = all.map { $0.located(at: "App/Fernlet/Fixture.swift") }
        #expect(located.map(\.path) == Array(repeating: "App/Fernlet/Fixture.swift", count: 3))
        #expect(
            located.filter { !$0.isLiteral }.map(\.key) == ["resource"],
            "the discovery pass keeps a resource resolution marked as one, or the resource wall sees nothing")
        #expect(located.map(\.line) == all.map(\.line) && located.map(\.call) == all.map(\.call))
        #expect(Self.literalKey("Made {} times", matches: "Made %lld times"))
        #expect(Self.literalKey("{}, {} time", matches: "%1$@, %2$lld time"))
        #expect(Self.literalKey("Made ^[{} time](inflect: true).", matches: "Made ^[%lld time](inflect: true)."))
        #expect(!Self.literalKey("Made {} times", matches: "Made %lld times today"))
        #expect(!Self.literalKey("Made it", matches: "Made %lld times"))
    }

    /// Planted violations: a resource resolved inside a string's `\(…)` is seen like any other, however
    /// the string is written and however deep it nests. Until 2026-12-19 the scan stepped over a whole
    /// literal, interpolations included, so each of these passed the resource wall.
    @Test func bareStringKeyScannerReadsInsideInterpolations() {
        let plants: [(source: String, keys: [String])] = [
            (#"let a = "\(String(localized: resource)) more""#, ["resource"]),
            (#"let a = "\(count) (of) \(String(localized: copy.line(for: day))), then""#, ["copy.line(for: day)"]),
            (#"let a = "\(flag ? "on \(String(localized: inner)) (" : "off")""#, ["inner"]),
            (#"let a = "\(names.map { "\"\($0)\"" }.joined()) \(String(localized: resource))""#, ["resource"]),
            ("let a = \"\"\"\n  a \"quoted\" word, \\(String(localized: resource))\n  \"\"\"", ["resource"]),
            ("let a = #\"\\(raw) \\#(String(localized: resource))\"#", ["resource"]),
            (#"f(String(localized: first), "\(String(localized: second))")"#, ["first", "second"])
        ]
        for plant in plants {
            let found = Self.bareStringKeys(in: plant.source).filter { !$0.isLiteral }
            #expect(found.map(\.key) == plant.keys, "\(plant.source)")
        }
        let nested = Self.bareStringKeys(in: #"String(localized: "With \(String(localized: "names.none"))", comment: "x")"#)
        #expect(nested.map(\.key) == ["With {}", "names.none"], "a literal key inside another key's interpolation")
        let below = Self.bareStringKeys(in: "let a = \"\"\"\n  one\n  \\(String(localized: resource))\n  \"\"\"\nlet b = String(localized: other)")
        #expect(below.map(\.line) == [3, 5])

        let silent = [
            #"let a = "String(localized: resource)""#,
            #"let a = "\(AttributedString(localized: resource))""#,
            ##"let a = #"\(String(localized: resource))"#"##,
            #"let a = "\(n)" // "\(String(localized: resource))""#,
            #"let a = "\(n /* String(localized: resource) */)""#
        ]
        for source in silent { #expect(Self.bareStringKeys(in: source).isEmpty, "\(source)") }
    }

    /// The runtime half: `AddressedCopy` inflects for the term of address it is handed, whatever
    /// the system's own Form of Address says, and the body profile's Sex picks that term.
    @Test func addressedCopyInflectsForTheProfilesSex() {
        let resource = LocalizedStringResource(
            "test.addressedCopy.ready", defaultValue: "¿Estás ^[listo](inflect: true)?",
            locale: Locale(identifier: "es"), comment: "Test-only Spanish default value")
        #expect(BiologicalSex.female.termOfAddress == .feminine)
        #expect(BiologicalSex.male.termOfAddress == .masculine)
        #expect(AddressedCopy.string(resource, addressing: BiologicalSex.female.termOfAddress) == "¿Estás lista?")
        #expect(AddressedCopy.string(resource, addressing: BiologicalSex.male.termOfAddress) == "¿Estás listo?")
        #expect(UserNutritionProfile().sex.termOfAddress == .masculine, "An unanswered profile must address the user in the masculine.")
    }

    /// An argument that is data comes back byte for byte through `AddressedCopy.argument(_:)`.
    ///
    /// `AttributedString(localized:)`, which `AddressedCopy` resolves through, parses the RESOLVED
    /// text as Markdown, interpolated arguments included (measured 2026-10-21): a planner note naming
    /// a lift someone typed as "*Row*" would store "Row". The unescaped line below proves the trap is
    /// live, so the escape is not decoration.
    @Test func addressedCopyArgumentsComeBackVerbatim() {
        for name in ["*Row* _wide_", "Cable fly [high](x) `1`", "Farmer's carry 50%", #"a\b \"#, "Bench press", "22.5 kg"] {
            let resource = LocalizedStringResource(
                "test.addressedCopy.argument", defaultValue: "\(AddressedCopy.argument(name)): welcome back.",
                comment: "Test-only: an escaped data argument")
            #expect(AddressedCopy.string(resource, addressing: .feminine) == "\(name): welcome back.")
        }
        let raw = "*Row*"
        let unescaped = LocalizedStringResource(
            "test.addressedCopy.argumentRaw", defaultValue: "\(raw): welcome back.", comment: "Test-only: the trap")
        #expect(AddressedCopy.string(unescaped, addressing: .masculine) == "Row: welcome back.",
                "AttributedString(localized:) no longer parses arguments as Markdown; AddressedCopy.argument's doc is stale")
    }

    /// No shipping code resolves a `LocalizedStringResource` with `String(localized:)`.
    ///
    /// Part I's first rule can only see a key written as a literal. A resource built elsewhere and
    /// resolved to a `String` (an announcement's line, a spoken cue, a background task's title) is
    /// the same trap one step removed: the Spanish drafting pass found the guided run's "rest over"
    /// line, whose translation marks "listo", on exactly that path, where VoiceOver would have read
    /// the markup aloud. Every such site goes through `AddressedCopy.string(_:addressing:)` (with the
    /// user's term of address) or `AddressedCopy.plain(_:)` (copy that never describes the user),
    /// both of which consume the markup. Comments are skipped, so documentation may name the call.
    @Test func noShippingCodeResolvesAResourceStraightToAString() throws {
        let (sites, filesScanned) = try Self.scanForBareStringKeys()
        #expect(filesScanned >= Self.minimumInflectionFilesScanned)
        let offenders = sites.filter { !$0.isLiteral }
        #expect(
            offenders.isEmpty,
            """
            \(offenders.count) `String(localized:)` call(s) resolve a caller-built resource straight to \
            a String, which keeps a translation's grammar-agreement markup verbatim. Use \
            AddressedCopy.string(_:addressing:) or AddressedCopy.plain(_:):
            \(offenders.map { "\($0.path):\($0.line): \($0.key)" }.sorted().joined(separator: "\n"))
            """
        )
    }

    /// Every catalog key in the scan roots whose key or any value carries `](inflect:`.
    static func inflectionMarkedCatalogKeys() throws -> [String] {
        var marked: [String] = []
        for root in inflectionScanRoots {
            guard let enumerator = FileManager.default.enumerator(at: RepoRoot.url(root), includingPropertiesForKeys: nil) else {
                Issue.record("Could not enumerate \(root): part I is unenforced.")
                continue
            }
            for case let url as URL in enumerator where url.pathExtension == "xcstrings" {
                let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
                let strings = (object as? [String: Any])?["strings"] as? [String: Any] ?? [:]
                for (key, entry) in strings {
                    let body = try JSONSerialization.data(withJSONObject: entry)
                    if key.contains("](inflect:") || String(decoding: body, as: UTF8.self).contains("](inflect:") {
                        marked.append(key)
                    }
                }
            }
        }
        return marked
    }

    /// Scans every shipping `.swift` file under ``inflectionScanRoots`` for `String(localized:)`
    /// calls: literal-key ones and resource resolutions, told apart by ``BareStringKeySite/isLiteral``.
    static func scanForBareStringKeys() throws -> (sites: [BareStringKeySite], filesScanned: Int) {
        var sites: [BareStringKeySite] = []
        var filesScanned = 0
        for root in inflectionScanRoots {
            guard let enumerator = FileManager.default.enumerator(at: RepoRoot.url(root), includingPropertiesForKeys: nil) else {
                Issue.record("Could not enumerate \(root): part I is unenforced.")
                continue
            }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                let source = try String(contentsOf: url, encoding: .utf8)
                filesScanned += 1
                let path = url.path.replacingOccurrences(of: RepoRoot.url.path + "/", with: "")
                sites += bareStringKeys(in: source).map { $0.located(at: path) }
            }
        }
        return (sites, filesScanned)
    }

    /// Every `String(localized: …)` call in `source`, at any depth: one inside a string's `\(…)`, as in
    /// `"\(String(localized: resource)) more"`, or inside another call's arguments is a call like any
    /// other. Skips comments, string text and `AttributedString(localized:)` (whose head contains
    /// `String(` but consumes the markup). Pure + testable.
    static func bareStringKeys(in source: String) -> [BareStringKeySite] {
        let chars = Array(source)
        let isCode = codeMask(chars)
        var sites: [BareStringKeySite] = []
        var line = 1
        for index in chars.indices {
            if chars[index] == "\n" { line += 1 }
            let preceded = index > 0 && (chars[index - 1].isLetter || chars[index - 1].isNumber || chars[index - 1] == "_")
            guard isCode[index], chars[index] == "S", !preceded, let openParen = localizedCallHead(chars, at: index) else { continue }
            let end = endOfCall(isCode, chars, openParen: openParen)
            let labelStart = skipWhitespace(chars, from: openParen + 1)
            let keyStart = skipWhitespace(chars, from: labelStart + "localized:".count)
            let call = String(chars[index..<end])
            if keyStart < chars.count, chars[keyStart] == "\"" {
                sites.append(BareStringKeySite(path: "", line: line, key: readStringLiteral(chars, from: keyStart).text, call: call))
            } else if keyStart < chars.count {
                let argument = String(chars[keyStart..<max(keyStart, end - 1)])
                sites.append(BareStringKeySite(path: "", line: line, key: argument, call: call, isLiteral: false))
            }
        }
        return sites
    }

    /// Index just past the `)` matching `openParen`, counting only the parens ``codeMask(_:)`` calls code.
    static func endOfCall(_ isCode: [Bool], _ chars: [Character], openParen: Int) -> Int {
        var depth = 0
        for index in openParen..<chars.count where isCode[index] {
            if chars[index] == "(" { depth += 1 }
            if chars[index] == ")" {
                depth -= 1
                if depth <= 0 { return index + 1 }
            }
        }
        return chars.count
    }

    /// What ``codeMask(_:)`` is inside of.
    private enum LexicalFrame {
        /// Code, with the parens open in it. Every frame but the outermost is a string's `\(…)`.
        case code(openParens: Int)
        /// A string literal's text: how many `#` it opened with, and whether with `"""`.
        case string(hashes: Int, isMultiline: Bool)
    }

    /// For each character, whether it is code: false in comments, string text and a string's own
    /// punctuation (`\(` and its `)` included), true for the code inside an interpolation, however deep
    /// the strings nest. Raw (`#"…"#`) and multi-line literals are read by their own delimiters.
    ///
    /// Iterative, with its own stack of frames. ``skipNonCode(_:from:)`` steps over a whole literal, its
    /// interpolations included, which is how the resource wall missed every call written inside one.
    /// LIMIT: a bare `/regex/` is read as code, so a lone quote in one opens a string; that string ends
    /// at the line's end, as any single-line one must, and costs the rest of that line at most.
    static func codeMask(_ chars: [Character]) -> [Bool] {
        var mask = [Bool](repeating: false, count: chars.count)
        var frames: [LexicalFrame] = [.code(openParens: 0)]
        var index = 0
        while index < chars.count, let frame = frames.last {
            switch frame {
            case .string(let hashes, let isMultiline):
                let quotes = isMultiline ? "\"\"\"" : "\""
                let pounds = String(repeating: "#", count: hashes)
                if matches(chars, at: index, quotes + pounds) {
                    frames.removeLast()
                    index += quotes.count + hashes
                } else if matches(chars, at: index, "\\" + pounds + "(") {
                    frames.append(.code(openParens: 0))
                    index += hashes + 2
                } else if matches(chars, at: index, "\\" + pounds) {
                    index += hashes + 2
                } else {
                    if chars[index] == "\n", !isMultiline { frames.removeLast() }
                    index += 1
                }
            case .code(let openParens):
                if let opening = stringOpening(chars, at: index) {
                    frames.append(opening.frame)
                    index = opening.end
                } else if chars[index] == "/", let end = skipNonCode(chars, from: index) {
                    index = end
                } else if chars[index] == ")", openParens == 0, frames.count > 1 {
                    frames.removeLast()
                    index += 1
                } else {
                    let change = chars[index] == "(" ? 1 : chars[index] == ")" ? -1 : 0
                    if change != 0 { frames[frames.count - 1] = .code(openParens: openParens + change) }
                    mask[index] = true
                    index += 1
                }
            }
        }
        return mask
    }

    /// When `index` opens a string literal, the frame it opens and the index just past its delimiter.
    private static func stringOpening(_ chars: [Character], at index: Int) -> (frame: LexicalFrame, end: Int)? {
        var quote = index
        while quote < chars.count, chars[quote] == "#" { quote += 1 }
        guard quote < chars.count, chars[quote] == "\"" else { return nil }
        // Only `"""` with nothing after it on its line opens a multi-line literal: `#"""#` is one quote.
        var after = quote + 3
        while after < chars.count, chars[after] == " " || chars[after] == "\t" { after += 1 }
        let isMultiline = matches(chars, at: quote, "\"\"\"") && after < chars.count && chars[after].isNewline
        return (.string(hashes: quote - index, isMultiline: isMultiline), quote + (isMultiline ? 3 : 1))
    }

    /// Whether a source key literal names `catalogKey`. ``readStringLiteral(_:from:)`` collapses each
    /// `\(…)` interpolation to `{}`; extraction turned each into a format specifier (`%@`, `%lld`,
    /// `%1$@`, …), so a `{}` matches exactly one specifier.
    static func literalKey(_ literal: String, matches catalogKey: String) -> Bool {
        guard literal.contains("{}") else { return literal == catalogKey }
        let pieces = literal.components(separatedBy: "{}")
        let specifier = "%(?:[0-9]+\\$)?[-#+ 0]*[0-9]*(?:\\.[0-9]+)?(?:hh|h|ll|l|q|z|t|j)?[@dDuUxXoOfFeEgGcCsSpaA]"
        let pattern = "^" + pieces.map(NSRegularExpression.escapedPattern(for:)).joined(separator: specifier) + "$"
        return catalogKey.range(of: pattern, options: .regularExpression) != nil
    }

    // MARK: - I2. Copy that describes the user is read only through an addressed reader

    /// Every key whose Spanish draft (2026-10-20) marks a word that describes the user,
    /// `^[listo](inflect: true)`: the owner's rule is that such a word agrees with the body profile's
    /// Sex (`UserNutritionProfile.sex`), masculine when it was never answered.
    ///
    /// Pinned by hand because the drafts are not in the catalogs yet (a later step applies them), so
    /// the catalogs alone cannot say today which keys describe the user. Once a translation carrying a
    /// gender mark lands, ``catalogKeysByMark()`` finds its key on its own, and this list is the floor
    /// that survives a draft being reworded. A key here that no catalog holds is a stale pin and
    /// fails, so a renamed key cannot quietly drop out.
    static let userGenderedKeys: [String] = [
        // App catalog, literal keys.
        "Tap anywhere when you're ready for the next one — take all the time you like.",
        "Fernlet quietly compares your recent heart rate variability and resting heart rate with your own usual range from the last several weeks — never anyone else's numbers. Days you moved a lot, marked yourself sick, or showed signs of coming down with something are taken into account so a hard workout doesn't read as a hard week.",
        "Timer's up — tap Next when you're ready. Nothing advances on its own.",
        "Nothing yet. Describe a meal when you are ready.",
        "Enter ingredients, macros, servings, and notes yourself.",
        "Open Food Facts is busy right now. Give it a minute, or name it yourself below.",
        "Couldn't reach Open Food Facts right now. You can try again, or name it yourself below.",
        "When it's been a while since a meal or some water, your companion can look a little hungry or thirsty — only in waking hours, never when you're unwell. Turn this off and it never will.",
        "Just a few easy stretches, kneeling, lying and sitting. Stop whenever you've had enough — resting counts just as much today.",
        "Only with a spotter or safety arms. Stop if your form breaks, and skip it when you're sore, sick or short on sleep.",
        "Welcome to Fernlet",
        "Rest's over. Start your next set when you're ready.",
        "A little tense",
        "Extra tense lately",
        "I'm ready",
        // App catalog, semantic keys.
        "home.thought.journalMood.tired",
        "signal.value.readyForLight",
        "signal.value.readyForModerate",
        "signal.value.readyForHard",
        "journal.dailyPrompt.body.3",
        "journal.day.review.feeling.quiet",
        "journal.day.review.feeling.tired",
        "move.workout.remove.restoresPlan",
        "move.workout.remove.restoresPlanAndHealth",
        // Package catalogs: AppServices, FernletDomainModel, FernletDomainWords, FernletLockUI, FernletScoring.
        "notification.workoutCue.restEnded.body",
        "notification.workoutCue.segmentEnded.body",
        "workoutNote.load.afterBreak",
        "workoutNote.load.afterBreakAt",
        "workoutNote.calibration.oneRepMax",
        "trainingSplit.recoveryFlow.summary",
        "feeling.quiet",
        "feeling.tired",
        "lock.disclosure.onlyIfConfident",
        "fernletVoice.retryAvailable",
        "workoutFallback.note.balancedStrengthCircuit",
    ]

    /// The readers that resolve a key for an explicit term of address: FernletUI's `AddressedText`
    /// (which reads the environment's), `AddressedCopy.string` / `.attributed`, and
    /// `FernletAnnouncer`'s resource overload (which resolves through `AddressedCopy`). The last three
    /// count only with an `addressing:` argument; the announcer's would otherwise default to masculine.
    static let addressedReaders: [(name: String, needsTerm: Bool)] = [
        ("AddressedText", false), ("AddressedCopy.string", true), ("AddressedCopy.attributed", true), ("announce", true),
    ]

    /// One read of a user-gendered key: where its literal sits, and the call that reads it.
    struct GenderedKeySite: Hashable, Sendable {
        /// Repo-relative path, filled in by the discovery pass.
        var path = ""
        /// 1-based line of the literal.
        let line: Int
        /// The key, as the catalog holds it.
        let key: String
        /// The call the literal is an argument of, looking through a `LocalizedStringResource(…)`
        /// built around it; `[` or `{` when it is an element or a block's value, "no call" when it
        /// is not inside any call at all.
        let reader: String
        /// Whether ``reader`` resolves the key for an explicit term of address.
        let addressed: Bool
    }

    /// Copy that describes the user is read only through an addressed reader.
    ///
    /// Every key of ``userGenderedKeys``, and every catalog key whose value carries a gender mark,
    /// must appear in shipping source only as an argument of `AddressedText(…)`, or of
    /// `AddressedCopy.string(…, addressing:)` / `.attributed(…, addressing:)` / `announce(…,
    /// addressing:)`, looking through a `LocalizedStringResource(…)` built around it.
    ///
    /// Why lexical, and not "the resource reaches an addressed reader eventually". Every one of the
    /// 35 sites this list started with was a SILENT miss: `Text("…")` inflects for the system's Form
    /// of Address, a component's `LocalizedStringKey` parameter does the same one call removed,
    /// `String(localized:)` keeps the raw markup, and `AddressedCopy.plain(_:)` says masculine to
    /// everyone — and all four read correctly in English, which is every build anyone runs. A literal
    /// sitting inside the addressed call that reads it is the one shape a line scan can prove; a key
    /// held in a property, returned from a `switch` or handed to a helper is the data-flow question
    /// this file's header says it cannot answer. So those sites were rewritten to the lexical shape:
    /// a helper takes the `Text` or `String` its caller resolved, and a switch returns
    /// `AddressedCopy.string(…)` from the case that needs it.
    ///
    /// It does not check WHICH term a reader passes. The compiler makes every reader name one;
    /// ``everyMasculineDefaultIsPinnedWithItsReason()`` holds the literal `.masculine`, and review
    /// holds the rest (`fernletTermOfAddress` in a view, `effectiveUserProfile.sex.termOfAddress` in
    /// the store, `WorkoutLoadContext.address` in the planner).
    @Test func userGenderedKeysAreReadOnlyThroughAnAddressedReader() throws {
        let catalogs = try Self.catalogKeysByMark()
        let stale = Self.userGenderedKeys.filter { !catalogs.all.contains($0) }
        #expect(stale.isEmpty, "Pinned user-gendered key(s) no catalog holds (renamed? re-pin them): \(stale)")
        let keys = Set(Self.userGenderedKeys).union(catalogs.genderMarked)
        let (sites, filesScanned) = try Self.scanForGenderedKeySites(keys: keys)
        #expect(filesScanned >= Self.minimumInflectionFilesScanned, "Scanned only \(filesScanned) Swift files: part I2 is unenforced.")
        let offenders = sites.filter { !$0.addressed }
        #expect(
            offenders.isEmpty,
            """
            \(offenders.count) read(s) of copy that describes the user are not addressed. Its translation \
            agrees a word with the profile's Sex, which only AddressedText, AddressedCopy.string / \
            .attributed(…, addressing:) and announce(…, addressing:) apply: Text("…") and a \
            LocalizedStringKey parameter inflect for the system's setting, String(localized:) keeps the \
            markup, and AddressedCopy.plain says masculine to everyone. Put the literal inside the \
            addressed call that reads it:
            \(offenders.map { "\($0.path):\($0.line): \($0.key.prefix(60)) (read by \($0.reader))" }.sorted().joined(separator: "\n"))
            """
        )
        let unread = Self.userGenderedKeys.filter { key in !sites.contains { $0.key == key } }
        #expect(unread.isEmpty, "Pinned user-gendered key(s) no shipping code reads (a stale pin, or a reader the scan cannot see): \(unread)")
    }

    /// Fixture: each reader shape part I2 must catch or pass, and the gender-mark detector.
    @Test func genderedKeyScannerNamesTheReaderOfEachLiteral() {
        let keys: Set<String> = ["I'm ready", "feeling.tired", "Day %lld, ready"]
        let source = """
        Text("I'm ready")
        Text(AddressedCopy.attributed("I'm ready", addressing: address))
        AddressedText("I'm ready")
        let a = AddressedCopy.string(LocalizedStringResource("feeling.tired", defaultValue: "Tired", bundle: .module), addressing: term)
        let b = String(localized: "feeling.tired", defaultValue: "Tired", bundle: .module)
        let c = AddressedCopy.plain("I'm ready")
        let d = AddressedCopy.string("I'm ready")
        static let e: LocalizedStringResource = "I'm ready"
        FernletAnnouncer.system.announce(.status, LocalizedStringResource("I'm ready"), addressing: termOfAddress)
        FernletAnnouncer.system.announce(.status, "I'm ready")
        EmptyState(text: "I'm ready")
        let f = ["I'm ready"]
        // Text("I'm ready")
        Text("I'm ready, really")
        AddressedText("Day \\(n), ready")
        """
        let sites = Self.genderedKeySites(in: source, keys: keys)
        #expect(sites.map(\.line) == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 15], "the comment and the longer sentence are not reads")
        #expect(sites.map(\.addressed) == [false, true, true, true, false, false, false, false, true, false, false, false, true])
        #expect(sites.map(\.reader) == [
            "Text", "AddressedCopy.attributed", "AddressedText", "AddressedCopy.string", "String", "AddressedCopy.plain",
            "AddressedCopy.string", "no call", "FernletAnnouncer.system.announce", "FernletAnnouncer.system.announce",
            "EmptyState", "[", "AddressedText",
        ])
        #expect(Self.genderMarks(in: "Estás ^[listo](inflect: true) y ^[%lld serie](inflect: true), ^[x](inflect:true)") == ["listo", "x"],
                "a count's plural mark is not a gender mark")
        #expect(Self.genderMarks(in: "^[listo](morphology: {})").isEmpty)
    }

    /// Every catalog key, and the ones whose value in any language carries a gender mark.
    static func catalogKeysByMark() throws -> (all: Set<String>, genderMarked: Set<String>) {
        var all: Set<String> = []
        var marked: Set<String> = []
        for root in inflectionScanRoots {
            guard let enumerator = FileManager.default.enumerator(at: RepoRoot.url(root), includingPropertiesForKeys: nil) else {
                Issue.record("Could not enumerate \(root): part I2 is unenforced.")
                continue
            }
            for case let url as URL in enumerator where url.pathExtension == "xcstrings" {
                let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
                let strings = (object as? [String: Any])?["strings"] as? [String: Any] ?? [:]
                for (key, entry) in strings {
                    all.insert(key)
                    let body = String(decoding: try JSONSerialization.data(withJSONObject: entry), as: UTF8.self)
                    if !genderMarks(in: key + body).isEmpty { marked.insert(key) }
                }
            }
        }
        return (all, marked)
    }

    /// The marked words of every gender mark in `text`: `^[…](inflect: true)` around words with no
    /// format specifier (a count's plural mark, `^[%lld serving](inflect: true)`, always holds one).
    /// Pure + testable.
    static func genderMarks(in text: String) -> [String] {
        var marks: [String] = []
        var rest = Substring(text)
        while let open = rest.range(of: "^[") {
            let afterOpen = rest[open.upperBound...]
            guard let close = afterOpen.range(of: "](") else { break }
            let words = afterOpen[..<close.lowerBound]
            let attribute = afterOpen[close.upperBound...].prefix { $0 != ")" }.filter { $0 != " " }
            if attribute == "inflect:true", !words.contains("%") { marks.append(String(words)) }
            rest = afterOpen[close.upperBound...]
        }
        return marks
    }

    /// Scans every shipping `.swift` file under ``inflectionScanRoots`` for reads of `keys`.
    static func scanForGenderedKeySites(keys: Set<String>) throws -> (sites: [GenderedKeySite], filesScanned: Int) {
        var sites: [GenderedKeySite] = []
        var filesScanned = 0
        for root in inflectionScanRoots {
            guard let enumerator = FileManager.default.enumerator(at: RepoRoot.url(root), includingPropertiesForKeys: nil) else {
                Issue.record("Could not enumerate \(root): part I2 is unenforced.")
                continue
            }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                let source = try String(contentsOf: url, encoding: .utf8)
                filesScanned += 1
                let path = url.path.replacingOccurrences(of: RepoRoot.url.path + "/", with: "")
                sites += genderedKeySites(in: source, keys: keys).map { site in
                    var located = site
                    located.path = path
                    return located
                }
            }
        }
        return (sites, filesScanned)
    }

    /// One open delimiter during ``genderedKeySites(in:keys:)``.
    struct OpenDelimiter: Sendable {
        /// `(`, `[` or `{`.
        let character: Character
        /// Its index in the source.
        let index: Int
        /// For `(`, the call's name as written before it (`AddressedCopy.string`, `Text`); else empty.
        let head: String
    }

    /// Every string literal in `source` that names one of `keys`, with the call that reads it.
    /// Comments are skipped, so documentation may quote a key. Pure + testable.
    static func genderedKeySites(in source: String, keys: Set<String>) -> [GenderedKeySite] {
        let chars = Array(source)
        let formatKeys = keys.filter { $0.contains("%") }
        var sites: [GenderedKeySite] = []
        var stack: [OpenDelimiter] = []
        var index = 0
        var line = 1
        while index < chars.count {
            let character = chars[index]
            if character == "\"" {
                let literal = readStringLiteral(chars, from: index)
                let key = literal.text.contains("{}")
                    ? formatKeys.first(where: { literalKey(literal.text, matches: $0) })
                    : (keys.contains(literal.text) ? literal.text : nil)
                if let key {
                    let reader = readerOfLiteral(chars, stack: stack)
                    sites.append(GenderedKeySite(line: line, key: key, reader: reader.name, addressed: reader.addressed))
                }
                line += countNewlines(chars, from: index, to: literal.end)
                index = max(literal.end, index + 1)
                continue
            }
            if let skip = skipNonCode(chars, from: index) {
                line += countNewlines(chars, from: index, to: skip)
                index = max(skip, index + 1)
                continue
            }
            if character == "\n" { line += 1 }
            if character == "(" || character == "[" || character == "{" {
                let head = character == "(" ? callHead(chars, before: index) : ""
                stack.append(OpenDelimiter(character: character, index: index, head: head))
            } else if character == ")" || character == "]" || character == "}" {
                _ = stack.popLast()
            }
            index += 1
        }
        return sites
    }

    /// The call a literal is an argument of, walking out through any `LocalizedStringResource(…)`
    /// built around it, and whether that call is an addressed reader. A `[` or `{` ends the walk:
    /// the literal is an element or a block's value, not an argument.
    static func readerOfLiteral(_ chars: [Character], stack: [OpenDelimiter]) -> (name: String, addressed: Bool) {
        for open in stack.reversed() {
            guard open.character == "(" else { return (String(open.character), false) }
            let name = open.head.hasPrefix(".") ? String(open.head.dropFirst()) : open.head
            if name == "LocalizedStringResource" { continue }
            guard let reader = addressedReaders.first(where: { name == $0.name || name.hasSuffix("." + $0.name) }) else {
                return (name, false)
            }
            guard reader.needsTerm else { return (name, true) }
            let call = code(chars, from: open.index, to: endOfCall(chars, openParen: open.index))
            return (name, call.contains("addressing:"))
        }
        return ("no call", false)
    }

    /// The name written immediately before the `(` at `openParen`: identifier characters and dots,
    /// so `AddressedCopy.string`, `FernletAnnouncer.system.announce`, `.announce`, `Text`.
    static func callHead(_ chars: [Character], before openParen: Int) -> String {
        var cursor = openParen - 1
        while cursor >= 0, chars[cursor] == " " { cursor -= 1 }
        var head: [Character] = []
        while cursor >= 0, chars[cursor].isLetter || chars[cursor].isNumber || chars[cursor] == "_" || chars[cursor] == "." {
            head.append(chars[cursor])
            cursor -= 1
        }
        return String(head.reversed())
    }

    /// One literal `.masculine` in shipping code, and why it is not standing in for a profile's term.
    struct MasculineDefault: Sendable {
        /// Repo-relative path of the file.
        let path: String
        /// The line's trimmed code, comments removed.
        let line: String
        /// Why no profile's term exists there.
        let reason: String
    }

    /// Every `.masculine` shipping code may write. The owner's rule allows it only where no profile
    /// can exist yet, or as an unanswered profile's own default; a `.masculine` that quieted the
    /// compiler at a call site that knew the profile is exactly the bug part I2 cannot see, so a new
    /// one argues its case here.
    static let masculineDefaults: [MasculineDefault] = [
        MasculineDefault(
            path: "FernletKit/Sources/FernletDomainModel/AddressedCopy.swift", line: "case .male: .masculine",
            reason: "BiologicalSex.termOfAddress itself: the male answer, which is also an unanswered profile's."),
        MasculineDefault(
            path: "FernletKit/Sources/FernletDomainCore/AddressedCopy.swift", line: "string(resource, addressing: .masculine)",
            reason: "AddressedCopy.plain: copy that never describes the user; part I2 keeps every user-gendered key off it."),
        MasculineDefault(
            path: "FernletKit/Sources/FernletUI/AddressedText.swift", line: "@Entry var fernletTermOfAddress: TermOfAddress = .masculine",
            reason: "The environment's value before the app root (or onboarding) sets it from the profile: the unanswered default."),
        MasculineDefault(
            path: "FernletKit/Sources/FernletUI/FernletAnnouncer.swift", line: "addressing address: TermOfAddress = .masculine",
            reason: "The resource overload's default for its many callers whose copy never describes the user; part I2 makes every user-gendered key pass addressing:."),
        MasculineDefault(
            path: "FernletKit/Sources/FernletDomainModel/WorkoutProgram+Load.swift",
            line: "address: TermOfAddress = .masculine, deloadWeek: Bool = false",
            reason: "A load context built without saying so (test fixtures) plans as an unanswered profile; WorkoutLoadContextBuilder always passes the effective profile's term."),
        MasculineDefault(
            path: "App/Fernlet/FernletStore.swift", line: "let address = self?.effectiveUserProfile.sex.termOfAddress ?? .masculine",
            reason: "The store owns the cue director, so it outlives every schedule; the fallback cannot run, and reads as an unanswered profile."),
        MasculineDefault(
            path: "App/Fernlet/GuidedRunIntentCueArmer.swift",
            line: "address == .feminine ? GuidedWorkoutRunState.AddressToken.feminine : GuidedWorkoutRunState.AddressToken.masculine",
            reason: "Saving the profile's own term into the run file at Start: anything but feminine is the male answer or an unanswered profile."),
        MasculineDefault(
            path: "App/Fernlet/GuidedRunIntentCueArmer.swift",
            line: "token == GuidedWorkoutRunState.AddressToken.feminine ? .feminine : .masculine",
            reason: "Reading the term the run saved at Start back for a cold-launched rest-over alert, before any profile is loaded; a run saved before the token existed reads as an unanswered profile."),
        MasculineDefault(
            path: "App/FernletWatch/WatchShared.swift",
            line: "address = list?.address == WatchList.feminine ? .feminine : .masculine",
            reason: "Reading the profile's own term back from the list the iPhone sent, on a watch, which holds no profile; before the first list it reads as an unanswered profile."),
        MasculineDefault(
            path: "FernletKit/Sources/AIContext/AIPromptLanguage.swift",
            line: "if address == .masculine { return \"When a word describes the person, use its masculine form.\" }",
            reason: "A comparison, not a default: the prompt line spells out the term the caller passed, which every prose call site reads from effectiveUserProfile.sex."),
    ]

    /// No `.masculine` in shipping code but the pinned ones, each with its reason.
    @Test func everyMasculineDefaultIsPinnedWithItsReason() throws {
        var found: [(path: String, line: String)] = []
        var filesScanned = 0
        for root in Self.inflectionScanRoots {
            guard let enumerator = FileManager.default.enumerator(at: RepoRoot.url(root), includingPropertiesForKeys: nil) else {
                Issue.record("Could not enumerate \(root): the masculine audit is unenforced.")
                continue
            }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                let source = try String(contentsOf: url, encoding: .utf8)
                filesScanned += 1
                let path = url.path.replacingOccurrences(of: RepoRoot.url.path + "/", with: "")
                found += Self.masculineLines(in: source).map { (path, $0) }
            }
        }
        #expect(filesScanned >= Self.minimumInflectionFilesScanned)
        let unlisted = found.filter { site in !Self.masculineDefaults.contains { $0.path == site.path && $0.line == site.line } }
        #expect(
            unlisted.isEmpty,
            """
            \(unlisted.count) `.masculine` in shipping code with no stated reason. Copy that describes the \
            user takes the profile's term (fernletTermOfAddress in a view, \
            effectiveUserProfile.sex.termOfAddress in the store); pin a real exception in masculineDefaults:
            \(unlisted.map { "\($0.path): \($0.line)" }.sorted().joined(separator: "\n"))
            """
        )
        let unused = Self.masculineDefaults.filter { entry in !found.contains { $0.path == entry.path && $0.line == entry.line } }
        #expect(unused.isEmpty, "masculineDefaults entries matching nothing (moved or reworded? re-pin): \(unused.map { "\($0.path): \($0.line)" })")
        #expect(Self.masculineLines(in: "// x = .masculine\n    let a = b ?? .masculine // why\n") == ["let a = b ?? .masculine"],
                "the audit reads code lines, comments removed")
    }

    /// The trimmed code lines of `source` that write `.masculine`, comments removed. Pure + testable.
    static func masculineLines(in source: String) -> [String] {
        let chars = Array(source)
        return code(chars, from: 0, to: chars.count)
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.contains(".masculine") }
    }

    /// A `LocalizedStringResource` built in package source names the module's bundle.
    ///
    /// The resource initializer's `bundle:` defaults to `.main`, the APP's bundle, so a key built in
    /// a package without one silently misses the module's catalog and renders its English default
    /// forever (FernletAnnouncer's doc and `FernletAnnouncerTests` measured the same trap on the
    /// announcer). Part A's rule reads `String(localized:)` only; this is its twin for the resources
    /// the addressed paths build (`AddressedCopy.string(LocalizedStringResource(…, bundle: .module,
    /// …), addressing:)`), which arrived with the gendered-address lane.
    @Test func packageBuiltResourcesNameTheModuleBundle() throws {
        let rootURL = RepoRoot.url(Self.packageSourceRoot)
        guard let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else {
            Issue.record("Could not enumerate \(Self.packageSourceRoot): the resource bundle rule is unenforced.")
            return
        }
        var offenders: [String] = []
        var resources = 0
        var filesScanned = 0
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let source = try String(contentsOf: url, encoding: .utf8)
            filesScanned += 1
            let path = url.path.replacingOccurrences(of: RepoRoot.url.path + "/", with: "")
            let calls = Self.resourceCalls(in: source)
            resources += calls.count
            offenders += calls.filter { !$0.call.contains("bundle: .module") }.map { "\(path):\($0.line): \($0.call)" }
        }
        #expect(filesScanned >= Self.minimumPackageFilesScanned)
        #expect(resources >= 10, "found only \(resources) package-built resources: the scan broke or the addressed paths moved")
        #expect(offenders.isEmpty, "Package `LocalizedStringResource(…)` built without `bundle: .module` (it resolves against the app's bundle):\n\(offenders.sorted().joined(separator: "\n"))")
        let fixture = Self.resourceCalls(in: """
            let a = LocalizedStringResource("k", defaultValue: "v", bundle: .module, comment: "c")
            let b = LocalizedStringResource("k")
            func f(_ r: LocalizedStringResource) {}
            // LocalizedStringResource("commented")
            """)
        #expect(fixture.map(\.line) == [1, 2], "a constructor is found, the type in a signature and a comment are not")
        #expect(fixture.map { $0.call.contains("bundle: .module") } == [true, false])
    }

    /// Every `LocalizedStringResource(` constructor call in `source` (not the type named in a
    /// signature), with its comment-free text flattened to one line. Pure + testable.
    static func resourceCalls(in source: String) -> [(line: Int, call: String)] {
        let chars = Array(source)
        let head = "LocalizedStringResource"
        var found: [(line: Int, call: String)] = []
        var index = 0
        var line = 1
        while index < chars.count {
            if let skip = skipNonCode(chars, from: index) {
                line += countNewlines(chars, from: index, to: skip)
                index = max(skip, index + 1)
                continue
            }
            if chars[index] == "\n" { line += 1 }
            let preceded = index > 0 && (chars[index - 1].isLetter || chars[index - 1].isNumber || chars[index - 1] == "_")
            let open = index + head.count
            guard !preceded, matches(chars, at: index, head), open < chars.count, chars[open] == "(" else {
                index += 1
                continue
            }
            let end = endOfCall(chars, openParen: open)
            let call = code(chars, from: index, to: end)
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .joined(separator: " ")
            found.append((line, call))
            line += countNewlines(chars, from: index, to: end)
            index = max(end, index + 1)
        }
        return found
    }

    // MARK: - I3. Mexico's Spanish is complete, and stays Mexico's (2026-11-01)

    /// iOS does not fall back from `es-MX` to `es` key by key: once a bundle has an `es-MX.lproj`, a key missing from
    /// it draws its English default (measured 2026-11-01: 6,313 of 7,259 keys). So every `es` entry has an `es-MX`
    /// one (`Scripts/fill-es-mx-catalogs.py` copies the missing ones), with the same variations and placeholders, and
    /// `es-MX` never writes vosotros or Spain's "quedada" / "pulsado".
    @Test func mexicanSpanishIsCompleteAndNeverSpains() throws {
        let catalogs = try Self.stringCatalogs()
        let spainOnly = try Regex(#"\b(os|vosotr\w+|vuestr\w+|\w+áis|\w+éis|\w+asteis|\w+isteis|quedadas?|pulsad[oa])\b"#)
            .ignoresCase()
        let placeholder = try Regex(#"%(\d+\$)?(lld|ld|d|@|#@\w+@|arg)"#)
        let marks = { (text: String) in text.matches(of: placeholder).map { String(text[$0.range]) }.sorted() }
        var mexicanEntries = 0
        for catalog in catalogs {
            let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: catalog)) as? [String: Any])
            for case let (key, entry as [String: Any]) in json["strings"] as? [String: Any] ?? [:] {
                let localizations = entry["localizations"] as? [String: Any] ?? [:]
                let place = "\(catalog.lastPathComponent) “\(key)”"
                guard let spanish = localizations["es"] else {
                    #expect(localizations["es-MX"] == nil, "\(place) has es-MX but no es")
                    continue
                }
                guard let mexico = localizations["es-MX"] else {
                    Issue.record("\(place) has es but no es-MX, so a phone in Mexico draws English. Run Scripts/fill-es-mx-catalogs.py")
                    continue
                }
                mexicanEntries += 1
                let spain = Self.stringUnits(in: spanish), mexican = Self.stringUnits(in: mexico)
                #expect(Set(mexican.keys) == Set(spain.keys), "\(place): es-MX has other variations than es")
                for (path, value) in mexican {
                    #expect(marks(value) == marks(spain[path] ?? ""), "\(place) \(path): es-MX changed the placeholders")
                    #expect(value.firstMatch(of: spainOnly) == nil, "\(place) \(path): “\(value)” is Spain's Spanish")
                }
            }
        }
        #expect(mexicanEntries > 7000, "only \(mexicanEntries) es-MX entries; Mexico's Spanish lost its strings")
    }

    // MARK: - I5. Latin America reads Mexico's Spanish (2026-11-13)

    /// Without an `es-419` localization, a phone set to Español (Latinoamérica), or to a regional Spanish iOS resolves
    /// to it (Colombia, Argentina…), reads Spain's `es`. The owner's call (2026-11-13): it reads Mexico's copy. iOS has
    /// no key-by-key fallback between Spanish variants (see I3), so `es-419` is a whole copy of `es-MX`, entry for entry,
    /// written only by `Scripts/fill-es-mx-catalogs.py`; and the project lists the region, so the app bundle ships it.
    @Test func latinAmericanSpanishIsMexicosEntryForEntry() throws {
        var latinAmericanEntries = 0
        for catalog in try Self.stringCatalogs() {
            let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: catalog)) as? [String: Any])
            for case let (key, entry as [String: Any]) in json["strings"] as? [String: Any] ?? [:] {
                let localizations = entry["localizations"] as? [String: Any] ?? [:]
                let place = "\(catalog.lastPathComponent) “\(key)”"
                guard let mexico = localizations["es-MX"] as? NSDictionary else {
                    #expect(localizations["es-419"] == nil, "\(place) has es-419 but no es-MX. Run Scripts/fill-es-mx-catalogs.py")
                    continue
                }
                guard let latinAmerica = localizations["es-419"] as? NSDictionary else {
                    Issue.record("\(place) has es-MX but no es-419, so a phone in Colombia draws English. Run Scripts/fill-es-mx-catalogs.py")
                    continue
                }
                latinAmericanEntries += 1
                #expect(latinAmerica.isEqual(mexico), "\(place): es-419 is not es-MX's copy. Edit es-MX, then run Scripts/fill-es-mx-catalogs.py")
            }
        }
        #expect(latinAmericanEntries > 7000, "only \(latinAmericanEntries) es-419 entries; Latin America lost its strings")
        let project = try String(contentsOf: RepoRoot.url("App/Fernlet.xcodeproj/project.pbxproj"), encoding: .utf8)
        #expect(project.contains("\"es-419\","), "knownRegions lost es-419, so Latin America reads Spain's es again")
    }

    /// Every string catalog under `App` and the package sources (the app, its extensions, every module), skipping build
    /// output. Requires the 19 catalogs that exist today, so a moved root fails loudly instead of scanning nothing.
    private static func stringCatalogs() throws -> [URL] {
        var catalogs: [URL] = []
        for root in ["App", packageSourceRoot] {
            let walker = try #require(FileManager.default.enumerator(at: RepoRoot.url(root), includingPropertiesForKeys: nil))
            for case let url as URL in walker where url.pathExtension == "xcstrings" && !url.path.contains("/build/") {
                catalogs.append(url)
            }
        }
        #expect(catalogs.count >= 19, "found \(catalogs.count) string catalogs; the scan lost its root")
        return catalogs
    }

    /// Every `stringUnit` value under one localization, keyed by its path ("" for the plain unit,
    /// "variations/plural/one" and so on).
    private static func stringUnits(in localization: Any) -> [String: String] {
        var found: [String: String] = [:]
        var pending: [(path: String, node: Any)] = [("", localization)]
        // Bounded: a catalog entry's variations nest a few levels deep; 256 nodes is far past any real entry.
        for _ in 0..<256 {
            guard let (path, node) = pending.popLast() else { break }
            guard let dictionary = node as? [String: Any] else { continue }
            for (name, child) in dictionary {
                if name == "stringUnit" {
                    found[path] = (child as? [String: Any])?["value"] as? String ?? ""
                } else {
                    pending.append((path.isEmpty ? name : path + "/" + name, child))
                }
            }
        }
        return found
    }

    // MARK: - I4. A counted noun has its plural forms (2026-11-30)

    /// Finds a number followed by a plural-looking word ("3 recipes", "Quedan 3 fotos") in one catalog value.
    ///
    /// Skipped on purpose: a value inside a plural variation (the catalog already picks it by the count), text
    /// inside `^[…](inflect: true)` (automatic grammar agreement makes it agree), and "N of M nouns", where the noun
    /// agrees with the fixed total. A word that doesn't end in "s" is never read as a plural (unless it is one of the
    /// irregular ones below), so "12 g", "5 min" and "Day 3" pass; so do the few words below that end in "s" without
    /// being a counted noun. An adjective in front of the noun ("3 hygiene logs") hides it; reviews still catch those.
    struct CountedNounMatcher {
        let counted: Regex<AnyRegexOutput>
        let inflection: Regex<AnyRegexOutput>
        static let notNouns: Set<String> = ["has", "was", "appears", "más", "antes", "después", "lbs"]
        static let irregularPlurals: Set<String> = ["people", "children", "women", "men"]

        init() throws {
            counted = try Regex(#"(?<fraction>%(\d+\$)?(lld|ld|d) (of|de) )?%(\d+\$)?(lld|ld|d) (?<word>\w+)"#)
            inflection = try Regex(#"\^\[[^\]]*\]\(inflect: true\)"#)
        }

        /// The plural-looking words that follow a count in `value`, e.g. ["recipes"] for "%lld recipes".
        func nouns(in value: String) -> [String] {
            let plain = value.replacing(inflection, with: "")
            return plain.matches(of: counted).compactMap { match in
                guard match.output["fraction"]?.substring == nil,
                      let word = match.output["word"]?.substring.map(String.init) else { return nil }
                let lower = word.lowercased()
                if Self.irregularPlurals.contains(lower) { return word }
                guard lower.count >= 3, lower.hasSuffix("s"), !Self.notNouns.contains(lower) else { return nil }
                return word
            }
        }
    }

    /// Keys whose count is never 1 where the string is used, or whose wording is someone else's call, each with why.
    /// An entry ending in "*" covers every key that starts with what comes before it.
    static let countedNounExemptions: [String: String] = [
        "You got rep %lld this time. That's progress.": "the rep's number, not a count of reps",
        "Last time: %@, rep %lld barely moved": "the rep's number", "Rep %lld barely moved": "the rep's number",
        "Rep %lld barely moved. Something to aim past next time.": "the rep's number",
        // One thing is drawn another way, so this only ever reads two or more.
        "%lld meals logged": "the toast names a single meal instead",
        "coachCopy.film.sides": "CoachCopyContent says it only for an exercise filmed from more than one side",
        "coachCopy.deleteAll*": "only for three or more copies; one and two have words of their own",
        "%lld pieces · %lld m · %@ rowing · %@ /\u{2060}500\u{00A0}m average": "RowingWords.summary says it only for intervals (two or more pieces)",
        "%@, stamp, %lld trips": "only when trips > 1", "%lld trips": "always more than one trip",
        "Made in %lld parts. Start with %@.": "only when there are two or more parts",
        "Next you'll check %lld recipes, one at a time. The ones another recipe uses come first.":
            "RecipePartsReviewScreen shows it only when plannedCount > 1",
        "recipeStep.tags.spokenCelsius": "RecipeStepHeat.celsiusRange is 60...320",
        "recipeStep.tags.spokenFahrenheit": "RecipeStepHeat.fahrenheitRange is 150...600",
        "Just you, %@, carousel, %lld photos": "a carousel holds more than one photo",
        "Photo from %@, %@, carousel, %lld photos": "a carousel holds more than one photo",
        // A fixed number, a limit, or a count already past a limit above 1.
        "Fernlet keeps the most recent %lld calls.": "AIAuditLog.entryLimit",
        "This workout is full at %lld exercises — remove one to add another.": "the editor's exercise limit",
        "You've saved %lld locations — remove one to add another.": "the saved-locations limit",
        "This recipe and the recipes it uses have %lld steps. A share can carry at most %lld, so it can't go to a nearby Fernlet or in Messages. Share it as text, or turn off notes in Settings › Sharing to send it without steps.":
            "the steps are already past the share limit",
        "of %lld continents": "seven", "of %lld countries": "every country", "of %lld oceans": "five",
        "I'm %lld or older": "the age floor", "ageGate.*": "the age floor, 13 or 18 years",
        "Three days of hard cardio point to %lld bpm, up from an estimate of %lld. Your zones use it from now on.":
            "a maximum heart rate worked out from an age, always far above 1",
        "lock.setup.entry.pinRule": "the PIN length", "coachPlan.issue.tooLong.*": "a length already past its limit",
        "coachPlan.decode.tooMany*": "a count already past its limit",
        "Average cycle length: %lld days": "a cycle is weeks long", "worldCorner.spoken": "rounds to 10 m and more",
        "workoutNote.dayNote.shortened": "a session length the person picked, in tens of minutes",
        "You can list up to %lld items at once. Unlist one to make room.": "ClothingShopLimits.maxListedItems",
        "You can list up to %lld items at once. Unlist one to make room. Your item is saved and ready whenever you are.":
            "ClothingShopLimits.maxListedItems",
        // A position, not a count ("reps for set 2").
        "Set %lld reps": "the stepper for set N's reps",
    ]

    /// "1 recipes" reads wrong in English and "1 personas" in Spanish, and nothing fails: the count goes in and the
    /// noun stays plural. So a value with a counted noun has plural variations in that language — whole-string
    /// one/other, or a `%#@name@` substitution per count — unless the key is a ``countedNounExemptions`` entry. A
    /// `.one` / `.other` pair picked in code gets no pass (2026-12-19). English is read from the key when the catalog
    /// has no `en` entry. Every exemption still has to be needed, so the list can't outlive its strings.
    @Test func everyCountedNounHasItsPluralForms() throws {
        let matcher = try CountedNounMatcher()
        var catalogs: [URL] = []
        for root in ["App", Self.packageSourceRoot] {
            let walker = try #require(FileManager.default.enumerator(at: RepoRoot.url(root), includingPropertiesForKeys: nil))
            for case let url as URL in walker where url.pathExtension == "xcstrings" && !url.path.contains("/build/") {
                catalogs.append(url)
            }
        }
        #expect(catalogs.count >= 19, "found \(catalogs.count) string catalogs; the scan lost its root")
        var exemptionsUsed: Set<String> = [], pluralValues = 0
        for catalog in catalogs {
            let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: catalog)) as? [String: Any])
            let strings = json["strings"] as? [String: Any] ?? [:]
            for case let (key, entry as [String: Any]) in strings where entry["extractionState"] as? String != "stale" {
                let findings = Self.countedNounFindings(key: key, entry: entry, matcher: matcher)
                pluralValues += findings.pluralValues
                guard !findings.nouns.isEmpty else { continue }
                if let exemption = Self.countedNounExemptions.keys.first(where: { $0 == key || ($0.hasSuffix("*") && key.hasPrefix($0.dropLast())) }) {
                    exemptionsUsed.insert(exemption)
                    continue
                }
                Issue.record("""
                    \(catalog.lastPathComponent) “\(key)”: \(findings.nouns.joined(separator: ", ")) follows a count with no \
                    plural form, so 1 reads “1 \(findings.nouns[0].split(separator: ":").last ?? "")”. Give that language \
                    one/other variations (a `%#@name@` substitution when the string has other numbers), or add the key \
                    to countedNounExemptions with the reason its count is never 1.
                    """)
            }
        }
        #expect(pluralValues > 200, "only \(pluralValues) plural values seen; the catalog walk read nothing")
        let unused = Set(Self.countedNounExemptions.keys).subtracting(exemptionsUsed)
        #expect(unused.isEmpty, "countedNounExemptions entries nothing needs any more: \(unused.sorted()). Remove them.")
    }

    /// The counted nouns in one entry ("es:fotos"), per language the app ships, and how many plural values it has.
    static func countedNounFindings(key: String, entry: [String: Any], matcher: CountedNounMatcher)
        -> (nouns: [String], pluralValues: Int) {
        guard entry["shouldTranslate"] as? Bool != false else { return ([], 0) }
        let localizations = entry["localizations"] as? [String: Any] ?? [:]
        var nouns: [String] = [], pluralValues = 0
        for language in ["en", "es", "es-MX", "es-419"] {
            let fallback: Any? = language == "en" ? ["stringUnit": ["value": key]] : nil
            guard let localization = localizations[language] ?? fallback else { continue }
            for (path, value) in stringUnits(in: localization) {
                if path.contains("plural") {
                    pluralValues += 1
                    continue
                }
                nouns += matcher.nouns(in: value).map { "\(language):\($0)" }
            }
        }
        return (nouns, pluralValues)
    }

    /// The matcher on planted values: each `trips` line must be read as a counted noun, each `passes` line must not.
    @Test func countedNounMatcherReadsCountsNotUnitsFractionsOrMarkup() throws {
        let matcher = try CountedNounMatcher()
        let trips = ["%lld recipes", "Quedan %lld fotos", "%1$@ · %2$lld people", "Remove %lld places this iPhone can't open?"]
        let passes = ["%lld min", "%lld g", "Day %lld", "%1$lld of %2$lld photos left today", "^[%lld serving](inflect: true)",
                      "%1$lld de %2$lld fotos", "%#@servings@", "Set %lld weight", "Make part %lld earlier", "y %lld más",
                      "Faltan %lld", "%lld%%"]
        for value in trips { #expect(!matcher.nouns(in: value).isEmpty, "“\(value)” has a counted noun the matcher missed") }
        for value in passes { #expect(matcher.nouns(in: value).isEmpty, "“\(value)” read as a counted noun: \(matcher.nouns(in: value))") }
        let plural: [String: Any] = ["localizations": ["en": ["variations": ["plural": [
            "one": ["stringUnit": ["value": "%lld recipe"]], "other": ["stringUnit": ["value": "%lld recipes"]]]]]]]
        let pluralFindings = Self.countedNounFindings(key: "%lld recipes", entry: plural, matcher: matcher)
        #expect(pluralFindings.nouns.isEmpty && pluralFindings.pluralValues == 2, "a plural entry was read as plain")
        let spanishOnly: [String: Any] = ["localizations": ["es": ["stringUnit": ["value": "%lld recetas"]]]]
        #expect(Self.countedNounFindings(key: "%lld recipes", entry: spanishOnly, matcher: matcher).nouns
            == ["en:recipes", "es:recetas"])
    }

    // MARK: - Discovery

    /// Scans every `.swift` file under ``packageSourceRoot`` for `String(localized:)` call sites.
    ///
    /// Returns the sites (paths made repo-relative for the failure report) and the number of files
    /// actually read, so the caller can enforce the floor rather than trusting an enumerator that may
    /// have silently returned nothing.
    static func scanPackageForLocalizedCalls() throws -> (sites: [LocalizedCallSite], filesScanned: Int) {
        let rootURL = RepoRoot.url(packageSourceRoot)
        guard let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else {
            Issue.record("Could not enumerate \(packageSourceRoot) — moved or renamed? The bundle:.module wall is unenforced.")
            return ([], 0)
        }
        var sites: [LocalizedCallSite] = []
        var filesScanned = 0
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let source = try String(contentsOf: url, encoding: .utf8)
            filesScanned += 1
            let relativePath = url.path.replacingOccurrences(of: RepoRoot.url.path + "/", with: "")
            for site in localizedCalls(in: source) {
                sites.append(LocalizedCallSite(
                    path: relativePath, line: site.line, text: site.text, passesBundle: site.passesBundle
                ))
            }
        }
        return (sites, filesScanned)
    }
}

// MARK: - J. The workout pack's text: the one sanctioned lookup outside a string catalog (2026-12-21)

/// Since build step 2 of the exercises-as-a-pack design, the how-to text (and so every exercise's drawn
/// name) is the workout pack's `Text-v1/<language>.json`, not a `String(localized:)` key. That is display
/// text resolved outside a string catalog, which every other part of this file forbids, so it gets
/// exactly one sanctioned lookup: `WorkoutPack` reads the text in the language this module's own strings
/// resolve in (else English, as the catalog fell back), and `ExerciseHowToCatalog.entries(from:)` is the
/// only code that turns it into drawn text. Everything else draws through `ExerciseHowToCatalog`.
extension LocalizationBoundaryTests {
    /// The file that reads the pack's text files.
    static let packTextReader = "FernletKit/Sources/FernletDomainModel/WorkoutPack.swift"
    /// The file that turns the pack's text into drawn strings.
    static let packTextLookup = "FernletKit/Sources/FernletDomainModel/ExerciseHowTo.swift"
    /// Where the files that read the pack may live. Rows and aliases are tokens and matching inputs, never
    /// display text; only `packTextLookup` may read text out of it.
    static let packReaders: Set<String> = [
        packTextReader, packTextLookup,
        "FernletKit/Sources/FernletDomainModel/WorkoutPack+Check.swift",
        // Chooses between the downloaded and the bundled copy (build step 4); reads no text of its own.
        "FernletKit/Sources/FernletDomainModel/WorkoutPack+Download.swift",
        "FernletKit/Sources/FernletDomainModel/WorkoutModels.swift",
        "FernletKit/Sources/FernletDomainModel/WorkoutAreaLoads.swift",
        // Each lift's tempo marks (which half a rep begins with, what its halves are called): tokens, never text.
        "FernletKit/Sources/FernletDomainModel/LiftTempoStyle.swift",
        "FernletKit/Sources/FernletExerciseArt/ExerciseAnimationCatalog.swift",
        // The baked motions (numbers, read through `motionData`), never text: since build step 3.
        "FernletKit/Sources/FernletExerciseArt/ExerciseAnimationRenderer.swift",
    ]

    /// Every shipping Swift file under the package sources and the app targets, repo-relative, with its text.
    static func shippingSources() throws -> [(path: String, text: String)] {
        var found: [(path: String, text: String)] = []
        for root in [packageSourceRoot, "App"] {
            let url = RepoRoot.url(root)
            let enumerator = try #require(FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil))
            for case let file as URL in enumerator where file.pathExtension == "swift" {
                let relative = root + "/" + file.path.dropFirst(url.path.count + 1)
                found.append((relative, try String(contentsOf: file, encoding: .utf8)))
            }
        }
        return found
    }

    @Test func thePackTextHasOneSanctionedLookup() throws {
        let sources = try Self.shippingSources()
        #expect(sources.count >= Self.minimumPackageFilesScanned)
        let namesTextFiles = sources.filter { $0.text.contains("\"Text-v1\"") }.map(\.path)
        #expect(namesTextFiles == [Self.packTextReader], "only WorkoutPack reads the pack's text files: \(namesTextFiles)")
        let readsPack = Set(sources.filter { $0.text.contains("WorkoutPack.bundled") || $0.text.contains("WorkoutPack.served") || $0.text.contains("WorkoutPack.load(") }.map(\.path))
        #expect(readsPack.isSubset(of: Self.packReaders), "new readers of the pack: \(readsPack.subtracting(Self.packReaders).sorted())")
        let readsText = sources.filter { $0.text.contains("pack.text(") || $0.text.contains("ExerciseHowToCatalog.entries(from:") }
            .map(\.path).filter { $0 != Self.packTextReader }
        #expect(readsText == [Self.packTextLookup], "pack text is drawn only through ExerciseHowToCatalog: \(readsText)")
        // The language is chosen as the module's own strings are.
        let domain = try #require(Bundle.main.url(forResource: "FernletKit_FernletDomainModel", withExtension: "bundle"))
        #expect(WorkoutPack.textLocalizations == Bundle(url: domain)?.preferredLocalizations)
    }

    /// No package code still asks its string catalog for a how-to key: those keys left it for the pack's
    /// catalog (WorkoutPack/ExerciseText.xcstrings), so such a call would draw its English default forever.
    @Test func noPackageCodeLooksUpAHowToKey() throws {
        let howToKey = try Regex(#""exercise\.[A-Za-z0-9]+\.(name|cue[1-5]|mistake|easier)""#)
        let offenders = try Self.shippingSources().filter { $0.text.contains(howToKey) }.map(\.path)
        #expect(offenders.isEmpty, "how-to keys looked up outside the pack: \(offenders)")
    }
}
