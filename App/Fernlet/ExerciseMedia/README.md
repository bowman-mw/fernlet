# Legacy exercise media folder

Fernlet uses its own exercise animations and generated stills, both in the workout pack
([baked motions](../../../WorkoutPack/Workouts/Motions-v1/), [stills](../../../WorkoutPack/Workouts/Stills-v1/)).
Leave this legacy folder empty.
Never commit media here.

The fallback reader and its numeric ID mapping in
[`ExerciseDemonstrations.json`](../ExerciseDemonstrations.json) remain in the source.
An exercise without an animation or a bundled fallback file displays a placeholder.
For a bundled Fernlet animation, Reduce Motion starts playback paused on the still.
