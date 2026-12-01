# iCloud account switch — plan (2026-11-30)

Two risks from the state-machine map (page CXFJn4RDMy8vcfc2CKRbwZ) are about a phone that changes
iCloud account (Settings → sign out, sign in with a different Apple ID) while Fernlet uses iCloud.
Neither is fixed yet: both need a test on a real phone first, because the simulator can't switch
Apple IDs, and Core Data's mirror behaviour on a switch isn't documented clearly enough to code
against. This page is the plan for each.

- `persistence-icloud-reload#2` — the synced Core Data store under a new account.
- `own-photo-backup#2` — the photo backup's bookkeeping, which is kept per phone, not per account.

Both lean on one shared piece: an **account tag**.

## The account tag (shared)

`FileManager.default.ubiquityIdentityToken` is an opaque value that changes when the signed-in
iCloud account changes, and is nil when signed out. Apple's guidance is to archive it and compare.
It needs no network and no CloudKit call.

- Store `SHA-256(NSKeyedArchiver data of the token)`, first 16 bytes, hex, as
  `fernlet.iCloud.accountTag` in `UserDefaults.standard`. It is device-local, never synced, and not
  a secret: it can't be reversed into an Apple ID. Add it to `Docs/PrivacyWipeCoverage.md` as wiped
  by Delete everything.
- Read it at launch and on `NSUbiquityIdentityDidChange`. FernletApp already observes that
  notification (`readyContent(store:)` → `reloadPersistenceForICloudAccountChange()`).
- Three outcomes: **same** account, **signed out** (token nil), **different** account (both tags
  present and different). Only "different" needs anything new. Signed out behaves as today.

## 1. The synced store under a new account (`persistence-icloud-reload#2`)

**Today.** On an account change with sync on, the app reloads the stack.
`PersistenceController.configure` attaches CloudKit again because a token is present, and the same
local SQLite file is mirrored under the new Apple ID. What `NSPersistentCloudKitContainer` then
does with rows the old account mirrored isn't something this code decides. It may purge them, keep
them, or export them into the new account. The last would put one person's health log in another
person's iCloud.

**Device test first** (two Apple IDs, A and B, on a test phone, with a build that logs row counts):

1. Sync on under A. Log a meal and a journal entry. Wait for export: the CloudKit console shows the
   rows in A.
2. Sign out of A in Settings. Open Fernlet. Record the local day rows and blob, and any mirror
   events in the audit log.
3. Sign in as B. Open Fernlet. Record local rows again, and check B's private database in the
   console. Did A's rows arrive in B?
4. Repeat with Fernlet killed during the switch, and with Fernlet in the foreground during it.
5. Switch back to A. Do A's rows come back down, duplicated or not?

**Fix, decided by what step 3 shows.** Owner calls are marked ⚑.

- If Core Data **exports A's rows into B**: before the reload that would attach CloudKit under a
  *different* tag, don't attach. Load local-only (sync stays chosen but not running) and show a
  note on Privacy & data. Draft: "This iPhone is now signed in to a different iCloud account.
  Fernlet has paused syncing so your data doesn't move between accounts." Offer two choices. ⚑
  - Sync this iPhone's Fernlet data to this account.
  - Keep it on this iPhone only (turns sync off and records the old account's copy as kept).
- If Core Data **purges A's rows locally**: the phone's data vanishes when B signs in, though it
  is safe in A's iCloud. Same pause, so nothing is purged before the person chooses, plus a line
  that A's copy is still in A's iCloud. ⚑
- If Core Data **keeps A's rows and exports nothing**: no change to sync. Still record the tag, so
  later work (below) can key on it.

**Tests that can pin it without a device.** A pure `AccountSwitchGate.decide(storedTag:currentTag:syncChosen:)`
→ `.attach` / `.pauseForChoice` / `.localOnly`. `PersistenceController` takes the decision as an
input to `reloadLatest`. The gate is unit-tested; the reload is tested by the existing in-memory
path.

## 2. Photo-backup bookkeeping per account (`own-photo-backup#2`)

**Today.** The upload ledger (`OwnPhotoUploadLedger`), the repair ledger
(`OwnPhotoRestoreRepairLedger`), the commit proof (`OwnPhotoEscrowCommitLedger`), the photo
generation marks (`SealedBackupGenerationStore`, photo namespace) and the format latch
(`SealedPhotoBackupMigrationLatch`) all live in `UserDefaults` with no account. After a switch to
B, the phone believes it already uploaded, so a full restore of B's set is never planned
(`fullRestorePlan` treats "uploaded before" as "not a new phone"). A's generation marks can also
make B's own first backup look like a rollback. The Sealed backup v2 bookkeeping
(`SealedBackupBookkeeping`) has the same shape.

**Plan.**

1. Write the account tag beside the photo ledgers at every manifest commit
   (`fernlet.sealedPhoto.accountTag`), and beside the v2 bookkeeping at every head commit.
2. At the start of every pass (`OwnPhotoBackupCoordinator.synchronize`, `synchronizeFullyVerified`,
   and the v2 engine's pass), compare the stored tag with the current one:
   - **Same:** carry on.
   - **Signed out:** the pass already fails its CloudKit calls; no bookkeeping change.
   - **Different:** before any CloudKit call, reset exactly what teardown resets today for the photo
     route (the upload, repair and commit ledgers, the photo generation namespace and the latch),
     *without* deleting anything in either account. Then record the new tag. The phone now reads
     as a new device for B: it restores B's set around its own photos (bug confirmation
     2026-10-15 §2 already supports a non-empty corpus).
3. ⚑ **Owner call: upload to B automatically?** After the reset, the next pass would also upload
   this phone's photos into B, because the switch is per phone and still on. Options:
   - (a) Upload: the switch means "back up my photos to my iCloud", whoever that is.
   - (b) Hold the upload and show "Your photo backup is on, but this iPhone is now signed in to a
     different iCloud account. Back up your photos to this account?" with Back up / Turn off.
   - Recommendation: (b), because an account switch is often a family hand-down or a shared phone.
4. The escrow key is a separate question, and only a note here: photos are sealed under the
   escrow key that iCloud Keychain syncs per account. Under B the phone may hold A's key only. The
   restore then reads `notRecognized`, and the existing recovery-code path covers it.

**Tests without a device.** Inject the account tag (a closure, as `identityFactory` and
`cloudFactory` are injected). Cover: same tag, no reset; different tag, ledgers reset and nothing
deleted in the mock database; a restore into a non-empty corpus runs after the reset; the hold in
(b), if chosen, uploads nothing.

**Phone check owed after building:** switch A → B → A with the photo backup on, counting records
per account in the CloudKit console.
