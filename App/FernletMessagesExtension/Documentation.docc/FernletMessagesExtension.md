# ``FernletMessagesExtension``

Fernlet's iMessage app: a composer that shares a recipe or one day's planned workout as a Messages
card, and a viewer that hands a received card to Fernlet for review.

## Overview

FernletMessagesExtension is a `com.apple.message-payload-provider` app extension whose principal
class, ``FernletMessagesViewController``, is an `MSMessagesAppViewController` built in UIKit — the
only UIKit target Fernlet ships. It links exactly one FernletKit product, `FernletExchangeWire`, and no
repository: `MessagesExtensionBoundaryTests` scans the whole target directory and allows only
`FernletExchangeWire`, `Foundation`, `Messages` and `UIKit` imports, because this code runs in a process
Messages hosts, and a store opened here would be a second persistence stack in the wrong process.

### Composing

The composer's whole view of the user's library is the bounded catalog the containing app
publishes into the App Group after each durable save (`FernletMessagesCatalogFileStore`: at most
100 recipes and 100 workouts). It never reads the app's stores. Workouts are in two lists (owner,
2026-12-12): **Finished**, from the last two weeks, and **Planned**; none goes with weights, and a
finished one's day is in the list only, never in its card. The compact
presentation shows up to four cards — the recipe picked in this session pinned first, or some
workouts of each list with the picked one among them — and the
expanded one adds search over the whole catalog. **Share** builds an `ExchangeMessageEnvelope`,
wraps it in an `MSMessage` with a template layout, and *inserts* it into the conversation's input
field; the person still presses Messages' own send button. Since 2026-09-24 the envelope is version
2 — the packet's raw JSON, deflated and base64url-encoded once — which carries about three times what
version 1 did: a realistic forty-step, sixteen-ingredient recipe fits. An item larger than a card can
carry (`ExchangeLimits`: Apple's 5,000-character URL limit, a 3,719-byte compressed frame, a 12 KiB
packet) never becomes a card Messages would refuse. Since 2026-11-30 (the owner's "Messages FILE
attachment", approved 2026-11-13) it goes into the draft as a **file** instead: the same packet as its
`.fernletrecipe` / `.fernletplan` (`ExchangeMessageFile` — byte for byte the Shortcuts export, so an
older Fernlet imports it through Shortcuts), written to the App Group's one-slot
`FernletMessages/Outgoing/` folder (`FernletMessagesOutgoingFileStore`, which empties itself before
each write) and handed to `MSConversation.insertAttachment`. The status says "Too long for a card, so
it's attached as a Fernlet recipe file." (or "…workout file."), the owner's wording; the person still
presses Messages' send button, and no helper text goes with the file (owner's call). On the receiving
iPhone the file opens in Fernlet (Share › Fernlet, or Files) into the same review a card opens — see
`ExchangeFileOpenRequest` in the app. A file that cannot be built or written, like any other failure,
says it couldn't insert. A recipe made in parts — the salad and
its homemade dressing takes 955 of the 5,000 characters — travels whole (recipe packet version 2), and
both the composer's preview and the received card put a "Parts: …" line, with the sender's part names,
above the note.

A planned workout's own notes travel inside its card too, and the recipient's Fernlet imports them.
So when a workout carries notes (`WorkoutPlanExchangePacket.includesNotes`), its composer row says so,
"Tomorrow · 5 exercises · Notes included" (2026-10-18, the owner's pick after the 2026-09-23 review
found the notes went unannounced); the preview line says what stays behind ("Goes without weights.", only for a planned workout without notes). Since World Review Batch 4 (`b4-msg-bubbles`,
owner, 2026-10-24) the card face's subcaption says it too — "2026-10-26 · 3 workouts · Notes
included" — as the recipe card's trailing caption always has; the card never shows the note text. A
finished workout's card reads "5 exercises", or "5 exercises · Weights included" when it was shared
from Move with the weights on.

The card artwork is drawn locally — since 2026-10-24 the World pixel scene: cream paper, the pixel
bowl or dumbbell, a grass strip under an ink line, and a framed "Fernlet recipe" / "Fernlet workout"
tag with the pixel fern, on a 1200×630 canvas that stays light in a dark conversation — so Messages
never fetches, and a recipient never sees, a private food photo.

### The World design (2026-10-24)

The panel is drawn in the app's design language (World Review Batch 4, `b4-msg-opening` …
`b4-msg-invalid`): the pixel fern and "Fernlet" over a Fraunces title, framed Recipes | Workouts, a
framed moss Share with a pixel share icon (faded until a card is picked), framed catalog cards with a
pixel bowl or dumbbell (the picked one ringed in moss with a check), a framed search field, the empty
catalog's sentence in a framed notice, a received card's counts in a framed card above a full-width
Review in Fernlet, and a pixel ⓘ over the three centred lines of a card that can't be opened. It
follows Dark Mode, Increase Contrast and Dynamic Type (the grid drops to one column, and the segments
stack, at accessibility sizes); today's panel was always light.

UIKit draws it, because this target may import only `FernletExchangeWire`, `Foundation`, `Messages` and
`UIKit`: ``FernletMessagesLook`` spells out the app's palette (WorldPalette's values) and type, and
`FernletMessagesFramedViews.swift` / `FernletMessagesPanelPieces.swift` rebuild FernletUI's framed
shapes. The faces (Fraunces SemiBold, DM Sans Regular and Medium) ship in `Fonts/` with their OFL
licences and register through the appex's own `UIAppFonts`, as the widget extension's do. The pixel
sprites are digit-keyed rows (``FernletMessagesSprite``), so the target's literal wall
(`LocalizationBoundaryTests` H2) reads no letters in them. The person's App colors pick is not read —
it lives in the app's defaults, and the extension reads only the App Group catalog — so the panel
keeps the default Oak and Moss. What the panel reads and writes did not change.

**One card builder, shared with the app (2026-09-30; the workout card since 2026-12-12).** A card — envelope URL, template
layout, artwork, summary line — is built by ``FernletMessagesCard`` with the copy in
``FernletMessagesCardCopy`` and the colours in ``FernletMessagesPalette``. Those two files are ALSO
members of the Fernlet app target, through a membership exception on this synchronized folder (the
precedent the widget files set), because the app's recipe Share screen composes the same card for
"Send in Messages" with `MFMessageComposeViewController`. The composer here inserts
`FernletMessagesCard.recipeMessage(for:)` and `workoutMessage(for:scheduledStartDayKey:)`, which Move's
share sheet sends too. A card composed in the app belongs to this
extension (the app embeds it), so it opens here exactly like one inserted from the composer. The
builder reads the recipe's name and counts off the envelope's validated card rather than the
packet's payload, so the shared files need no import beyond this target's four, even under the app
target's member-import visibility. `MessagesExtensionBoundaryTests` holds that the composer builds
through it, that no app file builds a card of its own, and that the membership exception lists
exactly those two files; `MessagesRecipeCardParityTests` exercises the builder from the app.

### Receiving

When a Fernlet card is opened (`willBecomeActive(with:)` with a selected message, or
`didSelect(_:conversation:)`), the controller decodes the message URL itself — either wire version,
so a card the 2026-09-23 build sent still opens — and re-validates the packet and its card through
`FernletExchangeWire`, whose inflate is bounded before it starts; it never trusts what the bubble
displays, and an envelope it cannot validate shows "This Fernlet item can't be opened" and writes
nothing. The decision is `FernletMessagesReceivedItem.resolve(messageURL:)`, a total, non-throwing
function in `FernletExchangeWire`; `showReceivedItem` is a thin switch over its three cases, each of
which draws a title and a status line.

**An opened card is drawn from its own URL and nothing else** (2026-09-30, after the owner's report
that receiving a recipe "pops up and is blank"). Until then it paid for the composer first:
`viewDidLoad` read and validated the whole App Group catalog and built a composer card per recipe (up
to 100, in the expanded style a received card opens in), and `willBecomeActive(with:)` read the
catalog again before looking at the selected message — all before the card's first frame, while
Messages shows its own blank panel with a spinner. Now `viewDidLoad` shows an opening state (the brand
mark on the panel's paper, every control hidden) — only while nothing is decided yet, so a card an
activation drew before the view loaded is never reset to that bare panel (Messages loaded the view
first in every run observed, but documents no order) — `willBecomeActive(with:)` makes one decision —
selected message → the card; none → re-read the catalog and draw the composer — and a presentation
change or search keystroke redraws only while the composer is up (`PanelState`). The composer still
reads the catalog fresh on every activation, and lazily if it is first drawn some other way.
`MessagesExtensionBoundaryTests.aReceivedCardIsDrawnWithoutTheComposersCatalog` holds that shape by
source scan. On the iOS 26.5 simulator the change is not measurable — a received card's **Review in
Fernlet** appeared 1.2–1.4 s after the tap (UI-test polling) with a 1-recipe, a 100-recipe and a
100-recipe catalog near the 1 MiB cap, before and after; the extension's own launch dominates — so it
is hardening, not a proven cause: it takes the coordinated catalog read, the one step on that path
that can wait on another process, off it. **Review in Fernlet** enqueues the validated packet into the App Group review inbox and opens
`fernlet://messages/recipe?id=…` (or `/workout`) — a link that carries an opaque inbox identifier
and nothing else. Nothing is imported here: the containing app presents the review, applies the
replay ledger and the calendar and safety checks, and saves only when the person confirms.

A card minted by this extension belongs to Fernlet, so a recipient without Fernlet gets Messages'
standard install prompt for Fernlet itself — the property that made an `MSMessage` card the wrong
transport for the separate Coach app, and the right one here. Messages matches the card to
`MSMessageExtensionBalloonPlugin:3RTUPF8FFH:MBO.Fernlet.MessagesExtension`, so the prompt also appears
on any device whose Fernlet has no such extension — a build older than 24 (the first TestFlight build
to carry it) — and on an iPad or a Mac, since the extension is iPhone-only. That prompt is empty while
Fernlet has no public App Store page, and a `data:` URL gets no browser fallback (Apple loads only an
HTTP(S) message URL when no app can open it). Every card carries one line meant for that recipient,
the layout's `trailingSubcaption` "Opens in Fernlet on iPhone" (`FernletMessagesCardCopy.cardOpensInFernlet`).
Messages draws a template layout itself, and Apple describes a recipient without the app seeing that
layout, so the line is *expected* to reach them; that is unverified.

**A blank card after a Fernlet update is Messages, not this extension** (confirmed by the owner
2026-09-30; it was the owner's "pops up and is blank" report). When Fernlet is updated or reinstalled
while Messages keeps running, pkd registers this extension under a new UUID, but the running Messages
process keeps asking for the old one: MobileSMS logs `Failed to start plugin; pkd returned an error:
... "no such plugin (uuid not found)"` and `[com.apple.Messages:AppCards] Loaded remote view.
Success=false`, and the card's sheet — blank for its first ~1.2-1.5 s even when all is well — is never
filled. The composer (+ > Fernlet) is blank in the same state, and every re-tap fails until Messages is
relaunched. None of this extension's code runs, so it cannot detect or repair it; force-quitting
Messages once after each Fernlet update is the fix, and the release checklist carries the tester note.
It reproduces on the simulator by reinstalling Fernlet while MobileSMS keeps running.

### What it keeps

Nothing of its own. The composer used to remember the last-picked recipe in the extension's own
`UserDefaults.standard` — a defaults domain the containing app cannot open, so "Delete everything"
could never clear it — and that write was removed on 2026-09-23. Its only writes are the review-inbox
records, which the app consumes and its wipe clears, and — since 2026-11-30 — the one outgoing file
attachment in the App Group's `FernletMessages/Outgoing/`, which the next attachment replaces and the
app's wipe clears too (`Tests/FernletTests/PrivacyWipeCoverageTests.swift`). It is the App Group rather than the
extension's temporary directory for exactly that reason: the app can reach it.

The appex ships its own `PrivacyInfo.xcprivacy`, because App Store Connect checks each executable
against the manifest of the bundle that carries it.
`MessagesExtensionBoundaryTests.theExtensionManifestDeclaresExactlyTheRequiredReasonAPIsItsBinaryUses`
holds that manifest to every source file compiled into the binary — this target plus the package
modules it links — and today they use no required-reason API, so it declares none.
`NoTrackingBoundaryTests` pins the same file for tracking flags.

### Icon

An iMessage app must ship an iMessage App Icon set — App Store Connect otherwise refuses the upload
(ITMS-90644 and relatives). `Assets.xcassets/iMessage App Icon.stickersiconset` carries Xcode's
twelve slots, including the 1024×768 Messages App Store image, and is wired through
`ASSETCATALOG_COMPILER_APPICON_NAME`. The art (owner-approved 2026-09-24, replacing the 2026-09-23
placeholder) is the smooth fern sprig the Home Screen icon carried until 2026-10-29, re-framed for 4:3: turned onto the 4:3 diagonal and
fitted, with 6% clearance, inside the superellipse the Messages "+" menu clips it to (36 × 27 pt on
iOS 26.5; Apple's own items there are circles). `Scripts/render-imessage-icon.py` renders all twelve
slots from that fern, kept as `Scripts/art/fern-sprig-icon-1024.png` now that the Home Screen icon is
pixel Sprout, and is the set's source of truth — never hand-edit the PNGs.

### Localization and accessibility

Every sentence lives in ``FernletMessagesCopy`` — or, for what a recipe card carries, in
``FernletMessagesCardCopy`` — and this target's `Localizable.xcstrings`, synced by
`Scripts/sync-string-catalogs.sh`; `LocalizationBoundaryTests` rules H1 and H2 hold every literal
here to "catalogued, or an argued token". ``FernletMessagesCopy`` passes no `bundle:` argument: an
appex's `Bundle.main` is its own bundle. The card copy passes `bundle: catalog`, because it is
compiled into the app too, where `Bundle.main` is the app's: ``FernletMessagesCardCopy/catalog`` is
this extension's bundle in either process — `Bundle.main` here, the embedded
`PlugIns/FernletMessagesExtension.appex` in the app — so a card composed by "Send in Messages" reads
out of this catalog, the three counts' hand-authored plural blocks included, and cannot read
differently from one inserted here in any language (fix round 2, 2026-09-30; round 1's app-side
lookup sent "1 servings"). The eight keys live in this catalog only: `Scripts/sync-string-catalogs.sh`
keeps them out of the app's harvest, and `MessagesExtensionBoundaryTests` keeps the app catalog free
of them. Either way a card reads in the sender's language, because the lookup runs in the sender's
process. Labels scale with Dynamic Type, each catalog card is one accessibility element whose
label is the item's title, and the target is inside the accessibility wall's scan.

### Haptics

Three, each answering the person's own tap, each beside words the panel already shows
(sounds-and-haptics Tier B, 2026-10-20, report B23): picking a different recipe or workout card plays
a selection tick (the card's moss outline is its visual twin); a card Messages took into the message
field plays a soft impact at half strength, as a heart sent in the app does; and every refusal or
failure — nothing picked, too large for a card, Messages would not take it, or a received card that
could not be handed to Fernlet — plays the error notification beside its status line. Never a sound.

The feels are ``FernletMessagesHaptic``'s, copied from FernletUI's `FernletFeedback` table (`tick`,
`logged`, `failed`), because this target cannot link FernletUI. That one file is the only place in the
target allowed a UIKit feedback generator: `Scripts/feedback-allowlist.json` names it, token by token,
with the invariant, and `FeedbackBoundaryTests` fails on any other. `MeshAndImportFeedbackTests` pins
the copy to FernletUI's events and the composer's three call sites by source. The system's Sounds &
Haptics switch governs them, as it governs every UIKit generator; Fernlet's own All / Fewer / Off level
lives in the app's defaults, which this process cannot read, so it does not reach the extension.

### Concurrency

The target builds in the Swift 5 language mode with `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, so
the controller and the copy vault are main-actor isolated. The two framework callbacks it passes —
`MSConversation.insert(_:completionHandler:)` and `NSExtensionContext.open(_:completionHandler:)` —
document no callback queue, so both hop to the main queue before touching UIKit, and the unannotated
one is marked `@Sendable` so it cannot silently inherit main-actor isolation.

### Testing

`FernletTests` does not link this target, so the controller itself cannot be exercised there. What
holds it instead: `FernletExchangeTests` (the envelope, card, limits, catalog and inbox logic the
controller drives), `ExchangeMessageEnvelopeV2Tests` (the version-2 wire, its inflate bound, its
capacity, and the version-1 cards that must keep opening), `ExchangeMultipartRecipeTests` (a recipe
made in parts as packet version 2, its versioned content hash, and the salad fixture on a card),
`MessagesReceivedItemTests` (which screen an opened card gets: the sender's own card opens as
itself, anything else is "can't be opened", nothing is empty), `MessagesExtensionBoundaryTests`
(imports, the copy vault's catalog, the manifest, and the received-card path's independence from the
catalog),
`MessagesRecipeCardParityTests` (the shared card builder, compiled into the app: the card's URL is
the envelope's own and opens as the same packet, and its face), `LocalizationBoundaryTests` H1/H2, and
every shipping-code wall, which since 2026-09-23 is held to
the full set of shipping roots by
`PowerOfTenBoundaryTests.everyShippingCodeWallScansEveryShippingRoot`. What a simulator cannot check
— two phones, real delivery, locked devices — is checked by hand
before a release.

``MessageTransportProbe`` is the Phase-0 device probe for carrying opaque bytes in `MSMessage.url`.
It has no call site, in shipping code or tests.

## Topics

### Composer and viewer

- ``FernletMessagesViewController``

### The recipe card (shared with the app)

- ``FernletMessagesCard``
- ``FernletMessagesCardCopy``
- ``FernletMessagesPalette``

### Copy

- ``FernletMessagesCopy``

### Haptics

- ``FernletMessagesHaptic``

### Phase-0 transport probe

- ``MessageTransportProbe``
- ``MessageTransportProbeError``
