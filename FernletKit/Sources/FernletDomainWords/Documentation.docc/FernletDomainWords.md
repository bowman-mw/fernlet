# ``FernletDomainWords``

Layer 0 — the few words of the domain model a small target draws without linking it: the words of a lift's tempo and the six moods' labels, with their own string catalog.

## Overview

A Swift binary keeps every type and protocol conformance of each module it links, so the Apple Watch
app carried all of `FernletDomainModel`, about 5 MB a slice, for sixteen strings (app size audit,
2027-01-01). The value types it needs moved to `FernletDomainCore`; the words it draws from the domain
model's string catalog moved here, with the members that read them, so the watch links
`FernletFoundation`, `FernletDomainCore` and this module through the `WatchReady` product.

`FernletDomainModel` re-exports this module (`@_exported import FernletDomainWords`), so every other
module and the app keep writing `import FernletDomainModel` and see the same members. The Apple Watch
app's two pages that draw these words import it by name.

Rules for what lives here:

- **Only words a small target draws.** Every other word of the domain model stays in that module's
  catalog. A key that moves here moves with its comment, every translation, every plural variation
  and every state, byte for byte, and keeps its name.
- **Every read names this module's bundle** (`bundle: .module`): a resource created in a package
  defaults to `Bundle.main`, which would miss the catalog and show English.
- **Extensions only.** The types are `FernletDomainCore`'s; this module declares none, and depends
  on nothing else in the package.
- **It is a catalog like any other**: `Scripts/sync-string-catalogs.sh` lists it, and
  `Scripts/fill-es-mx-catalogs.py` keeps its Mexican and Latin American Spanish complete.

## The words

A lift's tempo: `LiftTempoWord.text` (the watch's large word), `LiftTempoClock.repText(_:)` ("Rep 4 of
10") and `LiftTempo.spokenText(style:)` (the line VoiceOver reads). A mood: `FeelingTag.label(addressing:)`,
which agrees "Quiet" and "Tired" with the person through `AddressedCopy`.
