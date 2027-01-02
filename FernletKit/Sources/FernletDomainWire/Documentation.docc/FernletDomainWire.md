# ``FernletDomainWire``

Layer 0 — the two wire formats a Messages card carries, as stored and encoded: the coach plan and the shared recipe, with their limits and bounded decodes. No display strings, no resources.

## Overview

A Swift binary keeps every type and protocol conformance of each module it links: the linker cannot
drop them, because the runtime may look any of them up by name. The Messages extension reads two wire
types, a ``CoachPlan`` and a ``SharedRecipePayload``, and for them it carried all of
`FernletDomainModel`, about 5 MB a slice (app size audit, 2027-01-01). Their stored shapes moved here,
byte for byte, so the extension links `FernletExchangeWire` over this module and `FernletDomainCore`
in place of the domain model.

`FernletDomainModel` re-exports this module (`@_exported import FernletDomainWire`), so every other
module and the app keep writing `import FernletDomainModel` and see the same names. One module imports
it by name: `FernletExchangeWire`.

It is a module of its own, and not part of `FernletDomainCore`, for the same reason it exists: the
Apple Watch app and its widgets link the core, and with these types in it each grew by about 250 KB a
slice (measured 2027-01-01). They read no plan and no recipe, so they do not link this.

Rules for what lives here:

- **A type moves with its stored shape and its decode.** Its cases, frozen raw values, stored
  properties, coding keys, `init(from:)` and `encode(to:)`, its conformances, and logic that needs
  nothing outside this module and `FernletDomainCore`. Every decode here reads UNTRUSTED bytes and is
  bounded: each collection has a hard cap and a wrong shape fails closed.
- **What reads a catalogue or draws words stays behind**, as an extension in `FernletDomainModel`:
  an exercise's line (`CoachExercise.line`), a new exercise's resolving
  (`CoachExerciseDefinition.resolved()`), `CoachPlan.validate(knownExerciseNames:)` and its issues,
  the token matching (`CoachPlanTokens`), an error's sentence (`RecipeImportError.message`,
  `CoachPlanDecodeError.message`), the drawn cues, the recipe importer and the part labels. So this
  module has no string catalog and no resource bundle. Never add `String(localized:)` here.
- **Where the domain model needs a helper of a moved type that was internal, it is `package` here**,
  never `public`.
- **A constant two modules share is declared here once** (``ExerciseHowToBounds``,
  ``SharedWorkoutLimits``, ``CoachPlanLengthWords``), and the domain model's older name for it forwards
  to it.
- **Nothing is renamed on the way in.** A raw value, a coding key, a case order, a limit or a FROZEN
  text cue that moves here moves byte for byte (localization wall): these are the bytes a packet's
  content hash covers, and the bytes every Fernlet already out there reads.
- **Depends on `FernletDomainCore` alone**, and Foundation. It sits below the S3 wall with nothing
  sealed in it, and builds for iOS, macOS and watchOS.

## Topics

### The coach plan

- ``CoachPlan``
- ``CoachPlanStartPolicy``
- ``CoachPlanDay``
- ``CoachSession``
- ``CoachExercise``
- ``CoachBackupExercise``
- ``CoachExerciseWeight``
- ``CoachPlanEdit``
- ``CoachPlanEditAction``
- ``CoachExerciseDefinition``
- ``CoachPlanLimits``
- ``CoachPlanDecodeError``

### Reading a plan's loose values

- ``CoachPlanLooseValues``
- ``CoachPlanLengthWords``
- ``ExerciseHowToBounds``

### Plan tokens and text cues

- ``SessionKind``
- ``MuscleGroup``
- ``WorkoutDropSet``
- ``WorkoutSupersets``
- ``WorkoutPacingCue``
- ``SharedWorkoutLimits``

### The shared recipe

- ``SharedRecipePayload``
- ``SharedRecipeIngredient``
- ``SharedRecipeComponent``
- ``SharedRecipeLimits``
- ``RecipeComponentLimits``
- ``RecipeImportError``

### A recipe's steps

- ``RecipeStep``
- ``RecipeStepMethod``
- ``RecipeStepHeat``
- ``RecipeStepHobHeat``
- ``RecipeStepApplianceSetting``

### Grams

- ``Macros``
- ``PreciseMacros``
- ``MacroGramEntry``
