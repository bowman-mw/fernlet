# ``FernletDomainCore``

Layer 0 — the few domain value types a small target needs without the whole domain model: bare tokens with frozen raw values, no display strings, no resources.

## Overview

`FernletDomainModel` holds about 780 types, and a Swift binary keeps every type and protocol
conformance of each module it links: the linker cannot drop them, because the runtime may look any
of them up by name. A target that used one enum from `FernletDomainModel` therefore carried all of
it, about 4.4 MB a slice (app size audit, 2027-01-01). This module is where such a type moves, so
the small target links it in place of the domain model.

`FernletDomainModel` re-exports this module (`@_exported import FernletDomainCore`), so every
other module and the app keep writing `import FernletDomainModel` and see the same names. Nothing
else in the package imports this module by name; the Apple Watch widgets do, through the
`WatchWidgetsReady` product.

Rules for what lives here:

- **Tokens only.** A type here carries its stored shape and frozen raw values. Its display
  strings stay in `FernletDomainModel`, as an extension beside that module's string catalog, so
  this module has no catalog and no resource bundle. Never add `String(localized:)` here.
- **Nothing is renamed on the way in.** A raw value, a coding key or a case order that moves here
  moves byte for byte (localization wall): the same values are stored, synced and read by other
  processes.
- **No in-package dependencies**, and Foundation at most. It sits below the S3 wall with nothing
  sealed in it, and builds for iOS, macOS and watchOS.

## Topics

### Companion

- ``CompanionState``
