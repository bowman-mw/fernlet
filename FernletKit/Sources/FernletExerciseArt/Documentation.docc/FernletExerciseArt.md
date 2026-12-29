# ``FernletExerciseArt``

The exercise animations and their demonstration tile, shared by the Fernlet and Coach apps.

## Overview

A bundled catalog exercise's approved animation (revision r12) is drawn here: the workout pack's
baked motion (`FernletDomainModel`'s `WorkoutPack`) supplies each pose, a Swift port of the approved
`renderer.js` rasterises it at 640 × 480, and ``ExerciseAnimationTile`` shows it as a 4:3 tile that
rests on the pack's still until it plays. ``ExerciseAnimationCatalog`` finds an exercise's animation by
its catalog name; a custom exercise has none, and what an app draws for one is the app's own business.

``ExerciseAnimationTile`` needs `FernletUI`: its ground is `Color.cream`, and its corner mark is drawn
in the theme's tokens.

### Key types

- ``ExerciseAnimationCatalog``, ``ExerciseAnimationEntry``, ``ExerciseAnimationCharacter``: which
  animation an exercise has, and who draws it.
- ``ExerciseAnimationTile``: the tile, with pause by tap, VoiceOver and Voice Control.
- ``ExerciseAnimationRenderWorker``, ``ExerciseAnimationFrameRequest``,
  ``ExerciseAnimationRenderOutcome``: one frame on demand, for a screen that shows still poses.
- ``ExerciseDemonstrationLayout``, ``ExerciseDemonstrationSpokenName``,
  ``ExerciseDemonstrationPauseAccess``, ``ExerciseDemonstrationPauseBadge``: what an app's own
  demonstration media shares with the tile. `EnvironmentValues.exerciseAnimationPace` slows the loop.

### Invariants

- One renderer on one serial queue serves every looping tile; at most one loop plays at a time.
- No script runs and no web view is used: the motions are numbers read from the workout pack.
- Frames are bit for bit what the approved renderer draws. Keep the order of every floating-point step.
- The exercise names, IDs and palette keys are tokens and never localize. Display text resolves in
  this module's own catalog (`bundle: .module`).
- The unsafe pointers are confined to the rasteriser's fill loops and allowlisted in
  `Scripts/power-of-10-allowlist.json`.

### Position relative to the walls

On the **S3 wall**: a portable, non-walled target. It must depend on no `Private*` store, no
`AIProviders`, no `CloudKitSync`, and no module that holds HealthKit or location history. It opens no
network connection: the workout pack it reads is the one `FernletDomainModel` serves.

The module has its own library product, so the Coach app can link it without the umbrella
`FernletKit` product.
