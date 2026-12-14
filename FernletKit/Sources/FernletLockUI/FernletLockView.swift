// FernletLockView.swift
// Fernlet
//
// FernletLockSetupView  — five-step first-time passcode configuration.
// FernletLockView       — unlock screen shown when the gate is locked.
// FernletNumericPad     — custom 3×4 numeric keypad used for PIN entry.

import SwiftUI
import LocalAuthentication
import Security
import Combine
import FernletDomainModel
import FernletFoundation
import FernletLock
import FernletUI

/// Copy shared by the lock setup flow and the lock gate's set-up call to action — and, since the
/// module started localizing, where the rest of the lock's long-form copy is resolved.
///
/// One constant rather than two hand-written sentences: the two screens are seen back to back (the
/// gate offers the sheet), and they used to name different things — "the period and intimacy
/// sections" against "journal, period, and intimacy history" — with neither mentioning the worry
/// box, which the same key also seals.
///
/// Why the rest of the copy moved in here rather than staying at the call sites. FernletLockUI is a
/// PACKAGE module, so every line has to name its bundle: a bare `Text("…")` literal is harvested
/// into *this* module's `Localizable.xcstrings` but looked up in `Bundle.main`, which never consults
/// a package bundle — it compiles clean, looks translated to a translator, and renders English
/// forever. `String(localized:bundle:.module)` is the fix and it costs three or four lines per
/// string; the disclosure sheet, the reset dialog and the unrecoverable-key card each carry four to
/// six paragraphs, so inlining pushed those `body` properties past the 60-line ceiling (Power of 10
/// R4). Short labels that title a single view stay inline, where the reader can still see them.
enum FernletLockCopy {
    /// What the app lock actually protects. Every surface behind ``FernletLockScope/privateHub``.
    static var protectsSentence: String {
        String(localized: "lock.protectsSentence",
               defaultValue: "Protects your journal, cycle, intimacy notes and worry box.",
               bundle: .module,
               comment: "Sub-heading on the app-lock setup screen, on the gate's set-up prompt, and on the 'You're set' screen. Names all four kinds of writing the one passcode seals; listing fewer would tell the user the lock covers less than it does.")
    }

    /// Placeholder in the password field — the same field on the setup screen and on the unlock
    /// screen, so it lives out here rather than under ``FernletLockCopy/Setup``.
    static var passwordFieldPlaceholder: String {
        String(localized: "lock.field.password", defaultValue: "Password", bundle: .module,
               comment: "Placeholder inside the secure text field where the app-lock password is typed, both when creating it and when unlocking.")
    }

    // MARK: Shared verbs

    /// The buttons that several lock screens share.
    ///
    /// One key each rather than one per screen: "Cancel" dismisses the setup sheet, the no-recovery
    /// disclosure and the reset dialog, and "Reset app lock" is the destructive button on three
    /// different cards. Per-screen keys would let the same button drift into three wordings inside
    /// one flow, in a language nobody here can proofread.
    enum Action {
        /// Leaves the current step without writing anything.
        static var cancel: String {
            String(localized: "lock.action.cancel", defaultValue: "Cancel", bundle: .module,
                   comment: "Button. Leaves app-lock setup, the no-recovery disclosure, or the reset confirmation without changing anything.")
        }

        /// Acknowledges an alert that reports something already done.
        static var ok: String {
            String(localized: "lock.action.ok", defaultValue: "OK", bundle: .module,
                   comment: "Button acknowledging an app-lock alert. It only dismisses — whatever the alert describes has already happened and cannot be declined.")
        }

        /// Advances one step of the setup wizard. `continue` is a keyword, hence the suffix.
        static var continueButton: String {
            String(localized: "lock.action.continue", defaultValue: "Continue", bundle: .module,
                   comment: "Button advancing to the next step of app-lock setup.")
        }

        /// Submits a typed password on the unlock screen.
        static var unlock: String {
            String(localized: "lock.action.unlock", defaultValue: "Unlock", bundle: .module,
                   comment: "Button submitting the typed password on the app-lock unlock screen.")
        }

        /// DESTRUCTIVE. Shown on the reset confirmation, the lockout card and the lost-key card.
        static var resetAppLock: String {
            String(localized: "lock.action.resetAppLock", defaultValue: "Reset app lock", bundle: .module,
                   comment: "Destructive button. Deletes the passcode AND permanently destroys the sealed journal, cycle and intimacy notes — it never recovers them. Do not translate as 'reset password', 'restore' or anything that suggests the notes come back.")
        }
    }

    // MARK: Numeric pad

    /// The PIN pad's spoken copy. Nothing here is ever drawn — ``FernletNumericPad`` renders a glyph
    /// and these are the words VoiceOver, Braille and Voice Control get instead.
    ///
    /// Shared by all three pad hosts (setup, unlock, and the app's passcode-change screens), which is
    /// why it sits at the top level of the vault rather than under ``FernletLockCopy/Unlock``.
    enum Pad {
        /// Name of the delete key, which draws as an SF Symbol and so has no text of its own.
        /// Voice Control users speak this word to press it.
        static var backspace: String {
            String(localized: "lock.pad.backspace", defaultValue: "Delete", bundle: .module,
                   comment: "Spoken name of the backspace key on the PIN pad; it draws as a left-pointing delete glyph with no text. Use the word your platform's own keypad uses for removing the last typed digit.")
        }
    }

    // MARK: Setup wizard

    /// The five-step passcode-setup wizard's own copy.
    ///
    /// Steps 1–4 are ordinary form copy; the consequences live in ``FernletLockCopy/Disclosure``,
    /// the sheet the last step opens before anything is written.
    enum Setup {
        /// Title of the sheet, and the heading of its first step.
        static var navTitle: String {
            String(localized: "lock.setup.navTitle", defaultValue: "Set up app lock", bundle: .module,
                   comment: "Title of the sheet that creates the app-lock passcode.")
        }

        /// Lock-type card: four digits.
        static var pin4Title: String {
            String(localized: "lock.setup.kind.pin4.title", defaultValue: "4-digit PIN", bundle: .module,
                   comment: "Title of the lock-type card for a four-digit numeric passcode.")
        }

        /// Lock-type card: four digits, the honest trade-off.
        static var pin4Subtitle: String {
            String(localized: "lock.setup.kind.pin4.subtitle", defaultValue: "Fast, lower security", bundle: .module,
                   comment: "Subtitle under the '4-digit PIN' card. Keep the warning half — this option really is the weakest of the three.")
        }

        /// Lock-type card: six digits, the recommended default.
        static var pin6Title: String {
            String(localized: "lock.setup.kind.pin6.title", defaultValue: "6-digit PIN", bundle: .module,
                   comment: "Title of the lock-type card for a six-digit numeric passcode.")
        }

        /// Lock-type card: six digits, why it is the default.
        static var pin6Subtitle: String {
            String(localized: "lock.setup.kind.pin6.subtitle", defaultValue: "Good balance of speed and security", bundle: .module,
                   comment: "Subtitle under the '6-digit PIN' card, which is the recommended option.")
        }

        /// Lock-type card: an alphanumeric password.
        static var passwordTitle: String {
            String(localized: "lock.setup.kind.password.title", defaultValue: "Password", bundle: .module,
                   comment: "Title of the lock-type card for an alphanumeric passcode. Standalone card title, not a text-field label.")
        }

        /// Lock-type card: the length rule and the trade-off.
        static var passwordSubtitle: String {
            String(localized: "lock.setup.kind.password.subtitle", defaultValue: "8+ characters, highest security", bundle: .module,
                   comment: "Subtitle under the 'Password' card. '8+' is an enforced minimum length, not a suggestion.")
        }

        /// The badge on the recommended card. Rendered uppercase by the label style.
        static var recommendedBadge: String {
            String(localized: "lock.setup.kind.recommendedBadge", defaultValue: "RECOMMENDED", bundle: .module,
                   comment: "Small badge on the recommended lock-type card. Uppercase in English; use whatever a badge normally looks like in the target language.")
        }

        /// Placeholder in the confirm-password field.
        static var confirmPasswordFieldPlaceholder: String {
            String(localized: "lock.field.confirmPassword", defaultValue: "Confirm password", bundle: .module,
                   comment: "Placeholder inside the secure text field where the app-lock password is typed a second time.")
        }

        /// The password step's length rule.
        static var passwordRule: String {
            String(localized: "lock.setup.entry.passwordRule",
                   defaultValue: "Choose a password (8–64 characters).",
                   bundle: .module,
                   comment: "Instruction on the password-creation step. Both bounds are enforced by the app.")
        }

        /// The PIN step's instruction. `digits` is 4 or 6, matching the card the user picked.
        static func pinRule(digits: Int) -> String {
            String(localized: "lock.setup.entry.pinRule",
                   defaultValue: "Enter your \(digits)-digit PIN.",
                   bundle: .module,
                   comment: "Instruction on the PIN-creation step. The number is 4 or 6, whichever lock type the user chose.")
        }

        /// The confirm step's instruction.
        static var confirmHint: String {
            String(localized: "lock.setup.confirmHint", defaultValue: "Re-enter to confirm.", bundle: .module,
                   comment: "Instruction on the step that asks for the new passcode a second time.")
        }

        /// Shown when the confirmation does not match the first entry.
        static var passcodeMismatch: String {
            String(localized: "lock.setup.error.passcodeMismatch",
                   defaultValue: "Passcodes don't match. Try again.",
                   bundle: .module,
                   comment: "Inline error when the confirmation passcode differs from the first entry. Nothing was saved; the user simply retypes.")
        }

        /// What opting into biometrics does — and what it deliberately does not cover.
        ///
        /// - Parameter biometry: "Face ID", "Touch ID", "Optic ID" or the generic fallback.
        static func biometricExplainer(_ biometry: String) -> String {
            String(localized: "lock.setup.biometric.explainer",
                   defaultValue: "\(biometry) lets you unlock quickly without entering your passcode. Your passcode is still required to change lock settings.",
                   bundle: .module,
                   comment: "Explains the optional biometric unlock during setup. The placeholder is an Apple product name (Face ID / Touch ID / Optic ID) and is not translated. The second sentence is a real limit, not reassurance — keep it.")
        }

        /// The biometric opt-in toggle.
        ///
        /// - Parameter biometry: "Face ID", "Touch ID", "Optic ID" or the generic fallback.
        static func enableBiometric(_ biometry: String) -> String {
            String(localized: "lock.setup.biometric.enableToggle",
                   defaultValue: "Enable \(biometry)",
                   bundle: .module,
                   comment: "Label of the switch that turns on biometric unlock. The placeholder is an Apple product name (Face ID / Touch ID / Optic ID) and is not translated.")
        }

        /// Heading of the settled state shown after the lock is configured.
        static var doneTitle: String {
            String(localized: "lock.setup.done.title", defaultValue: "You're set", bundle: .module,
                   comment: "Heading shown once the app lock has been created, while the sheet dismisses itself.")
        }

        /// The plain success toast.
        static var toastConfigured: String {
            String(localized: "lock.setup.toast.configured", defaultValue: "App lock is set up.", bundle: .module,
                   comment: "Toast confirming the app lock was created.")
        }

        /// The qualified toast: the lock exists, the biometric opt-in the user asked for did not take.
        ///
        /// - Parameter biometry: "Face ID", "Touch ID", "Optic ID" or the generic fallback.
        static func toastBiometricFailed(_ biometry: String) -> String {
            String(localized: "lock.setup.toast.biometricFailed",
                   defaultValue: "App lock is set up. \(biometry) couldn't be turned on — you can enable it in Settings → App lock.",
                   bundle: .module,
                   comment: "Toast when the lock was created but the biometric opt-in failed. Both halves matter: the lock IS on, the biometric unlock is NOT. 'Settings → App lock' is a path through the app's own settings; translate both names the same way they are translated on those screens.")
        }

        /// A setup that would mint a FRESH key over entries no key on this iPhone can open. The
        /// Private tab's card names them and asks before anything is removed (period-data design
        /// 2026-09-30, §4.4 step 2, §4.9), so the setup sends the user there and writes nothing.
        static var openPrivateFirst: String {
            String(localized: "lock.setup.error.openPrivateFirst",
                   defaultValue: "Some entries on this iPhone can't be opened. Open the Private tab to review them, then set a passcode.",
                   bundle: .module,
                   comment: "Shown on the passcode setup screen when this iPhone holds entries sealed under a key that no longer exists. The Private tab ('Private' is the tab's name) shows them and asks before removing anything. Nothing was set up and nothing was deleted.")
        }

        /// No coordinator reached this sheet (nothing the app wired), so the entries already here are
        /// checked on the Private tab instead, by the gate's own tap.
        static var openPrivateOnce: String {
            String(localized: "lock.setup.error.openPrivateOnce",
                   defaultValue: "Open the Private tab once, then set a passcode. Fernlet checks the entries already on this iPhone there.",
                   bundle: .module,
                   comment: "Shown on the passcode setup screen when the entries already on this iPhone could not be checked from where the setup was opened. 'Private' is the tab's name. Nothing was set up and nothing was deleted.")
        }

        /// The entries check could not be decided this instant (the keychain did not answer).
        static var priorEntriesUndecided: String {
            String(localized: "lock.setup.error.priorEntriesUndecided",
                   defaultValue: "Fernlet can't check the entries on this iPhone right now, so the passcode wasn't set. Try again in a moment.",
                   bundle: .module,
                   comment: "Shown on the passcode setup screen when checking the entries already on this iPhone failed for a reason that can pass. Nothing was set up and nothing was deleted.")
        }
    }

    // MARK: No-recovery disclosure

    /// The disclosure sheet shown immediately before a passcode is written.
    ///
    /// Every line here is a warning, and each one is literally true: there is no support path, no
    /// backdoor, and no reset that recovers anything. A translation that softens "will become
    /// permanently unreadable" into "you may lose access", or that hints at contacting support, is
    /// the difference between a user who accepted this trade and one who lost years of private
    /// writing believing it was recoverable. Translate the finality, not just the words.
    enum Disclosure {
        /// Title of the disclosure sheet.
        static var navTitle: String {
            String(localized: "lock.disclosure.navTitle", defaultValue: "Before you set a passcode", bundle: .module,
                   comment: "Title of the sheet that discloses the consequences of setting an app-lock passcode.")
        }

        /// The headline. The strongest sentence in the app.
        static var title: String {
            String(localized: "lock.disclosure.title", defaultValue: "There is no recovery path", bundle: .module,
                   comment: "Headline of the no-recovery disclosure. Literally true: no support channel, no backup code, no way back. Do not soften it into 'recovery may be difficult'.")
        }

        /// Loss mode one: a forgotten passcode. A `.v2` key because the meaning changed
        /// (period-data design 2026-09-30, §10.5): cycle history is now saved in Fernlet whether or
        /// not it was copied to Apple Health, so the old "entries remain in Apple Health" promise no
        /// longer holds. Unconditional wording on purpose — this module cannot see the Health
        /// switches, and "anything Fernlet copied stays there" is true either way.
        ///
        /// Its backup sentence is true since design unit 5: a forgotten passcode ends in a reset,
        /// after which the Sealed backup restores from Privacy & Data, behind its fresh device-owner
        /// check (review C-U2-R4). Conditional on purpose: it is a promise only while the backup is on,
        /// and only before new entries are added (the journal and intimacy restores write only into
        /// an empty store — review U5-backup-v2-L-U5-R5).
        static var forgottenPasscode: String {
            String(localized: "lock.disclosure.forgottenPasscode.v2",
                   defaultValue: "If you forget your passcode, your journal, cycle history and intimacy entries saved in Fernlet can't be opened again. Anything Fernlet copied to Apple Health stays there. If Sealed backup is on in Privacy & Data, it keeps an encrypted copy you can restore after a reset, before you add new entries.",
                   bundle: .module,
                   comment: "First loss mode in the no-recovery disclosure. 'Can't be opened again' is literal: no support path exists. Only what Fernlet copied to Apple Health (if anything) survives there, and the encrypted Sealed backup in iCloud, which the user has to have turned on. The journal and intimacy backups restore only into an empty store, so the sentence tells the user to restore before adding new entries.")
        }

        /// Loss mode two, on Secure-Enclave hardware: losing the device's key, passcode or not.
        static var enclaveLoss: String {
            String(localized: "lock.disclosure.enclaveLoss",
                   defaultValue: "The same is true if this iPhone is erased, has its Secure Enclave reset, or is restored onto replacement hardware. The key lives inside this device's Secure Enclave and never leaves it.",
                   bundle: .module,
                   comment: "Second loss mode, strictly larger than the first: remembering the passcode does not help on erased or replacement hardware. 'Secure Enclave' is Apple hardware terminology — use whatever Apple's own localization uses.")
        }

        /// The one thing that survives loss mode two, and the one thing that never does.
        static var sealedBackup: String {
            String(localized: "lock.disclosure.sealedBackup",
                   defaultValue: "Turn on Sealed backup for journal, cycle, and intimate logs in Privacy & Data to keep an encrypted copy that survives. Worry Box notes are never backed up and are always lost.",
                   bundle: .module,
                   comment: "The only mitigation offered, plus its exception. 'Sealed backup' and 'Privacy & Data' are names of a setting and a settings screen in this app — translate them the same way they are translated there. The last sentence is an absolute: Worry Box notes have no backup at all.")
        }

        /// The ask. "If you're confident" describes the user, which Spanish agrees with them
        /// (*segura*), so it resolves through `AddressedCopy` for `address`, the setup view's
        /// `fernletTermOfAddress`.
        static func onlyIfConfident(addressing address: TermOfAddress) -> String {
            AddressedCopy.string(
                LocalizedStringResource("lock.disclosure.onlyIfConfident",
                                        defaultValue: "Only set a passcode if you're confident you'll remember it.",
                                        bundle: .module,
                                        comment: "Closing line of the no-recovery disclosure, asking the user to opt out if unsure."),
                addressing: address)
        }

        /// The acknowledgement that actually creates the lock.
        static var confirmButton: String {
            String(localized: "lock.disclosure.confirmButton",
                   defaultValue: "I understand — set up lock",
                   bundle: .module,
                   comment: "Button that acknowledges the no-recovery disclosure and creates the lock. The first half is the user asserting they read the warnings, so keep it in the first person.")
        }
    }
}

// MARK: - Setup view

/// Five-step first-time passcode configuration flow for the Fernlet app lock.
///
/// Walks the user through: lock-kind selection (4-digit PIN, 6-digit PIN, or 8–64 character
/// password), passcode entry, confirmation, an optional biometric-unlock toggle, and a
/// no-recovery disclosure sheet that must be acknowledged before anything is written. Only
/// after the disclosure is accepted does `finalizeSetup()` call
/// `FernletLockService.configure(credential:grantingScope:)` — which derives the Scrypt verifier and wraps
/// the content key in the keychain — and, if requested, `setBiometricEnabled(_:passcode:)`.
///
/// Presented as a sheet from the app's settings and privacy screens, the onboarding lock
/// step, and `FernletLockGateModifier`'s not-configured call-to-action overlay. Reads the
/// environment-injected `FernletLockService` (from the `FernletLock` module) and dismisses
/// itself after a brief success toast. If `configure` throws, the flow returns to the entry
/// step with both passcode fields cleared and the error shown inline. Runs on the main actor
/// (the module's default isolation).
///
/// - Important: The disclosure is not ceremonial, and it covers TWO loss modes, not one. A
///   forgotten passcode makes the sealed journal, cycle, and intimacy notes permanently
///   unreadable — and on Secure-Enclave hardware so does losing the device's enclave key (an
///   erase, an enclave reset, or a restore onto replacement hardware), because the content key is
///   hard-bound to it and a remembered passcode is not enough elsewhere. There is no recovery
///   path except the sealed backup.
public struct FernletLockSetupView: View {
    /// The surface whose unlock the freshly-created passcode grants. The user is authenticated at
    /// the moment they confirm it, so that one screen opens — but only that one, so setting a lock
    /// up from Settings doesn't also hand over the Private Hub.
    let grantingScope: FernletLockScope
    @Environment(FernletLockService.self) private var lockService
    /// The app's open coordinator — asked before a setup mints a fresh key over sealed entries.
    @Environment(\.fernletPrivateHubOpener) private var privateHubOpener
    @Environment(\.dismiss) private var dismiss
    /// The user's term of address (the app root sets it from the body profile), for the
    /// disclosure's closing line, which describes the user.
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    /// The World's framed look (`b3-lock-kind`, `b3-lock-pin`, `b3-lock-biometric`): the sheet on
    /// paper with its title inside, framed radio cards, square dots and a framed pad.
    @Environment(\.fernletFramedLook) private var look

    @State private var step: SetupStep = .kindPicker
    @State private var selectedKind: FernletLockCredentialKind = .pin6
    @State private var passcode = ""
    @State private var confirmation = ""
    @State private var biometricEnabled = false
    @State private var showDisclosure = false
    @State private var errorMessage: String?
    @State private var showSuccess = false
    /// True when `configure` succeeded but the requested biometric enable did not — the toast then
    /// says so instead of reporting a success the user did not get.
    @State private var biometricSetupFailed = false
    /// One `configure()` in flight at a time (R3). Two taps on "I understand — set up lock" during
    /// the sheet's dismiss animation would otherwise run two concurrent configures that interleave
    /// at the scrypt awaits, and the second mint would replace the content key the first installed
    /// and sealed under.
    @State private var isFinalizing = false

    public init(grantingScope: FernletLockScope) {
        self.grantingScope = grantingScope
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                (look?.paper ?? Color.parchment).ignoresSafeArea()
                // Once the lock IS configured the wizard stops pretending it isn't: the live step
                // (with its tappable Cancel and Continue, which re-opened the disclosure) is
                // replaced by a settled "You're set" state while the toast dwells.
                Group {
                    if showSuccess {
                        completedStep
                    } else {
                        stepContent
                    }
                }
                .padding(24)
                // The entry and confirm steps host the shared pad, and passcode CREATION is
                // mandatory and un-skippable — there is no route past it if the bottom row of keys
                // is off-screen at an accessibility text size.
                .fernletLockPadPage()
            }
            // Cancel top left and the title inside the sheet (`b1-frame-sheet`); Cancel goes once the
            // lock is configured.
            .fernletSheetToolbar(title: Text(verbatim: FernletLockCopy.Setup.navTitle),
                                 onCancel: showSuccess ? nil : { dismiss() })
        }
        .tint(Color.moss)
        .fernletSheet()
        .overlay {
            if showSuccess {
                successToast
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: showSuccess)
        .sheet(isPresented: $showDisclosure) {
            disclosureSheet
        }
    }

    // MARK: Step routing

    @ViewBuilder private var stepContent: some View {
        switch step {
        case .kindPicker:  kindPickerStep
        case .entry:       entryStep
        case .confirm:     confirmStep
        case .biometric:   biometricStep
        }
    }

    // MARK: Step 1 — kind picker

    private var kindPickerStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Package module: a bare `LocalizedStringKey` literal here would be harvested into
            // FernletLockUI's bundle but looked up in `Bundle.main`, which never consults it — so
            // it would read as English forever with a clean build. Resolve against `.module` and
            // hand the finished string to `verbatim:`.
            SectionLabel(verbatim: String(localized: "lock.chooseType", defaultValue: "Choose a lock type",
                                          bundle: .module,
                                          comment: "Header above the PIN/password lock-type picker"))
            // One sentence, shared verbatim with the gate's set-up call to action: naming a
            // narrower set here than the gate did (and omitting the worry box from both) told the
            // user the lock covers less than it actually does.
            Text(FernletLockCopy.protectsSentence)
                .font(look == nil ? .fernlet(.bubble) : FernletFramedFont.body)
                .foregroundStyle(look?.dim ?? Color.slate)
                .fernletWrappingText()

            VStack(spacing: 12) {
                kindCard(.pin4, title: FernletLockCopy.Setup.pin4Title,
                         subtitle: FernletLockCopy.Setup.pin4Subtitle)
                // The badge already says RECOMMENDED — the subtitle says something useful instead.
                kindCard(.pin6, title: FernletLockCopy.Setup.pin6Title,
                         subtitle: FernletLockCopy.Setup.pin6Subtitle, recommended: true)
                kindCard(.alphanumeric, title: FernletLockCopy.Setup.passwordTitle,
                         subtitle: FernletLockCopy.Setup.passwordSubtitle)
            }

            Spacer()

            actionButton(FernletLockCopy.Action.continueButton) {
                passcode = ""
                confirmation = ""
                step = .entry
            }
        }
    }

    private func kindCard(_ kind: FernletLockCredentialKind, title: String, subtitle: String, recommended: Bool = false) -> some View {
        Button {
            selectedKind = kind
        } label: {
            if let look {
                framedKindCard(kind, title: title, subtitle: subtitle, recommended: recommended, look: look)
            } else {
                standardKindCard(kind, title: title, subtitle: subtitle, recommended: recommended)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(kind == selectedKind ? [.isSelected] : [])
    }

    /// The framed radio card (`b3-lock-kind`): the kind in Fraunces with a gold Recommended tag, its
    /// line under it, the framed tick box, a moss ring when chosen.
    private func framedKindCard(_ kind: FernletLockCredentialKind, title: String, subtitle: String,
                                recommended: Bool, look: FernletFramedLook) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title)
                    .font(FernletFramedFont.cardTitle)
                    .foregroundStyle(look.text)
                if recommended {
                    FernletTag(text: Text(FernletLockCopy.Setup.recommendedBadge), fill: Color.goldenrod)
                }
            }
            Text(subtitle)
                .font(FernletFramedFont.body)
                .foregroundStyle(look.dim)
                .fernletWrappingText()
        }
        .modifier(LockRadioCardChrome(isSelected: kind == selectedKind, look: look))
    }

    /// Today's card: a radio circle, the name and its line on cream.
    private func standardKindCard(_ kind: FernletLockCredentialKind, title: String, subtitle: String,
                                  recommended: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: kind == selectedKind ? "checkmark.circle.fill" : "circle")
                .font(.title3.weight(.semibold))
                .foregroundStyle(kind == selectedKind ? Color.moss : Color.slate)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.fernlet(.headerMedium))
                        .foregroundStyle(Color.bark)
                    if recommended {
                        Text(FernletLockCopy.Setup.recommendedBadge)
                            .font(.fernlet(.labelSmall))
                            .foregroundStyle(Color.moss)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.moss.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                Text(subtitle)
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.slate)
            }
            Spacer()
        }
        .padding(16)
        .background(
            kind == selectedKind ? Color.moss.opacity(0.06) : Color.cream,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    kind == selectedKind ? Color.moss.opacity(0.4) : Color.bark.opacity(0.08),
                    lineWidth: 1
                )
        )
    }

    // MARK: Step 2 — passcode entry

    private var entryStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeading(selectedKind == .alphanumeric
                ? String(localized: "lock.createPassword", defaultValue: "Create password",
                         bundle: .module, comment: "Header when creating an alphanumeric app lock")
                : String(localized: "lock.createPIN", defaultValue: "Create PIN",
                         bundle: .module, comment: "Header when creating a numeric app lock"),
                        detail: selectedKind == .alphanumeric
                ? FernletLockCopy.Setup.passwordRule
                : FernletLockCopy.Setup.pinRule(digits: selectedKind == .pin4 ? 4 : 6))

            if let msg = errorMessage {
                errorBanner(msg)
            }

            if selectedKind == .alphanumeric {
                SecureField(FernletLockCopy.passwordFieldPlaceholder, text: $passcode,
                            prompt: .fieldPrompt(verbatim: FernletLockCopy.passwordFieldPlaceholder))
                    .textContentType(.newPassword)
                    .sheetTextInput()
            } else {
                pinDotsRow(current: passcode, total: selectedKind == .pin4 ? 4 : 6)
                    .frame(maxWidth: .infinity)
                FernletNumericPad(value: $passcode, maxLength: selectedKind == .pin4 ? 4 : 6) {
                    errorMessage = nil
                    step = .confirm
                }
                .frame(maxWidth: .infinity)
            }

            Spacer()

            if selectedKind == .alphanumeric {
                actionButton(FernletLockCopy.Action.continueButton, disabled: passcode.count < 8) {
                    errorMessage = nil
                    step = .confirm
                }
            }
        }
    }

    // MARK: Step 3 — confirm passcode

    private var confirmStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeading(selectedKind == .alphanumeric
                ? String(localized: "lock.confirmPassword", defaultValue: "Confirm password",
                         bundle: .module, comment: "Header when re-entering an alphanumeric app lock")
                : String(localized: "lock.confirmPIN", defaultValue: "Confirm PIN",
                         bundle: .module, comment: "Header when re-entering a numeric app lock"),
                        detail: FernletLockCopy.Setup.confirmHint)

            if let msg = errorMessage {
                errorBanner(msg)
            }

            if selectedKind == .alphanumeric {
                SecureField(FernletLockCopy.Setup.confirmPasswordFieldPlaceholder, text: $confirmation,
                            prompt: .fieldPrompt(verbatim: FernletLockCopy.Setup.confirmPasswordFieldPlaceholder))
                    .textContentType(.newPassword)
                    .sheetTextInput()
            } else {
                pinDotsRow(current: confirmation, total: selectedKind == .pin4 ? 4 : 6)
                    .frame(maxWidth: .infinity)
                FernletNumericPad(value: $confirmation, maxLength: selectedKind == .pin4 ? 4 : 6) {
                    validateAndAdvanceFromConfirm()
                }
                .frame(maxWidth: .infinity)
            }

            Spacer()

            if selectedKind == .alphanumeric {
                actionButton(FernletLockCopy.Action.continueButton, disabled: confirmation.isEmpty) {
                    validateAndAdvanceFromConfirm()
                }
            }
        }
    }

    /// Advances to the biometric step when the confirmation matches the original entry;
    /// otherwise shows the mismatch error and clears the confirmation field for retry.
    private func validateAndAdvanceFromConfirm() {
        if passcode == confirmation {
            errorMessage = nil
            step = .biometric
        } else {
            fail(FernletLockCopy.Setup.passcodeMismatch)
            confirmation = ""
        }
    }

    /// Shows `message` as this flow's error and plays the error haptic beside it (A12). The lock
    /// setup, change-passcode and duress-code flows each carry this same helper and the same one
    /// `done` on success, one-to-one: a duress code is set up exactly as a passcode is changed, so the
    /// two must feel identical as well as look identical. Imperative rather than keyed on
    /// `errorMessage`, so a second identical mismatch is felt too.
    private func fail(_ message: String) {
        errorMessage = message
        FernletFeedback.system.play(.failed)
    }

    // MARK: Step 4 — biometric toggle

    private var biometricStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionLabel(verbatim: String(localized: "lock.biometricHeader",
                                          defaultValue: "Biometric unlock (optional)",
                                          bundle: .module,
                                          comment: "Header above the Face ID / Touch ID opt-in"))

            let biometryName = biometricName(lockService.biometricType)
            Text(FernletLockCopy.Setup.biometricExplainer(biometryName))
                .font(look == nil ? .fernlet(.bubble) : FernletFramedFont.body)
                .foregroundStyle(look?.dim ?? Color.slate)
                .fernletWrappingText()

            if lockService.biometricType != .none {
                // One framed row with the framed switch (`b3-lock-biometric`).
                FernletFramedSection(header: nil) {
                    Toggle(isOn: $biometricEnabled) {
                        FernletRowLabel(title: Text(FernletLockCopy.Setup.enableBiometric(biometryName)))
                    }
                }
            } else {
                FernletCard {
                    EmptyState(verbatim: String(localized: "lock.noBiometrics",
                                                defaultValue: "No biometric authentication available on this device.",
                                                bundle: .module,
                                                comment: "Shown when the device has no Face ID or Touch ID"))
                }
            }

            Spacer()

            actionButton(FernletLockCopy.Action.continueButton) {
                showDisclosure = true
            }
        }
    }

    // MARK: Success state

    /// The settled state shown between a successful `configure` and the sheet dismissing itself —
    /// no live controls, so a second tap on a still-armed Continue can't re-open the disclosure for
    /// a lock that is already set up.
    private var completedStep: some View {
        VStack(spacing: 16) {
            Spacer()
            if let look {
                FernletIconTile(size: 56, fill: look.accent) { FernletIcon(.check, scale: 4, tint: look.onAccent) }
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Color.moss)
            }
            Text(FernletLockCopy.Setup.doneTitle)
                .font(look == nil ? .fernlet(.header) : FernletFramedFont.cardTitle)
                .foregroundStyle(look?.text ?? Color.bark)
            Text(FernletLockCopy.protectsSentence)
                .font(.fernlet(.bubble))
                .foregroundStyle(Color.slate)
                .multilineTextAlignment(.center)
                .fernletWrappingText()
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Disclosure sheet

    private var disclosureSheet: some View {
        NavigationStack {
            ZStack {
                (look?.paper ?? Color.parchment).ignoresSafeArea()
                disclosureContent
                    .padding(24)
            }
            // `b3-lock-disclosure` (redrawn for the button rule): Cancel top left and the title inside
            // the sheet; without the look, today's inline title and Cancel under the button.
            .fernletSheetToolbar(title: Text(verbatim: FernletLockCopy.Disclosure.navTitle),
                                 onCancel: look == nil ? nil : { showDisclosure = false })
        }
        .tint(Color.moss)
        .fernletSheet()
    }

    /// The disclosure's words: the flag, the title, both loss modes, the Sealed backup line, the
    /// closing line, then the confirm button.
    private var disclosureContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            disclosureHeader

            Text(FernletLockCopy.Disclosure.forgottenPasscode)
                .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                .foregroundStyle(look?.dim ?? Color.bark)
                .fernletWrappingText()

            // The second loss mode is strictly larger than the first, and it is new with hard
            // Secure-Enclave binding: the key lives inside THIS device's enclave, so a remembered
            // passcode does not help on erased or replacement hardware. Shown only where an enclave
            // exists — SE-less hardware stays legacy forever and its scrypt-wrapped key really does
            // restore, so the old copy is still true there.
            if FernletLockService.isSecureEnclaveBindingAvailable {
                Text(FernletLockCopy.Disclosure.enclaveLoss)
                    .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                    .foregroundStyle(look?.dim ?? Color.bark)
                    .fernletWrappingText()

                Text(FernletLockCopy.Disclosure.sealedBackup)
                    .font(look == nil ? .fernlet(.bubble) : FernletFramedFont.body)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
            }

            Text(FernletLockCopy.Disclosure.onlyIfConfident(addressing: termOfAddress))
                .font(look == nil ? .fernlet(.bubble) : FernletFramedFont.rowTitleBold)
                .foregroundStyle(look?.text ?? Color.slate)
                .multilineTextAlignment(look == nil ? .leading : .center)
                .frame(maxWidth: .infinity, alignment: look == nil ? .leading : .center)
                .fernletWrappingText()

            Spacer()

            actionButton(FernletLockCopy.Disclosure.confirmButton, disabled: isFinalizing) {
                showDisclosure = false
                finalizeSetup()
            }

            if look == nil {
                Button(FernletLockCopy.Action.cancel) { showDisclosure = false }
                    .frame(maxWidth: .infinity)
                    .font(.fernlet(.label))
                    .foregroundStyle(Color.slate)
                    .padding(.bottom, 8)
            }
        }
    }

    /// The warning's mark and title: the pixel flag on a framed warning tile above the centred
    /// Fraunces title under the look; today's triangle and header without it.
    @ViewBuilder
    private var disclosureHeader: some View {
        if let look {
            VStack(spacing: 12) {
                FernletIconTile(size: 70, fill: look.warn) {
                    LockPixelGlyphView(glyph: .flag, scale: 4, ink: look.text)
                }
                .accessibilityHidden(true)
                Text(FernletLockCopy.Disclosure.title)
                    .font(FernletFramedFont.cardTitle)
                    .foregroundStyle(look.text)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity)
        } else {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(Color.goldenrod)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

            Text(FernletLockCopy.Disclosure.title)
                .font(.fernlet(.header))
                .foregroundStyle(Color.bark)
        }
    }

    /// How long the success toast dwells before the sheet dismisses itself, read as it appears.
    ///
    /// 1.5 s is the sighted budget. Under VoiceOver or Switch Control the cursor cannot reach the
    /// toast in that time, and the sheet closed before it could be read. The toast carries nothing
    /// to act on, so the notice window applies. Holding the sheet that long is harmless:
    /// ``completedStep`` has no live controls, and Cancel is gone.
    ///
    /// - Parameter window: Test seam; `nil` (production) resolves to ``FernletDismissalWindow/system``
    ///   in the body, read at the moment of use, because VoiceOver can be turned on mid-setup.
    static func successToastDwell(using window: FernletDismissalWindow? = nil) -> Duration {
        (window ?? .system).window(standard: .seconds(1.5), assistive: FernletDismissalWindow.assistiveNoticeWindow)
    }

    /// Speaks the success toast as it appears.
    ///
    /// The toast arrives with no focus change, so a VoiceOver user heard nothing, and then the
    /// sheet closed under them. This speaks the toast's own sentence, already resolved against
    /// this module's catalog (a package caller's only correct form; see ``FernletAnnouncer``). It
    /// is spoken as a success in both variants: the lock IS configured, and the Face ID variant is
    /// a success with a caveat the user still has to hear. It speaks the event, never the passcode
    /// or its kind.
    ///
    /// - Parameters:
    ///   - biometricFailed: Whether the biometric opt-in the user asked for did not take.
    ///   - biometry: "Face ID", "Touch ID", "Optic ID" or the generic fallback.
    ///   - announcer: Test seam; `nil` (production) resolves to ``FernletAnnouncer/system``.
    static func announceSuccess(biometricFailed: Bool, biometry: String, using announcer: FernletAnnouncer? = nil) {
        let message = successToastMessage(biometricFailed: biometricFailed, biometry: biometry)
        (announcer ?? .system).announce(.success, resolved: message)
    }

    /// Commits the configuration after the disclosure is acknowledged: builds the
    /// `FernletLockCredential` for the chosen kind, calls the lock service's
    /// `configure(credential:)`, optionally enables biometrics, then shows and announces the
    /// success toast and dismisses. On a `configure` error the flow rewinds to the entry step
    /// with both fields cleared.
    ///
    /// At most ONE configure runs at a time (``isFinalizing``): concurrent configures would each
    /// mint a content key, and the loser's key is the one anything sealed in between was encrypted
    /// under.
    private func finalizeSetup() {
        guard !isFinalizing else { return }
        isFinalizing = true
        Task { @MainActor in
            defer { isFinalizing = false }
            do {
                let credential: FernletLockCredential
                switch selectedKind {
                case .pin4: credential = .pin4(passcode)
                case .pin6: credential = .pin6(passcode)
                case .alphanumeric: credential = .alphanumeric(passcode)
                }
                try await configureCheckingPriorEntries(credential)

                if biometricEnabled {
                    do {
                        try await lockService.setBiometricEnabled(true, passcode: passcode)
                    } catch {
                        // The lock itself IS configured, so the flow still completes — but the user
                        // asked for Face ID/Touch ID and did not get it, and a toast that says
                        // otherwise is a lie the user would only discover at the next unlock.
                        biometricSetupFailed = true
                        FernletAuditLog.log("lock.setup.biometricEnableFailed")
                    }
                }

                withAnimation { showSuccess = true }
                // A12: the passcode is set. The same `done` the change-passcode and duress flows play.
                FernletFeedback.system.play(.done)
                Self.announceSuccess(biometricFailed: biometricSetupFailed,
                                     biometry: biometricName(lockService.biometricType))
                do {
                    try await Task.sleep(for: Self.successToastDwell())
                } catch {
                    // Cancelled: skip the toast dwell and dismiss immediately.
                }
                dismiss()
            } catch let refusal as PriorEntriesRefusal {
                fail(refusal.message)
                step = .entry
                passcode = ""
                confirmation = ""
            } catch {
                fail(error.localizedDescription)
                step = .entry
                passcode = ""
                confirmation = ""
            }
        }
    }

    /// Why a setup stopped before writing anything because of the entries already on this iPhone.
    private enum PriorEntriesRefusal: Error {
        /// Some entries can never be opened here; the Private tab's card is where they are handled.
        case unopenableEntries
        /// The check could not be decided this instant.
        case undecided
        /// No coordinator reached this sheet, so the check cannot run here; the Private tab runs it.
        case uncheckedHere

        /// The sentence the setup shows. Main-actor like the copy it reads (an `Error` is otherwise
        /// nonisolated).
        @MainActor var message: String {
            switch self {
            case .unopenableEntries: FernletLockCopy.Setup.openPrivateFirst
            case .undecided: FernletLockCopy.Setup.priorEntriesUndecided
            case .uncheckedHere: FernletLockCopy.Setup.openPrivateOnce
            }
        }
    }

    /// Configures the credential WITHOUT acknowledging prior data first: the service adopts the
    /// no-passcode key when there is one (after a fresh device-owner check over existing entries).
    /// When it would mint a FRESH key over sealed entries instead (`priorSealedDataPending`), the
    /// app's open coordinator checks them — the same check the Private tab's gate runs — and only a
    /// "nothing here is unopenable" answer lets the setup mint, with the acknowledgement (period-data
    /// design 2026-09-30, §4.4 step 2, §4.9). Anything else writes nothing and says why.
    private func configureCheckingPriorEntries(_ credential: FernletLockCredential) async throws {
        do {
            try await lockService.configure(credential: credential, grantingScope: grantingScope, acknowledgedPriorData: false)
        } catch FernletLockError.priorSealedDataPending {
            switch await privateHubOpener?.reviewPriorEntriesBeforeFreshKey() {
            case .nothingUnopenable:
                try await lockService.configure(credential: credential, grantingScope: grantingScope, acknowledgedPriorData: true)
            case .unopenableEntries:
                throw PriorEntriesRefusal.unopenableEntries
            case .tryAgain:
                throw PriorEntriesRefusal.undecided
            case nil:
                throw PriorEntriesRefusal.uncheckedHere
            }
        }
    }

    // MARK: Helpers

    /// A step's title and its line: centred, the title in Fraunces under the framed look
    /// (`b3-lock-pin`); today's section label and bubble line without it.
    @ViewBuilder
    private func stepHeading(_ title: String, detail: String) -> some View {
        if let look {
            VStack(spacing: 6) {
                Text(verbatim: title)
                    .font(FernletFramedFont.cardTitle)
                    .foregroundStyle(look.text)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: detail)
                    .font(FernletFramedFont.body)
                    .foregroundStyle(look.dim)
                    .multilineTextAlignment(.center)
                    .fernletWrappingText()
            }
            .frame(maxWidth: .infinity)
        } else {
            SectionLabel(verbatim: title)
            Text(verbatim: detail)
                .font(.fernlet(.bubble))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
        }
    }

    @ViewBuilder
    private func actionButton(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        if look != nil {
            // The framed primary, full width (`b3-lock-kind`); faded while disabled.
            Button(action: action) {
                Text(verbatim: title).frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.primary))
            .disabled(disabled)
        } else {
            standardActionButton(title, disabled: disabled, action: action)
        }
    }

    private func standardActionButton(_ title: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.fernlet(.label))
            // Contrast-safe pair: white on plain `moss` measures 4.29:1 in light mode and 2.53:1 in
            // dark. Disabled fades the FILL only, so the label stays readable.
            .foregroundStyle(disabled ? Color.bark : Color.onMoss)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                Color.mossFill.opacity(disabled ? 0.55 : 1),
                in: RoundedRectangle(cornerRadius: 16)
            )
            .disabled(disabled)
    }

    @ViewBuilder
    private func errorBanner(_ msg: String) -> some View {
        if look != nil {
            FernletNotice(text: Text(verbatim: msg), tone: .warn) { EmptyView() }
        } else {
            standardErrorBanner(msg)
        }
    }

    private func standardErrorBanner(_ msg: String) -> some View {
        Text(msg)
            .font(.fernlet(.body))
            .foregroundStyle(Color.terracotta)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.terracotta.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    /// The toast copy. The lock is always configured by the time it appears; an opt-in biometric
    /// enable that FAILED is named here rather than hidden behind an unqualified success.
    private var successToastMessage: String {
        Self.successToastMessage(biometricFailed: biometricSetupFailed,
                                 biometry: biometricName(lockService.biometricType))
    }

    /// The toast's sentence for either outcome. It is one function so the toast and its
    /// announcement (``announceSuccess(biometricFailed:biometry:using:)``) cannot drift apart.
    ///
    /// - Parameters:
    ///   - biometricFailed: Whether the biometric opt-in the user asked for did not take.
    ///   - biometry: "Face ID", "Touch ID", "Optic ID" or the generic fallback.
    static func successToastMessage(biometricFailed: Bool, biometry: String) -> String {
        guard biometricFailed else { return FernletLockCopy.Setup.toastConfigured }
        return FernletLockCopy.Setup.toastBiometricFailed(biometry)
    }

    private var successToast: some View {
        VStack {
            Spacer()
            HStack(spacing: 12) {
                Image(systemName: biometricSetupFailed ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(biometricSetupFailed ? Color.goldenrod : Color.moss)
                Text(successToastMessage)
                    .font(.fernlet(.body))
                    .foregroundStyle(Color.bark)
                    .fernletWrappingText()
                Spacer()
            }
            .padding(16)
            .background(Color.cream, in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 20)
            .padding(.bottom, 48)
        }
    }

    /// The four in-flow screens of the setup wizard, in order.
    ///
    /// Drives ``FernletLockSetupView``'s step routing; the fifth stage (the no-recovery
    /// disclosure) is a sheet layered over the biometric step rather than a case here.
    private enum SetupStep {
        case kindPicker, entry, confirm, biometric
    }
}

// MARK: - Unlock copy

extension FernletLockCopy {
    /// The unlock screen's copy — the prompt, the lockout ladder, and the two terminal cards.
    ///
    /// Three things a translator must not soften here. The attempts line is a countdown to a real
    /// lockout, not a hint. The lockout cards describe a ladder that ends in a reset that destroys
    /// the sealed notes. And the lost-key card is reached only when the passcode was CORRECT — the
    /// user did nothing wrong, the device's key is gone, and the notes are already unreadable; copy
    /// that reads like a retry prompt would send them round the loop forever.
    ///
    /// Kept in the vault rather than inline because these lines are long, several are shared by two
    /// cards, and the `body` properties that render them are already near the 60-line ceiling.
    enum Unlock {
        /// The lock screen's own title. "Fernlet" is the product name and stays as it is.
        static var title: String {
            String(localized: "lock.unlock.title", defaultValue: "Fernlet Lock", bundle: .module,
                   comment: "Title on the app-lock unlock screen. 'Fernlet' is the app's name and is not translated.")
        }

        /// The prompt under the title.
        ///
        /// - Parameter credential: One of the ``credentialPIN4``/``credentialPIN6``/
        ///   ``credentialPassword``/``credentialPasscode`` labels, already localized.
        static func prompt(credential: String) -> String {
            String(localized: "lock.unlock.prompt",
                   defaultValue: "Enter your \(credential) to continue.",
                   bundle: .module,
                   comment: "Prompt on the unlock screen. The placeholder is the lock-type name in mid-sentence form ('4-digit PIN', '6-digit PIN', 'password', 'passcode') — the four lock.credential.* strings, which should be cased and inflected to fit this sentence.")
        }

        /// How many tries are left before the cooldown ladder starts.
        ///
        /// Two whole sentences chosen by a count check, because the English this replaced built the
        /// plural by splicing an "s" onto "attempt" — a construction that cannot survive translation
        /// into any language with more than two plural forms, or with a plural that changes the
        /// noun's stem. The eventual fix is one key with a proper plural variation in the string
        /// catalog (`.stringsdict`-style), authored through Xcode rather than by hand; until then
        /// two keys are at least translatable, and a translator can leave the "other" form covering
        /// every non-singular case.
        static func attemptsRemaining(_ remaining: Int) -> String {
            guard remaining != 1 else {
                return String(localized: "lock.unlock.attemptsRemaining.one",
                              defaultValue: "1 attempt remaining before lockout",
                              bundle: .module,
                              comment: "Warning above the passcode pad when exactly one try is left before the app lock stops accepting entries for a while. Singular form; see lock.unlock.attemptsRemaining.other for the rest.")
            }
            return String(localized: "lock.unlock.attemptsRemaining.other",
                          defaultValue: "\(remaining) attempts remaining before lockout",
                          bundle: .module,
                          comment: "Warning above the passcode pad counting the tries left before the app lock stops accepting entries for a while. Used for every count except 1 (see lock.unlock.attemptsRemaining.one).")
        }

        /// Mid-sentence name of a four-digit lock, for ``prompt(credential:)``.
        static var credentialPIN4: String {
            String(localized: "lock.credential.pin4", defaultValue: "4-digit PIN", bundle: .module,
                   comment: "Name of the four-digit lock type, used inside 'Enter your %@ to continue.' — inflect it for that sentence.")
        }

        /// Mid-sentence name of a six-digit lock, for ``prompt(credential:)``.
        static var credentialPIN6: String {
            String(localized: "lock.credential.pin6", defaultValue: "6-digit PIN", bundle: .module,
                   comment: "Name of the six-digit lock type, used inside 'Enter your %@ to continue.' — inflect it for that sentence.")
        }

        /// Mid-sentence name of an alphanumeric lock, for ``prompt(credential:)``.
        static var credentialPassword: String {
            String(localized: "lock.credential.password", defaultValue: "password", bundle: .module,
                   comment: "Name of the alphanumeric lock type, used inside 'Enter your %@ to continue.' — lower-case mid-sentence in English.")
        }

        /// Mid-sentence fallback when the configured lock kind is not yet known.
        static var credentialPasscode: String {
            String(localized: "lock.credential.passcode", defaultValue: "passcode", bundle: .module,
                   comment: "Generic fallback name for the lock, used inside 'Enter your %@ to continue.' when the configured kind is not known yet.")
        }

        /// Heading of both lockout cards — the timed cooldown and the terminal reset-required state.
        static var lockoutTitle: String {
            String(localized: "lock.lockout.title", defaultValue: "Too many failed attempts", bundle: .module,
                   comment: "Heading on both app-lock lockout cards: the timed cooldown and the final state where only a reset can continue.")
        }

        /// Countdown over an hour.
        static func cooldownHoursMinutes(hours: Int, minutes: Int) -> String {
            String(localized: "lock.cooldown.retry.hoursMinutes",
                   defaultValue: "Try again in \(hours)h \(minutes)m",
                   bundle: .module,
                   comment: "Live countdown on the lockout card. First number is hours, second is minutes; 'h' and 'm' are abbreviations that should be localized to the usual short units.")
        }

        /// Countdown over a minute.
        static func cooldownMinutesSeconds(minutes: Int, seconds: Int) -> String {
            String(localized: "lock.cooldown.retry.minutesSeconds",
                   defaultValue: "Try again in \(minutes)m \(seconds)s",
                   bundle: .module,
                   comment: "Live countdown on the lockout card. First number is minutes, second is seconds; 'm' and 's' are abbreviations that should be localized to the usual short units.")
        }

        /// Countdown under a minute.
        static func cooldownSeconds(_ seconds: Int) -> String {
            String(localized: "lock.cooldown.retry.seconds",
                   defaultValue: "Try again in \(seconds)s",
                   bundle: .module,
                   comment: "Live countdown on the lockout card, under a minute. 's' is an abbreviation for seconds and should be localized to the usual short unit.")
        }

        /// The end of the cooldown ladder: nothing but a destructive reset continues from here.
        ///
        /// A `.v2` key (design §10.5): what the reset deletes is now the whole cycle history saved in
        /// Fernlet, not "notes" beside a Health copy.
        static var resetRequiredBody: String {
            String(localized: "lock.reset.required.body.v2",
                   defaultValue: "You must reset app lock to continue. Your journal, cycle history and intimacy entries saved in Fernlet will be deleted.",
                   bundle: .module,
                   comment: "Body of the final lockout card. The reset is the only way forward AND it deletes the entries saved in Fernlet for good. Both halves have to survive translation.")
        }

        /// Heading of the lost-key card. The passcode was right; the device's key is gone.
        static var enclaveLostTitle: String {
            String(localized: "lock.enclaveLost.title",
                   defaultValue: "Sealed data can't be opened on this device",
                   bundle: .module,
                   comment: "Heading shown when the correct passcode was entered but this device's Secure Enclave key is gone. 'On this device' is the precise part: the data is not corrupt, it is unopenable here.")
        }

        /// Body of the lost-key card, including what a reset does and does not do.
        static var enclaveLostBody: String {
            String(localized: "lock.enclaveLost.body",
                   defaultValue: "Your passcode was correct. This device's Secure Enclave key — the only thing that can open your sealed journal, cycle, and intimacy notes — is gone. Resetting app lock does not bring those notes back; it clears the lock so you can use Fernlet again.",
                   bundle: .module,
                   comment: "Body of the lost-key card. Three things must survive: the user typed the right passcode, the notes are already unreadable, and resetting recovers nothing — it only makes the app usable again.")
        }

        /// The repair that beats a reset, when a biometric copy of the key survives.
        ///
        /// - Parameter biometry: "Face ID", "Touch ID", "Optic ID" or the generic fallback.
        static func enclaveLostBiometricRepair(_ biometry: String) -> String {
            String(localized: "lock.enclaveLost.biometricRepair",
                   defaultValue: "\(biometry) can still open your notes on this device and repair its key. Try that first — resetting destroys that surviving copy.",
                   bundle: .module,
                   comment: "Shown on the lost-key card when a biometric copy of the key survives. This is the ONE path that recovers the notes, so the 'try that first' has to read as urgent: the reset button underneath destroys it. The placeholder is an Apple product name and is not translated.")
        }

        /// The biometric repair button on the lost-key card.
        ///
        /// - Parameter biometry: "Face ID", "Touch ID", "Optic ID" or the generic fallback.
        static func unlockWithBiometric(_ biometry: String) -> String {
            String(localized: "lock.enclaveLost.unlockWithBiometric",
                   defaultValue: "Unlock with \(biometry)",
                   bundle: .module,
                   comment: "Button offering biometric unlock on the lost-key card. The placeholder is an Apple product name (Face ID / Touch ID / Optic ID) and is not translated.")
        }

        /// Inline error when the ladder is exhausted.
        static var errorResetRequired: String {
            String(localized: "lock.unlock.error.resetRequired", defaultValue: "Reset required.", bundle: .module,
                   comment: "Short inline error under the passcode field: no further attempts are accepted, only a reset continues.")
        }

        /// Inline error after a correct passcode when a biometric repair is still possible.
        ///
        /// - Parameter biometry: "Face ID", "Touch ID", "Optic ID" or the generic fallback.
        static func errorKeyGoneTryBiometric(_ biometry: String) -> String {
            String(localized: "lock.unlock.error.keyGoneTryBiometric",
                   defaultValue: "Your passcode was correct, but this device's key for sealed data is gone. Try \(biometry) — it can still open and repair it.",
                   bundle: .module,
                   comment: "Inline error after a CORRECT passcode when this device's key is gone but biometrics can still repair it. Do not phrase it as a wrong passcode. The placeholder is an Apple product name and is not translated.")
        }

        /// Inline error after a correct passcode with no repair available; the second one raises the card.
        static var errorKeyGone: String {
            String(localized: "lock.unlock.error.keyGone",
                   defaultValue: "Your passcode was correct, but sealed data can no longer be opened on this device. Enter it once more to confirm.",
                   bundle: .module,
                   comment: "Inline error after a CORRECT passcode when this device's key is gone. The re-entry is a deliberate double check before the app offers the destructive reset — do not phrase it as a wrong passcode.")
        }

        /// Inline error when biometry ran and did not recognise the user.
        ///
        /// - Parameter biometry: "Face ID", "Touch ID", "Optic ID" or the generic fallback.
        static func errorBiometricUnrecognized(_ biometry: String) -> String {
            String(localized: "lock.unlock.error.biometricUnrecognized",
                   defaultValue: "\(biometry) didn't recognize you. Try your passcode.",
                   bundle: .module,
                   comment: "Inline error when the biometric check ran and failed to match. The placeholder is an Apple product name and is not translated.")
        }

        /// Inline error when biometry locked itself during the prompt after too many failed tries.
        ///
        /// "Paused" is the owner's word (2026-10-20): gentler than "locked", and true, because the
        /// sensor comes back once the iPhone's own passcode is entered.
        ///
        /// - Parameter biometry: "Face ID", "Touch ID", "Optic ID" or the generic fallback.
        static func errorBiometricLockout(_ biometry: String) -> String {
            String(localized: "lock.unlock.error.biometricLockout",
                   defaultValue: "\(biometry) is paused after too many tries. Use your passcode.",
                   bundle: .module,
                   comment: "Inline error when the biometric sensor locked itself during the unlock prompt because too many tries failed. 'Paused' is deliberate: softer than 'locked', and the sensor returns once the iPhone's own passcode is entered. 'Your passcode' is the Fernlet passcode typed on this screen. The placeholder is an Apple product name and is not translated.")
        }

        /// Inline error when biometry is refused because the ladder is exhausted.
        static var errorTooManyAttempts: String {
            String(localized: "lock.unlock.error.tooManyAttempts",
                   defaultValue: "Too many attempts. Reset is required.",
                   bundle: .module,
                   comment: "Inline error when a biometric unlock is refused because too many passcode attempts failed and only a reset continues.")
        }

        /// A lockout, spoken as one sentence.
        ///
        /// Two whole sentences joined, as a FORMAT rather than by splicing them together in Swift
        /// with a space: the pieces are independently translated, and a language that needs them
        /// reordered, differently punctuated, or written right-to-left cannot express that from the
        /// call site.
        ///
        /// - Parameters:
        ///   - title: The lockout heading, already localized.
        ///   - countdown: The live "try again in …" line, already localized.
        static func announceLockout(title: String, countdown: String) -> String {
            String(localized: "lock.unlock.announce.lockout",
                   defaultValue: "\(title) \(countdown)",
                   bundle: .module,
                   comment: "Spoken aloud when the app lock refuses an entry because a cooldown is running; the screen shows a card instead of an error line. First placeholder is the lockout heading, second is the live countdown. Both are complete phrases — order, join and punctuate them however the two read naturally together.")
        }

        /// A failed attempt and the countdown to lockout, spoken as one sentence. Same
        /// format-not-splice reasoning as ``announceLockout(title:countdown:)``.
        ///
        /// - Parameters:
        ///   - failure: The failure sentence, already localized.
        ///   - attempts: The attempts-remaining warning, already localized.
        static func announceFailureWithAttempts(failure: String, attempts: String) -> String {
            String(localized: "lock.unlock.announce.failureWithAttempts",
                   defaultValue: "\(failure) \(attempts)",
                   bundle: .module,
                   comment: "Spoken aloud after a failed app-lock attempt. First placeholder is what went wrong, second is the warning counting the tries left before lockout. Both are complete sentences — order, join and punctuate them however the two read naturally together.")
        }

        /// What the bare spinner that replaces the PIN dots is doing.
        ///
        /// The spinner covers the whole unlock round trip — key derivation plus the content-key
        /// unwrap — which is deliberately slow. Unlabeled it is an unnamed, valueless element, so a
        /// blind user cannot tell a working check from a screen that has stopped responding.
        static var checkingPasscode: String {
            String(localized: "lock.unlock.checking", defaultValue: "Checking your passcode", bundle: .module,
                   comment: "Spoken while the app lock verifies a submitted passcode; the screen shows only a spinner. Present tense — the check is still running.")
        }

        /// VoiceOver's reading of the PIN-dot row: the only feedback a masked field can give.
        static func pinProgress(entered: Int, total: Int) -> String {
            String(localized: "lock.pinDots.accessibilityLabel",
                   defaultValue: "\(entered) of \(total) digits entered",
                   bundle: .module,
                   comment: "Spoken by VoiceOver for the row of PIN dots. First number is how many digits have been typed, second is how many the PIN has. This is the only feedback a masked PIN field gives, so keep both numbers.")
        }
    }
}

// MARK: - Unlock view

/// The unlock screen shown while the Fernlet app lock is engaged.
///
/// Renders the credential prompt matching the configured kind — a PIN-dot row plus
/// ``FernletNumericPad`` for PINs, or a secure password field — and hands the entry to
/// `FernletLockService.unlock(passcode:for:)`, which verifies it and unwraps the content key.
/// It mirrors the service's full failure-state machine:
///
/// - An attempt counter warns how many tries remain before the service's lockout
///   (`FernletLockService.attemptsPerCooldownBatch` failed attempts per cooldown batch).
/// - While a cooldown deadline is active, input is replaced by a countdown card refreshed by
///   a 1-second timer; when the deadline passes, the service state is refreshed so input
///   returns.
/// - When the service reports `requiresReset` (cooldown ladder exhausted), input is replaced
///   by a card explaining that only a destructive reset — invoked through `onResetRequested`,
///   since the confirmation dialog lives in the presenting context — can continue.
///
/// Biometrics are offered only while the service's single policy,
/// `FernletLockService.isBiometricUnlockAvailable`, is true — which requires one passcode
/// success (unlock or initial configure) in the current app process, so a cold-launched
/// locked app shows and auto-prompts no Face ID / Touch ID until the passcode has been
/// entered once. When available, `onAppear` additionally asks the service's
/// `consumeAutoBiometricPromptOpportunity()` before auto-triggering, so the prompt fires
/// once per lock session rather than on every recreation; a manual biometric button remains
/// available. Biometric failures fall back to passcode entry, and the service's own
/// fail-closed guard (`biometricNotAvailable` before the process's first passcode success)
/// lands in the same silent passcode fallback.
///
/// Used as `FernletLockGateModifier`'s overlay and directly by the app's progress-photo
/// timeline. Runs on the main actor (the module's default isolation); the lock service is
/// environment-injected.
public struct FernletLockView: View {
    @Environment(FernletLockService.self) private var lockService
    /// A folding iPhone's screen.
    @Environment(\.fernletFold) private var fold
    /// The surface being unlocked. A successful entry here opens THIS screen only — any unlock
    /// another locked screen was holding is revoked by the same call.
    var scope: FernletLockScope
    /// Called after any successful unlock (passcode or biometric); the gate overlay passes
    /// an empty closure because it disappears reactively, while sheet presenters use it
    /// to dismiss.
    var onUnlocked: () -> Void
    /// Whether appearing should consume the lock session's one automatic biometric opportunity.
    /// Callers that were not reached through an explicit unlock action can leave the biometric
    /// button available without presenting the system prompt on navigation alone.
    var automaticallyPromptsBiometrics: Bool
    /// Invoked when the user taps "Reset app lock" on the reset-required card; the
    /// presenting context owns the destructive confirmation. When nil, no reset button
    /// is offered.
    var onResetRequested: (() -> Void)?

    @State private var passcode = ""
    @State private var errorMessage: String?
    @State private var isCheckingBiometric = false
    @State private var isUnlocking = false
    @State private var cooldownRemaining: TimeInterval = 0
    /// How many times IN A ROW a correct passcode has come back
    /// `FernletLockError.contentKeyUnrecoverable` on this screen. Reset by any other outcome.
    ///
    /// Two, not one, before the destructive card appears: the service classifies a keychain that
    /// merely would not answer as the retryable `.contentKeyTemporarilyUnavailable`, but nothing
    /// is free, and a second identical answer is cheap insurance against advising a user with a
    /// recoverable key to destroy it. On the first occurrence the passcode pad stays live and the
    /// message points at Face ID (which really can repair the wrap) instead.
    @State private var contentKeyUnrecoverableCount = 0
    /// Puts VoiceOver's cursor on the inline error the moment one appears.
    ///
    /// The failure states of this screen used to be visible-only: the cursor stayed wherever the
    /// pad had left it, so a wrong PIN, an exhausted ladder and a lost content key all read as
    /// "nothing happened". Focus moves only TOWARD an error and never away from one, so it can never
    /// yank the cursor off a key the user is in the middle of pressing.
    @AccessibilityFocusState private var isErrorFocused: Bool
    /// One-second tick that keeps the cooldown countdown text current while a deadline
    /// is active.
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// Creates the unlock screen.
    ///
    /// - Parameters:
    ///   - scope: The surface this unlock grants. No default — an unlock belongs to exactly
    ///     one screen.
    ///   - onUnlocked: Called after a successful passcode or biometric unlock.
    ///   - onResetRequested: Optional handler for the reset-required card's destructive
    ///     reset button; omit it to hide the button.
    ///   - automaticallyPromptsBiometrics: Whether appearing consumes the session's automatic
    ///     biometric opportunity. The manual biometric button remains available when false.
    public init(
        scope: FernletLockScope,
        onUnlocked: @escaping () -> Void,
        onResetRequested: (() -> Void)? = nil,
        automaticallyPromptsBiometrics: Bool = true
    ) {
        self.scope = scope
        self.onUnlocked = onUnlocked
        self.onResetRequested = onResetRequested
        self.automaticallyPromptsBiometrics = automaticallyPromptsBiometrics
    }

    public var body: some View {
        ZStack {
            FernletLockPageBackground()

            // ~272pt of keypad before the header, the error line, the attempts warning and either
            // lockout card, on a screen the user cannot skip, in an app that declares landscape on
            // iPhone and locks orientation nowhere. See ``fernletLockPadPage()`` — every host of
            // the shared pad uses it.
            unlockStack
                .padding(.horizontal, 32)
                .fernletLockPadPage()
        }
        .onAppear {
            refreshCooldown()
            if automaticallyPromptsBiometrics { autoPromptBiometricIfEligible() }
        }
        // Toward an error only, never away from one: an arriving failure takes the cursor, and
        // clearing the message at the start of the next attempt leaves it where the user put it.
        .onChange(of: errorMessage) { _, message in
            guard message != nil else { return }
            isErrorFocused = true
        }
        .onReceive(timer) { _ in refreshCooldown() }
        // The trigger is `String?`, and it is set to nil at the START of every attempt — feeding it
        // to a plain trigger directly would buzz on the way INTO each try. Only an arriving message
        // is a failure (`failed`: the error pattern, under the app-wide Haptics level).
        .fernletFeedback(.failed, trigger: errorMessage) { _, message in message != nil }
        .animation(.easeInOut(duration: 0.2), value: errorMessage)
        .animation(.easeInOut(duration: 0.2), value: isInputDisabled)
    }

    /// The unlock screen's whole column — header, failure feedback, the entry surface (with either
    /// lockout card above it) and the biometric offer.
    ///
    /// Extracted from ``body`` when the `ScrollView` went in: the body was already close to the
    /// 60-code-line ceiling (Power of 10 R4), and wrapping in a scroll container plus a geometry
    /// reader would have pushed it over.
    ///
    /// On an open folding iPhone the two parts stand either side of the fold, so no key lies on it and the whole pad
    /// shows; on its short outer screen they stand closer together. The views are the same ones either way, so digits
    /// already typed survive a fold.
    @ViewBuilder private var unlockStack: some View {
        let isOpen = fold.foldX != nil
        let spacing: CGFloat = fold.isOuter ? 12 : 28
        let layout = isOpen ? AnyLayout(HStackLayout(spacing: 2 * FernletFold.gap)) : AnyLayout(VStackLayout(spacing: spacing))
        VStack(spacing: spacing) {
            Spacer()
            layout {
                VStack(spacing: spacing) { unlockHead }
                    .frame(maxWidth: isOpen ? .infinity : nil)
                VStack(spacing: spacing) { unlockEntry }
                    .frame(maxWidth: isOpen ? .infinity : nil)
            }
            Spacer()
        }
    }

    /// The lock's picture, its words, and what went wrong.
    @ViewBuilder private var unlockHead: some View {
        header

        // Error / cooldown feedback
        if let msg = errorMessage {
            Text(msg)
                .font(.fernlet(.body))
                .foregroundStyle(Color.terracotta)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .accessibilityFocused($isErrorFocused)
        }

        // Attempt counter
        let attempts = lockService.currentAttemptCount
        if attempts > 0 && !isInputDisabled {
            let remaining = FernletLockService.attemptsPerCooldownBatch - attempts
            // Terracotta ink, not goldenrod: goldenrod on parchment measured about 2.2:1,
            // and this line is the warning that the next mistakes cost a lockout.
            Text(FernletLockCopy.Unlock.attemptsRemaining(remaining))
                .font(.fernlet(.labelSmall))
                .foregroundStyle(Color.terracottaInk)
        }
    }

    /// Where the passcode is entered, and the biometric offer under it.
    @ViewBuilder private var unlockEntry: some View {
        // Input
        if contentKeyUnrecoverableCount >= 2 {
            // Checked FIRST: this state is not a failed attempt (requiresReset is false and
            // stays false), so nothing else in this branch would ever surface it — and the
            // reset it prescribes has to be reachable from the very screen that prescribes it.
            contentKeyUnrecoverableCard
        } else {
            // The lockout cards ACCOMPANY the entry surface; they no longer replace it.
            // `FernletLockService.unlock` runs the duress compare before the `requiresReset`
            // and cooldown guards precisely because lockout is when coercion is likeliest —
            // and that property is unreachable if the pad the duress code is typed on has
            // been swapped out for a countdown. A non-duress entry still refuses exactly as
            // before (the guards below the compare are untouched) and still costs no attempt,
            // so nothing here weakens the ladder: the real verifier is never even derived
            // while a cooldown is in force.
            if lockService.requiresReset {
                resetRequiredCard
            } else if isInputDisabled {
                cooldownCard
            }
            inputSection
        }

        // Biometric button — isBiometricUnlockAvailable is the service's single
        // offer policy (enabled + usable biometry + one passcode success this
        // process); never restate its conjunction here.
        if !lockService.requiresReset && !isInputDisabled && lockService.isBiometricUnlockAvailable {
            biometricButton
        }
    }

    /// How long the auto-prompt waits for the overlay to settle before presenting Face ID.
    private static let autoBiometricPromptDelay: Duration = .milliseconds(80)

    /// Presents the once-per-lock-session automatic biometric prompt, after a short settle delay.
    ///
    /// `isBiometricUnlockAvailable` includes `passcodeUnlockedThisProcess`, so a cold-launched
    /// locked app never auto-prompts Face ID before the process's first passcode success (the
    /// service guard is the fail-closed backstop).
    private func autoPromptBiometricIfEligible() {
        Task { @MainActor in
            do {
                try await Task.sleep(for: Self.autoBiometricPromptDelay)
            } catch {
                // Cancelled: neither spend the session's single auto-prompt opportunity nor raise
                // Face ID from a task that was asked to stop.
                return
            }
            guard lockService.isBiometricUnlockAvailable,
                  !lockService.requiresReset,
                  !isInputDisabled,
                  lockService.consumeAutoBiometricPromptOpportunity() else { return }
            triggerBiometric()
        }
    }

    // MARK: Sub-views

    /// The lock glyph, title and "enter your <credential>" line at the top of the unlock screen.
    private var header: some View {
        VStack(spacing: 10) {
            // T1-8 (carried from A1's review): decorative and redundant with the title text right
            // below it — hidden from VoiceOver inside the glyph. World: the framed pixel lock.
            FernletLockGlyph(systemName: "lock.fill", symbolSize: 36, diameter: 72)

            FernletLockTitle(text: Text(FernletLockCopy.Unlock.title))

            FernletLockPrompt(text: Text(FernletLockCopy.Unlock.prompt(credential: credentialLabel)))
        }
    }

    /// Reads the credential kind once per render — each read is a keychain query, and this screen
    /// re-renders on every key press.
    private var inputSection: some View {
        let kind = lockService.credentialKind
        return Group {
            if kind == .alphanumeric {
                alphanumericInput
            } else {
                pinInput(total: kind == .pin4 ? 4 : 6)
            }
        }
    }

    /// The dots and the pad. The pad submits from the tap that fills it (``FernletNumericPad/onFilled``),
    /// never from an `onChange` on the passcode, which a busy first unlock could coalesce away.
    private func pinInput(total: Int) -> some View {
        VStack(spacing: 24) {
            if isUnlocking {
                FernletLoadingMark(.ring, label: Text(verbatim: FernletLockCopy.Unlock.checkingPasscode))
                    .frame(height: 28)
            } else {
                pinDotsRow(current: passcode, total: total)
            }
            FernletNumericPad(value: $passcode, maxLength: total, onFilled: attemptUnlock)
                .opacity(isUnlocking ? 0.35 : 1)
                .allowsHitTesting(!isUnlocking)
        }
        .animation(.easeInOut(duration: 0.15), value: isUnlocking)
    }

    private var alphanumericInput: some View {
        VStack(spacing: 16) {
            SecureField(FernletLockCopy.passwordFieldPlaceholder, text: $passcode,
                        prompt: .fieldPrompt(verbatim: FernletLockCopy.passwordFieldPlaceholder))
                .textContentType(.password)
                .sheetTextInput()
                .submitLabel(.go)
                .onSubmit { attemptUnlock() }
                .disabled(isUnlocking)

            ZStack {
                actionButton(FernletLockCopy.Action.unlock) { attemptUnlock() }
                    .opacity(isUnlocking ? 0 : 1)
                if isUnlocking {
                    FernletLoadingMark(.ring, label: Text(verbatim: FernletLockCopy.Unlock.checkingPasscode))
                }
            }
            .animation(.easeInOut(duration: 0.15), value: isUnlocking)
        }
    }

    private var cooldownCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.badge.exclamationmark")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Color.goldenrod)

            Text(FernletLockCopy.Unlock.lockoutTitle)
                .font(.fernlet(.header))
                .foregroundStyle(Color.bark)

            Text(cooldownDisplayText)
                .font(.fernlet(.body))
                .foregroundStyle(Color.slate)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .background(Color.cream, in: RoundedRectangle(cornerRadius: 18))
    }

    private var cooldownDisplayText: String {
        // The thresholds stay strictly-greater, exactly as they were: at 60s on the nose the
        // countdown still reads in seconds rather than flipping to "1m 0s" for one tick.
        if cooldownRemaining > 3600 {
            return FernletLockCopy.Unlock.cooldownHoursMinutes(
                hours: Int(cooldownRemaining / 3600),
                minutes: Int(cooldownRemaining.truncatingRemainder(dividingBy: 3600) / 60))
        } else if cooldownRemaining > 60 {
            return FernletLockCopy.Unlock.cooldownMinutesSeconds(
                minutes: Int(cooldownRemaining / 60),
                seconds: Int(cooldownRemaining.truncatingRemainder(dividingBy: 60)))
        } else {
            return FernletLockCopy.Unlock.cooldownSeconds(Int(cooldownRemaining))
        }
    }

    private var resetRequiredCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Color.terracotta)

            Text(FernletLockCopy.Unlock.lockoutTitle)
                .font(.fernlet(.header))
                .foregroundStyle(Color.bark)

            Text(FernletLockCopy.Unlock.resetRequiredBody)
                .font(.fernlet(.body))
                .foregroundStyle(Color.slate)
                .multilineTextAlignment(.center)
                .fernletWrappingText()

            if let onReset = onResetRequested {
                Button(FernletLockCopy.Action.resetAppLock, role: .destructive, action: onReset)
                    .font(.fernlet(.label))
                    .padding(.top, 4)
            }
        }
        .padding(20)
        .background(Color.cream, in: RoundedRectangle(cornerRadius: 18))
    }

    /// The terminal hard-binding card: the passcode was right and this device's Secure-Enclave key
    /// is gone, so the sealed notes are already unreadable.
    ///
    /// Its job is to make the remedy the error names actually reachable. `requiresReset` is false
    /// here (a correct passcode is not a failed attempt, and the service deliberately never
    /// records one), so `resetRequiredCard` — the app's only other route to `onResetRequested` —
    /// can never appear in this state; without this card the overlay would re-invite the passcode
    /// forever, and the Settings reset button sits behind an `.appLockSettings` gate. The copy is
    /// honest about what reset does and does NOT do: it clears the lock so the app is usable
    /// again, it does not recover anything. When a biometric copy of the key survives, that repair
    /// leads and the destructive button is explicitly framed as destroying it.
    private var contentKeyUnrecoverableCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.trianglebadge.exclamationmark.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Color.terracotta)

            Text(FernletLockCopy.Unlock.enclaveLostTitle)
                .font(.fernlet(.header))
                .foregroundStyle(Color.bark)
                .multilineTextAlignment(.center)
                .fernletWrappingText()

            Text(FernletLockCopy.Unlock.enclaveLostBody)
                .font(.fernlet(.body))
                .foregroundStyle(Color.slate)
                .multilineTextAlignment(.center)
                .fernletWrappingText()

            if canRepairWithBiometrics {
                let biometry = biometricName(lockService.biometricType)
                Text(FernletLockCopy.Unlock.enclaveLostBiometricRepair(biometry))
                    .font(.fernlet(.bubble))
                    .foregroundStyle(Color.bark)
                    .multilineTextAlignment(.center)
                    .fernletWrappingText()

                Button(FernletLockCopy.Unlock.unlockWithBiometric(biometry)) { triggerBiometric() }
                    .font(.fernlet(.label))
                    .foregroundStyle(Color.moss)
                    .buttonStyle(.plain)
                    .disabled(isCheckingBiometric)
                    .padding(.top, 4)
            }

            if let onReset = onResetRequested {
                Button(FernletLockCopy.Action.resetAppLock, role: .destructive, action: onReset)
                    .font(.fernlet(.label))
                    .padding(.top, 4)
            }
        }
        .padding(20)
        .background(Color.cream, in: RoundedRectangle(cornerRadius: 18))
    }

    /// True while a `.biometryCurrentSet` copy of the content key survives AND biometrics may be
    /// offered — the state where the honest first move is a repair, not a destructive reset.
    private var canRepairWithBiometrics: Bool {
        lockService.isBiometricUnlockAvailable && lockService.hasBiometricRecoveryCopy
    }

    private var biometricButton: some View {
        Button {
            triggerBiometric()
        } label: {
            // World (`b2-private-pin`): the moss-ink word beside a pixel face; today's symbol label
            // without the framed look.
            FernletBiometricLabel(title: biometricName(lockService.biometricType),
                                  systemImage: biometricSystemImage(lockService.biometricType))
        }
        .buttonStyle(.plain)
        .disabled(isCheckingBiometric)
    }

    // MARK: Actions

    /// Submits the entered passcode to `FernletLockService.unlock(passcode:for:)`, clearing the
    /// field on every outcome. A `cooldownActive` error silently switches to the countdown
    /// card; other errors surface inline. Re-entrant calls are ignored while a check is
    /// in flight.
    private func attemptUnlock() {
        guard !isUnlocking else { return }
        errorMessage = nil
        isUnlocking = true
        Task { @MainActor in
            defer { isUnlocking = false }
            do {
                _ = try await lockService.unlock(passcode: passcode, for: scope)
                passcode = ""
                contentKeyUnrecoverableCount = 0
                onUnlocked()
            } catch FernletLockError.cooldownActive {
                passcode = ""
                contentKeyUnrecoverableCount = 0
                refreshCooldown()
                errorMessage = nil
                // The only arm with no inline error text — the countdown card carries the state
                // instead, and it is a card that silently appeared. Say the countdown out loud.
                announceUnlockFailure(FernletLockCopy.Unlock.announceLockout(
                    title: FernletLockCopy.Unlock.lockoutTitle,
                    countdown: cooldownDisplayText))
            } catch FernletLockError.resetRequired {
                passcode = ""
                contentKeyUnrecoverableCount = 0
                errorMessage = FernletLockCopy.Unlock.errorResetRequired
                announceUnlockFailure(FernletLockCopy.Unlock.errorResetRequired)
            } catch FernletLockError.contentKeyUnrecoverable {
                // The passcode was RIGHT; this device's Secure Enclave key is gone, so the sealed
                // data is unopenable. Say so instead of inviting another attempt (nothing-silent).
                // The FIRST occurrence keeps the pad live and points at the biometric repair; the
                // second raises the card that actually offers the reset (see the count's doc).
                passcode = ""
                contentKeyUnrecoverableCount += 1
                let keyGone = canRepairWithBiometrics
                    ? FernletLockCopy.Unlock.errorKeyGoneTryBiometric(biometricName(lockService.biometricType))
                    : FernletLockCopy.Unlock.errorKeyGone
                errorMessage = keyGone
                announceUnlockFailure(keyGone)
            } catch FernletLockError.contentKeyTemporarilyUnavailable(let status) {
                // NOT the terminal state: the keychain would not answer, which says nothing about
                // whether the key survives. Never advance the count, never mention reset.
                passcode = ""
                contentKeyUnrecoverableCount = 0
                let unavailable = FernletLockError.contentKeyTemporarilyUnavailable(status: status).errorDescription
                errorMessage = unavailable
                if let unavailable { announceUnlockFailure(unavailable) }
            } catch {
                passcode = ""
                contentKeyUnrecoverableCount = 0
                errorMessage = error.localizedDescription
                announceUnlockFailure(error.localizedDescription)
            }
        }
    }

    /// Speaks a FAILED unlock attempt, appending the attempts-remaining warning when one is on
    /// screen.
    ///
    /// **Security — this must never be reachable from a success.** `FernletLockService.unlock`
    /// answers a duress code and a real passcode identically, on purpose; an announcement keyed off
    /// *which* credential matched would be a duress oracle audible from across the room. So this is
    /// called only from the catch arms of ``attemptUnlock()`` and ``triggerBiometric()``, where
    /// nothing knows or can know which secret was tried — every path through them has already
    /// failed.
    ///
    /// Where a failure ALSO sets `errorMessage`, two channels carry it: this announcement and the
    /// `@AccessibilityFocusState` move onto the error text, which speaks the same words. A focus
    /// change can swallow a pending announcement and vice versa, so pairing them means the failure
    /// is spoken exactly once in practice and never zero times. The `cooldownActive` arm is the
    /// exception and the reason this exists: it clears `errorMessage` and shows a card instead, so
    /// there is no error text to focus and this announcement is the ONLY channel.
    ///
    /// - Parameter message: An ALREADY-LOCALIZED sentence from ``FernletLockCopy`` or an error's
    ///   `localizedDescription` — hence ``FernletAnnouncer``'s `resolved:` form. The announcement
    ///   API takes a plain `String`, so a literal here would be spoken in English forever: this
    ///   module is an SPM package and its catalog is only consulted through `bundle: .module`.
    private func announceUnlockFailure(_ message: String) {
        let attempts = lockService.currentAttemptCount
        let remaining = FernletLockService.attemptsPerCooldownBatch - attempts
        let spoken = (attempts > 0 && !isInputDisabled && remaining > 0)
            ? FernletLockCopy.Unlock.announceFailureWithAttempts(
                failure: message,
                attempts: FernletLockCopy.Unlock.attemptsRemaining(remaining))
            : message
        FernletAnnouncer.system.announce(.error, resolved: spoken)
    }

    /// Runs `FernletLockService.unlockWithBiometrics(for:)`. Unavailable biometrics and a
    /// dismissed system sheet fall back silently to passcode entry; recognition failures and
    /// reset-required states surface as inline messages. Re-entrant calls are ignored while a
    /// check is in flight.
    private func triggerBiometric() {
        guard !isCheckingBiometric else { return }
        errorMessage = nil
        isCheckingBiometric = true
        // Read before the prompt: a lockout the prompt itself triggers turns `biometricType` to
        // `.none`, and the message would then name "Biometrics" instead of the sensor that locked.
        let biometry = lockService.biometricType
        Task { @MainActor in
            defer { isCheckingBiometric = false }
            do {
                _ = try await lockService.unlockWithBiometrics(for: scope)
                // The bypass copy opened the corpus (and re-established the enclave wrap on the
                // way through), so the terminal state is over.
                contentKeyUnrecoverableCount = 0
                onUnlocked()
            } catch {
                // One answer feeds all three failure channels — the inline text, the error haptic
                // `body` keys off that text, and the announcement — so a `nil` (a dismissed sheet,
                // unavailable biometrics) means no text, no buzz and no speech, just the keypad.
                let failure = FernletBiometricUnlockFailure.message(for: error, biometry: biometry)
                errorMessage = failure
                if let failure { announceUnlockFailure(failure) }
            }
        }
    }

    /// Recomputes the remaining cooldown from the service's locked-state deadline; once the
    /// deadline passes it calls `lock(reason: .manual)` purely to make the service re-read
    /// (and clear) the expired deadline so input is re-enabled.
    private func refreshCooldown() {
        if case .locked(let deadline) = lockService.state, let d = deadline {
            cooldownRemaining = max(0, d.timeIntervalSinceNow)
            if cooldownRemaining == 0 {
                // Deadline passed — refresh state
                lockService.lock(reason: .manual)   // triggers re-read of deadline
            }
        } else {
            cooldownRemaining = 0
        }
    }

    // MARK: Helpers

    /// True while a future cooldown deadline is in force: the countdown card is shown ABOVE the
    /// entry surface (never instead of it — the duress code must stay typeable during a lockout),
    /// the attempts-remaining line is suppressed, and the biometric button is hidden, since
    /// biometrics may never step around a cooldown.
    private var isInputDisabled: Bool {
        if case .locked(let deadline) = lockService.state, let d = deadline, d > .now {
            return true
        }
        return false
    }

    /// The lock kind's name as it reads INSIDE ``FernletLockCopy/Unlock/prompt(credential:)`` —
    /// mid-sentence, which is why these are separate keys from the setup screen's card titles even
    /// where the English happens to match.
    private var credentialLabel: String {
        switch lockService.credentialKind {
        case .pin4: FernletLockCopy.Unlock.credentialPIN4
        case .pin6: FernletLockCopy.Unlock.credentialPIN6
        case .alphanumeric: FernletLockCopy.Unlock.credentialPassword
        case nil: FernletLockCopy.Unlock.credentialPasscode
        }
    }

    private func actionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.fernlet(.label))
            .foregroundStyle(Color.onMoss)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.mossFill, in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - PIN dots row

/// Row of `total` circles with the first `current.count` filled — the masked progress
/// indicator shown above ``FernletNumericPad`` in both the setup and unlock flows.
///
/// Spoken as one element carrying a live count ("2 of 6 digits entered"). Without it the row is a
/// handful of decorative circles, and a VoiceOver user typing a PIN has no way to tell how many
/// digits have landed — the one piece of feedback the masked field exists to give.
private func pinDotsRow(current: String, total: Int) -> some View {
    // World (`b2-private-pin`, `b3-lock-pin`): framed squares under the framed look; today's circles
    // without it. The count only, never the digits.
    FernletPinDots(entered: current.count, total: total)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(FernletLockCopy.Unlock.pinProgress(entered: current.count, total: total))
}

// MARK: - Numeric pad

/// Custom 3×4 numeric keypad (digits 0–9 plus backspace) used for PIN entry.
///
/// A binding-driven input surface: taps append digits to `value` up to `maxLength` and the
/// backspace key removes the last one; callers react to the binding (both lock flows
/// auto-advance when the PIN reaches its full length). Used by ``FernletLockSetupView`` and
/// ``FernletLockView`` here, and by the app's passcode-change flows in `SettingsSheet`, in
/// place of the system keyboard so PIN entry stays visually consistent with the lock screens.
///
/// Every key press ticks (report B24), the same on every key of every pad — see
/// `press(_:into:maxLength:feedback:preferences:)`.
public struct FernletNumericPad: View {
    /// The PIN accumulated so far; owned by the caller, mutated one digit at a time.
    @Binding var value: String
    /// Maximum digit count (4 or 6 in practice); key presses beyond it are ignored.
    var maxLength: Int
    /// Called from the key press that fills the value to ``maxLength`` — the host's submit or advance.
    ///
    /// Called from the tap itself rather than left to the host's `onChange(of:)`: SwiftUI coalesces
    /// value changes that land in one frame, and when it does it logs "onChange(of: String) action
    /// tried to update multiple times per frame" and can skip the call. That is what stranded a
    /// first Private unlock — a busy main thread bunched the last taps, the full-length change was
    /// never seen, and the pad sat full and inert, every further digit ignored (owner's report
    /// 2026-10-29). A tap is a discrete event; it cannot be coalesced away.
    var onFilled: (() -> Void)?

    /// The delete key's own token. Internal vocabulary, never spoken and never persisted — the glyph
    /// is what `padKey` draws for it and ``FernletLockCopy/Pad/backspace`` is what VoiceOver says.
    static let backspaceKey = "⌫"
    /// The bottom-left hole in the 3×4 grid. Named so the empty-string check reads as "the gap",
    /// and so nothing mistakes it for a key that lost its label.
    private static let gapKey = ""

    /// The 3×4 grid, row by row. The last row is ``gapKey``, zero, ``backspaceKey`` — spelled out
    /// rather than referencing the constants because a stored property's initializer runs before
    /// there is a `Self` to reach them through.
    private let rows: [[String]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"],
        ["", "0", "⌫"]
    ]

    /// The key face's minimum box. A MINIMUM rather than a fixed frame: at the accessibility Dynamic
    /// Type sizes a 24pt digit no longer fits inside 76×56, and a hard frame clipped it.
    private static let keyMinWidth: CGFloat = 76
    private static let keyMinHeight: CGFloat = 56
    /// The World look (`b2-private-pin`, `b3-lock-pin`), when the app root sets one: framed keys, set
    /// wider apart, with the pixel delete glyph.
    @Environment(\.fernletFramedLook) private var look

    public init(value: Binding<String>, maxLength: Int, onFilled: (() -> Void)? = nil) {
        self._value = value
        self.maxLength = maxLength
        self.onFilled = onFilled
    }

    public var body: some View {
        VStack(spacing: look != nil ? 16 : 12) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: look != nil ? 24 : 16) {
                    ForEach(row, id: \.self) { key in
                        padKey(key)
                    }
                }
            }
        }
    }

    /// One key, or — for the grid's bottom-left hole — a layout-only stand-in.
    ///
    /// The hole used to be a real `Button` with an empty label, disabled. VoiceOver and Switch
    /// Control still enumerate a disabled button, so the pad exposed a nameless "dimmed button" the
    /// user had to swipe past on the way to 0, and Voice Control had nothing to call it. It is now a
    /// hidden mirror of a key face: `hidden()` keeps its layout so the 0 and the delete key stay
    /// under the 8 and the 9 at every Dynamic Type size, and takes it out of the tree entirely.
    @ViewBuilder private func padKey(_ key: String) -> some View {
        if key == Self.gapKey {
            keyFace("0")
                .hidden()
                .accessibilityHidden(true)
        } else {
            Button {
                handleKey(key)
            } label: {
                keyFace(key)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(key == Self.backspaceKey
                                ? Text(verbatim: FernletLockCopy.Pad.backspace)
                                : Text(verbatim: key))
        }
    }

    /// The drawn face of one key: its glyph on a tile.
    ///
    /// The digits were `.fernlet(.stat)` — 14pt, less than half the size iOS's own passcode keypad
    /// uses — inside a hard 76×56 frame. They now scale with Dynamic Type from 24pt, and the frame
    /// is a floor rather than a ceiling so a grown digit pushes the tile out instead of clipping.
    /// World (`b2-private-pin`, `b3-lock-pin`): framed paper tiles, 72 pt, the digit in the look's ink
    /// and the delete key's pixel glyph; today's cream tile and symbol without the look.
    private func keyFace(_ key: String) -> some View {
        Group {
            if key == Self.backspaceKey {
                backspaceGlyph
            } else {
                Text(verbatim: key)
                    .font(.custom(FernletFontName.dmSansMedium, size: look != nil ? 30 : 24, relativeTo: .title2))
            }
        }
        .foregroundStyle(look?.text ?? Color.bark)
        .modifier(FernletPadKeyChrome(minWidth: Self.keyMinWidth, minHeight: Self.keyMinHeight))
    }

    /// The delete key's glyph: the pixel delete in the look's ink under the framed look (it stays
    /// visible on dark paper), today's symbol without it.
    @ViewBuilder
    private var backspaceGlyph: some View {
        if let look {
            LockPixelGlyphView(glyph: .backspace, scale: 2, ink: look.text)
        } else {
            Image(systemName: "delete.left")
                .font(.title2.weight(.medium))
        }
    }

    private func handleKey(_ key: String) {
        if Self.press(key, into: &value, maxLength: maxLength) { onFilled?() }
    }

    /// One key press, on whichever pad: unlock, passcode setup, change-passcode, duress-code setup.
    ///
    /// B24: the tick plays FIRST and UNCONDITIONALLY — the same `tick` for every digit and for the
    /// backspace, on every pad, whether or not the press changed the value (a digit past
    /// `maxLength`, a backspace on an empty field). Nothing about it reads the value, the key, the
    /// scope or the lock: it sounds before the code goes anywhere, so it cannot depend on which code
    /// will match, and a duress code feels exactly like the real one, key for key
    /// (`FernletLockService`'s duress-indistinguishability rule). Haptics only; never a sound.
    ///
    /// - Parameters:
    ///   - key: The pressed key's token: a digit, or ``backspaceKey``.
    ///   - value: The PIN accumulated so far.
    ///   - maxLength: The pad's digit count; digits past it are ignored.
    ///   - feedback: Test seam. `nil` (production) resolves in the body to the shared player.
    ///   - preferences: Test seam. `nil` (production) reads the app-wide Haptics level now.
    /// - Returns: `true` when this press filled `value` to `maxLength` — a digit that took it from one
    ///   short to full. A digit past the limit, a backspace, or the gap never does.
    @discardableResult
    static func press(
        _ key: String,
        into value: inout String,
        maxLength: Int,
        feedback: FernletFeedback? = nil,
        preferences: FernletFeedbackPreferences? = nil
    ) -> Bool {
        (feedback ?? .system).play(.tick, preferences: preferences ?? .resolved())
        if key == backspaceKey {
            if !value.isEmpty { value.removeLast() }
        } else if key != gapKey, value.count < maxLength {
            value.append(key)
            return value.count == maxLength
        }
        return false
    }
}

// MARK: - Pad page hosting

public extension View {
    /// Hosts a screen that contains a ``FernletNumericPad`` so its keys stay reachable at every
    /// Dynamic Type size and in every orientation.
    ///
    /// The pad's key tiles are a MINIMUM (76×56) around a `relativeTo: .title2` digit, so the whole
    /// 3×4 grid grows with the user's text size — from ~260pt at the default size to well over 300pt
    /// at the accessibility sizes. Every host of the pad is also a screen the user cannot skip
    /// (unlock, passcode creation, passcode change, biometric re-verification), the app declares
    /// landscape on iPhone, and none of these screens locks orientation. Unscrolled, the bottom rows
    /// of the pad simply fall off the screen with no way to reach them.
    ///
    /// The geometry-derived `minHeight` is what keeps this from being a visual change: while the
    /// content fits, the host's own `Spacer`s still centre it exactly as before and
    /// `.basedOnSize` suppresses the rubber-band, so a default-size portrait screen looks
    /// untouched; only content that genuinely overflows starts scrolling.
    ///
    /// - Important: apply this to the screen's CONTENT (inside its background layer), not to the
    ///   background — a `Color.ignoresSafeArea()` inside a `ScrollView` would scroll away.
    ///   `DuressPINSetupView` is the one pad host that cannot use this, because its pad is a
    ///   `safeAreaInset`; it caps the pad's Dynamic Type instead.
    func fernletLockPadPage() -> some View {
        GeometryReader { proxy in
            ScrollView {
                self
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

// MARK: - Biometric unlock failures

/// What ``FernletLockView`` says when a biometric unlock does not unlock: the inline message, or
/// `nil` to fall back to the keypad without a word.
///
/// The view sets its `errorMessage` from this answer and nothing else, and the screen's error
/// haptic and its failure announcement both key off that message, so leaving a dismissal out of
/// the answer keeps it out of all three channels. It used to be decided per channel. The speech
/// skipped a dismissed sheet, but the red text and the error buzz still fired, and the gate
/// auto-presents Face ID once per lock session. Someone who prefers typing their passcode waves
/// that sheet away on every visit to the Private tab, and every visit greeted them with a failure.
///
/// Decided from the error alone. It never knows which credential last opened the lock and must not
/// learn it: a duress session suppresses biometrics with the same `.biometricNotAvailable` every
/// other refusal uses, and this answers that refusal with the same silence.
///
/// Pure and main-actor (the module's default isolation), so a unit test drives every error the
/// biometric path can throw without hosting the view.
enum FernletBiometricUnlockFailure {
    /// The inline message for a biometric attempt that failed with `error`, or `nil` when the screen
    /// should stay as it is.
    ///
    /// - `nil`: the person dismissed the system sheet (``isDismissal(_:)``), or biometrics are not
    ///   available right now (`FernletLockError.biometricNotAvailable`, which also covers
    ///   PIN-before-biometrics and duress suppression). Either way the keypad is the answer.
    /// - The "didn't recognize you" line for `FernletLockError.biometricFailed`, and for
    ///   `LAError.authenticationFailed`, which is what a face or finger that never matched within
    ///   the system's retry limit comes back as. Named from the device's biometry rather than a
    ///   hard-coded "Face ID": the English literal this replaced told Touch ID and Optic ID users
    ///   that a sensor they do not have failed, and it would have baked the wrong product name into
    ///   every translation.
    /// - The "paused after too many tries" line for `LAError.biometryLockout`, when the sensor
    ///   locked itself during this prompt.
    /// - The too-many-attempts line for `FernletLockError.resetRequired`.
    /// - The error's own description for anything else, a keychain that refused to answer among
    ///   them. LocalAuthentication's own descriptions are developer text, never translated, which
    ///   is why the two LocalAuthentication failures a person can actually cause are named above.
    ///
    /// - Parameters:
    ///   - error: What `FernletLockService.unlockWithBiometrics(for:)` threw.
    ///   - biometry: The device's biometry, read BEFORE the prompt. A lockout makes
    ///     `FernletLockService.biometricType` answer `.none` afterwards, which would name the
    ///     generic "Biometrics" instead of the sensor that just locked.
    /// - Returns: An already-localized sentence for the inline error, or `nil` for silence.
    static func message(for error: any Error, biometry: LABiometryType) -> String? {
        guard !isDismissal(error) else { return nil }
        if let code = (error as? LAError)?.code {
            switch code {
            case .authenticationFailed:
                return FernletLockCopy.Unlock.errorBiometricUnrecognized(biometricName(biometry))
            case .biometryLockout:
                return FernletLockCopy.Unlock.errorBiometricLockout(biometricName(biometry))
            default:
                return error.localizedDescription
            }
        }
        switch error as? FernletLockError {
        case .biometricNotAvailable?:
            return nil
        case .biometricFailed?:
            return FernletLockCopy.Unlock.errorBiometricUnrecognized(biometricName(biometry))
        case .resetRequired?:
            return FernletLockCopy.Unlock.errorTooManyAttempts
        default:
            return error.localizedDescription
        }
    }

    /// Whether `error` is the person (or the system on their behalf) closing the biometric sheet,
    /// rather than biometrics failing.
    ///
    /// The cancel arrives in one of two shapes, depending on which step was showing UI:
    /// - **LocalAuthentication** (the usual one): `KeychainItem.loadBiometricBypassSync` evaluates
    ///   the access control first and rethrows the reply's error unwrapped, an `NSError` in
    ///   `LAErrorDomain` that bridges to `LAError`. Cancel, the sheet's fallback button, the app
    ///   cancelling, and the system cancelling (the app leaving the foreground) are all declines.
    /// - **Keychain**: if the read that follows ever puts up its own prompt, a cancel there comes
    ///   back as `errSecUserCanceled`, wrapped by that read as
    ///   `FernletLockError.keychainFailure(operation:status:)`.
    ///
    /// Every other status and code, `errSecAuthFailed` and `.biometryLockout` included, is a real
    /// failure and still shows, speaks and buzzes.
    static func isDismissal(_ error: any Error) -> Bool {
        if case .keychainFailure(_, let status)? = error as? FernletLockError {
            return status == errSecUserCanceled
        }
        guard let code = (error as? LAError)?.code else { return false }
        switch code {
        case .userCancel, .userFallback, .appCancel, .systemCancel: return true
        default: return false
        }
    }
}

// MARK: - Biometric helpers (shared by Setup + Unlock)

/// User-facing name for a biometry type ("Face ID", "Touch ID", "Optic ID", or the generic
/// "Biometrics"), shared by the setup and unlock screens and the app's lock settings.
///
/// The three Apple product names are deliberately NOT localized: Apple ships them untranslated in
/// almost every locale, and a translated "Face ID" would name a feature no iPhone's own UI calls
/// that. Only the generic fallback — which is our own word, used when the device reports a biometry
/// we have no product name for — goes through the catalog.
public func biometricName(_ type: LABiometryType) -> String {
    switch type {
    case .faceID: "Face ID"
    case .touchID: "Touch ID"
    case .opticID: "Optic ID"
    default: String(localized: "lock.biometrics.generic", defaultValue: "Biometrics", bundle: .module,
                    comment: "Generic name for the device's biometric unlock, used only when it is neither Face ID, Touch ID nor Optic ID. It is substituted into sentences like 'Enable %@' and '%@ didn't recognize you.'")
    }
}

/// SF Symbol name matching a biometry type, paired with ``biometricName(_:)`` wherever a
/// biometric label is rendered. Types without a dedicated symbol (including Optic ID) fall
/// back to "person.badge.key".
public func biometricSystemImage(_ type: LABiometryType) -> String {
    switch type {
    case .faceID: "faceid"
    case .touchID: "touchid"
    default: "person.badge.key"
    }
}
