# ``FernletShareExtension``

The share-sheet extension that hands a recipe page, link, caption or pictures to Fernlet for review.

## Overview

FernletShareExtension is a `com.apple.share-services` app extension. Its `NSExtensionActivationRule` accepts one web page, one web URL, plain text, or up to 20 images, so it appears in the share sheet for Safari pages, links and captions shared from other apps, and photos or screenshots of a recipe, including a recipe spread over several screenshots. The principal class, ``ShareViewController``, saves what was shared as one record in an App-Group inbox, then tries to open Fernlet at the review screen for that record.

### What is read

``SharePayloadReader`` looks at every attachment of the share, at most 32, and takes the first page, link and text, and every picture up to 20, into a ``SharedPayload``:

- **A Safari page.** `SharedRecipePage.js` is the extension's `NSExtensionJavaScriptPreprocessingFile`: Safari runs it in the page being shared and passes its result along. It returns the page's address and title, the text of each `application/ld+json` script block, the page's visible text, and the address in its `og:image` tag. The script only reads the page Safari already loaded.
- **A link.** A URL attachment, delivered as a `URL` or a `String`. Only `http` and `https` addresses count.
- **Plain text.** Text that is nothing but one web address is treated as a link. Anything else is kept as text (``SharedText``), and its first web link, found with `NSDataDetector`, stands in when nothing else gave an address.
- **Pictures.** Up to 20 images, kept in share order, each reduced by ``SharedPhotoEncoder`` with ImageIO to a JPEG no larger than 2048 pixels on its longest side (1280 if that comes out over 4 MB). An original is never decoded at full size, and its metadata is not kept.

A share extension has a small memory budget, so the pictures are loaded strictly one after another, after everything else: the next original is not asked for until the one before has been reduced and released. The extension never holds more than one original, and the reduced copies together stay within 32 MB; a picture that would pass that total is left out. Starting new loads stops after 120 seconds in all, and the share goes on with what was read.

The extension makes no network request and never reads the pasteboard. A page's picture address is stored, not fetched. Reading the recipe out of the page is the app's job, later.

### What the app does with it

The extension only gathers and hands over. In the app, one picture, a caption or a page opens the recipe editor pre-filled, as before. Several pictures are read on the phone one at a time, each into its recipe lines, and together into parts: a sauce on one slide, an oil on the next, the dish itself (`RecipePartsReader` in `AIProviders`; a caption with part headings such as "For the sauce:" reads the same way). A line of a later part that names an earlier one is linked to it by rules, and when the on-device model is on, one further on-device call is asked about the lines the rules left unlinked; code checks each answer and keeps it only as a link marked to check. The app's parts screen then shows each part with its picture for the person to confirm, offers a picture with no recipe text as the recipe's photo, and opens one recipe editor per recipe, the ones another recipe uses first and the dish last, so they are saved as linked recipes. Nothing is saved except by an editor's Save; reading the pictures and linking the parts, the on-device model's share of it included, happen on the phone and make no network request; and the inbox record and all its pictures are deleted when the review ends. The app target's page describes that flow ("A recipe can also arrive from outside").

### The inbox hand-off

``SharedRecipeInboxWriter`` writes one ``SharedRecipeInboxRecord`` per share as `SharedRecipeImports/Inbox/<id>.json` in the shared App Group `group.MBO.Fernlet` (falling back to Application Support, then tmp), with its pictures beside it: the first as `<id>.jpg`, the following ones as `<id>-02.jpg` up to `<id>-20.jpg`. The record lists them in share order in `photoFileNames`, and still names the first in `photoFileName`, the only photo field before several pictures were supported. The app opens a picture only under the name it would generate itself for that record at that place in the list, and reads an older record's single picture from `photoFileName`. Files are written atomically with protection until first user authentication, ISO-8601 dates and sorted keys. Each file is written once and never rewritten; the app only reads and deletes, through `SharedRecipeInbox` in the `AppServices` module, so the two processes never coordinate over the same bytes.

Everything is bounded before it is written:

| Limit | Value |
| --- | --- |
| Records kept (`maxRecords`) | 20; the oldest, by file modification date, are evicted with every picture of theirs |
| Address (`maxURLByteCount`) | 2048 UTF-8 bytes, `http` or `https` only |
| Title (`maxTitleCharacters`) | 300 characters |
| JSON-LD (`maxJSONLDBlocks`, `maxJSONLDCharacters`) | 32 blocks, 512 KB of characters in all |
| Page text (`maxPageTextCharacters`) | 60,000 characters |
| Shared text (`maxTextCharacters`) | 8,000 characters |
| Photo file (`maxPhotoFileBytes`) | 6 MB (the encoder aims for 4 MB) |
| Pictures in one share (`maxPhotos`, `maxPhotoBytesPerShare`) | 20 pictures, 32 MB in all |

The eviction reads file modification dates, which is why the target's privacy manifest declares `NSPrivacyAccessedAPICategoryFileTimestamp` with reason `C617.1` (files inside the app group container).

### Opening the app, and the fallback card

After the record is written, ``ContainingAppOpener`` asks the system to open `fernlet://shared-recipe/<id>`. The link carries only the record's opaque id; the shared content stays in the inbox file. iOS has no supported way for a share extension to open its containing app, so this uses the common responder-chain workaround, an undocumented route the owner chose knowingly on 2026-11-30, and then the public `NSExtensionContext.open`. Failure is expected on some systems and is handled: nothing is lost, because the record is already saved.

The interface is one small card (``ShareStatusCard``) on a dimmed background, showing a ``ShareStatus``:

- **Working**: "Saving to Fernlet…" with a spinner.
- **Opened**: no resting state; the request completes at once.
- **Saved, not opened**: "Saved. Open Fernlet to check the recipe." Done completes the request.
- **Nothing usable**: "Fernlet couldn't find a recipe link, text or photo in this share." Done cancels the request with a ``ShareExtensionError``.
- **Save failed**: "Fernlet couldn't save this share. Try again." Done cancels the request.

The card uses Dynamic Type text styles and system semantic colours, scrolls when large text outgrows the screen, and each status change is posted as a VoiceOver announcement.

Every wait on a system callback (an item provider handing over an item, the system answering an open request) goes through ``SingleAnswer``, which answers exactly once: by the callback, or by a fallback after a time limit. A callback that never fires cannot leave the card on "Saving".

### The twin, and its mirror test

A deliberate constraint shapes this target: it links no FernletKit modules at all (it imports only UIKit, Foundation, UniformTypeIdentifiers, ImageIO and CoreGraphics), which keeps a share-sheet launch cheap and keeps the extension away from the app's sealed stores. The cost is that ``SharedRecipeInboxRecord`` and the inbox's conventions are a hand-maintained twin of `SharedRecipeInboxRecord` and `SharedRecipeInbox` in `FernletKit/Sources/AppServices/SharedRecipeInbox.swift`. The JSON shape is shared by convention, not by a common source file.

`FernletTests/SharedRecipeInboxMirrorTests` holds the two together. It reads both source files and fails when the record's stored properties or any limit literal differ, when the directory, fallback chain or coder settings differ, when the two sides generate a record's picture names differently, when the extension's eviction stops removing every picture, or when the page script's limits leave the inbox's. It also writes records shaped like the extension's (one picture, several, and an older single-picture record) and reads them back through the app-side inbox.

The extension no longer writes the recipe-URL import queue (`SharedRecipeImports/PendingRecipeURLs.json`); the app still uses that queue for its own deferred imports.

## Topics

### Share-sheet entry point

- ``ShareViewController``
- ``ShareStatus``
- ``ShareExtensionError``
- ``ShareStatusCard``

### Reading the share

- ``SharePayloadReader``
- ``SharedPayload``
- ``SharedText``
- ``SharedPhotoEncoder``

### Inbox hand-off

- ``SharedRecipeInboxWriter``
- ``SharedRecipeInboxRecord``
- ``SharedRecipeInboxWriterError``

### Opening the app

- ``ContainingAppOpener``
- ``SingleAnswer``
