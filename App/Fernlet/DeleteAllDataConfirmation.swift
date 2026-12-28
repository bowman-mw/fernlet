import SwiftUI
import FernletDomainModel
import FernletFoundation
import FernletUI

/// The one confirm dialog for "delete everything", shared by both Settings entry points.
///
/// It lives in its own file rather than in either view because the bug this change exists to fix was
/// exactly two entry points disagreeing about what deletion meant — one that cleared part of the data
/// while promising all of it, and one behind a lock the user might not have. A single funnel
/// (`FernletStore.deleteAllData`) with two hand-written dialogs would drift back into the same shape the
/// first time someone edited one of them.
///
/// The copy follows the house rule for destructive confirmations: name the exact data, say whether it
/// can be recovered, and never use a category word ("all other protected data") where an enumeration is
/// what makes the sentence true.
///
/// **2026-08-21 (artboard 5e):** the shipping confirm surface is now the typed-gate
/// ``DeleteEverythingSheet``; both entry points present it instead of the `make(...)` alert. The
/// alert builder stays because `DeleteHealthOfferTests` pins the offer derivation and the copy
/// invariants through it — `message(...)`'s hand-reconciled claims (what goes, what is kept on
/// purpose, the conditional iCloud sentences, the three Apple Health paragraphs) are the record the
/// sheet's scannable lists were ported from, and any change to the wipe funnel must keep BOTH
/// tellings true. ``HealthSampleOffer``, ``failureMessage(for:)`` and ``DeletingEverythingOverlay``
/// are shared by both presentations.
enum DeleteAllDataConfirmation {

    /// What the dialog offers — and says — about the samples Fernlet wrote into Apple Health.
    ///
    /// Three states rather than a `Bool` because the offer and the explanation stopped agreeing.
    /// Gating the second destructive button on `healthKitMasterEnabled` gave the most
    /// privacy-conscious user the LEAST deletion: turning Health off does not retract the
    /// sexual-activity, menstrual-flow, workout, mindful-session and body-measurement samples Fernlet
    /// already wrote, and that user was never offered their removal. The offer therefore keys off
    /// "has Fernlet ever been prompted for a capability that writes samples"
    /// (`HealthCapabilityRequestLedger`), which survives the toggle, while the wording still has to
    /// tell the toggle-off user why Health is being mentioned at all.
    ///
    /// Offering too widely is the deliberate direction: `HealthKitService.deleteAllAuthoredSamples()`
    /// is gated on neither the toggle nor device availability, an unauthorized type is an expected
    /// skip, and a delete Fernlet cannot reach comes back `.accessRevoked` and is named in the failure
    /// alert — so an offer that finds nothing costs one no-op pass and never lies.
    enum HealthSampleOffer {
        /// Fernlet has no record of ever being prompted for a capability that writes samples, so it
        /// has nothing of its own to delete: one "Delete" button and no keep-vs-delete question.
        case nothingAuthored
        /// The Health integration is on — the pre-existing case, described in the present tense.
        case integrationOn
        /// The integration is OFF, but Fernlet was prompted for at least one write-capable capability,
        /// so entries it wrote earlier may still sit in Apple Health. Same two outcomes as
        /// ``integrationOn``; only the wording changes, because "turn Health back on to let Fernlet
        /// remove it" is no longer what this user has to do.
        case integrationOff

        /// Whether the dialog offers the second destructive button (delete from Health too).
        ///
        /// Switched rather than `!= .nothingAuthored` so a fourth state cannot inherit "offers" — the
        /// defect being fixed here was exactly a Health state nobody re-decided the offer for.
        var offersHealthDelete: Bool {
            switch self {
            case .nothingAuthored: return false
            case .integrationOn, .integrationOff: return true
            }
        }
    }

    /// Builds the dialog. `healthSamples` decides whether the user is offered the SECOND destructive
    /// button and how the closing Apple Health paragraph reads — see ``HealthSampleOffer``. It is
    /// deliberately NOT the live `healthKitMasterEnabled` preference on its own.
    ///
    /// `onFinished` receives the outcome so the caller can surface a partial failure. Every layer of the
    /// delete is best-effort; the caller must not assume success just because the dialog was confirmed.
    /// `hasICloudDayCopy` (a live sync copy OR one kept behind after sync was turned off) and
    /// `hasSealedBackup` are claimed as SEPARATE sentences: a user may have one without the other, and
    /// the old single sentence claiming both — "as this device syncs" — was false for the keep-cloud-copy
    /// user (sync off) and overclaimed for anyone with only one of the two.
    static func make(
        healthSamples: HealthSampleOffer,
        hasICloudDayCopy: Bool,
        hasSealedBackup: Bool,
        delete: @escaping (Bool) async -> FernletStore.DeleteAllOutcome,
        onFinished: @escaping (FernletStore.DeleteAllOutcome) -> Void
    ) -> DestructiveConfirmation {
        DestructiveConfirmation(
            title: "Delete everything?",
            // `verbatimMessage:` because this body is ASSEMBLED — up to four sentences chosen by
            // what the user actually has in iCloud — so it can never be one catalog key. The
            // fragments localize individually inside `message(…)`.
            verbatimMessage: message(
                healthSamples: healthSamples,
                hasICloudDayCopy: hasICloudDayCopy,
                hasSealedBackup: hasSealedBackup
            ),
            confirmLabel: healthSamples.offersHealthDelete ? "Delete, keep Health" : "Delete",
            auditEvent: "settings.deleteAll.confirmed",
            secondaryConfirm: healthSamples.offersHealthDelete
                ? DestructiveConfirmation.SecondaryConfirm(
                    label: "Delete, and from Health",
                    auditEvent: "settings.deleteAll.withHealthSamplesConfirmed",
                    perform: { onFinished(await delete(true)) }
                )
                : nil,
            perform: { onFinished(await delete(false)) }
        )
    }

    /// Paragraphs in the order the user needs them: what goes, what stays, and what Fernlet cannot reach
    /// on their behalf. The iCloud and Health sentences are CONDITIONAL — a claim about deleting an
    /// iCloud backup that the code will skip (because there isn't one) is exactly the kind of
    /// nearly-harmless overpromise that made the old "Reset everything" label untrue.
    /// The composed dialog body. Internal rather than private so `DeleteHealthOfferTests` can assert
    /// on the COPY directly: since review T2-1 the dialog stores its body as a `Text` (some bodies
    /// are assembled), and a `Text` cannot be read back for a `.contains` assertion. The copy is
    /// what those tests are about, so they now call the builder instead of the wrapper.
    static func message(healthSamples: HealthSampleOffer, hasICloudDayCopy: Bool, hasSealedBackup: Bool) -> String {
        // "meals and their photos" + "gym progress photos" + "saved recipes and their photos" — never a
        // bare "photos". The photos this funnel deletes are the user's OWN logged pictures: the ones
        // attached to meals (`mealPhotoStore`), the gym progress-photo timeline (`progressPhotoStore`,
        // step 4b), and each recipe's own photo (`recipePhotoStore`, step 4c). The shared-photo wall is KEPT
        // (see below), so an unqualified "photos" here would contradict the kept list and re-open the exact
        // says-more-than-it-does gap this dialog exists to close. This enumeration is the invariant backstop
        // (there's no test coupling this text to the funnel) — keep it in step with what step 4/4b/4c delete.
        //
        // Two 2026-09-30 rounds changed this sentence's meaning, so it carries both under one new key:
        // - "cycle history", not "cycle notes" (period-data design §9.11; review L-U4-2): since the
        //   cutover every period entry — flow, temperature, mucus, ovulation test, first-day and spotting
        //   flags with the note and symptoms — is one sealed record in Fernlet, and the wipe deletes them
        //   all. For a user who never copied cycle data to Apple Health that is the ONLY copy.
        // - Step 4d deleted the session photos nobody had chosen yet, so `.v2` and `.v3` named them. Since
        //   `.v4` (owner, 2026-12-01, Q1) they stay waiting, like the wall, and the kept paragraph names them.
        // `deleteAll.scope.base` is retired; `.v2` carried both changes (the session-photo round's interim
        // `deleteAll.scope.withUnchosenSessionPhotos` key folded into it when the two rounds merged).
        // - `.v3` (owner's pick AX-milestones, 2026-12-01) also names the milestones and the stamp book's
        //   stamps, which the wipe clears (`resetAll`: the milestone ledger, `SillyStampStore`), so the Stamp
        //   book's "Nothing resets or expires, unless you delete everything." holds here too.
        var scope = String(
            localized: "deleteAll.scope.base.v4",
            defaultValue: """
                This deletes your logged days, meals and their photos, gym progress photos, journal \
                entries, cycle history, intimate logs, Worry Box notes, saved recipes and their photos, \
                custom items, coins, milestones and stamps.
                """,
            comment: "First sentence of the delete-everything dialog. Enumerates every kind of user content the wipe removes; never shorten to a bare 'photos'. 'Cycle history' is every period entry saved in Fernlet (flow, temperature and the other fields, plus notes and symptoms), not only the notes. 'Milestones and stamps' are the Stamp book's milestone counts and silly-stat stamps."
        )
        // Two INDEPENDENT claims, not one. The day-blob copy in iCloud (a live sync copy or one kept after
        // sync was turned off) and any sealed encrypted backups are removed by different legs of the
        // funnel, and a user can have either without the other — so each is only promised when it exists.
        if hasICloudDayCopy {
            scope += " " + String(localized: "deleteAll.scope.icloudCopy",
                                  defaultValue: "Your iCloud copy goes too.",
                                  comment: "Appended to the delete-everything scope only when a day-record copy exists in iCloud.")
        }
        if hasSealedBackup {
            scope += " " + String(localized: "deleteAll.scope.sealedBackups",
                                  defaultValue: "Any encrypted iCloud backups go too.",
                                  comment: "Appended to the delete-everything scope only when the user has sealed encrypted backups in iCloud.")
        }
        // NOT "none of it can be recovered": local data is included in iOS device backups by default
        // (StoragePreferences.localBackupExcludedFromiOSBackup defaults to false, deliberately), so an
        // encrypted backup taken before today can still restore it. Fernlet cannot reach into that, and
        // an absolute permanence claim would be false for every user on the default setting.
        scope += " " + String(localized: "deleteAll.scope.noUndo",
                              defaultValue: "Fernlet can't undo this.",
                              comment: "Closing line of the delete-everything scope. Deliberately NOT an absolute permanence claim — an iOS device backup taken earlier can still restore local data.")

        var paragraphs = [scope]

        // A multi-device caveat, only when there is a day-blob copy in iCloud. Day records and custom
        // items keep no tombstones, so a device you are actively using can re-upload its most recent
        // days — and re-add the clothing designs it still holds — after the wipe reaches the cloud.
        // Say so rather than imply the cloud is instantly and permanently empty (owner decision
        // 2026-08-21: disclose these two, don't tombstone them).
        //
        // Two per-row stores are deliberately NOT in this sentence, because they genuinely resist it:
        // the coin ledger and — since 2026-08-21 — the milestone ledger both write a reset-boundary
        // marker at the wipe, and their aggregation voids every row from before it (milestones by day
        // AND instant, which is what also voids rows re-derived from a day that came back). Rows that
        // sync back from an offline device raise no balance and no lifetime count. Naming them here
        // would be the says-more-than-it-does gap in reverse: a survival that no longer happens.
        //
        // Two residuals keep that claim honest, both shared with the coin ledger and both written up
        // in Docs/PrivacyWipeCoverage.md: (1) the wipe DAY itself stays countable/earnable, so
        // same-day pre-wipe content re-synced from another device can re-derive on that one day —
        // voiding it instead would lock out genuine post-wipe care on the day the user wiped;
        // (2) if the marker's own write fails it lives only in an in-memory retry queue, so a process
        // death before it flushes loses the boundary silently. Neither is big enough to name in the
        // dialog — the user's data is deleted in both — but neither may be quietly forgotten either.
        if hasICloudDayCopy {
            paragraphs.append(String(
                localized: "deleteAll.multiDeviceCaveat",
                defaultValue: """
                    If you use Fernlet on another device, this reaches it the next time that device \
                    syncs — and a device you're using right then may re-add its most recent days and \
                    any custom clothing designs it still has.
                    """,
                comment: "Second paragraph of the delete-everything dialog, shown only when an iCloud day copy exists. Discloses that an actively-used second device can re-upload recent days after the wipe."
            ))
        }

        // Blocks are NOT listed as kept. A block is a row in the trust vault (`blockedAt != nil`) and
        // the wipe clears the vault wholesale, so it is a CONSEQUENCE spelled out below, not a survivor.
        // What genuinely survives is the self-ban — Fernlet's own shop being barred for reported content —
        // which must outlive a wipe or "delete my data" becomes a way to launder it.
        //
        // The shared-photo wall is named in FULL — "the ones friends sent you and the ones you shared
        // with them" — not the narrower "photos friends sent you" it used to say. The cache holds BOTH
        // (a photo the user shared is cached under their own fingerprint), so the old copy disclosed
        // half of what survives. By product decision the wall has no bulk clear — pictures come off it
        // one at a time (`MeshSessionPhotos.deletePhoto`) — so this funnel leaves the whole wall
        // intact and the copy says how to remove them, rather than implying they are gone.
        //
        // The Fernlet identity is NOT in the kept list any more. It used to be, and it was true then;
        // the wipe now destroys the proximity keypairs (`wipeIdentityForDeleteAll`, bitchat adoptions
        // Increment 1) precisely so a post-wipe "fresh start" isn't still recognizable to every
        // friend's trust vault. Saying it survives would be the same says-more-than-it-does gap this
        // dialog exists to close, in reverse — so the consequence is stated where the user needs it,
        // next to the re-add sentence that the vault clear already required.
        //
        // Milestone counts left the kept list on 2026-08-20 for the same reason, in the other
        // direction: the wipe now deletes the milestone ledger (delete-everything coverage round),
        // so naming it as a survivor would disclose a survival that no longer happens.
        paragraphs.append(String(
            localized: "deleteAll.keptOnPurpose.v2",
            defaultValue: """
                Kept on purpose: your shared photos — both the ones friends sent you and the ones you \
                shared with them — and any restriction on sharing your own designs. Hangout photos you haven't \
                chosen yet stay too, waiting for you to keep or delete them. You remove photos \
                one at a time from the photo itself; there's no bulk delete. Your app lock stays set up. \
                This phone gets a brand-new Fernlet identity, so friends' phones won't recognize it: \
                you'll need to add each other again in person, and anyone you blocked will no longer be \
                blocked — block them again if you meet.
                """,
            comment: "Third paragraph of the delete-everything dialog: exactly what survives the wipe, and the consequences of the new identity. Every clause here is load-bearing — see the code comment above it before changing any of them."
        ))
        paragraphs.append(healthParagraph(for: healthSamples))
        return paragraphs.joined(separator: "\n\n")
    }

    /// The closing Apple Health paragraph, one per ``HealthSampleOffer`` state.
    ///
    /// The toggle-off wording is the point of the split. The master switch being off does NOT retract
    /// what Fernlet already wrote, and the old copy — "turn Health back on to let Fernlet remove it" —
    /// sent that user to a switch they had deliberately turned off, for a deletion the app can perform
    /// without it. It now says that anything written before is still there and that Fernlet can still
    /// delete it, while naming the one case where it can't: share access revoked in the Health app,
    /// which the wipe reports as an incomplete store rather than swallowing.
    ///
    /// "Anything Fernlet wrote", never "the entries Fernlet wrote": the ledger behind this state records
    /// that a PROMPT was shown, not that a sample was written, so a user who was prompted and denied
    /// gets the offer with nothing behind it. The hedge is what keeps that dialog true.
    ///
    /// The no-record wording stays a hedge ("no record of writing"), never "Fernlet has never written
    /// anything": the ledger errs toward forgetting — an unreadable row reads as never-requested — so a
    /// flat denial would be the one sentence here that the code cannot back up.
    private static func healthParagraph(for offer: HealthSampleOffer) -> String {
        switch offer {
        case .integrationOn:
            return String(
                localized: "deleteAll.health.integrationOn",
                defaultValue: """
                    Fernlet can also delete the entries it wrote to Apple Health. It can only ever \
                    delete its own — everything else in Apple Health is yours to delete in the Health app.
                    """,
                comment: "Health paragraph of the delete-everything dialog when the Health integration is on."
            )
        case .integrationOff:
            return String(
                localized: "deleteAll.health.integrationOff",
                defaultValue: """
                    Health is turned off in Fernlet, but anything Fernlet wrote to Apple Health before \
                    that is still in Apple Health, and Fernlet can still delete it — you don't have to \
                    turn Health back on. It can only ever delete its own; everything else in Apple \
                    Health is yours to delete in the Health app. If you've taken Fernlet's Health \
                    access away since, it will say so instead of claiming it's gone.
                    """,
                comment: "Health paragraph of the delete-everything dialog when the Health integration is off but Fernlet previously wrote samples."
            )
        case .nothingAuthored:
            return String(
                localized: "deleteAll.health.nothingAuthored",
                defaultValue: """
                    Fernlet has no record of writing anything to Apple Health, so it isn't offering to \
                    delete from there. If it wrote entries on an earlier install, turn Health back on to \
                    let Fernlet remove them, or delete them yourself in the Health app.
                    """,
                comment: "Health paragraph of the delete-everything dialog when Fernlet has no record of authoring any Health samples."
            )
        }
    }

    /// Shown when a wipe came back incomplete. Naming the store that failed is the point: "something went
    /// wrong" would leave the user unable to tell whether their journal is gone.
    ///
    /// The closing line deliberately does NOT promise that retrying fixes everything, and does not say
    /// the leftovers are "on your device". Both were true when every store was local; "hearts parked in
    /// iCloud" is neither — those records sit on a CloudKit public database, and once the wipe cleared
    /// the outbox the record names needed to delete them are gone, so a retry cannot reach them.
    ///
    /// They do NOT age out on their own. `HeartDropOutbox.entryLifetime` (14 days) is the SENDER's
    /// local outbox prune interval, not a server-side expiry, and on this path the wipe has already
    /// emptied that outbox — so the cleanup that would have deleted them can never run. The records
    /// remain sealed, unreadable ciphertext not linked to the user by name, which is what makes the
    /// residual acceptable rather than harmless. Privacy-Policy.md §12 states it the same way; do not
    /// re-introduce an auto-expiry claim here without changing the mechanism first.
    static func failureMessage(for outcome: FernletStore.DeleteAllOutcome) -> String {
        // The sibling assembled body, and it had zero `String(localized:)` — the same gap review
        // T2-1 closed in `message(…)` next door. The store list stays an argument: it is built from
        // store NAMES, each drawn through `DeleteAllStoreNames` (the names themselves are frozen
        // tokens), and joined with `ListFormatter.localizedString(byJoining:)`, which already
        // applies the locale's own list conjunction.
        String(
            localized: "deleteAll.failure",
            defaultValue: """
                Fernlet deleted everything it could, but couldn't finish: \
                \(ListFormatter.localizedString(byJoining: outcome.incompleteStores.map(DeleteAllStoreNames.displayName(for:)))). \
                Anything named there may still exist. Trying again can help for anything still on this phone.
                """,
            comment: "Shown when a delete-everything wipe came back incomplete. The argument is the list of stores that failed. Deliberately does NOT promise a retry fixes everything — records already gone from the outbox cannot be reached again."
        )
    }
}

/// The names the delete-everything failure alert draws for the stores a wipe could not finish.
///
/// `FernletStore.DeleteAllOutcome.incompleteStores` holds frozen English store NAMES, and they are
/// tokens: the funnel compares them (`contains("your encrypted iCloud backup")`) and dedupes them, and
/// the wipe suites assert them by spelling. So they never localize — this is their display half, an
/// exact match on each frozen name for its `deleteAll.store.*` catalog key (the house shape of
/// `StoredWorkoutName`). A name this build does not know draws as itself, so a store added later
/// still names itself rather than vanishing from the alert; `DeleteAllDataTests` pins that every name
/// the funnel writes has an entry here. A display default normally repeats its frozen name; the two
/// "session" names draw "hangout" (the wording a person reads changed on 2026-11-27, the names did
/// not), and the same suite pins those two by their wording. `nonisolated`: a pure lookup over
/// `Sendable` resources.
nonisolated enum DeleteAllStoreNames {
    /// Every frozen store name the wipe funnel writes, keyed to its display resource.
    static let names: [String: LocalizedStringResource] = [
        "your day history": LocalizedStringResource(
            "deleteAll.store.dayHistory", defaultValue: "your day history",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "leftover traces in your local records": LocalizedStringResource(
            "deleteAll.store.leftoverLocalTraces", defaultValue: "leftover traces in your local records",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your storage settings": LocalizedStringResource(
            "deleteAll.store.storageSettings", defaultValue: "your storage settings",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your encrypted iCloud backup": LocalizedStringResource(
            "deleteAll.store.encryptedICloudBackup", defaultValue: "your encrypted iCloud backup",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your iCloud copy": LocalizedStringResource(
            "deleteAll.store.iCloudCopy", defaultValue: "your iCloud copy",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your cycle history": LocalizedStringResource(
            "deleteAll.store.cycleHistory", defaultValue: "your cycle history",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your intimate logs": LocalizedStringResource(
            "deleteAll.store.intimateLogs", defaultValue: "your intimate logs",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your journal entries": LocalizedStringResource(
            "deleteAll.store.journalEntries", defaultValue: "your journal entries",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your Apple Health entries (Fernlet's Health access is turned off — remove them in the Health app)": LocalizedStringResource(
            "deleteAll.store.appleHealthEntriesAccessOff", defaultValue: "your Apple Health entries (Fernlet's Health access is turned off — remove them in the Health app)",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your Apple Health entries": LocalizedStringResource(
            "deleteAll.store.appleHealthEntries", defaultValue: "your Apple Health entries",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "meal photos": LocalizedStringResource(
            "deleteAll.store.mealPhotos", defaultValue: "meal photos",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "progress photos": LocalizedStringResource(
            "deleteAll.store.progressPhotos", defaultValue: "progress photos",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "recipe photos": LocalizedStringResource(
            "deleteAll.store.recipePhotos", defaultValue: "recipe photos",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "session photos you hadn't chosen yet": LocalizedStringResource(
            "deleteAll.store.unchosenSessionPhotos", defaultValue: "hangout photos you hadn't chosen yet",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "photos from the camera on your own": LocalizedStringResource(
            "deleteAll.store.soloCameraPhotos", defaultValue: "photos from the camera on your own",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "photos from road trips": LocalizedStringResource(
            "deleteAll.store.roadTripPhotos", defaultValue: "photos from road trips",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name. The photos taken on road trips with friends, theirs included"),
        "shared recipe inbox": LocalizedStringResource(
            "deleteAll.store.sharedRecipeInbox", defaultValue: "shared recipe inbox",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "Messages import inbox": LocalizedStringResource(
            "deleteAll.store.messagesImportInbox", defaultValue: "Messages import inbox",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your exported data file": LocalizedStringResource(
            "deleteAll.store.exportedDataFile", defaultValue: "your exported data file",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "widget data": LocalizedStringResource(
            "deleteAll.store.widgetData", defaultValue: "widget data",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "Messages catalog": LocalizedStringResource(
            "deleteAll.store.messagesCatalog", defaultValue: "Messages catalog",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your Apple Health permission history": LocalizedStringResource(
            "deleteAll.store.appleHealthPermissionHistory", defaultValue: "your Apple Health permission history",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "AI activity log": LocalizedStringResource(
            "deleteAll.store.aiActivityLog", defaultValue: "AI activity log",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your nearby-friends identity": LocalizedStringResource(
            "deleteAll.store.nearbyFriendsIdentity", defaultValue: "your nearby-friends identity",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "nearby designer bans": LocalizedStringResource(
            "deleteAll.store.nearbyDesignerBans", defaultValue: "nearby designer bans",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "hearts parked in iCloud": LocalizedStringResource(
            "deleteAll.store.heartsParkedInICloud", defaultValue: "hearts parked in iCloud",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your nearby-friends session state": LocalizedStringResource(
            "deleteAll.store.nearbyFriendsSessionState", defaultValue: "your nearby-friends hangout state",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your nearby-friends delivery state": LocalizedStringResource(
            "deleteAll.store.nearbyFriendsDeliveryState", defaultValue: "your nearby-friends delivery state",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your saved recipes": LocalizedStringResource(
            "deleteAll.store.savedRecipes", defaultValue: "your saved recipes",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your custom items": LocalizedStringResource(
            "deleteAll.store.customItems", defaultValue: "your custom items",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your coins": LocalizedStringResource(
            "deleteAll.store.coins", defaultValue: "your coins",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your milestone history": LocalizedStringResource(
            "deleteAll.store.milestoneHistory", defaultValue: "your milestone history",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your exchange import history": LocalizedStringResource(
            "deleteAll.store.exchangeImportHistory", defaultValue: "your exchange import history",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your body-signals baseline": LocalizedStringResource(
            "deleteAll.store.bodySignalsBaseline", defaultValue: "your body-signals baseline",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your cached Apple Health readings": LocalizedStringResource(
            "deleteAll.store.cachedAppleHealthReadings", defaultValue: "your cached Apple Health readings",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your day summaries": LocalizedStringResource(
            "deleteAll.store.daySummaries", defaultValue: "your day summaries",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your map history": LocalizedStringResource(
            "deleteAll.store.mapHistory", defaultValue: "your map history",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. The World map's record of where the person has been (its uncovered fog). Keep it lowercase unless it is a name."),
        "your downloaded maps": LocalizedStringResource(
            "deleteAll.store.downloadedMaps", defaultValue: "your downloaded maps",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. The detailed map regions downloaded to this iPhone. Keep it lowercase unless it is a name."),
        "your Worry Box notes": LocalizedStringResource(
            "deleteAll.store.worryBoxNotes", defaultValue: "your Worry Box notes",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
        "your private memories": LocalizedStringResource(
            "deleteAll.store.privateMemories", defaultValue: "your private memories",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. The Core memories the person chose to keep private. Keep it lowercase unless it is a name."),
        "your sealed store": LocalizedStringResource(
            "deleteAll.store.sealedStore", defaultValue: "your sealed store",
            comment: "Delete everything, the failure alert: one item in the list of what could not be deleted, read mid-sentence after 'couldn't finish:'. Keep it lowercase unless it is a name."),
    ]

    /// The localized name for the frozen store name `token`, or `token` itself for one this build
    /// has no entry for.
    static func displayName(for token: String) -> String {
        guard let resource = names[token] else { return token }
        return AddressedCopy.plain(resource)
    }
}

/// A full-screen busy overlay shown while the "delete everything" wipe runs.
///
/// The wipe is multi-second (CloudKit + HealthKit deletes) and the destructive alert dismisses the
/// moment the user confirms, so without this the screen stays fully interactive: a second tap could
/// interleave a second wipe, or the user could log new data into a store mid-deletion. The dimmed
/// layer swallows taps; the caller (``SettingsSheet`` or ``PrivacyDataSettingsView``) also disables
/// the delete button and blocks dismissal while it is up.
struct DeletingEverythingOverlay: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.20).ignoresSafeArea()
            // The framed busy card with its pixel spinner (`b3-deleting`). The spinner is hidden,
            // not labelled: "Deleting everything…" is the label, and this overlay is the app's most
            // consequential busy state — the one place a doubled or empty utterance is least welcome.
            SettingsBusyCard(text: "Deleting everything…")
        }
        .accessibilityIdentifier("deleteAll.spinner")
        // T1-4: dims and swallows taps over the settings rows behind it, but was transparent to
        // VoiceOver/Switch Control — a blind user could keep flipping the iCloud toggle, the sealed
        // backup switches or the Health master switch mid-wipe. `.isModal` is this overlay's half;
        // the caller hides the covered content (`SettingsSheet`, `PrivacyDataSettingsView`).
        .accessibilityAddTraits(.isModal)
    }
}
