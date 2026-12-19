# ``FernletHousehold``

The household core: the sealed rows people who live together share, who is in, the keys the rows are sealed under, how copies merge, and one phone's state machine over all of it. **Begun in household step 2a (2026-12-03); switched on in the app on 2026-12-17 (`HouseholdBuild.isSwitchedOn`).**

## Overview

A household is up to eight people who share recipes, groceries and a few other things. Each person has one **shelf**: a set of sealed records in their own storage that only they write and everyone in the household reads. This module is everything about a household that needs no screen, no network and no radio: the byte formats, the checks, the merge, and the decisions one phone makes when it is handed what a carrier fetched.

**What it is not.** It has no SwiftUI and no display strings. It never imports CloudKit, and it reaches no radio. It has no entry point of its own: the app builds the session and the refresher (`HouseholdRuntime`) when somebody starts or joins a household in person, adds a device by code, or opens Fernlet where a household is. Delete Everything empties this module's ordinary places. The carrier is in `CloudKitSync`, and joining's exchange and the radio are in `FernletSocial`.

### The rule everything follows

**Nothing disappears by being absent.** A row goes away only when someone who may remove it wrote a removal. A shelf that vanishes, a share that ends, a person who leaves, a Delete Everything on someone else's phone, a carrier that is late, repeats itself or loses a record: none of these removes anything here. Removing is a value (``HouseholdRowState``), never a missing record, and ``HouseholdReplica`` takes its readings in any order, with any loss and any repeat.

### Two kinds of row

Every lasting row is a ``HouseholdLastingRow``, one of two Swift types in one frozen byte layout (written at the top of `HouseholdRow.swift`):

- A ``HouseholdAuthoredRow`` is one person's: a recipe, a product, their own name and look, a roster statement, a key wrap. Their phone signs it (Ed25519, under `FernletCryptoPurpose.Signature.householdRowV1`), it is identified by (author, item), and only its author may change it. A row is kept byte for byte, so a phone that keeps someone else's row passes on the author's signed bytes and never signs again. It is drafted as a ``HouseholdAuthoredDraft`` and becomes a row once the phone's identity has signed it, so the replica never touches a private key.
- A ``HouseholdJointRow`` is everybody's: a grocery line, the household's name, a plant. It has no author, no device and no signature. Holding the household key is proof enough, and it is identified by its item alone.

A row's ``HouseholdRowHeader`` carries its kind, item, stamp, state and, when it has a photo, the photo's digest. The kind is a ``HouseholdRowKind``: a frozen ASCII token that may be one this build does not know. ``HouseholdKnownKind`` lists the eighteen it does know, each with its ``HouseholdRowClass``, the ``HouseholdPart`` a person can switch off for one phone, and its ``HouseholdMergeRule``. **Tokens never localize and never change**: a kind's token is inside signed rows and inside the HMAC that names a record (`LocalizationBoundaryTests.frozenHouseholdRowKindAndPartTokens` pins both lists). A row of an unknown kind, or one whose `minReader` is above ``HouseholdFormat``'s reader version, is kept, merged and passed on, and its body is not shown.

Rows that pass only in person (dishes on the table, tubs, walks; step 3) are not lasting rows. They will be a third type that no function here takes.

### Stamps and merging

A ``HouseholdStamp`` is milliseconds, a counter and a random tie-break, handed out by a ``HouseholdClock`` that never goes at or below a stamp the phone has applied, whatever the wall clock says. Under one record name the newer stamp wins, then the state. A row stamped more than 24 hours ahead waits and is applied when its time comes, so a wrong clock neither wins nor is lost (a phone whose own clock is more than a day slow therefore holds what right clocks wrote until its clock is right again). Clearing a list writes, for each row seen, a cleared row with the stamp of the row it saw, so anything written at the same moment stays and two phones clearing at once is the same as one. A day flag (a pet's walk line) carries a day and a flag and no clock reading at all; one more than a day ahead is refused.

An authored row is taken only if the phone that signed it is, or ever validly was, its author's: one by a phone the roster does not know waits. **No stamp decides what a person wrote while they were in**: a stamp is the writer's claim, and an ending's stamp is the claim of whoever signed the ending, so a going hides nothing the person put in. What someone who has gone may still do is decided by whose phone signed a row and by what this phone already holds, never by a date. A row signed by a phone that is out never replaces a row this phone holds, wherever it is read from. Under a name this phone does not hold it is taken and shown. A row signed by a person's present phone replaces a held copy that a former phone of theirs signed, whatever the stamps say. **A person's own phone is the witness of their own rows.** From their own shelf, which only their own account writes, a phone takes its person's rows by the ordinary rule even when a former phone of theirs signed them, until it has read that shelf to the end once since that phone went: a lost phone's last edit or removal is not undone by the phone that replaces it, and a lost phone that still has the person's account changes nothing afterwards. From anyone else's shelf, or by hand-over, a row under its person's name never replaces the copy it holds. The present phone then signs again, with the stamp kept, what its own shelf holds from a former phone (`draftResigns`, 64 rows a refresh), because the others never take a former phone's row over one they hold, and so that an older row of the present phone, shown again by anyone, cannot undo it. A phone never puts on its shelf a row that a phone which is out signed, and never signs again a row under its person's name that came from anywhere else; what a host hands a new phone gives way to what that person's own shelf shows, whatever the stamps say. A former phone is settled 14 days after it was noticed even if its shelf holds a record no key opens. Two present devices of one person write one shelf, and either puts back the rows of both after Share again. What a phone takes under a new name at the last reading of the shelf of someone who has gone may not be the household's copy (the person may have rewritten it on the way out), so it gives way once to a different copy that a shelf of someone who is in shows, and the phone puts it on its own shelf only after 28 days on no shelf, never as the keeper everyone picks. So someone who has gone, with their old key, can add new things under their own name (at the last reading of their shelf, or later through someone who is in and carries them), and can change or remove nothing the household holds.

### The roster: which statements count

Who is in is a set of signed statements (``HouseholdStatement``, whose ``HouseholdStatementContent`` is founded, added, left, taken out, or a new way to reach a shelf), read the same way by every phone whatever order they arrived in. A statement is the body of an authored `roster` row, and every phone repeats every counting statement on its own shelf, so a leaving is still seen after the leaver's shelf is gone. A stamp is the writer's own claim, and a phone that is out still holds its signing key, so **no stamp is trusted to say what came first**. The rules, in the header of `HouseholdRoster.swift`:

1. A statement counts when the phone that signed it was validly added, and either that `added` has not been ended or an ending of it names the statement as honoured. A statement's id is a digest of who signed it, when, and what it says, so one id is one statement.
2. A phone may always end its own `added` (`left`). Its own list of what stays honoured is used only until another phone has ended the same `added`. Every other phone therefore countersigns a going at once with a `takenOut` of its own, and a phone that left cannot sign a second `left` that honours something new.
3. Two people who take each other out, each before seeing the other's statement, both stand and both are out; anyone left can add either again. Each ending keeps the list it was written with. Once another member has countersigned a removal, an answer by the phone that went does not count. In a household of two there is nobody to countersign, and several people who are out acting together cannot be told from an honest dispute: then everyone named stays out. It fails towards "out", which adding someone again mends, and never towards "in".
4. An ending that would cancel the `added` of its own signer defeats itself.
5. A person's ``HouseholdMemberID`` is a digest of the first phone they joined with. Any phone under that id counts only if the person's own phone hosted it (its `added` names the hosting phone's `added`), or its `added` names an ending of every other phone of theirs that counts. Only statements that already exist can be named, so this shows the person had gone first without trusting a stamp. Anyone may add a person who has gone again under their old id (a new phone, coming back): that is the plan's rule, and it means a member id is not proof of who holds the phone once its owner has been taken out.

An `added` also carries the newcomer's own signed consent (``HouseholdAddRequest``, under `Signature.householdRosterV1`), so nobody is put in by someone else alone, and a household has exactly one founding statement (its id is a digest of it). `HouseholdRosterEvaluator` reads the statements in layers so that a disputed statement never changes the standing of one nobody disputes.

``HouseholdRoster`` holds the statements and ``HouseholdRosterView`` is the answer: the current members and devices (each a ``HouseholdMembership`` with its ``HouseholdDeviceKeys``), which statements count, how to reach each shelf, and whether a row signed by a phone at a stamp falls inside a time that phone was in.

### The key ring

A ``HouseholdKeyRing`` holds numbered 32-byte keys (``HouseholdKey``), kept so old rows stay readable. Each has a ``HouseholdKeyCertificate`` its maker signed (drafted as a ``HouseholdKeyDraft``): number, id, when it was made, a commitment to the secret, and a digest of everyone its maker saw as gone. The key that seals new rows is the newest held key made by a phone that is in whose digest matches this phone's own view; the moment anyone else goes, no older key matches, whatever any clock says, and the phone makes a new one. The higher number wins, then the larger id, so two phones that change the key at once need no coordinator.

A key reaches a phone as a ``HouseholdKeyWrap``: the secret sealed to that phone's agreement key with a fresh ephemeral key, written as an authored `key-wrap` row. Any phone holding a key in use wraps it for any current phone that has no copy on a readable shelf. A phone opens only wraps written by a phone that is or was a member's, for a key made by one. Where either phone is out now, the key is taken only if some shelf holds a record sealed under it that this phone has not opened: that is how a recipe shared under a new key just before its author was taken out is still read, and someone who has gone cannot fill the key ring. Such a record waits for its key for 14 days after the phone learned its author had gone. A key made by a phone that is out never seals anything new.

A row leaves the phone padded to one of nine sizes (1, 2, 4 … 256 KB), sealed with ChaChaPoly under a key derived from the ring key, with the household, the shelf it is written to, the record's name and the key's id as authenticated data. The record's name comes from ``HouseholdRecordNamer``: an HMAC of (kind, author, item) under a name key made once with the household. Whoever stores a record learns its size step and which key sealed it, and cannot move it to another shelf or name. Twenty-two `fernlet.household.*` purposes in `FernletCryptoPurpose` (four of them step 2b's, three step 2c's, one step 2d's) separate the signatures, digests, names and seals (`Docs/Crypto-Domain-Separation.md` §3).

The phone's own keys never enter this module. Its identity (the Ed25519 and X25519 keys every phone already has for friends, device-only, never synced) comes in behind ``HouseholdDeviceIdentity``: two public keys, a signature under a purpose, and a key agreement. The adapter over the real identity belongs to the step that adds joining.

### Keeping

When a row's own shelf is gone, or its author is out, some other phone keeps the row on its own shelf so that it is not lost: the member every phone picks without asking (the lowest digest of the record's name with the id of each member who is in and whose own shelf has been read and is not gone), or a phone that holds a better copy than any shelf shows, or any phone once the row has been on no shelf for 14 days. A phone that already keeps a row goes on keeping it until the keeper everyone picks shows it. A kept row is the author's signed bytes; nobody may change it, and anyone may remove it for everyone. A removed or cleared joint row is dropped after 60 days unless some shelf still holds an older row for the item, and a phone that had no reading for 60 days writes nothing until it has read, from the start, every shelf that answers, and then drops joint rows no shelf shows, so a person away for months revives nothing. A shelf that does not answer, is gone, or never existed holds nobody up; what the phone remembers of a shelf that did not answer is from before it went away, so that shelf is read whole when it answers again, and the person's own unsent edit of a line, if it is older than 60 days and only such a shelf is remembered to hold the line, is neither sent nor dropped until a shelf that has answered shows the line.

A phone that finds every other shelf gone at once (at least two that it has read before) writes and keeps nothing, looks again a day later, and then asks its person whether to leave or keep waiting (``HouseholdStatus``). It never leaves by itself, because that is also what a fault in the carrier would look like. The person's own edits are still taken and wait. One shelf gone means only that; a network error means nothing; a member who never had a shelf is not asked about. A phone that reads it was taken out stops writing at once and goes on reading for a day, in case the statement turns out not to count; then it forgets its keys. A phone whose own shelf is gone sends nothing until its person chooses to share again; the new shelf is reached another way, so the phone signs a `link` statement that has to pass in person before anyone can read it.

### One phone's state machine

``HouseholdReplica`` is one phone's whole view: the roster, the ring, the best row under each record name, what each shelf holds (``HouseholdHolding``), and a clock. It is a value type with no I/O.

- **Reading.** `ingest(_:now:)` takes one `HouseholdFetchResult` and answers with a ``HouseholdIngestReport``. The roster of a whole reading is applied before its rows, and a record the phone cannot use yet waits as it arrived and is tried again at every reading.
- **Writing.** Own rows, joint rows, roster statements, keys and wraps are drafted on the replica and committed once signed; a refused edit throws ``HouseholdEditError``.
- **The shelf.** `outbox(now:sending:)` answers with a ``HouseholdOutbox``: what belongs on this person's own shelf and what comes off it. Each ``HouseholdOutboxItem`` says why it is written (``HouseholdOutboxReason``), because a carrier's driver delays what a phone writes in answer to something it read, so eight open phones do not all answer at once (``HouseholdSending``).
- **Beginning.** ``HouseholdFoundingDraft`` starts a household; ``HouseholdHandover`` is what a newcomer is handed in person, each row checked on arrival.
- **Showing.** `visibleRows(of:)` answers with ``HouseholdVisibleRow`` values: there, by someone the roster knows, in a part that is on, and not removed by anyone who may.
- **Writing down.** ``HouseholdPersistedState`` is a whole replica and ``HouseholdStoreChanges`` is what changed since the last save. The name key and the ring are a separate value that goes to the keychain and nowhere else.

``HouseholdSession`` is the actor that puts a replica to work with an identity, a carrier and a store (``HouseholdStoring``). A refresh reads every shelf, takes in what it finds, opens any key wrapped for this phone, arranges who may read this person's shelf, makes a key or wraps where the rules ask, writes this person's shelf, and answers with a ``HouseholdRefreshReport``. Readers are arranged after a reading that reached the person's own shelf, from the roster as it is then, and only by a device that is in by its own roster (`arrangesReaders`). A device that is still joining, holds a roster it can read nothing in, or is out arranges nothing: a device that is out stops reading, so what it knows no longer moves. A second device of a person that was shut for a day or more first reads the person's shelf whole. **The shelf is the person's, not the device's**: it is due for deletion 30 days after the person left or was taken out on every device, never because one device of theirs was taken out, never once the device has seen another device write to the shelf since it stopped (the person came back), and only after one reading of the shelf made after those 30 days. With several devices, the last to stop deletes. A person with another device in can take only this device out (`draftRemoveThisDevice`, one `left` for its own `added`); it reads on for a day like a device that was taken out (so that it learns if the person ended up out after all), then forgets its keys, and writes nothing; everything a carrier or a screen does for someone who has gone (leaving the others' shares, removing the account's subscription, copying the household's recipes, saying "you left") waits for `personIsOut`. **A row a newer Fernlet wrote is never written over by an older one**: where the held live row needs a newer reader, or its body is in a newer form, an edit of one's own row and an edit of a joint row are refused (``HouseholdEditError/newerFormat``, shown as "Update Fernlet to change this"; `mayChange(rowNamed:)` says which), and a former phone's row in a newer form is not signed again. Removing stays possible, one's own item and any joint row: a joint row is not signed, so anyone could write one that claims a newer form, and nobody may fix a line in place that way. A build that has shipped cannot be taught this later. When a person chooses to share again, what the phone noted about the other shelves being gone is dropped for good (`shareAgain()`, step 2b): their other device may have left every one of those shares when it deleted everything, and each comes back only when its owner's phone lets the account in again. Until then those shelves count as never read, nothing is asked, and what is theirs goes up; one that is really gone is noted again when the carrier says so. After a reading is written down the session tells the carrier to settle, so a phone that is shut in between is handed the same things again. Nothing in a session runs by itself: no timer, no subscription, no background task. Whoever owns it decides when it refreshes, and its `mayRun` closure stops it cold.

``HouseholdLocalStore`` is the store: one Core Data store of its own that is not mirrored to iCloud, photos as files beside it, and the name key and key ring in the keychain (service `com.fernlet.household`, readable only while the phone is unlocked, this device only). It also keeps one block for each of the person's private zones (below). Its `wipe()` removes all of it, and `wipeOrdinaryPlaces(directory:keychainService:)` does so with no store open; Delete Everything and the silent wipe call that (`Docs/PrivacyWipeCoverage.md`). Nothing creates the store yet.

### The carrier seam

The core talks to a carrier through `HouseholdTransporting`, declared in `FernletDomainModel` with the values it carries (`HouseholdSealedRecord`, `HouseholdShelfChanges`, `HouseholdTransportPlan`, `HouseholdFetchResult`, `HouseholdSaveOutcome`). It lives there because both sides can see that module and neither may see the other: this module must not import CloudKit, and `CloudKitSync`, where the CloudKit carrier lives (`HouseholdCloudTransport`, step 2b), must not import this module. Everything that crosses the seam is an opaque name, an opaque sealed payload or a 16-byte member id. The core never assumes a delivery is complete, ordered, single or prompt. `HouseholdAccount.swift` beside it has the drawer's seam and what is done once for a whole account. How the carrier works, and what nobody has proved about iCloud yet, is in `Docs/Household-CloudKit-Transport.md`.

### What step 2b added here

- **Names every device of a person works out alike.** A person owns three zones in their own storage (``HouseholdOwnZone``): the shelf, the drawer and the blocks. Each is named by a prefix and an HMAC of the zone, the person and a generation number under the household's name key, so two devices make or find one shelf, and no two shelves of a household look related. ``HouseholdReplica`` hands the names to the carrier in its plan. The generation is 0, except where a carrier lets people in by an open link and has to move a shelf to take somebody off it.
- **Echoes.** What a phone writes in answer to something it read waits, so that eight open phones do not all answer one edit: 20 to 90 seconds for rows and tidying, 2 to 20 for a key and its wraps, counted from when the phone first noticed and written down. Everything is worked out again when its time comes. The person's own edits, this phone's own statements, its countersigns and the new way to its shelf never wait.
- **When anything runs.** ``HouseholdRefresher`` decides when a session reads and sends, and only while Fernlet is in front. A push, coming to the front, a household screen, the network coming back and pulling down each lead to one refresh; one runs at a time and what arrives during it is answered by exactly one more; there is no polling timer. Edits go up 3 seconds after the last one, or 15 after the first of a steady run, and never before a refresh has finished since Fernlet came to the front. ``HouseholdRunGate`` is the one switch: whatever stops the household (``HouseholdStopReason``: a decoy session, an age pause, another Apple Account, a wipe) closes it first and cancels second, and a cancelled task finds it closed. What is done for the whole account follows the person, never one device.
- **The drawer.** Private household things that follow a person between their own devices and never go through the household: Just you groceries, Mine tubs, answers; and, in a zone of its own, who they have blocked. A ``HouseholdDrawerRow`` is neither a lasting row nor a today row, and nothing that fills a shelf, a hand-over or a catch-up takes one (`HouseholdDrawerWallTests`). ``HouseholdDrawerSealer`` names and seals it under a key derived from the name key, the person and the zone, with labels of its own, so a drawer row put on a shelf opens as nothing and the other way round. ``HouseholdDrawer`` merges as a shelf does (newest stamp, removal a value, a stamp a day ahead waits, the 60-day absence rule) with a clock of its own, and never writes to a drawer that was there and is gone until the person says so (the blocks' zone is made again by itself while the shelf is there). ``HouseholdDrawerSession`` drives it: the drawer follows the person's iCloud sync switch, the blocks do not.

### What step 2c adds here

- **What a device is.** Each device writes one row of its own (kind `device`, ``HouseholdDeviceRow``) at its first whole reading of its person's shelf, saying only what it is (``HouseholdDeviceKind``: an iPhone, an iPad, or unknown), never a name. It is the sign that the device has opened the shelf. Its item is a digest of the device's signing key, and a `device` row whose item is not its own signer's does not decode, so no other device of the person and nobody else can write or replace it. A device puts only its own back after Share again and leaves another device's alone; a phone takes only its own person's `device` rows. `devices(of:)` answers with a ``HouseholdDeviceEntry`` for each device of a person that is in: whether it has opened the shelf (asked of what the shelf holds, not of what the phone holds) and what it is. A device may take only itself out once another device of its person has opened the shelf (`anotherDeviceHasOpened`).
- **How this device ended.** `deviceStanding` answers with a ``HouseholdDeviceStanding``: still joining, in, or out with a ``HouseholdDeviceEnding``. Read from the roster alone, never from a stamp: who signed the endings of this device's `added` (the person's own word first, since everyone else countersigns), and whether the person is still in on another device. It tells "you left here" and "you left on your other device" from "you were taken out", and "this device was removed" (here, on another device of theirs, or by somebody else) from either; it never says who.
- **The date-and-time line.** `heldAhead` (and the refresh report's `heldAhead`) answers with a ``HouseholdHeldAhead``: how many rows wait for being dated more than a day ahead of this device's clock, and from how many shelves. One person's wrong clock dates only their own shelf ahead; the line shows while rows wait from two or more (`showsDateLine`). Worked out afresh at every reading and not written down; rows handed over in person come from no shelf and are not counted.
- **Leaving while the household is stopped.** ``HouseholdRunGate`` remembers why it was closed (`close(because:)`, which ``HouseholdRefresher``'s `stop(_:)` uses; a wipe stays a wipe), and a session made over the gate asks it. `leave(now:carrierSaysAnotherAccount:)` (also `HouseholdRefresher.leave(carrierSaysAnotherAccount:)`) works while paused by age, and under another Apple Account when no other device of the person is in (with one in it would end that one too: refused). The gate may not know of another account, so the caller also says whether the carrier's health is waiting for one, and then the same refusal holds with the gate open. The leaving is signed and written down on this device and reaches no shelf: the first refresh once the household may run again under the person's own account writes it, and until then it can pass in person. Offline is no stop: the leaving waits for the network like any edit. In a decoy, during a wipe, or before the household was ever let run, nothing is signed; a decoy or wipe that begins while the phone signs keeps nothing.
- **One account, one person's devices.** A session made with `accountsMatch` (the app: `HouseholdCloudWayIn.isSameAccount`) never announces a way in on the iCloud account of someone else who is in: a person who joined with no iCloud was compared with nobody then, and is compared when they have one. A further device of a person goes in only with the way to their shelf they have now: `makeAddRequest` fills it in when none is given and refuses another (plan section 18, J3). Every device then has it on record, so a lost phone leaves nobody looking at a dead shelf (K2), and a device later signed in to another Apple Account points nobody anywhere: the carrier reads, writes and announces nothing under an account the roster's way in does not name (step 2b).
- **Adding one's own device by code.** Four codes the two devices of one person show each other in turn (``HouseholdDeviceCode``). The new device begins a run (``HouseholdNewDeviceRun``: code 1, its keys, a random number, the time, a digest of the number, its account and its two keys, what it is; refused while it is in a household). The device that is in reads it (``HouseholdDeviceOffer``, refused for another account or a stale code; a photo of code 1 lets no other keys past the account check) and, once it has read its shelf whole with its roster statements up there (`isReadyToAddOwnDevice`), makes code 2: the add request and a digest of the account it is signed in to, worked out there under another tag and never code 1's handed back, signed and sealed to the new device (`HouseholdSession.ownDeviceCode2`, a ``HouseholdOwnDeviceHostRun``; each run is answered once). The new device checks the run, the account and the signature and asks its person (``HouseholdDeviceCodeAsk``), then shows code 3, its consent with the number. The device that is in signs the `added` and shows code 4 (`ownDeviceCode4`): sealed to the new device, the household id, the name key, the whole key ring and that statement, which make the new device's replica; the roster, wraps and rows come from the person's own shelf. A fourth device is refused. The `again` code (`ownDeviceCodeAgain`) hands the same, with the person's own `added` statements and no new one, to a device of theirs that is in and has no keys (Fernlet deleted and put back, or code 4 never scanned). A code lives five minutes; codes 2 and 4 open only on the device whose keys code 1 carried. Code 4 is shown as a moving code: ``HouseholdDeviceCodePieces`` splits a code into numbered pieces of about 700 bytes with a digest of the whole, and ``HouseholdDeviceCodeAssembler`` puts them back in any order, with repeats and gaps, from one code of one run. Refusals are ``HouseholdDeviceCodeError``. Signatures go through ``HouseholdDeviceIdentity`` under `Signature.householdDeviceCodeV1`, so the identity adapter needs its twin.
- **A new device of someone else's, kept only with its consent.** A member who adds a new device for someone else who is in on other devices (a lost phone's replacement, in a hangout) signs the take-outs of those devices and holds them, keeping nothing (`HouseholdSession.prepareReplacingAdd`, a ``HouseholdReplacingAdd``). The request the new device consents to names them among the endings it comes after: a statement's id is a digest of it, known once drafted. Once a consent that verifies comes, `completeReplacingAdd` keeps the take-outs and then the `added` together; a new device that never consents, a consent that does not verify, or another device of the person's put in meanwhile keeps nothing, so nobody is taken out by a request alone. The seats are checked again when any consent comes (`draftAdd`), so two adds under way at once never make a ninth person or a fourth device.
- **Keys without a store.** Fernlet deleted and put back is the same device, still in, with an empty store; the keychain item may have kept the household's secrets, which now also say whose they are and which device's (its signing key): they are begun again from on that device only. `HouseholdLocalStore.keptSecrets()` reads them without the rest of the store (``HouseholdKeptSecrets``), and `HouseholdReplica(beginningAgainFrom:device:now:)` begins again from them as a newcomer does: the person's own shelf read whole first, every shelf asked for everything, no statement, no key change. Without them, the `again` code.

### What step 2d adds here: shared recipes

The non-screen half of step 2d (plan section 7 and section 18, "What goes up, and when", whose thirteen rules are its specification; `HouseholdPublishingRulesTests` and `HouseholdShowingRulesTests` name each). The app reaches it through `FernletStore+HouseholdRecipes.swift`.

- **The body.** A ``HouseholdRecipeBody`` is a recipe with the foods its lines point at, and a copy of each recipe it uses that is not shared itself (``HouseholdRecipeContent``). It is one JSON object kept as it was read, so a key a later Fernlet added is carried through an edit made here; `HouseholdRecipeKeys` lists what this build knows, and a field added inside a line or a step has to raise ``HouseholdFormat``'s body instead. It also carries when its act was made, the digests of its last sixteen texts, a version's `original` and `basedOn` with the original's lines as they were (``HouseholdKeptOriginal``), and `bookID`. Not carried: picture links, anything logged, what was searched for, the private notes (owner, 2026-12-11), and a picture Fernlet fetched from a page. Somebody else's recipe is bounded again, marked as supplied by somebody else, and has no picture link.
- **Only an act publishes.** What the person does on a device is written down as an act (``HouseholdWaitingActs``) with its time and the row they were looking at, and goes up after the opening's refresh, in the order read, put, send. `HouseholdSession.carryOut` is the one place a `recipe` row is written, and it is handed acts, never a book. An act made later wins over the person's other device's; a photo and a sharing act touch only their own part; a removal stands against an edit made without knowing, and gives way only to the recipe having been put in again later; a recipe made while recipes are switched off here starts just the person's; a text that loses is listed among the earlier ones. **A book that differs publishes nothing, ever**: it is old, or it arrived, or an older Fernlet stripped it (``HouseholdRecipeOlderBuilds``). Acts that were carried out are kept until the row that says them is on the person's shelf: until then they are what this device shows, and if the other device's row took its place meanwhile, they are done again.
- **Which words stand.** ``HouseholdRecipeResolver`` answers for an id: the person's own book, their saved web recipes, then the household, read only for everyone else's. An own shared recipe can say one thing in the book and another in the household; "Which words stand" below is the one rule, and the page, the editor, the totals, a log, a save, what goes up and what is kept on leaving all ask it (``HouseholdRecipeMerge``).
- **Asked, once, of the person.** ``HouseholdRecipeQuestion``: a change that arrived from a device outside the household, and a shared recipe that is gone from the book any other way than by deleting it here; each after a day and a finished refresh. The answers live in the drawer, so the other device does not ask too. A deleted id is never used again: what comes back has an id worked out from it, and the row's `bookID` says which recipe of the book it is.
- **Versions and copies.** My version is a recipe of one's own linked to the first one; Keep mine and Use it here too move `basedOn` and the kept lines together. What the original changed is said line by line (``HouseholdOriginalChange``), and Use it here too brings in only what the person did not change themself. Copies are made when the person is out on every device, never when one device is, under ids both of their devices work out alike (``HouseholdCopiesInputs``).
- **What somebody else wrote.** Rows are read off the main actor, each once, and somebody else's body straight into what this build knows, bounded as it is read; the row keeps every byte. Until the rows were read nothing shows, nothing is asked and nothing is taken for missing. An id that two people use is the first one's this device saw (``HouseholdRecipeShelf/firstAuthors``), for a page, a line and a plan alike. Their words stay marked (`RecipeDefinition.isPeerSupplied`) in a version and a copy.
- **Leaving.** The copies, the person's own lines and planned dinners that pointed at what was copied, and a food with the numbers of what was not, are written in one save, and only a saved book ends it (``HouseholdLeavingCopies``).
- **Asked of the core for it.** A put that keeps the row's photo (``HouseholdPhotoEdit``), the last live form of an own thing that was removed (`lastLiveOwnRow`, written down), and a removal against an edit made without knowing of it, told by what the own shelf held before and never by a stamp: the removal stands, in either order. Not against the recipe having been put in again after it: of taking out and putting in, on whichever of the person's devices, the later stands, by when the person did each (`sharedAt` in the row, `at` in the body of a removal), and in the same second the removal.

#### Which words stand

A recipe is taken apart (``HouseholdRecipeParts``): its name, its servings, its lines, its steps, what it makes, its web page's part, each food of the person's own, and each recipe inside it. Every field a row carries is in the digest of one part, and what never travels is in none. Each part is decided by itself, so a food corrected on one device and a name changed on another are both kept.

What is looked at: **the book** on this device; **the household**, which is the row with this device's own acts over it, those that wait and those carried out but not on the shelf yet; **what both last said**, kept part by part in this device's ledger and moved only when the book and a row that is on the shelf are found alike (one this device wrote and has not sent may never get there); and **what a part once said**, from the row (`earlier`, sixteen of a part) and from this device's ledger (sixty-four). `times` in the row says when a part last changed.

| The book's part | The household's part | Shown, loaded by the editor, and kept on leaving | Written into the book before any save | Asked |
| --- | --- | --- | --- | --- |
| The same as the household's | Any | That | Nothing | No |
| A text the row lists as an older one, or this device remembers as one | Any | The household's | The household's | No |
| What both last said, not listed, where the row's list of that part is full | Moved on | The household's | The household's | No |
| What both last said, not listed though there was room | Moved on, by a row made without knowing of it | The book's | Nothing | After a day |
| An older Fernlet's copy of either, with nothing left of what that one drops | Any | The household's | The household's | No |
| Anything else | Still what both last said | The book's | Nothing | After a day |
| Anything else | Moved on too, or nothing is known of what both said | The book's | Nothing | After a day |
| Changed since the recipe was taken out, in one that is out and is shared again | Any | The book's | Nothing | No |
| None: the food or the recipe inside never arrived | Any | The household's | The household's | No |

"Asked" is the card "You changed this on another device", with Share the change and Leave it as it is. Nothing in the book is written over but a text the household is known to have had.

**Taken out and shared again.** A recipe that is out is the person's alone, and its page shows the book. So a part that moved since stands, also back to a text the row lists: this device keeps what the book said when it took the recipe out (`takenOutAs`); where the other device did, what both last said is taken, if that is still what the household had. A part that did not move follows the table, since the book may never have taken what the other device typed last.

**Step tags are read, and a later build may read them otherwise.** A row carries its steps' tags as they were read when it was written. A copy whose steps hold no tag but what their words read as is held against older digests by the words alone, so a better reading makes no recipe look changed.

**What is written into the book is no edit.** Nobody typed it there, so a recipe keeps the book's own date, and its row of the person's own sync, like that of a food or a recipe inside, is dated just after the one before (`CoreDataFernletRepository.itemsAreBrought(recipes:foods:)`). Dated as an edit it would go over what the person typed on a device outside the household, or a private note, that has not come here yet, and nobody would be asked.

**What goes up** is an act, and only what that act changed: a save says the parts that differ from the book just before it, a corrected food itself, a deletion the lines and the steps of the recipes it rewrote; everything else is the household's. A change that came from outside, and that the person was not asked about yet or said to leave, never goes up with them. Where the row has moved since the act was made:

| What the act says of a part | What the row says of it now | What goes up |
| --- | --- | --- |
| What it was when the act was made | Moved on | The row's |
| Changed | What it was when the act was made | The act's |
| Changed | Changed too | The later of the two by `times`; the act's at the same second. The other is listed in `earlier` |
| Changed twice before it went up | Any | The second; the first is listed in `earlier` |
| Any | The recipe was shared from the other device, and nothing is known in common | The row's; the book keeps its own and the person is asked |

Both of the person's devices may write a row before either hears of the other: one stands on the shelf, and the other is kept (`HouseholdReplica.rowsUnder`) until what it says, and every older text it lists that the standing one does not, was said again. A text that is nowhere listed would count as typed outside wherever the person's own sync took it. The list has room for sixteen of a part; what fell off a full one is not said again.

`HouseholdOwnDevicesOrderTests` plays all of this in seeded orders on two devices, one outside the household and another member's, beside the same books with no household at all: what the person's own sync would leave of what was typed has to be there, and asked about.

Accepted limits. A saved web recipe has one row for all of the person's devices, so what is written into it is told apart by iCloud alone. A part changed *back*, on a device where no household is shown, to words the household once had is taken for an old copy: dates can't tell, since a private note moves them too. Steps cleared on such a device come back when nothing else that an older Fernlet drops is left in the recipe, since that is what an older Fernlet's copy looks like. The lines are one part: changed on two devices at once, the later list stands whole. A step's time, method or heat set by hand and then set to just what its words say, on a device where no household is shown, counts as not touched.

### What step 2e adds here: products and foods

A scanned product is a `product` row, a food made by hand a `food` row; the kind is chosen when one is first shared and is the item's for good. ``HouseholdFoodDesk`` is a small sibling of the recipe desk: the same order (read, put, send), the same precedence of taking out against putting in, and only an act publishes. A food is ONE part, so nothing of it is merged:

- Where the own row has moved since the person looked at it, the act made later stands whole, at the same second the act's, and the other one's digest joins `earlier`. Two rows written at once are put right the same way, with the time each had.
- The person's own food gives way to the household's copy where it says what that one once said (`HouseholdFoodReader`). Anything else is theirs, typed where no household is shown: it stands, and after a day they are asked once. Nobody is asked about a food that is missing.
- A version ("The label looks different") keeps the original as it was. Use it here too takes what only the original changed; a number never comes without the serving it belongs to (`HouseholdFoodComparison`).
- ``HouseholdFoodIndex`` is what a scan and a typed search find: handed to `FoodCatalog.setHouseholdFoods(_:ownAsShown:)`, held in memory, never stored or synced.
- Anybody can write a row under any id. An id means the person's own food, then that of whoever this device first saw share it (``HouseholdFoodShelf/food(withID:)``, ``HouseholdFoodEntry/answersForItsID``); another one under it is listed, and opens, by its key. A product stands for a food inside a recipe only where one person wrote both (``HouseholdRecipeResolver/suppliedFoods(beside:open:)``).

When something was scanned, what was searched for and how much anyone had are in no row. A link, of a food or of a recipe's page, keeps of its query only what names the item, and is cleaned the same way when it is read (`HouseholdLinkCleaning`); two links count as the same where they are the same cleaned. A copy of somebody's food that a recipe took is the person's own with a mark (`FoodItem.isHouseholdCopy`), answers no scan, never starts shared, and is never what a food saved under its name becomes.

### What step 3c adds here: groceries and basics

Everyone's list is joint `grocery` rows and the basics are joint `basic` rows; Just you is `just-you` rows in the person's own drawer. A row is one thing for one dinner, or one typed thing, under a random id. ``HouseholdGroceryDesk`` is a smaller sibling of the other desks: it has no ledger of acts, since the last change to a joint row wins whole, so an edit goes straight into the replica, offline too.

- Rows become lines when they are read (`HouseholdGroceryRows`): the same thing for two dinners is one line with the amounts added up, and two people who both typed milk have one line, until the amounts differ. Ticking, moving or taking off a line does it to all its rows. ``HouseholdGroceryLine`` carries the digest of each row the screen showed, and a carrying in or a change held open is weighed against them.
- A list with something ticked on it and nothing open is carried in by the device that sees it: exactly the rows it saw are cleared, with the stamps they had, so two phones finishing at once write the same rows and whatever was written since stays. Never by time, never while nothing may be written here, and never with a newer Fernlet's row on the list. In the drawer, clearing means the same.
- `HouseholdReplica.putGrocery` is the one door to a row of Everyone's. It takes the name, the id and the servings of a dinner off a row unless the household's own row of that recipe is live and no act made here takes it out, and the name it leaves is that row's, whatever the caller calls it. ``HouseholdGroceryNotes`` remembers on this device alone which dinner it was. Lines show the household's present name, and a hidden name for one somebody else wrote that Fernlet doesn't show.
- The two arrows write a line where it goes first and take it off where it was after that, under one id, as it is by then. To Everyone's only what this build knows of a row goes over, and the places on that list are counted on it alone.
- What Just you can't take (it holds ``HouseholdDrawer/maxRows`` rows, or could not be read) is ``HouseholdGroceryChange/refused`` before anything is written, and a dinner goes on whole or not at all.
- The app works out what a dinner needs before it asks: a recipe inside it, shared or not, goes on as its own ingredients, as much of it as the dinner uses, so no line names a recipe there is. A dinner that uses one this device can't find is not offered, only counted. Just you, its basket too, is in the person's own data export as plain lines; Everyone's never is.
- A basic's id is a digest of its folded name (``HouseholdGroceryNames/basicID(_:)``, frozen), so the same basic added on two phones is one. Whether something a dinner needs is a basic is matched by name in English and Spanish (``HouseholdGroceryNames/matches(_:basics:)``): only on which list it starts hangs on that.

Nothing in a row says who put it on or ticked it, and the time it was added is kept in whole minutes, for the order of the list.

### What step 3a adds here: what passes only in person

A dish on the table, what became of it, and a walk never go to iCloud. They are a third kind of row,
``HouseholdTodayRow``, which no carrier, sealer or outbox takes: its class byte is one the lasting rows' decoder
refuses, and `HouseholdUnitTodayRowWallTests` lists every file that may name it. Each is signed by the device
that wrote it, says itself how long to keep it and who may pass it on (``HouseholdTodayPassing``), and so goes
from phone to phone, also through one that knows no such kind.

``HouseholdTodayBoard`` holds them, as a value: which of two counts, whose share is full, what is over, and what
the roster says of the device that wrote it. Every row has a place of its writer's own, so nobody's word takes
another's place, and every phone ends with the same rows in whatever order they came; what became of a dish is the
newest word of anybody's. The list a phone sends of what it holds names to each device only what that device may have
from here, wrote itself or has offered. ``HouseholdTodayDesk`` is the board at work: it writes it down in the
household's store as one block (``HouseholdTodayStoring``), keeps this device's switch for catching up, and runs
each catch-up's talk with another device (``HouseholdTodayTalk``) against the session and the board: who is in
first, then keys, then rows. Somebody who is out is told that they are, and nothing else. With its last word a device tells
one of somebody who is in whether it is an iPhone, since a housemate's `device` row is refused: ``HouseholdTodayReply/partnerIsPhone``
hands it to whoever drives the talk, and nothing here keeps it or passes it on. ``HouseholdTodaySchedule`` says when to dial. The session has one door for it,
`HouseholdSession.takeInPerson(_:only:now:)`, which takes statements and keys and no row of a shelf. The radio is
`FernletSocial`'s, and the app makes it where a household is open (`HouseholdBuild.catchesUpInPerson`, `true` since 2026-12-17).

### What step 3b adds here: the shared table

What somebody cooked is a `dish` row, and what became of it is everybody's `dish-state` rows, both of step 3a. What a person said
about a dish is a `dish-answer` row in their own drawer. Neither goes the other's way: ``HouseholdTableDesk`` is the one place that
has both at hand, and `HouseholdTableWallTests` keeps it at that.

- A dish's item is a digest of the cook and the cook's meal (``HouseholdItemID/init(dishOf:meal:)``, frozen), so putting one meal on
  twice is one dish, the cook's devices can find it again, and nobody else learns which meal it was.
- ``HouseholdDishBody`` is the recipe as it was cooked, in a shared recipe's own keys and cleaned as one is, with when it was cooked
  and how many servings. The private notes never go along, nor the recipe's own id and dates. A key this build doesn't know stays.
- A dish is on the table for 2 days after it was cooked, to the second by what the body says, while the newest word that counts is
  "table" or there is none. Which words count is decided where rows are read (`HouseholdTodayBoard.wordsThatCount(blocked:now:)`):
  "off" is the cook's alone, and so is taking it back; "all eaten" is anybody's, and the last word of anybody's counts.
- A person is asked about a dish of somebody else's once, on whichever device first has the chance, also where it was all eaten
  before they said anything. One row for each dish and device keeps two devices' answers apart (`HouseholdDishAnswers`); where both
  were told "had" before either knew of the other, ``HouseholdTableTwice`` is asked, and nothing is removed by itself. Just before
  asking, ``HouseholdTableDesk/readAnswersAgain(upTo:)`` reads the drawer once more, for 3 seconds at most.
- Alone in a household nothing goes on. What is too large, or too old, is refused; what can't be written down isn't said to be on.

The app makes a table where it makes the radio (`HouseholdBuild.catchesUpInPerson`, `true` since 2026-12-17).

### What step 4d adds here: leftovers and the fridge

A tub is a dish of the table whose newest word that counts is "fridge" (``HouseholdTableStanding/fridge``), or a Mine tub: a
`mine-tub` row in the person's own drawer, which is never a today row and never on the board. ``HouseholdTableDesk/fridge`` is the
fridge as last read, from the same reading as the table, under the same one timer.

- A dish's row is kept its 2 days, also when it is put away (owner, 2026-12-15). The tub lives on its own small copy of the dish
  (``HouseholdDishBody/tubCopy()``: no steps, foods without tags or portions), which its "fridge" state carries and which is kept to
  the start of day 5 and a margin. Read from the copy, a tub has no recipe page (``HouseholdTub/hasRecipe``). A tub's age is the
  number of days, by this device's calendar, since the day it was cooked: 0 is "Cooked today", 4 is its last day, and it leaves at
  the start of day 5. Newest first.
- For that, four rules of step 3a are loosened, each kept to its intent: a "fridge" state may carry a body, at most
  ``HouseholdTodayBounds/maxStateBodyBytes``, and no other state may; a state may be given its own keep-until (never less than its
  dish's and a day, never more than a row's 7 days); a word of a dish whose row is gone may be said while a "fridge" state of it is
  here (or by its cook, putting it in); and such a word goes as far as the strictest state of that dish here, or to a phone that holds
  an older word of the same place.
- "fridge" is anybody's, from the table (Put away) or from "gone" (Undo of Gone); "gone" is anybody's, from the table or the
  fridge; "table" again is anybody's, from the fridge (Undo of Put away). The cook's "off" still beats every later word. One pot
  makes one tub: what stands in the fridge is never put in again, and ``HouseholdFridgePut/alreadyIn(by:)`` says who put it there.
- Leftovers on a meal of one's own puts away the dish that meal was a helping of (found through the person's drawer), or else the
  dish they cooked as it. Where that dish has no row here the cook's device writes one, ranked ``HouseholdTodayRank/loggedMeal`` so
  that All done's body counts more, with the frozen body key `fromMeal` where it has no recipe page (``HouseholdDishBody/fromMeal``).
  Such leftovers never were on the table: nobody is asked about them.
- Mine: a drawer row whose body is the cook and the dish's body as read. Making one writes on the board only the cook's "off" (the
  cook's own pot, by Leftovers or Make it mine), so that nobody else's Leftovers makes it a shared tub too. Somebody else's Mine writes
  nothing on the board, and the dish leaves only their own table: a "gone" of theirs could hide a Put away they hadn't heard of. A
  blocked cook's tubs, shared or Mine, are hidden; Mine tubs are hidden from the start of day 5 and removed from the drawer a day later.

### What step 3d adds here: the home gym

One joint `gym-item` row for each thing in the room: a piece of equipment, a pair of dumbbells, a kettlebell, the bar, the plates of one size. A thing's id is a digest of its token (``HouseholdGymThing``, frozen), so the same bench ticked on two phones is one row and the last change to it stands for everyone. Nothing in a row says who put it in.

- ``HouseholdGymList`` is the rows read into one list, within what a place's own list holds, in the same order on every device whoever wrote them. A row whose item isn't its token's digest, or whose numbers no gym has, is none. Plates without a bar have the ordinary one, as on a place's own list.
- ``HouseholdGymDesk`` writes only what differs between the list a person saw and the one they left, straight into the replica. `HouseholdReplica.changeGym` is the one door to a row.
- A weight keeps the unit it was put in with. Laid over a place (``HouseholdGymList/applied(to:unit:)``) a list in both units becomes one inventory; in ``HouseholdGymDraft``, what the equipment page edits, the other unit's weights stay beside it as they are.
- ``HouseholdGymDraft/rebase(onto:)`` brings somebody else's change into an open draft for everything its person hasn't touched.
- ``HouseholdGymShelf/isReady`` is false until this device has read its person's shelf once: an empty list is not known to be empty before.

Which place of the person's uses the list is not known here. That is a mark in the app, on the device.

### What step 4a adds here: the house

One joint `house-item` row for each thing standing in the household's one room. Its item is 16 random bytes made when the thing is put in, so two sofas are two things; its body (`v` 1, `thing`, `col`, `row`; frozen tokens) is kept as read, so a key a later Fernlet adds survives a move made here. A later `v` or a thing this build doesn't know is kept, passed on, not drawn and never written over. Nothing in a row says who put a thing in, or where anybody's home is.

- ``HouseholdHouseShelf`` reads at most 200 live rows, ordered by stamp, then item, into ``HouseholdHouseRoom/init(arranging:)``: at most 24 things, one on a spot, each on a spot of its kind, the same on every device. A thing on a taken spot or one of the wrong kind is drawn on the nearest free one; nothing is written for it.
- ``HouseholdHouseDesk`` writes only ``HouseholdHouseRoom/changes(from:to:)``, the difference between the room a person saw and the one they left. `HouseholdReplica.changeHouse` is the one door to a row: nothing where the row says it already, nothing over a newer Fernlet's, no 25th thing, nothing with the part off. The last move of a thing wins.

Which of the person's homes the house stands at is not known here. That is a mark in the app, on the device.

### What step 4b adds here: plants and pets

Plants and pets live inside the house: where the part `.house` is off on a device there are none, and nothing is written from it. No new row kind: `plant-drink`, `pet` and `walk-line` were frozen with the house's part.

- A plant is a thing of the house (``HouseholdHouseThing/isPlant``). Each day it had a drink is one joint `plant-drink` row (body `v` 1, `plant`, `day`; kept raw), whose item is a digest of the plant and the day (``HouseholdDay``), so two people watering one plant on one day write one row: once a day, from anyone. Growth is the days counted, up to 14 (``HouseholdBounds/plantGrownDrinks``); a full-grown plant has one late row that says its last day instead of a row a day. `changeHouse` removes a plant's drink rows in the save that takes it out of the room.
- A pet is one joint `pet` row, its item 16 random bytes, its body (`v` 1, `name`, `kind`, `coat`, `main`, `second`, `ears`, `eyes`, `collar`, `size`; frozen tokens) kept raw so a later Fernlet's keys survive a change. A later `v` or a token this build doesn't know is kept, passed on, not shown and never written over. At most six live pets (``HouseholdBounds/maxPets``): a 7th is refused in the replica.
- The walk line is a `walk-line` day flag a pet: `true` only from ``HouseholdPetsDesk/walked(_:)``; every device that reads the pets writes `(today, false)` once a day for each (a cover row, never over a row of today), so a line of today is on every shelf and does not say whose device walked the pet. It is shown on its own day only.
- ``HouseholdPetsDesk`` acts straight into the replica, as the house's desk, and writes the cover rows after each reading. ``HouseholdPetsShelf`` reads the plants in the room's order and at most 64 pet rows by item.

Nothing in these rows says who gave a drink, added a pet or walked it, at what time of day, or where anybody is. Whether this device may say a pet had a walk (its switch, iCloud) is the app's to decide.

### What step 4c adds here: walks together

A walk somebody is on, that housemates close by may join, over the board of step 3a. Each phone records its own walk; the board only says that one is under way and who joined it. Bodies are `{"v":1}`: no place, route, distance, time beyond the stamp, or kind of walk.

- A `walk` row (frozen in 3a) is written by the device that records the walk: value 1 (``HouseholdTodayWalk/open``) while others may join, 2 once it is over or full; any other value reads as over. It is kept until 15 minutes after the start, and offered only within 15 minutes of its stamp whatever it says. Besides `passing` 2 its kind never lets it go to, or come from, a device of the walker's other than the one that wrote it (`HouseholdTodayRoster.mayPass`, asked by sender and receiver).
- A `walk-join` row (new token, frozen) says somebody joined: owner the walker, author the joiner, never the same person (``HouseholdTodayBoard/draftJoin(owner:item:keepUntil:now:)``); `passing` 2, and only from its writer to a current device of the walker's. Kept 15 minutes. The short name keeps one a joiner.
- ``HouseholdTodayBoard/walksToJoin(roster:blocked:now:)`` and ``HouseholdTodayBoard/joiners(of:roster:blocked:now:)`` read them: never one's own, never anybody blocked, at most seven joiners (``HouseholdTodayWalk/maxJoiners``). ``HouseholdTodayWalkDesk`` offers, closes and joins through ``HouseholdTodayDesk`` and calls `onWrote` so the radio tells those nearby.

Who is close by, the switch, the hangout leg and the gate are the app's.

### Its place on the walls

- **S3 wall.** The target depends on `FernletDomainModel`, `FernletFoundation`, `FernletCrypto` and `FernletConnections`, and on no `Private*` store. `CloudKitSync` and `AIProviders` have no dependency edge to it, so the strict build (`Scripts/spm-wall-check.sh`, `DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR`) fails either of them that imports it: the two walled modules never see a household row or key.
- **CloudKit.** CloudKit is an SDK framework and needs no package edge, so the compiler cannot refuse it. `S3BoundaryTests.proximityAndCloudSyncDoNotImportEachOther` does: no file here may import CloudKit, and no file of `CloudKitSync` or `AIProviders` may import this module.
- **No-tracking wall.** Nothing here speaks to iCloud. `NoTrackingBoundaryTests` pins the one file that does, and that no household file reads a name, an address or a number of anybody.
- **Background refresh.** `BackgroundRefreshBoundaryTests` lists the module as forbidden to the refresh handler, and ``HouseholdRefresher`` by name. Nothing in a household runs in the background in the first version.
- **Isolation.** No `defaultIsolation`: pure value types, two actors (``HouseholdSession``, ``HouseholdDrawerSession``), one Core Data store, and ``HouseholdRefresher``, which is the main actor's.

### Bounds

Every cap is a named constant of ``HouseholdBounds``: 8 members, 3 phones a person, 5,000 rows a shelf and 40,000 a phone, a 64 KB body, a 200 KB photo, a 256 KB sealed payload, 512 roster statements, 256 keys and 2,048 waiting records (256 a shelf). A phone that meets more than a limit allows keeps what it already holds and refuses the rest, with two exceptions that make room for what counts: a full roster drops statements that do not count, and a full key ring drops the oldest key that seals nothing on any shelf. It never traps. Reading bytes fails with a ``HouseholdDecodingError``, never past the end and never past a named limit; signing, sealing and opening fail with a ``HouseholdCryptoError``.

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

### Devices

- ``HouseholdDeviceRow``
- ``HouseholdDeviceKind``
- ``HouseholdDeviceEntry``
- ``HouseholdDeviceStanding``
- ``HouseholdDeviceEnding``

### Adding one's own device by code

- ``HouseholdDeviceCode``
- ``HouseholdDeviceCodeError``
- ``HouseholdNewDeviceRun``
- ``HouseholdDeviceCodeAsk``
- ``HouseholdDeviceOffer``
- ``HouseholdOwnDeviceHostRun``
- ``HouseholdDeviceCodePieces``
- ``HouseholdDeviceCodeAssembler``
- ``HouseholdKeptSecrets``

### The roster

- ``HouseholdStatement``
- ``HouseholdStatementContent``
- ``HouseholdAddRequest``
- ``HouseholdReplacingAdd``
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
- ``HouseholdHeldAhead``
- ``HouseholdRefresher``
- ``HouseholdRunGate``
- ``HouseholdStopReason``
- ``HouseholdStoring``
- ``HouseholdLocalStore``
- ``HouseholdLocalStoreError``
- ``HouseholdPersistedState``
- ``HouseholdStoreChanges``

### The drawer and a person's own zones

- ``HouseholdOwnZone``
- ``HouseholdDrawer``
- ``HouseholdDrawerSession``
- ``HouseholdDrawerParts``
- ``HouseholdDrawerReport``
- ``HouseholdDrawerRow``
- ``HouseholdDrawerKind``
- ``HouseholdKnownDrawerKind``
- ``HouseholdDrawerFormat``
- ``HouseholdDrawerSealer``
- ``HouseholdDrawerReading``
- ``HouseholdDrawerOutbox``
- ``HouseholdDrawerStoring``
- ``HouseholdDrawerError``

### Shared recipes

- ``HouseholdRecipeBody``
- ``HouseholdRecipeBodyError``
- ``HouseholdRecipeContent``
- ``HouseholdRecipeKey``
- ``HouseholdRecipePolicy``
- ``HouseholdRecipeOlderBuilds``
- ``HouseholdTextDigest``
- ``HouseholdRecipeDesk``
- ``HouseholdRecipeBookReading``
- ``HouseholdRecipeFiling``
- ``HouseholdRecipeMemoryFiling``
- ``HouseholdRecipeLedger``
- ``HouseholdArrivedText``
- ``HouseholdWaitingActs``
- ``HouseholdTextAct``
- ``HouseholdPhotoAct``
- ``HouseholdSharingAct``
- ``HouseholdVersionLink``
- ``HouseholdActParts``
- ``HouseholdActOutcome``
- ``HouseholdPhotoEdit``
- ``HouseholdRecipeShelf``
- ``HouseholdSharedRecipe``
- ``HouseholdOwnRecipeRow``
- ``HouseholdRecipeResolver``
- ``HouseholdResolvedRecipe``
- ``HouseholdRecipePlace``
- ``HouseholdRecipePhoto``
- ``HouseholdRecipeMerge``
- ``HouseholdRecipeParts``
- ``HouseholdPartKey``
- ``HouseholdPartDigest``
- ``HouseholdPartEntry``
- ``HouseholdRecipeQuestion``
- ``HouseholdRecipeAnswer``
- ``HouseholdVersionOffer``
- ``HouseholdKeptOriginal``
- ``HouseholdKeptLine``
- ``HouseholdOriginalChange``
- ``HouseholdVersionLineMark``
- ``HouseholdBookCopy``
- ``HouseholdRecipeCopies``
- ``HouseholdLeavingCopies``
- ``HouseholdCopiesInputs``
- ``HouseholdCopiesDecision``

### What the recipe screens read

- ``HouseholdRecipeListing``
- ``HouseholdRecipeEntry``
- ``HouseholdAddedBy``
- ``HouseholdOriginal``
- ``HouseholdOwnRecipeStanding``
- ``HouseholdPutInCandidate``
- ``HouseholdRecipePerson``
- ``HouseholdRecipeWait``
- ``HouseholdCameIn``
- ``HouseholdNewestRecipe``
- ``HouseholdCopyGroup``

### Shared products and foods

- ``HouseholdFoodTextAct``
- ``HouseholdFoodLink``
- ``HouseholdWaitingFood``
- ``HouseholdFoodKind``
- ``HouseholdFoodKey``
- ``HouseholdFoodBody``
- ``HouseholdFoodDesk``
- ``HouseholdFoodIndex``
- ``HouseholdFoodLedger``
- ``HouseholdFoodFiling``
- ``HouseholdFoodMemoryFiling``
- ``HouseholdFoodOriginal``
- ``HouseholdFoodEntry``
- ``HouseholdUnreadableFoods``
- ``HouseholdFoodListing``
- ``HouseholdFoodOutcome``
- ``HouseholdFoodCarriedOut``
- ``HouseholdFoodQuestion``
- ``HouseholdFoodBookReading``
- ``HouseholdSharedFood``
- ``HouseholdOwnFoodRow``
- ``HouseholdFoodShelf``
- ``HouseholdFoodField``
- ``HouseholdFoodChange``
- ``HouseholdFoodOffer``

### Groceries and basics

- ``HouseholdGroceryDesk``
- ``HouseholdGroceryShelf``
- ``HouseholdGroceryList``
- ``HouseholdGroceryLine``
- ``HouseholdGroceryPart``
- ``HouseholdGroceryAmount``
- ``HouseholdGroceryPlace``
- ``HouseholdGrocerySeen``
- ``HouseholdGroceryBasic``
- ``HouseholdGroceryDinner``
- ``HouseholdGroceryNew``
- ``HouseholdGroceryEdit``
- ``HouseholdGroceryChange``
- ``HouseholdGroceryCarried``
- ``HouseholdGroceryNames``
- ``HouseholdGroceryNotes``
- ``HouseholdGroceryFiling``
- ``HouseholdGroceryMemoryFiling``

### What passes only in person

- ``HouseholdTodayRow``
- ``HouseholdTodayHeader``
- ``HouseholdTodayDraft``
- ``HouseholdTodayKind``
- ``HouseholdTodayDishState``
- ``HouseholdTodayRank``
- ``HouseholdTodayPassing``
- ``HouseholdTodayFormat``
- ``HouseholdTodayBoard``
- ``HouseholdTodayName``
- ``HouseholdTodayEntry``
- ``HouseholdTodayTaken``
- ``HouseholdTodayStoring``
- ``HouseholdTodayDesk``
- ``HouseholdTodayReply``
- ``HouseholdTodayPartner``
- ``HouseholdTodayTalk``
- ``HouseholdTodaySide``
- ``HouseholdTodayStep``
- ``HouseholdTodayEnding``
- ``HouseholdTodaySchedule``
- ``HouseholdInPersonReport``
- ``HouseholdTodayBounds``
- ``HouseholdTodayError``

### The shared table

- ``HouseholdTableDesk``
- ``HouseholdTable``
- ``HouseholdTableDish``
- ``HouseholdDishKey``
- ``HouseholdDishBody``
- ``HouseholdTableSaid``
- ``HouseholdTableAnswer``
- ``HouseholdTableMeal``
- ``HouseholdTableTwice``
- ``HouseholdTablePut``
- ``HouseholdTableStanding``

### The fridge

- ``HouseholdFridge``
- ``HouseholdTub``
- ``HouseholdFridgePut``

### The home gym

- ``HouseholdGymDesk``
- ``HouseholdGymShelf``
- ``HouseholdGymList``
- ``HouseholdGymThing``
- ``HouseholdGymWeight``
- ``HouseholdGymChanges``
- ``HouseholdGymDraft``

### The house

- ``HouseholdHouseDesk``
- ``HouseholdHouseShelf``
- ``HouseholdHouseRoom``
- ``HouseholdHousePiece``
- ``HouseholdHouseSpot``
- ``HouseholdHouseThing``
- ``HouseholdHouseCategory``

### Plants and pets

- ``HouseholdPetsDesk``
- ``HouseholdPetsShelf``
- ``HouseholdPet``
- ``HouseholdPetLook``
- ``HouseholdPetKind``
- ``HouseholdPetCoat``
- ``HouseholdPetEars``
- ``HouseholdPetSize``
- ``HouseholdPlant``
- ``HouseholdDay``

### Walks together

- ``HouseholdTodayWalkDesk``
- ``HouseholdTodayWalk``
- ``HouseholdWalkOffer``

### Bounds and errors

- ``HouseholdBounds``
- ``HouseholdDecodingError``
- ``HouseholdCryptoError``
- ``HouseholdEditError``
