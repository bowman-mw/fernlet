# ``AppServices``

Assorted iOS platform-service shims — Vision food capture, nutrition-label OCR, local notifications, the App-Group recipe-import queue, and WeatherKit ambience — kept out of the app target so the features they back are module-testable.

## Overview

`AppServices` is the Layer-6 "[S] platform shims" grab-bag of the FernletKit carve-up: small, mostly stateless services that wrap an Apple framework (Vision, CoreImage, UserNotifications, WeatherKit, CoreLocation, `NSFileCoordinator`) behind types the app and unit tests can hold without touching that framework directly. Nothing here owns durable app state — the one file this module writes (the pending-recipe JSON) is a hand-off queue, not a store — and nothing here renders UI; the SwiftUI surfaces that consume these services (`FoodCaptureRouter`, `NutritionLabelCameraSheet`, `BarcodeScanView`, `HomeView`, `SettingsSheet`, `ContentView`, and friends) all live in the app target.

The food-capture half is three parallel pipelines feeding the app's single meal-logging cascade. ``BarcodeScanner`` (with the ``BarcodePayloadDetecting`` seam and its production conformer ``VisionBarcodeDetector``) reads retail product barcodes off still photos, sharing its symbology list with the app's live VisionKit scan path. ``NutritionLabelScanner`` is the deepest pipeline: CoreImage perspective-correction and contrast preprocessing, Vision text recognition primed with label vocabulary, then a pure, heavily fuzz-tolerant line parser producing a ``NutritionLabelResult`` (including dual-column "as prepared" labels via ``DualColumnScanResult``, and %-Daily-Value back-solving against the shared `FDADailyValues` table in `FernletDomainModel`). ``VisionFoodImageClassifier`` (behind ``FoodImageClassifying``) labels whole meal photos on-device, and the pure ``FoodImageTaxonomy`` filters those labels down to concrete foods and composes the short description the store's meal resolution consumes. In every pipeline the Vision work runs in a detached task and the parsing/filtering logic is pure, which is what makes the `NutritionLabelScannerTests` / `MealPhotoRecognitionTests` suites possible without a camera.

The remaining services are independent of one another. ``NotificationService`` is the app's entire local-notification surface (authorization, the opt-in gentle daily check-in, the best-effort mesh session-message ping, the guided workout's in-session rest-end, hold-end and cardio segment-end cues for a phone in the background, and the cooking step timer's one "Timer's up" cue (`replaceCookingTimerCue(endingAt:soundFileName:addressing:now:)`, 2026-12-01, naming no recipe) — each scheduled only while a run is live, replaced on every move of the run, cancelled when it ends, and never a reason to ask for permission); its notable invariant is that the pending notification request itself is the persisted check-in preference — there is no shadow flag to drift. ``SharedRecipeImportQueue`` is the `NSFileCoordinator`-guarded App-Group JSON file through which the `FernletShareExtension` hands shared recipe URLs to the app; `FernletStore` drains it on launch/foreground with retry, budget-deferral, and delete-everything semantics captured on the type. ``WeatherKitService`` provides the opt-in, privacy-lean weather surfaces (mood-recovery prompt, walk-friendliness ``WeatherComfort``, Home-ambience ``WeatherAmbient``): coarse location only, a shared 90-minute conditions cache, coalesced in-flight requests, a persisted budget of ten WeatherKit calls a day (``WeatherRequestBudget``, stored by ``WeatherRequestBudgetStore`` and cleared by "delete everything") with a 30-minute hold after a failed call, and `nil` on every failure — a spent budget included — so weather can never block or nag. ``WeatherKitService/coarseLatitude()`` (2026-11-27) hands Home's "Short days" card the latitude of the fix the app already holds, rounded to 1°, for an on-device day length: it never asks for a location or a permission and never fetches.

**Position relative to the S3 wall:** `AppServices` sits entirely outside the sealed side — its only in-package dependencies are `FernletDomainModel` and `AIProviders`, and it never touches a `Private*` store. The `AIProviders` edge is wall-legal and points *downward* (toward the walled module, not from it); it exists solely so the `RecipeDefinition(importedRecipe:)` bridge in this module (and its `init(reimported:preserving:)` refresh variant, which re-imports a saved recipe's source page while keeping the user's photo id and notes) can consume `AIProviders`' `ImportedRecipe` when a web import lands. Nothing in this module can widen the wall: the wall constrains what `AIProviders`/`CloudKitSync` may import, and this module only gives them nothing.

**Concurrency:** the target deliberately has no `defaultIsolation(MainActor.self)` — isolation is mixed per type. ``WeatherKitService`` is an explicitly `@MainActor` singleton whose CoreLocation delegate callbacks hop back to the main actor; everything else is `nonisolated` value types, protocols, or caseless namespaces whose async statics detach for Vision/CoreImage work. Privacy posture is uniform: all image analysis is fully on-device, the weather types are stripped to booleans and a coarse sky bucket before leaving the service, and notification content re-sanitizes any peer-supplied name defensively.

## Topics

### Barcode capture

- ``BarcodePayloadDetecting``
- ``VisionBarcodeDetector``
- ``BarcodeScanner``

### Meal-photo classification

- ``FoodImageClassifying``
- ``VisionFoodImageClassifier``
- ``FoodImageClassification``
- ``FoodImageTaxonomy``

### Nutrition-label scanning

- ``NutritionLabelScanner``
- ``NutritionLabelResult``
- ``DualColumnScanResult``
- ``NutritionLabelScanError``

### Shared recipe imports

- ``SharedRecipeImportQueue``
- ``SharedRecipeImportRecord``

### Shared recipe reviews

Since 2026-11-30 the share extension no longer writes the queue above. It leaves one record per share
(a page with what Safari loaded of it, a link, a caption's text, or up to 20 pictures) in
``SharedRecipeInbox``, and the app opens each in the recipe editor for review. Every field is bounded
where it is read, records expire after a week, and "delete everything" empties the inbox. The queue
stays for links the app itself defers (a pasted link on a day the on-device model is resting) and for
records an older build of the extension left behind.

A share's pictures are files beside its record (`<id>.jpg`, then `<id>-02.jpg` up to `<id>-20.jpg`),
listed in share order in `photoFileNames`; a record written before several pictures were supported has
only `photoFileName`, and still reads. ``SharedRecipeInbox/photos(for:)`` opens a picture only under
the name it would generate itself for that record at that place in the list, so no path from the JSON
is ever followed, and reads at most 20 pictures and 32 MB for one share. Removing, evicting, purging
and clearing a record all delete every picture file it could own.

The inbox only hands the pictures over, in order. What they read as is decided by the app and
`AIProviders`: one picture is one recipe; several are read one by one into parts (`RecipePartsReader`),
which the app's parts screen confirms before one recipe editor per recipe saves them as linked recipes
(the app page's "A recipe can also arrive from outside"). The record and every picture of it are
removed when that review ends, however it ends.

Since 2026-12-03 the app keeps a small note beside each record about its review
(``SharedRecipeReviewNote``, `<id>.review`, written only by the app): when the review was first shown,
how many readings of the share were started and never came back, and which of its recipes are already
saved. Three rules read it. A share whose review was shown once never opens by itself again: left open
when the app was closed, it waits behind the Food page's one "shared recipes waiting" row. A share
whose reading never came back twice (``SharedRecipeInbox/maxUnfinishedReadings``: the app crashed, hung
or was closed each time) is not read a third time; its review opens on the page that asks for the
recipe's text or a screenshot. And a share of several recipes stopped partway does not offer the
saved ones again. The note is deleted with its record by ``SharedRecipeInbox/remove(_:)``, treated as
the record's own file by ``SharedRecipeInbox/purgeExpired(now:)`` (so a note the extension leaves
behind when it evicts a record goes at the next purge), and gone with the directory on "delete
everything". It is never written for a share that has left the inbox, and removing a share twice is
no failure: the end of a review can be reported more than once.

- ``SharedRecipeInbox``
- ``SharedRecipeInboxRecord``
- ``SharedRecipeReviewNote``
- ``SharedRecipeLink``

## Localization

The module owns a `Localizable.xcstrings` (added by the 2026-08-22 accessibility review, T2-19). It exists because two places in `AppServices` produce a sentence a **person** reads. ``NotificationService`` is the first, and a notification body is read in the hardest place to catch a mistake — on a Lock Screen, or spoken by Announce Notifications and a Braille display, with the app not even running. ``WeatherKitService/moodRecoveryPrompt()`` is the second: the gentler-day line the app draws on Home, a bare literal until 2026-10-25 that read English in every language. Their strings resolve through `String(localized:…, bundle: .module)`; without the `bundle:` the lookup goes to `Bundle.main` (the app's), misses this module's catalog, and returns English forever with a clean build and no failing test. `LocalizationBoundaryTests` enforces both halves — the `bundle:` rule and the catalog file's continued existence.

Three of those bodies describe the user — the rest-ended and cardio segment-ended cues' and the cooking timer cue's "when you're ready" — and Spanish agrees that word with them (*lista*). They resolve through FernletDomainModel's `AddressedCopy`, with a `LocalizedStringResource` built against `bundle: .module`, for the term of address `replaceWorkoutCues(_:soundFileName:addressing:now:)` is handed: the app passes the effective body profile's `BiologicalSex.termOfAddress` at each schedule (gendered-address lane, 2026-10-21).

Nothing else in this module localizes, and that is correct rather than an omission: `WeatherComfort`/`WeatherAmbient` expose *typed* values for the app target to render, `SharedRecipeImportQueue` moves URLs between processes, and `NutritionLabelScanner`'s vocabulary is matching input — tokens, all of it. Add a key here only when a person reads the string.

### Notifications

- ``NotificationService``
- ``NotificationService/WorkoutCue``
- ``NotificationService/WorkoutCueKind``

### Weather and ambience

- ``WeatherKitService``
- ``WeatherComfort``
- ``WeatherAmbient``
- ``AmbientSky``
- ``WeatherRequestBudget``
- ``WeatherRequestBudgetStore``
