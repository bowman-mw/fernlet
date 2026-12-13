# ``PrivateMediaStore``

At-rest AES-256-GCM-sealed photo storage for Fernlet's most personal images — friends' shared photos, session photos nobody has chosen yet, photos from the disposable camera used on your own, meal photos, and gym progress (body) photos.

## Overview

PrivateMediaStore is one of Fernlet's sealed Layer-3 "S3" stores: the on-device home for photo
bytes that must never sit on disk in the clear and must never be reachable by the walled modules.
It holds four kinds of media, each with its own store type but one shared at-rest scheme:

- ``PrivateMediaStore`` — the friend **photowall cache**: photos peers share over the proximity
  mesh, owned by the session photos (`MeshSessionPhotos`) in `FernletSocial`. Because its input is
  peer-supplied, this
  store carries the decompression-bomb defenses (a byte cap plus an ImageIO pixel-bounds check,
  ``PrivateMediaStore/isWithinSafePixelBounds(_:)``, that never decodes the full bitmap).
  ``PrivateMediaStore/commitKept(_:onto:)`` is the per-photo keep commit a review answer uses: it
  reports exactly which photos landed (see "The pending session-photo corpus" below).
- ``PendingSessionPhotoStore`` — the **pending corpus**: session photos (taken here or received
  from a peer) held from the moment they exist until the person answers the review, and never on
  the wall before that. Its own directory, its own device-bound key, excluded from the device
  backup. It shares the wall's file machinery (bomb checks, thumbnails, orphan sweep) through the
  internal `FriendPhotoCorpusFiles`, so those exist once.
- ``SoloCameraPhotoStore`` (World build, owner 2026-10-24) — the **solo camera corpus**: photos
  from the disposable camera used on your own, ten a day, sealed the moment they are taken and held
  until the companion's sleep. Built on the pending corpus's pattern and custody (its own directory,
  its own born-device-bound key, excluded from backup, never escrowed); see "The solo camera
  corpus" below.
- ``RoadTripPhotoStore`` (World build, road trip mode PR 3, owner-approved 2026-11-10) — the **trip roll**:
  the photos this iPhone took during a road trip and the trip photos friends handed over at a catch-up, up
  to 30 per person per trip, shown at once. Sealed under the solo camera's device-bound row in its own
  three domains; see "The road trip corpus" below.
- ``MealPhotoStore`` — the user's **own photos**, keyed by caller-owned ids: meal photos
  (referenced from `Meal.photoID`) and, in a second instance, recipe photos keyed by recipe id.
  Photos are normalized on the way in (ImageIO thumbnail-path downscale to a bounded JPEG, so a
  48 MP camera original is bounded rather than rejected) and sealed before they touch disk.
- ``ProgressPhotoStore`` — the **gym progress-photo timeline** (Move tab). Composition, not
  duplication: bytes go through an inner ``MealPhotoStore``; this store adds the one thing
  progress photos otherwise lack — a dated, captioned index (``ProgressPhotoRecord`` entries) —
  and seals that index too, because a body-photo timeline's dates and notes are as personal as
  the pictures.

All three seal under a symmetric key supplied by ``PrivateMediaKeyProviding``, whose production
conformer ``KeychainPrivateMediaKeyProvider`` mints a random 256-bit key per
``KeychainPrivateMediaKeyProvider/Role`` and stores it in a fixed keychain row. The seal /
open / seal-then-write mechanics are one internal extension on that protocol (`gcmSeal`,
`gcmOpen`, `sealAndWrite` in `MediaAtRestCrypto.swift`) which all three stores call, replacing a
hand-rolled copy per store; the helpers are deliberately policy-free, so each store's fail-closed
decision stays at its own call site. Note this module does NOT use `FernletCrypto`/ColumnCrypto:
it seals via CryptoKit directly with its own keychain key. `UIImage` helpers for outbound
friend-photo sizing round out the module.

### Four media keys, not one (security-hardening Phase 5; the pending row 2026-09-30; the solo-camera row 2026-10-24)

There used to be exactly one media key behind all four corpora, deliberately backup-restorable, so
the user's own meal and body photos were readable by anyone who could restore the device backup.
Phase 5 splits custody in two while leaving the friend wall byte-for-byte alone:

| Role | Keychain account | Custody | Corpora |
| --- | --- | --- | --- |
| ``KeychainPrivateMediaKeyProvider/Role/friendWall`` | `…private-media.contentKey` (original) | `AfterFirstUnlock`, non-sync — **backup-restorable, permanently** | the friend photowall cache |
| ``KeychainPrivateMediaKeyProvider/Role/ownPhotos`` | `…private-media.ownContentKey` (new) | minted `AfterFirstUnlock`, **re-bound in place to `AfterFirstUnlockThisDeviceOnly`** once its gate holds (step 5c) | meal, recipe, progress bytes + the progress index |
| ``KeychainPrivateMediaKeyProvider/Role/pendingSessionPhotos`` | `…private-media.pendingContentKey` (2026-09-30) | **born `AfterFirstUnlockThisDeviceOnly`**, non-sync — no gate, because nothing pending is escrowed or meant to travel | the pending corpus: held photos, thumbnails, and its index |
| ``KeychainPrivateMediaKeyProvider/Role/soloCameraPhotos`` | `…private-media.soloCameraContentKey` (World build, 2026-10-24) | **born `AfterFirstUnlockThisDeviceOnly`**, non-sync — the pending row's custody, for the pending row's reason | the solo camera corpus: photos, thumbnails, and its index (with the day's film count); since road trip mode PR 3 also the road trip corpus, under its own purposes |

The wall keeps the original row precisely so nothing about it changes: no re-encryption, no
migration, and the survives-delete-all / never-deleted-by-wipe properties hold verbatim. The
`ownPhotos` row is the one that becomes device-bound, which is what makes bulk file + keychain
theft of the user's own photos worthless off-device.

One piece carries the on-disk half of that split, in `OwnPhotoCorpusLayout.swift`:

- ``OwnPhotoCorpusLayout`` — the on-disk names of the own corpora, in one place, because a name that
  drifted would silently leave a corpus unswept (and therefore still backup-restorable) without
  failing any build. ``OwnPhotoSealedLocations`` is the value it hands to whatever walks them.

**There were three, and the other two were retired at the close of the crypto standardization
round** (owner decision, 2026-08-29; `Docs/Plan-Crypto-Standardization-2026-08-27.md`).
`OwnPhotoKeyMigrator` was the eager, idempotent, crash-safe re-seal pass that moved own files off
the shared friend-wall key, and `OwnPhotoMigrationLatch` was its persisted proof — half of
``OwnPhotoKeyBinder``'s irreversible binding gate. Phase 3 deleted `MediaAtRestCrypto`'s unmarked
at-rest read, which did two things at once: it left that pass with no input any shipping writer can
produce (every file the pre-split key ever sealed predates the `FMA2` marker, so none of them opens
any more), and it silently NARROWED what the latch attested, because a pre-split file became
`unopenable` residue — a bucket deliberately outside `isClean`, so a pass over a corpus of them
latched regardless. Rather than keep a healer that could no longer heal and a proof that no longer
proved what its name said, both went, and ``MediaAtRestFormatMigrator``'s latch inherited the gate
half. See ``OwnPhotoKeyBinder`` for exactly what the replacement does and does not preserve, and
`OwnPhotoKeyBindingTests.aWallKeySealedOwnFileNoLongerBlocksTheGateAndIsLostAcrossTheFlip` for the
one thing it costs, pinned rather than left as a surprise.

Until the key is bound, the own read paths (``MealPhotoStore`` and ``ProgressPhotoStore``, via an injected `legacyKeyProvider`) **dual-open**: own key first, then the pre-split key, re-sealing under the own key on access. That fallback only ever trusts bytes that GCM-open under a key this app owns, so it is not a widening of the legacy-plaintext rule below — plaintext is still refused exactly where it was before. Since Phase 3 it reaches only files carrying the `FMA2` marker, which in practice means it no longer recovers anything: every file the pre-split key actually sealed predates the marker. Those photos are unopenable — a consequence of the deletion recorded here rather than left to be rediscovered. Dropping the fallback is the BINDING's decision (``OwnPhotoKeyBinder``) and not a read path's, which is why it is still wired.

Where that KEY migration used to sit, the **format** migration now stands alone: ``MediaAtRestFormatMigrator`` (crypto-standardization Phase 2.3, cut back by Phase 3) — a `FormatMigrator` conformer on the same shared `FernletCrypto` contract. It ran second, after the key pass, under an ordering contract that no longer has two sides; it now runs FIRST in the launch task, and the binder follows it, because ``OwnPhotoKeyBinder``'s first gate half reads this pass's latch. **Phase 3 deleted `gcmOpen`'s legacy-read branch, and the migrator's ciphertext conversion went with it**: an unmarked box has no reader left, so re-sealing one is not a thing that can be attempted, and the pass now classifies it into ``MediaAtRestFormatMigrationResult/unopenableUnprefixed`` and leaves it byte-identical forever (non-blocking — a latch that waited for that count to fall would wait forever). What it still converts is the **pre-sealing plaintext JPEG** generation, exactly where the read paths' upgrade branches exist (meal corpus, wall photos, wall thumbnails) — a generation that never went near the deleted branch and is the more urgent one anyway, since those bytes are photographs sitting on disk in the clear. Classification goes through ``MediaAtRestFormatCensus``'s own shared classifier, so the counter and the converter can never disagree about what a blob is, and every seal goes through the existing `sealAndWrite` path binding the existing per-location purposes — no new purpose, no new crypto call shape, and nothing is ever deleted. ``MediaAtRestFormatMigrationResult/refusedPlaintext`` (parseable plaintext the pass refuses to seal, in the born-sealed corpora where sealing would be laundering) is the other non-blocking bucket. The two mutable index manifests are no longer writable by this pass at all — neither sits inside a plaintext-eligible directory — so the compare-before-write guard that bounded their stale-write race went with the arm it guarded; they are still enumerated and classified, simply never replaced.

### The pending session-photo corpus

Session photos never touch the wall until the person chooses them (owner decision, 2026-09-30:
"None of the photos should be saved to the camera roll until this selection has been made").
``PendingSessionPhotoStore`` holds them in the meantime, under
`<proximitySupportDirectory>/PendingSessionPhotos/` (`Photos/`, `Thumbnails/`,
`PendingSessionPhotoIndex.sealed` — frozen names), and its sealed ``PendingSessionPhotoIndex`` is
the durable truth a review is rebuilt from after a process kill. The store is built for one owner,
`FernletSocial`'s session photos (`MeshSessionPhotos`), which keep the in-memory mirror and pass it
into every write.

- **Why not the wall with a flag.** The wall's index is its file manifest with a FIFO cap (a
  pending photo could evict a kept one, or be evicted unseen), every wall reader would need a
  filter, the wall key and files are backup-restorable by product decision, and delete-all keeps
  the wall. None of that is right for photos nobody chose. A subdirectory, not siblings of
  `MeshPhotos/`, because each store sweeps orphans by directory.
- **Identity is split.** Dedup and tombstones key on ``HeldPhotoKey`` — the origin fingerprint AND
  the origin's item id — because an item id alone is published to the whole roster before delivery
  and a member can mint an item reusing another's. Files, the review selection and the wall use the
  held photo's LOCAL id (`payload.id`), which the owner mints fresh on a collision, so two origins'
  same-id photos coexist. The store refuses a hold that would reuse another held photo's local id.
- **Answers are tombstoned, not recorded.** ``PendingSessionPhotoStore/commitAnswers(_:in:now:)``
  removes answered photos and writes an ``AnsweredSessionPhoto`` per key in ONE sealed index write,
  sweeping files only after it commits. A tombstone lives 24 h (well past the latest instant a
  routed copy can still arrive) and records no verdict. Capped at 1024; past it the
  soonest-expiring goes, whose worst case is a re-OFFER, never a silent keep.
- **No timer, ever.** A held photo leaves only through an answer, the duress silent wipe (its
  crypto-erase, then ``PendingSessionPhotoStore/purgeAll()``), or an index whose AEAD open fails under a
  present key. Delete Everything is not on the list: the photos stay waiting (owner, 2026-12-01).
  `heldAt` orders the review and is never an expiry. The 200-photo cap is a refusal
  (``PendingSessionPhotoStore/Hold/full``), never an eviction.
- **A read says why it failed.** ``PendingSessionPhotoStore/readImage(for:)`` answers
  ``PendingSessionPhotoStore/HeldImageRead/gone`` only for bytes that can never open again (the
  file is missing, or it does not open under a present key) and
  ``PendingSessionPhotoStore/HeldImageRead/unavailable`` for a read that may succeed later (no key
  right now, a file that exists and cannot be read). The owner removes a photo the person chose to
  keep only when it is gone; an unavailable one stays held for the retry.
- **Deferral versus purge.** An index that exists but cannot be read (no key, a file read error) is
  deferred and never written over. A present key that does not OPEN it purges the corpus at once —
  unlike the wall, because an unopenable pending file is corruption or a duress-swept key and has
  nothing to preserve. A file that opens but is not this build's `schemaVersion` (an older TestFlight
  build over a newer one) is deferred as ``PendingSessionPhotoStore/Deferral/unsupportedFormat``:
  never written, never purged.
- **Outside the format census and migrator, on purpose.** ``MediaAtRestFormatCensus`` and
  ``MediaAtRestFormatMigrator`` do not walk `PendingSessionPhotos/`: it is born sealed in the
  current `FMA2` format by its only writer, it is ephemeral, and nothing in it predates the format.
  It is not an unswept location.
- **The friend offer beside them.** `PendingFriendOffer.sealed` holds a ``SessionFriendOffer``: who an
  ended hangout's "keep as friends" question may still ask about (owner, 2026-12-01, Q5). Same
  directory, key and backup exclusion, its own AEAD purpose, its own rules: 7 days from the hangout's
  end (``SessionFriendOffer/lifetime``), at most 64 people, erased from the file on the load that finds
  them expired, and a record that does not open or decode is REMOVED
  (``PendingSessionPhotoStore/FriendOfferLoad/unusable(removed:)``), never kept for another build: an
  unanswered question is not worth keys left on disk past a date nobody can read. Only a file that
  cannot be read yet is deferred.
- **Delete-all and duress.** Delete Everything keeps the photos and their key row, drops the tombstones
  (``PendingSessionPhotoStore/forgetAnswers(in:)``) and removes the friend offer
  (``PendingSessionPhotoStore/removeFriendOffer()``, keyless); with no photo held the owner removes the
  whole directory (``PendingSessionPhotoStore/purgeAll()``, keyless). The duress silent wipe sweeps the whole `com.fernlet.private-media` service,
  so the pending row goes with it; a kill before the purge leaves files that the next load finds
  unopenable under the freshly minted key, and removes.

The wall side of the answer is ``PrivateMediaStore/commitKept(_:onto:)``, the only wall write a
keep uses. ``PrivateMediaStore/save(_:)`` cannot say whether a given photo is on the wall (it skips
refused or unsealable bytes, only audits a failed image write, and trims by a peer-signed
`addedAt`), so `commitKept` reports ``PrivateMediaStore/WallKeepResult/keptOnWall`` — ids whose
sealed bytes landed AND that the committed index names — makes room only by evicting photos already
on the wall, and removes its own files if the index write fails. It also returns
``PrivateMediaStore/WallKeepResult/committedWall``, the wall exactly as the committed index names
it: the owner REPLACES its in-memory wall with that list and never inserts the kept photos into its
old one, because only the store knows which wall photos the keep evicted, and a mirror that still
names an evicted photo (or misses a survivor) makes the owner's next full-index save sweep a photo
nobody chose to lose. A photo reaches the wall only by
being re-sealed under the wall key through that path: pending and wall bytes use different keys and
different AEAD purposes, so no file can be moved between corpora.

Both indexes read back by construction. `FriendPhotoSessionMetadata` is a wire type whose DECODER
refuses more than `FriendPhotoLimits.maxParticipants` participants while its synthesized encoder
bounds nothing, and a local session's list is unbounded at its source; one such entry used to make
a whole index undecodable (the wall then read as unrecoverable, the pending corpus as deferred for
good). Every entry is cut to that bound as it is written, and each store decodes its encoded index
back before sealing it, refusing a write that would not read — the previous file stays.

The wall's ``PrivateMediaStore/loadIndex()`` also treats an index file that EXISTS but cannot be
read as ``PrivateMediaStore/IndexLoad/deferred``, never as an empty wall: the key row is
`AfterFirstUnlock` while the file is `.completeFileProtection`, so a locked background launch has
the key and still cannot read the file, and an empty read there let the next save sweep every kept
photo. An index that a PRESENT key still cannot open is the opposite case,
``PrivateMediaStore/IndexLoad/unrecoverable``: nothing can ever name its photo files again, so the read
sweeps them at once (2026-10-17), as the pending corpus already purges in the same case, rather than
leaving sealed friend photos on disk, and in device backups, until some later save happens to sweep them.

### The solo camera corpus (World build)

The disposable camera opened with no session (owner, 2026-10-24: "I think the photos can be saved in
the friend area") keeps its photos in ``SoloCameraPhotoStore``, under
`<proximitySupportDirectory>/SoloCameraPhotos/` (`Photos/`, `Thumbnails/`, `SoloCameraIndex.sealed`
— frozen names). There is no review and no Develop step: a shot is sealed the moment it is taken.

- **Why not an own-photo corpus.** The own corpora are minted under a backup-restorable key that is
  escrowed once its gate holds, and ``OwnPhotoCorpusLayout``'s fixed location set feeds the format
  pass, the census and the binding gate — widening it for a born-sealed corpus with no legacy
  generation would only add risk. The owner asked for device-only, so the corpus takes the pending
  corpus's custody instead: its own born-device-bound row, a directory excluded from the backup,
  never escrowed, synced, exported or handed to the AI.
- **The film lives in the sealed index.** ``SoloCameraIndex/film`` counts the shots of one local day
  (``SoloCameraFilm``); ``SoloCameraPhotoStore/add(_:imageData:filmDay:dailyLimit:)`` checks and
  spends it in the same sealed write that adds the photo, against the index read afresh from disk.
  No `UserDefaults` key: the count is sealed, device-only and wiped with the photos.
- **Held, then shown.** Each ``SoloCameraPhoto`` carries `revealsAt`, fixed at capture by the app
  (the first time the companion falls asleep after the shot), and `revealedAt`, which
  ``SoloCameraPhotoStore/reveal(asOf:)`` stamps once the photo is due so it stays shown.
- **Fail-closed like the pending corpus.** Deferred when it cannot be read right now, purged only on
  an AEAD failure under a present key (which is how the duress wipe's crypto-erase ends), capped at
  ``SoloCameraPhotoStore/maxPhotos`` (a refusal, never an eviction).
- **Wipes.** ``SoloCameraPhotoStore/purgeAll()`` is the Delete everything leg; the duress silent
  wipe crypto-erases the row with the rest of the service; the recovery lock keeps it, as it keeps
  every sibling photo corpus. A decoy session never opens it (the app keeps a decoy's shots in
  memory).

### The road trip corpus (World build)

A road trip's photos (`Docs/World-RoadTrip-Spec.md` §2.7, owner-approved 2026-11-10) live in
``RoadTripPhotoStore``, under `<proximitySupportDirectory>/RoadTripPhotos/` (`Photos/`, `Thumbnails/`,
`RoadTripPhotoIndex.sealed` — frozen names): this iPhone's own shots on the trip's roll and the friends'
trip photos a catch-up handed over, each with its trip, its author (the member's stable id), its id on the
author's phone and its capture time (``RoadTripPhoto``).

- **The solo row, its own domains.** It takes the solo camera's custody — the same born-device-bound row,
  excluded from backup, never escrowed, synced, exported or handed to the AI — and the duress silent wipe's
  sweep of the service crypto-erases it with the solo corpus. Its bytes, thumbnails and index are sealed
  under `AEAD.privateRoadTripPhoto{Image,Thumbnail,Index}V1`, so nothing crosses between the two corpora.
- **Bounded and once.** ``RoadTripPhotoStore/add(_:imageData:perAuthor:perTrip:)`` refuses a photo past
  the app's per-person (30) or per-trip (150) bound, or ``RoadTripPhotoStore/maxPhotos`` in all, and a
  second copy of one author's photo (``RoadTripPhotoStore/Add/duplicate``): a transfer re-sent at a later
  catch-up lands once.
- **Hidden, not deleted.** "Hide from the map" is a flag in the sealed index
  (``RoadTripPhotoStore/setHidden(_:_:)``); it goes with the photos.
- **No place here.** Where a trip photo was taken is map data, kept in the map's vault (the app's
  `PhotoPlaceStore` over `road-trip-photo-places.bin`) and deleted with map history.
- **Wipes.** ``RoadTripPhotoStore/purgeAll()`` is the Delete everything leg (4f); the recovery lock keeps
  it, as it keeps every sibling photo corpus. A decoy session never opens it.

### The binding gate (step 5c)

``OwnPhotoKeyBinder`` decides whether the `ownPhotos` row may become device-bound, and performs the
flip. It is a **runtime gate, not a build-time constant**, and that is the design rather than an
unfinished version of one — both of its conditions are facts about this device at this moment:

1. ``MediaAtRestFormatMigrationLatch`` is set — this device walked every own-photo location and
   classified every file it found. Binding on a corpus nobody managed to look at turns any straggler
   into permanently unreadable bytes, with no error anywhere. (This half was `OwnPhotoMigrationLatch`
   until that pass was retired; the "I could not look" refusal — an unlistable directory, bytes that
   could not be READ, no own key — is preserved exactly, and what is not is spelled out at
   ``OwnPhotoKeyBinder``.)
2. The user has a sanctioned cross-device route — the own-photo escrow backup has actually
   **committed** a copy (``OwnPhotoKeyBinder/init(escrowRouteCommitted:defaults:)`` takes evidence
   that a manifest reached iCloud, never the bare preference: a switch flipped while offline or
   signed out is intent, and binding is irreversible), or ``OwnPhotoDeviceBindingConsent`` is
   recorded (Privacy & Data → "Lock photos to this device"). Binding before it silently deletes
   their only path onto a replacement phone.

``KeychainPrivateMediaKeyProvider/defaultDeviceBinding(for:)`` therefore stays backup-restorable for
both roles: it is the class a row is *minted* under, and a build-time `true` would bind on devices
failing either condition. The `deviceBound` mint mode is still what mints a *fresh* row bound, on a
device that has already passed the gate.

Two mechanics are load-bearing and easy to get wrong:

- The flip is an **in-place `SecItemUpdate`**
  (``KeychainPrivateMediaKeyProvider/bindOwnPhotoRowToThisDevice()``), never the module's usual
  delete-then-add store. A delete-then-add leaves an interval with no own-photos key on the device,
  and a crash or lock inside that interval destroys **every** own photo the user has.
- "Is it bound?" is read from the row's real `kSecAttrAccessible`
  (``OwnPhotoKeyBinder/isOwnPhotoKeyDeviceBound()``), never from a persisted flag. A cached flag
  rides the device backup onto a new phone that the device-bound row itself never reached, so the
  new device would drop its dual-open fallback on the strength of a belief that is false there.
  Absent or unreadable answers "not bound", which keeps the fallback — the safe direction.

Once bound, the app constructs the own stores with `legacyKeyProvider: nil` (`FernletStore` and
`OwnPhotoBackupCoordinator` must agree, and a test pins the biconditional). That drop is what makes
the binding mean anything. **Honest limit:** an encrypted device backup taken while the row was
still backup-restorable already carries the old key, so the binding protects backups taken *after*
the flip.

### The escrow seam (what makes device-binding survivable)

Device-binding the own key would otherwise mean "your photos die with the phone", so step 5b added
an opt-in **own-photo escrow backup** in the app target (`SealedPhotoBackupService` +
`OwnPhotoBackupCoordinator`): one AES-GCM-sealed CloudKit record per photo id under the user's
backup-escrow key, plus a sealed per-corpus manifest written last as the commit marker. This module
supplies only the local seam it needs, and each piece is shaped by a hazard:

- ``MealPhotoStore/storedPhotoIDs()`` — the corpus has no index of its own (ownership lives in
  `Meal.photoID` / the recipe id), so the directory IS the id set an upload must enumerate.
- ``MealPhotoStore/restoreSealedPhoto(_:forID:)`` (and ``ProgressPhotoStore/restoreSealedPhoto(_:forID:)``)
  — seals restored bytes **as-is**, skipping normalization. A second lossy re-encode would change
  the SHA-256 the manifest committed, and every later backup would then see the whole restored
  corpus as changed and re-upload it forever. Only ever hand it bytes that already authenticated
  under an escrow-sealed record.
- ``MealPhotoStore/isEmptyForRestore()`` / ``ProgressPhotoStore/isEmptyForRestore()`` — the
  per-corpus no-clobber gate, deliberately **file presence**, not "no ids I can parse": a corpus
  holding bytes this build cannot name is still in use. An unlistable directory reads as NOT empty
  (fail closed → no restore). The progress corpus additionally requires its index to be absent.
- ``ProgressPhotoStore/timelineIsUnreadable()`` / ``ProgressPhotoStore/startNewTimelineOverUnreadableIndex()``
  — a timeline index present but unopenable while a key IS available refuses every add (risk
  `progress-photo-index#1`); only the person's "Start a new timeline" (owner's pick 2026-12-01) moves
  the index into the corpus's ``OwnPhotoLegacyQuarantine`` — never a delete — so adds work again. No
  key reads as "cannot look", never as unreadable.
- ``MealPhotoStore/holdsOnlyUnopenableFiles()`` / ``ProgressPhotoStore/holdsOnlyUnopenableFiles()``
  — the second half of that gate, and the answer to the case step 5c creates. A device-backup
  restore onto a new phone brings the sealed files back without the bound key, so presence alone
  reads a corpus of permanently-unopenable bytes as "in use" and declines the escrow restore that
  exists for exactly that moment. This asks the other question, by **probing with early exit** (one
  GCM open in the healthy case) rather than trusting a persisted verdict — a verdict lives in
  `UserDefaults`, rides the device backup, and would therefore arrive on the new phone already
  claiming "openable" about files whose key did not travel. It fails closed everywhere it cannot
  establish an answer, and it counts the meal corpus's legitimate pre-sealing **plaintext** as
  openable, because the read path still returns it — which is also why stranded files are never
  deleted to resolve this.
- ``ProgressPhotoStore/backupIndexPayload()`` / ``ProgressPhotoStore/restoreIndexPayload(_:)`` — the
  timeline index travels with the bytes (inside the manifest), because body photos restored without
  their dates and captions render as an invisible timeline. Export answers **nil** for a
  present-but-unreadable index so the caller skips the corpus rather than uploading "you have no
  photos" over a good copy; import refuses when an index already exists.
- ``ProgressPhotoStore/mergeRestoredIndexPayload(_:restoredIDs:)`` — the import a corpus with a
  timeline of its own takes instead: a new phone's progress photos, taken before its photo backup was
  turned on, keep their rows, and the restored rows join them — only for bodies that actually landed,
  so no row names a photo that is not on disk (bug confirmation 2026-10-15 §2). With no live index it
  is ``ProgressPhotoStore/restoreIndexPayload(_:)`` exactly.
- ``OwnPhotoLegacyQuarantine`` — `LegacyQuarantine/<corpus>/` beside the corpora (W-19, 2026-10-26).
  Photos sealed before the `FMA2` marker read as dead bytes to this build yet are intact, and a
  corpus holding only them is restored over by id. So before ``MealPhotoStore/restoreSealedPhoto(_:forID:)``
  writes an id holding a file no read path opens, and before
  ``ProgressPhotoStore/restoreIndexPayload(_:)`` replaces an unreadable index, the store MOVES the
  file there (a unique name when one is taken; never deleted, never overwritten) and refuses the
  write when it cannot. The folder is excluded from backup, outside every location the backup, the
  census and the migration enumerate, and cleared only by the corpus's own `deleteAll()`.

### Position relative to the S3 wall

In `FernletKit/Package.swift` this target depends only on `FernletFoundation` and
`FernletDomainModel` (which supplies the `FriendPhotoPayload` wire DTO). It sits on the
**protected side** of the wall: the walled consumers `AIProviders` and `CloudKitSync` omit every `Private*` store from
their dependency lists by construction, so `import PrivateMediaStore` there is a hard build
error under `DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR` (see `Scripts/spm-wall-check.sh`
and `Tests/FernletTests/S3BoundaryTests`). Its own dependents are `FernletSocial` (the session
photos' photowall cache and pending corpus) and the app target (`FernletStore` owns the
meal/recipe/progress stores).

### Fail-closed invariants

Every store here fails **closed**, and changes must preserve that:

- **No key ⇒ no plaintext write.** When ``PrivateMediaKeyProviding/mediaKey()`` returns nil,
  bytes are dropped (or the whole save refused) rather than written unsealed.
- **Unopenable bytes read as missing.** Bytes that neither GCM-open nor qualify as trusted
  legacy plaintext resolve to nil — never ciphertext or garbage handed to the UI.
- **Legacy plaintext is upgraded only where it can legitimately exist.** The original meal-photo
  store and the photowall predate sealing, so a plaintext file that passes the image-bounds gate
  is re-sealed in place on first read. Stores born sealed (recipe photos, body photos, the
  progress index) disable that path: an unsealed file dropped at a valid path (tampered restore,
  shared-container write) is refused, not laundered into authentic ciphertext.
- **A present-but-unreadable index is never clobbered.** ``ProgressPhotoStore`` mutations refuse
  to rewrite an index they cannot decode, since overwriting would silently drop a still-sealed
  timeline and permanently orphan its photo files.
- **Restored bytes are authenticated bytes.** ``MealPhotoStore/restoreSealedPhoto(_:forID:)`` is a
  restore seam, not a general write path: it skips normalization, so the only thing standing between
  it and laundering is the caller's obligation to pass bytes that opened from an escrow-sealed
  record whose manifest content hash matched. The image-bounds check it makes is a backstop.
- **Delete-all coverage.** Meal, recipe, and progress photos are wiped by "delete everything",
  and the pending corpus's friend offer and tombstones with them (its photos stay, like the wall); the
  friend photowall deliberately survives it (friends' photos are the friends' gift, removed one at
  a time) — which is why
  ``KeychainPrivateMediaKeyProvider/deleteKeychainRowForWipe()`` intentionally has no callers.
  **No** keychain row is deleted by the wipe: the friend key because the wall it protects
  survives, the pending key because the photos still waiting do, the own key because its stores are
  emptied instead (an empty store's key protects nothing, and deleting the row would strand anything
  captured between the wipe and relaunch).
  The `invalidateEncryptionKeyCache()` seams drop provider-cached keys after a wipe so RAM
  matches the keychain (see `Docs/PrivacyWipeCoverage.md`).

### Concurrency

Everything here is nonisolated: plain structs plus one non-`Sendable` class
(``KeychainPrivateMediaKeyProvider``, whose cached key is unsynchronized). Safety is by
confinement — each store and its key provider live inside one isolation domain, in practice the
main actor of the owner (`FernletSocial`'s `MeshSessionPhotos` or the app's `FernletStore`). Do not share a
provider instance across isolation domains.

## Topics

### Sealed photo stores

- ``PrivateMediaStore/PrivateMediaStore``
- ``PrivateMediaStore/WallKeepResult``
- ``MealPhotoStore``
- ``ProgressPhotoStore``
- ``ProgressPhotoRecord``

### Pending session photos

- ``PendingSessionPhotoStore``
- ``PendingSessionPhotoIndex``
- ``HeldSessionPhoto``
- ``HeldPhotoKey``
- ``AnsweredSessionPhoto``
- ``SessionFriendOffer``
- ``SessionFriendOfferPerson``

### Solo camera photos

- ``SoloCameraPhotoStore``
- ``SoloCameraIndex``
- ``SoloCameraPhoto``
- ``SoloCameraFilm``

### Road trip photos

- ``RoadTripPhotoStore``
- ``RoadTripPhotoIndex``
- ``RoadTripPhoto``

### At-rest key management

- ``PrivateMediaKeyProviding``
- ``KeychainPrivateMediaKeyProvider``

### Own-photo corpus layout

- ``OwnPhotoCorpusLayout``
- ``OwnPhotoLegacyQuarantine``
- ``OwnPhotoSealedLocations``

### At-rest format census (Phase 0)

- ``MediaAtRestFormatCensus``
- ``MediaAtRestFormatClass``
- ``MediaAtRestFormatTally``
- ``MediaAtRestFormatLocationCensus``
- ``MediaAtRestFormatCensusReport``
- ``FriendWallCorpusLayout``

### At-rest format migration (Phase 2.3)

- ``MediaAtRestFormatMigrator``
- ``MediaAtRestFormatMigrationResult``
- ``MediaAtRestFormatMigrationLatch``

### Own-photo device binding

- ``OwnPhotoKeyBinder``
- ``OwnPhotoKeyBindingOutcome``
- ``OwnPhotoDeviceBindingConsent``
