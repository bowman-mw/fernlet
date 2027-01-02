# ``FernletDomainCore``

Layer 0 — the few domain value types a small target needs without the whole domain model: bare tokens with frozen raw values, no display strings, no resources.

## Overview

`FernletDomainModel` holds about 780 types, and a Swift binary keeps every type and protocol
conformance of each module it links: the linker cannot drop them, because the runtime may look any
of them up by name. A target that used one enum from `FernletDomainModel` therefore carried all of
it, about 4.4 MB a slice (app size audit, 2027-01-01). This module is where such a type moves, so
the small target links it in place of the domain model.

`FernletDomainModel` re-exports this module (`@_exported import FernletDomainCore`), so every
other module and the app keep writing `import FernletDomainModel` and see the same names. Two
other modules in the package import this module by name, `FernletDomainWire` and `FernletExchangeWire`,
for the Messages extension; the Apple Watch widgets do, through the `WatchWidgetsReady` product, and
so does the Apple Watch app, through `WatchReady`.

The watch app's own value types are here since 2027-01-01: what a guided run counts on the wrist (a
lift's tempo, the heart-rate counters, the last-rep and effort tokens) and the few frozen names its
rules match. The words it draws for a tempo and for a mood are in `FernletDomainWords`, which has
its own string catalog; with the two, the watch app no longer links the domain model.

Rules for what lives here:

- **Tokens only.** A type here carries its stored shape and frozen raw values, and logic that
  needs nothing outside this module. Its display strings stay in `FernletDomainModel`, as an
  extension beside that module's string catalog (or, for the few a small target draws, in
  `FernletDomainWords`), so this module has no catalog and no resource
  bundle. Never add `String(localized:)` here. ``AddressedCopy`` resolves a resource its caller
  built, with the caller's bundle, and holds no key of its own.
- **A member that needs a type left behind stays behind**, as an extension in `FernletDomainModel`.
  Where the domain model needs a helper of a moved type that was internal, the helper is `package`
  here, never `public`.
- **A constant two modules share is declared here once** (``HeartRateLimits``, ``HoldLeadIn``,
  ``CardioMachineLine``, ``PoolSwimLine``, ``AssistedLiftNames``), and the domain model's older
  name for it forwards to it.
- **Nothing is renamed on the way in.** A raw value, a coding key or a case order that moves here
  moves byte for byte (localization wall): the same values are stored, synced and read by other
  processes.
- **No in-package dependencies**, and Foundation at most. It sits below the S3 wall with nothing
  sealed in it, and builds for iOS, macOS and watchOS.

## Topics

### Companion

- ``CompanionState``

### Moods and copy

- ``FeelingTag``
- ``AddressedCopy``

### A lift's tempo

- ``LiftTempo``
- ``LiftTempoStyle``
- ``LiftTempoWord``
- ``LiftTempoClock``
- ``HoldLeadIn``

### Heart rate in a guided run

- ``HeartRateLimits``
- ``SustainedHeartRate``
- ``LiftHeartRateEasing``
- ``CardioTargetTally``

### Load and effort tokens

- ``LoadUnit``
- ``ExerciseEffort``
- ``LastRepNote``

### Exercise tokens and names

- ``Equipment``
- ``ExerciseModality``
- ``ExerciseNameFolding``
- ``AssistedLiftNames``

### Plan lines

- ``CardioMachineLine``
- ``PoolSwimLine``
