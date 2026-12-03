# ``FernletHousehold``

The household core: the sealed rows people who live together share, who is in, the keys the rows are sealed under, how copies merge, and one phone's state machine over all of it. **Household step 2a. Nothing in the app uses this module yet.**

## Overview

A household is up to eight people who share recipes, groceries and a few other things. Each person has one **shelf**: a set of sealed records in their own storage that only they write and everyone in the household reads. This module is everything about a household that needs no screen, no network and no radio: the byte formats, the checks, the merge, and the decisions one phone makes when it is handed what a carrier fetched.

**What it is not.** It has no SwiftUI and no display strings. It never imports CloudKit, and it reaches no radio. It has no entry point: no screen, setting or launch step builds a session, so no household can exist on a phone that runs this build. The carrier (step 2b), joining in person (2c) and the first shared things (2d, 2e) arrive in later steps, and the policy, the spec and the entry point arrive together with the last of them.

### The rule everything follows

**Nothing disappears by being absent.** A row goes away only when someone who may remove it wrote a removal. A shelf that vanishes, a share that ends, a person who leaves, a Delete Everything on someone else's phone, a carrier that is late, repeats itself or loses a record: none of these removes anything here. Removing is a value (``HouseholdRowState``), never a missing record, and ``HouseholdReplica`` takes its readings in any order, with any loss and any repeat.

### Two kinds of row

Every lasting row is a ``HouseholdLastingRow``, one of two Swift types in one frozen byte layout (written at the top of `HouseholdRow.swift`):

- A ``HouseholdAuthoredRow`` is one person's: a recipe, a product, their own name and look, a roster statement, a key wrap. Their phone signs it (Ed25519, under `FernletCryptoPurpose.Signature.householdRowV1`), it is identified by (author, item), and only its author may change it. A row is kept byte for byte, so a phone that keeps someone else's row passes on the author's signed bytes and never signs again. It is drafted as a ``HouseholdAuthoredDraft`` and becomes a row once the phone's identity has signed it, so the replica never touches a private key.
- A ``HouseholdJointRow`` is everybody's: a grocery line, the household's name, a plant. It has no author, no device and no signature. Holding the household key is proof enough, and it is identified by its item alone.

A row's ``HouseholdRowHeader`` carries its kind, item, stamp, state and, when it has a photo, the photo's digest. The kind is a ``HouseholdRowKind``: a frozen ASCII token that may be one this build does not know. ``HouseholdKnownKind`` lists the seventeen it does know, each with its ``HouseholdRowClass``, the ``HouseholdPart`` a person can switch off for one phone, and its ``HouseholdMergeRule``. **Tokens never localize and never change**: a kind's token is inside signed rows and inside the HMAC that names a record (`LocalizationBoundaryTests.frozenHouseholdRowKindAndPartTokens` pins both lists). A row of an unknown kind, or one whose `minReader` is above ``HouseholdFormat``'s reader version, is kept, merged and passed on, and its body is not shown.

Rows that pass only in person (dishes on the table, tubs, walks; step 3) are not lasting rows. They will be a third type that no function here takes.

### Stamps and merging

A ``HouseholdStamp`` is milliseconds, a counter and a random tie-break, handed out by a ``HouseholdClock`` that never goes at or below a stamp the phone has applied, whatever the wall clock says. Under one record name the copy that wins is, in order: one its author's phone could have written when it says, then the newer stamp, then the state. A row stamped more than 24 hours ahead is held and applied when its time comes, so a wrong clock neither wins nor is lost. Clearing a list writes, for each row seen, a cleared row with the stamp of the row it saw, so anything written at the same moment stays and two phones clearing at once is the same as one. A day flag (a pet's walk line) carries a day and a flag and no clock reading at all.

### The roster: which statements count

Who is in is a set of signed statements (``HouseholdStatement``, whose ``HouseholdStatementContent`` is founded, added, left, taken out, or a new way to reach a shelf), read the same way by every phone whatever order they arrived in. A statement is the body of an authored `roster` row, and every phone repeats every counting statement on its own shelf, so a leaving is still seen after the leaver's shelf is gone.

- An `added` carries the newcomer's own signed consent (``HouseholdAddRequest``, under `Signature.householdRosterV1`), so nobody is put in a household by someone else alone.
- A statement's id is a digest of who signed it, when, and what it says. One id is one statement.
- **A statement counts** when the phone that signed it was validly added, and either that `added` has not been ended, or a `left` or `takenOut` that ended it names the statement as honoured. Nothing a phone signs after it is out can count, whatever stamp it puts on it: a stamp is the writer's own claim.
- Two people who take each other out at the same moment both stand and both are out. Letting either cancel the other would let someone who was taken out put themselves back by signing one more statement. Anyone left can add either again.
- A person is in while any of their phones' `added` is not ended, so coming back, or a new phone, is a new `added` with the same ``HouseholdMemberID``.

``HouseholdRoster`` holds the statements and ``HouseholdRosterView`` is the answer: the current members and devices (each a ``HouseholdMembership`` with its ``HouseholdDeviceKeys``), which statements count, how to reach each shelf, and whether a row signed by a phone at a stamp falls inside a time that phone was in.

### The key ring

A ``HouseholdKeyRing`` holds numbered 32-byte keys (``HouseholdKey``), kept for good so old rows stay readable. Each has a ``HouseholdKeyCertificate`` its maker signed (drafted as a ``HouseholdKeyDraft``): number, id, when it was made and a commitment to the secret, so a phone that passes a key on cannot say somebody else made it, or when. The key that seals new rows is the newest held key that a phone still in made after the last time anyone left; when no held key qualifies, the phone makes one. The higher number wins, then the larger id, so two phones that change the key at once need no coordinator.

A key reaches a phone as a ``HouseholdKeyWrap``: the secret sealed to that phone's agreement key with a fresh ephemeral key, written as an authored `key-wrap` row. Any phone holding a key in use wraps it for any current phone that has no copy on a readable shelf.

A row leaves the phone padded to one of nine sizes (1, 2, 4 … 256 KB), sealed with ChaChaPoly under a key derived from the ring key, with the household, the record's name and the key's id as authenticated data. The record's name comes from ``HouseholdRecordNamer``: an HMAC of (kind, author, item) under a name key made once with the household. Whoever stores a record learns its size step and nothing else. Fourteen `fernlet.household.*` purposes in `FernletCryptoPurpose` separate the signatures, digests, names and seals (`Docs/Crypto-Domain-Separation.md` §3).

The phone's own keys never enter this module. Its identity (the Ed25519 and X25519 keys every phone already has for friends, device-only, never synced) comes in behind ``HouseholdDeviceIdentity``: two public keys, a signature under a purpose, and a key agreement. The adapter over the real identity belongs to the step that adds joining.

### Keeping

When a row's own shelf is gone, or its author is out, some other phone keeps the row on its own shelf so that it is not lost: the member every phone picks without asking (the lowest digest of the record's name with each current member's id), or a phone that holds a better copy than any shelf shows, or any phone once the row has been on no shelf for 14 days. A kept row is the author's signed bytes; nobody may change it, and anyone may remove it for everyone. A removed or cleared joint row is dropped after 60 days unless some shelf still holds an older row for the item, so a person away for months revives nothing.

A phone that finds every other shelf gone at once (in a household of three or more) writes and keeps nothing, looks again a day later, and then asks its person whether to leave or keep waiting (``HouseholdStatus``). It never leaves by itself, because that is also what a fault in the carrier would look like. One shelf gone means only that; a network error means nothing.

### One phone's state machine

``HouseholdReplica`` is one phone's whole view: the roster, the ring, the best row under each record name, what each shelf holds (``HouseholdHolding``), and a clock. It is a value type with no I/O.

- **Reading.** `ingest(_:now:)` takes one `HouseholdFetchResult` and answers with a ``HouseholdIngestReport``. The roster and keys of a whole reading are applied before its rows, and a record the phone cannot open yet waits for its key.
- **Writing.** Own rows, joint rows, roster statements, keys and wraps are drafted on the replica and committed once signed; a refused edit throws ``HouseholdEditError``.
- **The shelf.** `outbox(now:sending:)` answers with a ``HouseholdOutbox``: what belongs on this person's own shelf and what comes off it. Each ``HouseholdOutboxItem`` says why it is written (``HouseholdOutboxReason``), because a carrier's driver delays what a phone writes in answer to something it read, so eight open phones do not all answer at once (``HouseholdSending``).
- **Beginning.** ``HouseholdFoundingDraft`` starts a household; ``HouseholdHandover`` is what a newcomer is handed in person, each row checked on arrival.
- **Showing.** `visibleRows(of:)` answers with ``HouseholdVisibleRow`` values: there, by someone the roster knows, in a part that is on, and not removed by anyone who may.
- **Writing down.** ``HouseholdPersistedState`` is a whole replica and ``HouseholdStoreChanges`` is what changed since the last save. The name key and the ring are a separate value that goes to the keychain and nowhere else.

``HouseholdSession`` is the actor that puts a replica to work with an identity, a carrier and a store (``HouseholdStoring``). A refresh reads every shelf, takes in what it finds, opens any key wrapped for this phone, makes a key or wraps where the rules ask, writes this person's shelf, and answers with a ``HouseholdRefreshReport``. Nothing in it runs by itself: no timer, no subscription, no background task. Whoever owns a session decides when it refreshes, and its `mayRun` closure stops it cold.

`HouseholdLocalStore` is the store: one Core Data store of its own that is not mirrored to iCloud, photos as files beside it, and the name key and key ring in the keychain (service `com.fernlet.household`, readable only while the phone is unlocked, this device only). Its `wipe()` removes all three. Nothing creates the store yet, and the step that adds the entry point must call `wipe()` from Delete Everything and the silent wipe (`Docs/PrivacyWipeCoverage.md`, "Open gaps").

### The carrier seam

The core talks to a carrier through `HouseholdTransporting`, declared in `FernletDomainModel` with the values it carries (`HouseholdSealedRecord`, `HouseholdShelfChanges`, `HouseholdTransportPlan`, `HouseholdFetchResult`, `HouseholdSaveOutcome`). It lives there because both sides can see that module and neither may see the other: this module must not import CloudKit, and `CloudKitSync`, where the CloudKit carrier will live, must not import this module. Everything that crosses the seam is an opaque name, an opaque sealed payload or a 16-byte member id. The core never assumes a delivery is complete, ordered, single or prompt.

### Its place on the walls

- **S3 wall.** The target depends on `FernletDomainModel`, `FernletFoundation`, `FernletCrypto` and `FernletConnections`, and on no `Private*` store. `CloudKitSync` and `AIProviders` have no dependency edge to it, so the strict build (`Scripts/spm-wall-check.sh`, `DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR`) fails either of them that imports it: the two walled modules never see a household row or key.
- **CloudKit.** CloudKit is an SDK framework and needs no package edge, so the compiler cannot refuse it. `S3BoundaryTests.proximityAndCloudSyncDoNotImportEachOther` does: no file here may import CloudKit, and no file of `CloudKitSync` or `AIProviders` may import this module.
- **Background refresh.** `BackgroundRefreshBoundaryTests` lists the module as forbidden to the refresh handler. Nothing in a household runs in the background in the first version.
- **Isolation.** No `defaultIsolation`: pure value types, one actor and one Core Data store.

### Bounds

Every cap is a named constant of ``HouseholdBounds``: 8 members, 3 phones a person, 5,000 rows a shelf and 40,000 a phone, a 64 KB body, a 200 KB photo, a 256 KB sealed payload, 512 roster statements, 256 keys, 512 held rows and 2,048 records waiting for a key. A phone that meets more than a limit allows keeps what it already holds and refuses the rest. It never traps, and it never drops something it already accepted to make room. Reading bytes fails with a ``HouseholdDecodingError``, never past the end and never past a named limit; signing, sealing and opening fail with a ``HouseholdCryptoError``.

## Topics

### Identifiers

- ``HouseholdID``
- ``HouseholdMemberID``
- ``HouseholdItemID``
- ``HouseholdKeyID``
- ``HouseholdSixteenBytes``
- ``HouseholdDeviceKeys``

### Rows

- ``HouseholdLastingRow``
- ``HouseholdAuthoredRow``
- ``HouseholdJointRow``
- ``HouseholdAuthoredDraft``
- ``HouseholdRowHeader``
- ``HouseholdRowState``

### Kinds, parts and formats

- ``HouseholdRowKind``
- ``HouseholdKnownKind``
- ``HouseholdRowClass``
- ``HouseholdPart``
- ``HouseholdMergeRule``
- ``HouseholdFormat``

### Stamps

- ``HouseholdStamp``
- ``HouseholdClock``

### The roster

- ``HouseholdStatement``
- ``HouseholdStatementContent``
- ``HouseholdAddRequest``
- ``HouseholdRoster``
- ``HouseholdRosterView``
- ``HouseholdMembership``

### Keys and sealing

- ``HouseholdKeyRing``
- ``HouseholdKey``
- ``HouseholdKeyCertificate``
- ``HouseholdKeyDraft``
- ``HouseholdKeyWrap``
- ``HouseholdRecordNamer``
- ``HouseholdDeviceIdentity``

### One phone's state

- ``HouseholdReplica``
- ``HouseholdStatus``
- ``HouseholdShelfStanding``
- ``HouseholdHolding``
- ``HouseholdHoldingKey``
- ``HouseholdVisibleRow``
- ``HouseholdIngestReport``

### Beginning a household

- ``HouseholdFoundingDraft``
- ``HouseholdHandover``

### Writing the shelf

- ``HouseholdOutbox``
- ``HouseholdOutboxItem``
- ``HouseholdOutboxReason``
- ``HouseholdSending``

### The session and the store

- ``HouseholdSession``
- ``HouseholdRefreshReport``
- ``HouseholdStoring``
- ``HouseholdPersistedState``
- ``HouseholdStoreChanges``

### Bounds and errors

- ``HouseholdBounds``
- ``HouseholdDecodingError``
- ``HouseholdCryptoError``
- ``HouseholdEditError``
