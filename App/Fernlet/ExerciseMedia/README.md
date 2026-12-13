# Legacy exercise media folder

Fernlet uses its own [exercise animations](../ExerciseAnimations.bundle/) and
[generated stills](../ExerciseAnimationStills.bundle/). Leave this legacy folder empty.
Never commit media here.

The fallback reader and its numeric ID mapping in
[`ExerciseDemonstrations.json`](../ExerciseDemonstrations.json) remain in the source.
An exercise without an animation or a bundled fallback file displays a placeholder.
For a bundled Fernlet animation, Reduce Motion starts playback paused on the still.
