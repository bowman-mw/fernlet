# ``FernletExchangeWire``

The portable exchange core: versioned recipe and workout-plan packets, the bounded card and
`MSMessage.url` envelope a Fernlet Messages card carries, and the App Group catalog and review
inboxes the extension and the containing app share.

## Overview

FernletExchangeWire is the one FernletKit product the Messages extension links
(`.library(name: "FernletExchangeWire", …)` in `FernletKit/Package.swift`), and it is kept small enough
to live in a process Messages hosts: Foundation, CryptoKit, Compression (Apple's system framework,
for the version-2 envelope's DEFLATE, since 2026-09-24), `FernletDomainWire` and `FernletDomainCore` and nothing else — no
repository, no store, no sync, no HealthKit, no Proximity, no `Private*` module, and since 2027-01-01
no `FernletDomainModel`. A Swift binary keeps every type and protocol conformance of each module it
links, so the extension carried the whole domain model, about 5 MB a slice, for two wire types; those
types' stored shapes moved to `FernletDomainWire`, and what reads the domain model (building a packet
from a saved recipe or a planned workout, asking the exercise catalogue about a shared line) stayed in
`FernletExchange`, which re-exports this module. So every other module and the app keep writing
`import FernletExchange` and see the same names. The extension has no exercise catalogue (it carries
no workout pack), and says so where a shared workout's lines ask
(``WorkoutPlanExchangePacket/sharedWorkout(isExerciseName:)``). The containing app links it too, through the umbrella
`FernletKit` product, for four things: the Files and Shortcuts exchange (`ExchangeIntentService`,
`ExchangeFileIntents`, the `.fernletrecipe` / `.fernletplan` document types declared in
`FernletExchangePackets.swift`), the app half of the Messages hand-off
(`FernletMessagesCatalogPublisher`, `FernletMessagesRecipeImport`, the two review sheets), the
recipe share codec, and — since 2026-09-30 — composing a recipe card itself: the recipe Share
screen's "Send in Messages" builds a ``RecipeExchangePacket`` and an ``ExchangeMessageEnvelope``
and hands the card to `MFMessageComposeViewController`, through the extension's own card builder
(`FernletMessagesCard`, compiled into both targets). There is still ONE envelope and ONE card
format: the app's card and the extension's are the same bytes (`MessagesRecipeCardParityTests`).

**The rule that shapes the whole module: a packet carries data, never a decision.** Nothing here
opens a repository, resolves a duplicate, applies a collision policy, schedules a workout or saves a
recipe. Every type validates bytes and stops. Import policy — the replay ledger
(`ExchangeImportLedger`), the calendar preview, the safety filter, the duplicate policy, the review
gate — lives in the app, which is the only process that can see the canonical stores. That is what
lets both processes reject malformed input *before* either considers touching a store, and what keeps
the extension's footprint down to "can render a card and write one inbox record".

### Packets

``RecipeExchangePacket`` and ``WorkoutPlanExchangePacket`` are the two portable payloads. Each is a
versioned JSON document (`fernlet.exchange.recipe` / `fernlet.exchange.workout-plan`) with a
`packetID`, an `originContentID` and a lowercase-hex SHA-256 `contentHash` over every other field.
The hash is **integrity, not authentication**: it detects a truncated or edited file and proves
nothing about who produced it (signing and trust live in `ProximityKit`). It also gives the app's
replay ledger a stable identity, which is why a forwarded message still maps to the same import.

A workout plan's session notes are the sender's own words and travel inside the packet.
``WorkoutPlanExchangePacket/includesNotes`` says whether any do; it is derived from the plan, so it
is neither encoded nor hashed. The iMessage app's composer reads it to say "Notes included" before
the person sends (2026-10-18), while the card face shows only the date and the session count.

A workout plan is version 1, version 2 when a shared workout carries the sender's weights, and
**version 3 when it has structured exercises** (2026-12-24, `CoachExercise.isStructured`: a superset, a
drop set, a backup and the like) or its coach's id, whose keys an older reader would re-hash without. Each carries only its
own shape, the packet stamps the plan with the lowest `schemaVersion` that holds it, and a plan without
structured exercises is byte for byte what it was. A recipe is version 1 when it is one part — byte-for-byte what every
earlier build wrote — and **version 2 when it is made in parts** (2026-09-24): a salad and its
homemade dressing carry the payload's `components` partition, which an older reader could not keep
(it re-hashes the payload it decoded, without the unknown key), so the version is the gate and an
older build refuses the file as a format it does not know rather than calling it corrupt. **The
content-hash scheme is versioned with it**: both schemes are SHA-256 over the canonical pre-image,
the pre-image carries the version, so neither can verify the other's packets, and each version may
carry only its own shape — scheme 1 never holds `components`, scheme 2 always does
(`ExchangeMultipartRecipeTests` checks the scheme-2 digest against a pre-image it builds itself).

A recipe that has **alcohol** in it is **version 3** (2026-11-30), in one part or several: each
ingredient line then states its grams of alcohol (`SharedRecipeIngredient.alcohol`, written only
above zero), so the friend's copy counts the calories the sender's does. The number sits inside
the hash, which an older reader could not verify, so the version is again the gate. Every recipe
without alcohol still goes out as version 1 or 2, byte for byte as before; a version 1 or 2
packet that carries alcohol is refused, and so is a version 3 packet that carries none, so a
recipe has one valid version (`AlcoholSharedRecipeTests`). The paste text and the mesh carry the
same optional key and need no version.

A recipe that **uses other saved recipes** brings them as recipes of their own since 2026-12-12 (owner:
"Yes, send them too"), and needs no version. The packet's `recipe` is what it always was: the whole
recipe, flat, each recipe it uses a fixed ingredient with its steps in a labelled leading part. The
recipes go beside it in ``RecipeExchangePacket/usedRecipes`` (``RecipeExchangeUsedRecipes``), an
optional key the content hash does not cover, so an older build ignores it, its hash check still
passes, and it opens the flat recipe. The key has a hash of its own, taken over the packet's hash, and
``RecipeExchangePacket/decode(_:)`` refuses it when that fails or its shape is not one a sender writes: at
most `SharedRecipeLimits.maxSubRecipes`, each inside the usual limits, each naming only recipes before
it. ``RecipeExchangePacket/importPayload`` puts them back for the importer. A recipe that uses none has
no key. What does not fit is dropped in one order: a card too small for them becomes a file that holds
them; past the file's 64 KiB, or when a receiver would refuse one of them, the packet goes without
them, the recipe still whole. The App Group catalog drops them before it drops an item
(`MessagesUsedRecipesTests`).

Their encodings are **frozen**. `ExchangeCoder` pins `.sortedKeys` and `.withoutEscapingSlashes`, and
the private `RecipeHashInput` / `WorkoutPlanHashInput` pre-images are the hashed bytes — adding,
renaming or retyping a field in either changes the digest of every already-exported file, which then
fails ``ExchangePacketError/invalidHash``. `WorkoutPlanHashInput` transitively freezes `CoachPlan`'s
coding keys, because the whole plan is inside the digest.

`ExchangeRecipePayloadBuilder` (in `FernletExchange`) and ``ExchangeWorkoutPlanBuilder`` build the payloads from domain
values only (a `RecipeDefinition` plus its `FoodItem`s; one day's `PlannedWorkout`), and
``ExchangeRecipePayloadValidator`` holds the recipe bounds the app-side share codec historically
enforced (servings, name and note length, ingredient and step counts), plus the shape of a multipart
recipe's `components` partition when a payload carries one. The recipe builder has two forms (multipart
recipes, 2026-09-24). `ExchangeRecipePayloadBuilder.payload(for:foodItems:)` is what EVERY build can
read: byte-identical to earlier builds for a one-part recipe, and a multipart recipe comes out flattened
(whole recipe, section-labelled steps, no `components` key) — what an older reader makes of a multipart
share; no shipping wire sends it any more. `ExchangeRecipePayloadBuilder.componentPayload(for:foodItems:subRecipeIndex:)`
adds the partition. It is the form for the paste text, the mesh, and ``RecipeExchangePacket``, which
versions its own hash (above). It also carries an ingredient's fractional grams
(`SharedRecipeIngredient.preciseMacros`, 2026-09-29) when its food has them, written at tenths of a
gram; ``ExchangeRecipePayloadValidator`` refuses one that does not round, at tenths, to the ingredient's
whole-gram fields, so an older and a newer reader count the same grams. That key is ignorable
on the paste text and the mesh, but not inside a hash: ``RecipeExchangePacket`` strips it before
hashing in both versions and refuses a packet that carries it, and `payload(for:foodItems:)` strips it
too. A file, Shortcut or Messages card therefore rounds a 3.4 g ingredient to whole grams. A web-imported recipe
currently exchanges with **no ingredients** — its ingredient lines live in `webImport`, which the
builder does not read — and `FernletExchangeTests.webImportedRecipesShareWithNoIngredientsAPinnedDefect`
pins that as a known defect awaiting an owner decision, not a specification.

### The Messages envelope

``ExchangeMessageEnvelope`` is the serverless `MSMessage.url` payload: a `data:` URL carrying one
packet, and the bounded ``ExchangeCardMetadata`` that describes it for the bubble. The card is
**display only**: the receiving side decodes the packet through its own `decode`
(``ExchangeMessageEnvelope/validatedPayload()``) and derives the card from it, so a hand-edited
bubble cannot misdescribe what an import would do.

There are two wire versions, and every build from 2026-09-24 on reads both:

- **Version 2** — written since 2026-09-24. The packet travels as raw JSON inside a small document
  (`format`, `formatVersion`, the packet under `recipe` or `workoutPlan`, and a workout plan's
  `scheduledStartDayKey`), which is deflated (raw DEFLATE — Apple Compression's `.zlib`, no zlib
  header) behind a four-byte header — magic `F`, frame version `2`, the document's length as a
  big-endian `UInt16` — and base64url-encoded ONCE, unpadded, after the prefix
  `data:application/vnd.fernlet.exchange.v2,`. No card travels: the receiver derives it.
- **Version 1** — the 2026-09-23 build. The envelope's own JSON (the packet base64'd into
  `packetData`, the card beside it) base64'd again after `data:application/vnd.fernlet.exchange+json;base64,`.
  Read, never written: a card already in a conversation must keep opening, and an envelope whose
  card disagrees with its packet is still rejected.

The prefix picks the reader, and each reader accepts only its own encoding. Version 1's two base64
passes cost 16/9 of the packet's size; version 2's single pass over deflated JSON is why the same URL
now carries about three times as much: on a realistic sixteen-ingredient recipe, version 1 ran out
at five steps (a 2.5 KB packet) and version 2 carries all forty (7.8 KB, deflated to a 3.5 KB frame).
`ExchangeMessageEnvelopeV2Tests` measures that, and pins two version-1 cards minted by the
2026-09-23 build — and the version-1 content-hash pre-images, as literals — so the old wire cannot
silently stop opening.

**The inflate is bounded before it starts.** DEFLATE reaches about 1,032:1, so a 3.7 KB frame could
otherwise claim almost 4 MB inside a process Messages hosts. The frame's declared length is checked
against ``ExchangeLimits/maxMessageDocumentBytes`` (one packet at
``ExchangeLimits/maxMessagePacketBytes``, 12 KiB, plus a 1 KiB margin) before a byte is inflated; it
then becomes the inflater's hard ceiling — the output closure throws the moment the running total
would pass it — and the inflated count must equal it exactly, so a truncated stream or one that lies
about its length is refused rather than half-read. The Swift overlay's `OutputFilter` does the work,
so the seam needs no unsafe pointer and no Power-of-10 allowlist entry.
`FernletCoachLink` reuses this module's DEFLATE and base64url helpers through `package` access.

The bounds in ``ExchangeLimits`` come from Apple, not from taste. Apple documents that an
`MSMessage` URL "cannot be longer than 5,000 characters"; ``ExchangeLimits/maxMessageURLCharacters``
is that number, and both envelope bounds are derived from it: ``ExchangeLimits/maxMessageFrameBytes``
(3,719 — the largest version-2 frame whose unpadded base64url fits after the 41-character prefix) and
``ExchangeLimits/maxMessageEnvelopeBytes`` (3,711 — the version-1 equivalent after its 50-character
prefix). ``ExchangeLimits/maxMessagePacketBytes`` is the review inbox's per-record cap, so every card
that opens can be handed to Fernlet for review. Until 2026-09-23 the envelope bound was 16 KiB, so a
large recipe passed every check here and then failed inside `MSConversation.insert` with nothing to
say why; now anything too large is refused up front with ``ExchangePacketError/tooLarge``. The limit
is still unmeasured on hardware,
and raising it needs that measurement, never the file limits (64 KiB recipes, the coach-plan paste
limit for plans).

### Too long for a card: the file attachment

Since 2026-11-30 an item the envelope refuses for size travels as a **file** in the conversation
instead (the owner's "Messages FILE attachment", approved 2026-11-13). ``ExchangeMessageFile`` is that
file: the packet's own encoded bytes as a `.fernletrecipe` (`com.mbo.fernlet.recipe`) or
`.fernletplan` (`com.mbo.fernlet.workout-plan`) — the existing exchange formats, byte for byte what the
Shortcuts export writes, so there is no new format or version and an older build imports it through
Shortcuts. Its bounds are the file bounds (64 KiB for a recipe, the plan paste limit for a plan), and
its name is the item's own, made safe by ``ExchangeMessageFile/filename(for:pathExtension:)`` — the
one rule the Shortcuts export now uses too. A one-day plan carries the sender's day inside it
(`startPolicy` `.fixedDate`), so its review opens on that day as a card's does.

The iMessage app writes it to ``FernletMessagesOutgoingFileStore`` — one slot in the App Group's
`FernletMessages/Outgoing/`, emptied before every write and by the app's wipe — and inserts it with
`MSConversation.insertAttachment`; the app's "Send in Messages" adds it to its Messages draft.

``FernletExchangeFileItem`` is the receiving half and the file-borne twin of
``FernletMessagesReceivedItem``: total and never throwing, it resolves a file's bytes and extension to
the recipe or plan review record, or ``FernletExchangeFileItem/invalid``. Its records come from
``FernletMessagesInboxRecord/init(openedFile:receivedAt:)`` and
``FernletMessagesWorkoutInboxRecord/init(openedFile:receivedAt:)``, bounded by the FILE limits rather
than the inbox's card-sized ``FernletMessagesInboxLimits/maxPacketBytes``. They are never enqueued —
the app holds one in memory for its review — so the inbox's cap, and the invariant that every card that
opens fits it, are unchanged. `MessagesFileAttachmentTests` pins all of it.

### Opening a card

``FernletMessagesReceivedItem`` is what the extension shows for a card someone opened, decided from
the card's URL alone (2026-09-30): ``FernletMessagesReceivedItem/recipe(_:card:)``,
``FernletMessagesReceivedItem/workoutPlan(_:card:)`` — already the review-inbox record it will be
handed on as, so a plan card that opens can always be handed to Fernlet — or
``FernletMessagesReceivedItem/invalid``. It is total and never throws, so no input, `nil` included,
yields an empty screen, and it reads no file: opening a card needs nothing from the App Group catalog,
which is the composer's. It lives here rather than in the extension's view controller so
`MessagesReceivedItemTests` can drive it with the sender's own encoder; the extension's
`showReceivedItem` is a thin switch over it.

### The App Group documents

Three coordinated files in the `group.MBO.Fernlet` container, all written atomically with
`.completeFileProtection` and read through `NSFileCoordinator`, because two processes touch them:

- ``FernletMessagesCatalogFileStore`` — `FernletMessages/MessagesCatalog.json`, the bounded,
  privacy-filtered ``FernletMessagesCatalog`` (at most 100 recipes and 100 workouts, at most 30
  of them finished ones from the last two weeks, 1 MiB) that **the app publishes** after a durable save and **the extension only reads**. It is the
  extension's whole view of the user's library: ``FernletMessagesRecipePicker`` and
  ``FernletMessagesWorkoutPicker`` search and order it, and nothing here can widen access to a
  repository. Because it is the whole view, the app's publisher leaves out an item these types
  refuse (a recipe past the 24-serving bound, a plan title past 120 characters) instead of failing
  the publish — one such item used to freeze the extension on a stale catalog.
- ``FernletMessagesInboxStore`` and ``FernletMessagesWorkoutInboxStore`` — `FernletMessages/Inbox/`,
  where **the extension enqueues** an independently validated received packet
  (``FernletMessagesInboxRecord`` / ``FernletMessagesWorkoutInboxRecord``) and **the app consumes**
  it once its review is presented. Twenty records, seven days, 384 KiB each; expired records are
  purged at launch and before every enqueue.

The extension hands off with ``FernletMessagesInboxLink`` — `fernlet://messages/recipe?id=<uuid>` or
`…/workout?id=<uuid>` — which carries an **opaque inbox identifier and nothing else**: never a
packet, never a title, so the deep link leaks nothing a URL log could keep.

Production never falls back: if the App Group container cannot be resolved, the stores report
failure rather than writing somewhere less protected.

**Wiping.** All three documents are content the user can delete. The app's "Delete everything"
funnel clears the catalog (`messagesCatalogPublisher.clear`, unconditionally since 2026-09-23) and
both inboxes (`FernletMessagesRecipeInboxCoordinator.clear`); see `Tests/FernletTests/PrivacyWipeCoverageTests.swift`. The
extension itself persists nothing outside these files.

### Position relative to the walls

On the **S3 wall**: a portable, non-walled Layer-1 target over `FernletDomainModel`; it names no
sealed type and reaches no `Private*` store, and `MessagesExtensionBoundaryTests` pins that the
extension imports nothing but this module and Apple UI frameworks. On the **no-tracking wall**: it
holds no HTTP client and names no host — the only URLs it builds are `data:` and `fernlet:` URLs. On
the **localization wall**: every string here is a token (formats, wire keys, the `fernlet` scheme)
and stays English; display copy lives in the extension's `FernletMessagesCopy` and the app. On the
**Power-of-10 wall**: every loop is bounded — by a catalog or inbox limit, or by a fixed list — and
the one decompression is bounded by a declared length checked before it starts (R3's framing rule;
`SealedPayloadFraming` is the precedent).

**Concurrency.** The target declares no default isolation, and every type is `nonisolated`: the
packets, records, cards and limits are `Sendable` values, and the three file stores are plain
structs holding a `FileManager` and a URL, because the MainActor-default extension, the
MainActor-default app and its App Intents all call them. Cross-process safety comes from file
coordination, not from an actor — the other writer is a different process.

## Topics

### Packets and payloads

- ``RecipeExchangePacket``
- ``RecipeExchangeUsedRecipes``
- ``WorkoutPlanExchangePacket``
- ``ExchangeRecipePayloadValidator``
- ``ExchangeWorkoutPlanBuilder``
- ``ExchangeWorkoutLine``
- ``ExchangeWorkoutWeight``
- ``ExchangePacketError``

### The Messages envelope

- ``ExchangeMessageEnvelope``
- ``ExchangeMessagePayload``
- ``ExchangeCardMetadata``
- ``ExchangePacketKind``
- ``ExchangeLimits``
- ``FernletMessagesReceivedItem``

### The file attachment

- ``ExchangeMessageFile``
- ``FernletExchangeFileItem``
- ``FernletMessagesOutgoingFileStore``

### The App Group catalog

- ``FernletMessagesCatalog``
- ``FernletMessagesRecipeCatalogEntry``
- ``FernletMessagesWorkoutCatalogEntry``
- ``FernletMessagesCatalogFileStore``
- ``FernletMessagesCatalogLimits``
- ``FernletMessagesRecipePicker``
- ``FernletMessagesWorkoutPicker``
- ``FernletMessagesWorkoutDay``

### The review inboxes and hand-off link

- ``FernletMessagesInboxStore``
- ``FernletMessagesInboxRecord``
- ``FernletMessagesWorkoutInboxStore``
- ``FernletMessagesWorkoutInboxRecord``
- ``FernletMessagesInboxLimits``
- ``FernletMessagesInboxLink``
- ``FernletMessagesInboxTarget``
- ``FernletMessagesInboxDestination``
