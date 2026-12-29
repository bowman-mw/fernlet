# The workout pack

Every catalog exercise in one data format: its catalog row, its animation row, its search aliases, its
how-to text in every language, its two stills and its **baked motion**, the poses the approved motion
engine draws, saved frame by frame. The same files ship in two places: bundled in the app as the
offline floor, and as an Apple-hosted Background Assets pack (like `BrandedFoodPack/`), so an exercise can
be added or changed without an App Store update. The pack holds numbers and text only; nothing in it
runs.

**Build step 5 of 5 (2026-12-21): the first exercise added through the pack.** Pack version 2 adds the
Reverse curl (exercise-219), drawn with the approved Barbell curl motion. It is the first pack
uploaded: TestFlight internal testers got it on 2026-12-22, and a phone showed the new exercise. It has not been
submitted for the App Store yet.

**Step 4 (2026-12-21): the same files as a downloadable pack.** `Manifest.json` and
`Scripts/workout-pack/make-pack.sh` build the Apple-hosted pack, and the app serves whichever copy is newest
and valid ("Which copy the app uses", below).

**Step 3 (2026-12-21): the app plays the baked frames.** The app bundles `Workouts/` as is,
and `WorkoutPack` (FernletDomainModel) reads it once, whole, at first use: `WorkoutExerciseCatalog` serves
its catalog rows and aliases, `ExerciseHowToCatalog` its how-to entries and text, and the app's animation
catalog its animation rows and stills. The app's renderer plays the baked motions (`ExerciseAnimationMotion`,
each file checked against the manifest when it is first played): **the live engine and JavaScriptCore have
left the app**, and the engine's two files live in `WorkoutPack/Engine` as the bake's source, with their
hashes in the manifest's `engine`. The stills moved here too (`Workouts/Stills-v1`), so they ship inside the
bundled copy. Step 2 (the app reads the bundled copy) is fernlet#430. The old
sources are gone (`WorkoutExercises.json`, `ExerciseAnimationCatalog.json`, `searchAliases`, the
`ExerciseHowTo+*.swift` bodies): **the pack's row files are the source now**, edited by hand, and the
how-to text's string catalog is `WorkoutPack/ExerciseText.xcstrings`. `WorkoutPackServingTests` holds the
app to the pack, and `WorkoutPackFormatTests` the pack to its text catalog and the app's playback to the
engine (run from `WorkoutPack/Engine` in a test JavaScriptCore context). Step 1 (the format and the
converter) is fernlet#428. Step 3 is fernlet#431, step 4 fernlet#432.

**Adding or changing an exercise:** edit its row in `Exercises-v1.json` and `Animations-v1.json` (and
`Aliases-v1.json`, `HowTo-v1.json`), its motion in `Engine/movements.js` and `Engine/motion-engine.js`, its
stills in `Workouts/Stills-v1`, and its text in `ExerciseText.xcstrings`; then run `convert` and `selftest`.
To borrow an approved motion, copy its record in `movements.js`, keep its `number` (the engine picks the pose by
number), and give it the new `id`, `title` and `fingerprint` (the first 16 hex digits of the SHA-256 of the record's
compact JSON without `fingerprint`). List the new stills and `movements.js` in
`Tests/ExerciseAnimationReference/manifest.json`.

```sh
Scripts/workout-pack/convert                # rewrite WorkoutPack/Workouts from its sources (~75 s)
Scripts/workout-pack/convert --assemble DIR # the same, plus the whole pack, stills included, in DIR/Workouts
Scripts/workout-pack/validate               # check the pack in the repo (--pack DIR for an assembled one)
Scripts/workout-pack/selftest               # the pack is current, the text matches, the validator refuses bad packs
Scripts/workout-pack/make-pack.sh           # build workout-exercises.aar, the pack to upload (--trial N for ba-serve)
Scripts/workout-pack/side-by-side OUT       # live engine and baked frames drawn side by side (PNGs + index.html)
```

## Download policy

The Background Assets pack downloads **with the install** (`prefetch` in its `Manifest.json`; owner,
2026-12-21), not `onDemand` as the food pack does. A fresh install then has the newest exercises from
the first launch if the download has finished by then, else from the next one. The policy covers app
updates as well as first installs, so people who already have the app get the pack too. The bundled copy
remains the floor when the pack is missing or invalid.

iOS treats that download as optional and drops it when Background App Refresh is off or Low Power Mode is on
(BAErrorDomain 111; seen on a phone, 2026-12-22, with build 722). So the app also asks for the newest pack
while it is open (`WorkoutPackRequest`): once per launch, and again at the next return to the app if that
failed. The audit lines are `workout.pack.request.ready` and `workout.pack.request.failed`. What arrives is
used from the next launch. That the request gets past those two settings is still to be checked on a phone.

## Which copy the app uses

`App/Fernlet/DownloadedWorkoutPack.swift` is the one file that talks to `AssetPackManager` for this pack. At
launch, before anything reads the catalog, it offers the folder iOS unpacked to `WorkoutPack`
(FernletDomainModel, `WorkoutPack+Download.swift`), which chooses once per launch (`WorkoutPack.served`).
It asks iOS for the whole `Workouts` folder: iOS stages only the items an app asks for, so asking for the
manifest gave a folder with the manifest alone, and the pack was refused (seen on a phone, 2026-12-22).
The choice:

1. **Newer:** the pack's `packVersion` must be above the bundled copy's. After an app update the bundled
   copy is usually as new, and it is used.
2. **Valid, all or nothing:** the app clones the pack into its own `Caches/WorkoutPack` and checks the clone:
   every rule the bundled copy meets, every bundled name still there with its id, a motion and two stills per exercise,
   and the size and SHA-256 of **every** file, motions and stills included. This runs at every launch.
3. **Else the whole bundled copy**, never a mix, with one audit line, `workout.pack.download.notUsed`, and
   the reason. A pack that is simply not there leaves none. A pack in use leaves `workout.pack.download.serving`
   and its version.

**An update while the app runs.** Everyone is served the same live pack, and iOS may replace or delete its
files at any time under the same names. The app reads motions and stills on demand, so it reads them from its
own clone, which nothing changes while it runs. The new version is taken at the next launch: the catalog, the
how-tos and the planner's tables are built once per run, and a list that changed mid-workout would be worse
than one that waits.

The downloader extension (`App/FernletFoodDownloader`) and the `BA…` Info.plist keys serve every pack the app
has, and needed no change. Under the test harness no pack is offered, so the planner and safety tests always
run on the bundled copy.

## Files

Everything is under `Workouts/`, and every file name carries the schema number, as `BrandedFoods-v1.sqlite`
does. All text is UTF-8 JSON.

| File | What | Source |
|---|---|---|
| `Manifest-v1.json` | The pack: schema, version, the names, the languages, and the size and SHA-256 of every file | (written by `convert`) |
| `Exercises-v1.json` | One catalog row per exercise, in catalog order (`ExerciseTarget`'s fields, plus area loads and, on a lift counted in reps, its tempo marks `tempoStart` and `tempoWords`, `LiftTempoStyle`) | itself (until 2026-12-21 `App/Fernlet/WorkoutExercises.json`) |
| `Animations-v1.json` | One animation row per exercise (`id`, `duration`, `hold`, `stillProgress`) | itself (until 2026-12-21 `App/Fernlet/ExerciseAnimationCatalog.json`) |
| `Aliases-v1.json` | Other names people type, keyed by the frozen name | itself (until 2026-12-21 `WorkoutExerciseCatalog.searchAliases`) |
| `FormerNames-v1.json` | Optional, none today: English names an exercise was drawn by before, keyed by the stored name. Each still finds the exercise, exactly | itself, edited by hand (Rules, 1) |
| `HowTo-v1.json` | Per exercise: `name`, `keyStem` and the number of cues (3 to 5) | itself (until 2026-12-21 `FernletDomainModel/ExerciseHowTo+*.swift`) |
| `Text-v1/<language>.json` | Per language, string key → text, the keys unchanged (`exercise.<keyStem>.name`, `.cue1`…`.cueN`, `.mistake`, `.easier`) | `WorkoutPack/ExerciseText.xcstrings` (until 2026-12-21 in `FernletDomainModel/Localizable.xcstrings`) |
| `Motions-v1/exercise-NNN.json` | One baked motion per exercise (below) | `WorkoutPack/Engine/{movements,motion-engine}.js`, run (until 2026-12-21 `App/Fernlet/ExerciseAnimations.bundle`) |
| `Stills-v1/{female,male}/exercise-NNN.png` | The two stills | itself (until 2026-12-21 `App/Fernlet/ExerciseAnimationStills.bundle`) |

The stills live in the pack since step 3, one copy in the repo. The manifest lists them apart from the
other files (`stills`, below), each with its size and hash; `convert` keeps them as they are and lists
them, and `convert --assemble` copies the whole folder, stills included.

### Manifest

```json
{ "schema": 1, "packVersion": 2, "exerciseCount": 219,
  "framesPerLoop": [48, 96, 192, 384, 768], "languages": ["de", "en", "es", "es-419", "es-MX", "fr"],
  "names": ["Bench press", …],
  "engine": { "movements.js": "<sha256>", "motion-engine.js": "<sha256>" },
  "files": [ { "path": "Exercises-v1.json", "bytes": 151745, "sha256": "…" }, … ],
  "stills": [ { "path": "Stills-v1/female/exercise-001.png", "bytes": 10605, "sha256": "…" }, … ] }
```

`names` is the catalog in order, and the one place the count is pinned. `engine` names the approved
engine the motions were baked from: the bake keeps the approval because the frames come from those exact
bytes. `packVersion` goes up by one with every published pack; `convert --pack-version N` sets it.

### Text

A language file holds only the keys that language has text for. A missing key falls back to English, as
the string catalog does today. English must have every key. The translators keep working in a string
catalog, `WorkoutPack/ExerciseText.xcstrings` (the keys and records moved whole from FernletDomainModel's
catalog, review states included; no target compiles it). The pack carries only the text. The app reads
it in the language FernletDomainModel's own strings resolve in (`WorkoutPack.textLocalizations`), else
English: the one sanctioned lookup of display text outside a compiled catalog (LocalizationBoundaryTests,
part J).

## Motions

The engine (`motion-engine.js`) is a function of loop progress `t` (0 to 1) that returns a pose: 11
joints, the spine, the feet, the arm and hip sockets, and a list of shapes (bench, bar, cable, the
weight stack). `convert` runs `movements.js`, `motion-engine.js` and `bake.js` in macOS JavaScriptCore
(`osascript -l JavaScript`; this Mac has no node), and saves the pose that the engine's bridge (the app's
`ExerciseAnimationEngine.bridgeSource` until step 3, now `ExerciseAnimationLiveEngine` in the tests) returns,
at `t = i / N` for `i = 0 … N`. `N` is the motion's `framesPerLoop`.

```json
{ "id": "exercise-001", "schema": 1, "framesPerLoop": 48, "frameCount": 49, "hold": false,
  "viewPreset": null, "viewElevation": 25, "cuts": [],
  "body": { "hip": {"value": [0, 0, 39]},
            "j.lh": {"template": [-21, 29, 83], "tracks": [[-2100, 0, 0, …], [2900, 0, -2, …], [8300, -15, -45, …]]}, … },
  "shapeRuns": [ { "from": 0, "count": 49, "slots": [ {"value": {"type": "line", "color": "metal", …}}, … ] } ] }
```

- **Numbers** are rounded to hundredths of a model unit (the figure is about 110 units tall).
- **A channel** is one pose field (`hip`, `spine`, `feet`, `sockets`, …) or one joint (`j.le`). Each
  is stored one of three ways:
  - `{"value": v}`: it never changes, so it is stored once. Most props are stored this way.
  - `{"template": v0, "tracks": [...]}`: only its numbers change. There is one track per number, taken in
    depth-first order with object keys sorted. A track is the first frame's value in hundredths, then
    the change from each frame to the next. Frame `f`'s number is the sum of the track's first `f + 1`
    entries divided by 100. The template keeps the strings and nulls.
  - `{"frames": [v0, v1, …]}`: its shape changes, so it is stored whole for every frame. No motion
    needs this today.
- **Shapes** come in runs of frames that draw the same kinds of shape in the same order (`shapeRuns`).
  Within a run, each slot is a channel like those above. A new run starts where a shape enters or leaves
  the scene: the Stair climber's steps and the Sled push's turf stripes scroll.
- **`framesPerLoop`** is 48, 96, 192, 384 or 768. `convert` picks the fewest frames at which a straight
  blend between two frames stays within **0.5 model units** of the live engine everywhere in the loop
  (under a point on screen). Each count is a multiple of 48, so the 49 poses the camera frames
  (`t = i / 48`) are always baked frames, and framing needs nothing extra. A held pose (`hold`) has one
  frame.
- **`cuts`** are jumps in the motion. Bird dog switches sides at `t = 0.5`. A jump is a step that
  bisection narrows to under 1e-9 of the loop while the figure still moves more than one unit. For each
  jump the poses just before it and at it are stored after the loop's frames (`beforeFrame`, `atFrame`).
  Playback never blends across one.

**Playback** (the reference is `sample` in `Scripts/workout-pack/workout_pack.py`; the app's player is
`ExerciseAnimationMotion`, which `WorkoutPackFormatTests` holds to the engine): find the frames `i` and
`i + 1` around `t`, and blend their numbers in a
straight line. Strings and nulls come from frame `i`. When the two frames draw different shapes, the
nearer frame's shapes are used. If a cut lies between the two frames, blend from frame `i` to the
before-frame up to the cut, and from the at-frame to frame `i + 1` after it. Direction vectors (`up`,
`forward`, a basis) come out slightly short mid-blend. A player should renormalize them; the app's does,
for every direction whose two ends are unit vectors. The test measures only positions. The camera is framed
over the baked frames at `t = i / 48` (49 poses, without the joints `sampleExercise` adds), and
`WorkoutPackFormatTests` holds that camera to the one framed over the engine's raw poses.

**Side by side.** `side-by-side OUT [ids]` draws each exercise twice with the approved reference
renderer: once from the engine (`renderExercise`), once from the played-back pack pose (`drawExercise`).
It draws at moments half-way between two baked frames, and marks every pixel that differs. By default
it draws the Glute push-through, the Machine biceps curl (a weight stack), the Plank (a held pose) and
the Clean (the largest blend error). On 2026-12-21 at most 183 of 230,400 pixels differed per picture,
all of them one-pixel edges. The Plank differed by as much with no blending at all, so that is the
rounding to hundredths.

### Measured (2026-12-21, engine of fernlet#425; the Reverse curl added since)

| | |
|---|---|
| Exercises baked | 219 of 219. None threw, none reported a limb out of reach |
| Frames per loop | 48 ×195, 96 ×8, 192 ×3, 384 ×12, 768 ×1 (Snatch). The fast ones are the Olympic lifts, jumps, slams, the get-up, a few cardio machines and leg swings |
| At a baked frame | at most 0.008 units off the live engine (rounding only) |
| Half-way between frames | at most 0.47 units for the body (Clean), 0.43 for shapes (with the scrolling props compared against the frame that draws the same set) |
| Cuts | 1: Bird dog, at t = 0.5 |
| Motions | 3.37 MB for all 219 (median about 12 KB for a 48-frame motion, largest 322 KB) |
| All pack files | 4.47 MB, plus 3.66 MB of stills: 8.2 MB on disk |
| Compressed | 0.50 MB for the pack files as an lzfse `.aar` (`aa archive -a lzfse`). The PNG stills do not compress, so the download is about 4.1 MB |

## Rules

1. **Names are frozen** (the localization wall). An exercise's English name is its identity in plans,
   logs, progression and the how-to lookup. A pack may add exercises and change their details. It may
   never rename or remove one. `Published/` keeps a copy of the names of every manifest that went out,
   starting with the 218 the App Store app already ships (`Manifest-v1-app-floor.json`). The validator
   refuses a pack missing any of them, or holding two names that are the same once case and spacing
   are ignored. When a pack is published, copy its manifest into `Published/`.

   **The drawn name can change** (2026-12-22): it is text, `exercise.<keyStem>.name` in
   `ExerciseText.xcstrings`, and the stored name stays the key. When an English drawn name that went out
   changes, list the old one in `FormerNames-v1.json` (`{"Bench press": ["Flat bench press"]}`), so a
   line, a plan or a search that has it still finds the exercise. A drawn or former name may not be another
   exercise's stored, drawn or former name (the app refuses such a pack too) or one of its aliases.

   **A stored name and its `exercise-NNN` id mean one exercise for good.** `Published/Names-v1.json` locks
   each pair, with every English name the exercise went out drawn by. `Scripts/workout-pack/lock-names`
   writes it and only ever adds. The validator refuses a pack that breaks a lock, and the app refuses a
   downloaded pack whose pairs differ from its bundled copy's.
2. **A file name's layout never changes.** An update replaces the contents under the same names (the
   manifest's hashes say which contents belong together). A new layout gets a new schema number in every
   file name, and the pack keeps the old files, and keeps them up to date, while app versions that read
   them are still in use.
3. **All or nothing.** The app takes the whole pack or none of it. A row with a token this build
   does not know, missing English text or a bad frame makes it fall back to the bundled copy, never a
   mix. `validate` checks the same rules before anything is published: the schema of every file, the
   manifest's sizes and hashes, the frozen names, every muscle, gear, area and load token against
   `Scripts/workout-pack/tokens.json` (which `WorkoutPackFormatTests` pins to the domain enums), English
   for every key, and whole poses in every motion. So a new token (a new kind of gear, say) needs an app
   release first: older versions of the app refuse the pack and stay on their bundled copy.
4. **The source of truth stays in the repo.** Adding an exercise is still a PR. It just stops being an
   app release.

## Upload

The pack is uploaded apart from the app and gets its own review; no app build changes. Uploading, and each
release below, needs the owner's OK.

1. Merge the change to `main`, with `packVersion` raised: `Scripts/workout-pack/convert --pack-version N`.
   `packVersion` is ours, inside our manifest, and it is what the app compares. App Store Connect also
   numbers each upload by itself; the two numbers need not match.
2. `Scripts/workout-pack/make-pack.sh`. It validates the pack, refuses a version no phone would take, and
   writes `WorkoutPack/workout-exercises.aar` (about 4 MB). Use a release Xcode: Apple does not accept a pack
   packaged by a beta for review.
3. Upload the `.aar` in one of three ways. The App Store Connect role must be Account Holder, Admin, App
   Manager or Developer.
   - **Transporter** (Mac App Store): drag the file in and press Deliver.
   - **Command line:** `xcrun altool --upload-asset-pack WorkoutPack/workout-exercises.aar --apple-id <the
     app's Apple ID> --wait`, with altool's usual sign-in options.
   - **App Store Connect API:** create a `backgroundAssets` record once (`assetPackIdentifier`
     `workout-exercises`), then for each upload a `backgroundAssetVersions` record and a
     `backgroundAssetUploadFiles` one (`assetType` `ASSET`), send the bytes where the answer says, and mark the
     file `uploaded`.
4. **TestFlight, internal testers:** no review. They are served the newest processed version by itself. Open
   the app twice (an update is taken at the launch after it arrives) and check the audit line
   `workout.pack.download.serving` or the changed exercise.
5. **TestFlight, external testers:** TestFlight › Builds & Assets › Asset Packs › Set Up External Testing (or
   Replace) › pick the version › Submit for Review. The app build must have been submitted first.
6. **App Store:** General › Asset Packs › Select Asset Pack Version (or Replace) › Add for Review › Submit for
   Review. Once approved it replaces the live pack for every installed version of the app.
7. Copy the manifest that went out into `Published/` (`Manifest-v1-pack-N.json`) in the next commit and run
   `Scripts/workout-pack/lock-names`, so its names, ids and drawn names are frozen too and `make-pack.sh` asks for a higher version next time.

**A bad pack cannot be taken back.** Apple documents no roll-back. Publish the fix, or the old contents, under
a higher `packVersion`. Archiving the pack in App Store Connect removes every version of it.

The first upload also needs what the food pack needs: the app group `group.MBO.Fernlet` on the extension's
identifier `MBO.Fernlet.FoodDownloader` (BrandedFoodPack/README.md, "Upload").

## Trying a pack without App Store Connect

```sh
Scripts/workout-pack/make-pack.sh --trial 2
xcrun ba-serve --host <this Mac's name or address> WorkoutPack/workout-exercises-trial.aar
```

- `--trial N` makes a pack that says version N without touching the repo's, so an app built from the same
  commit takes it. The trial archive is never uploaded. To see a difference on screen, change something in
  `Workouts/` after building the app (and run `convert`), then build the trial pack.
- `ba-serve` serves over HTTPS only. It asks for a TLS certificate from the keychain whose name is the
  `--host` value; if a certificate authority of your own signed it, the phone must trust that authority.
- On the phone: Developer Mode on, then Settings › Developer › Development Overrides › URL Override (under
  Background Assets Testing), and enter the address `ba-serve` prints. Then run the app from Xcode, and open
  it a second time once the pack has arrived.
- To serve an update, build `--trial 3` and serve it with `--asset-pack-versions 3`: `ba-serve` numbers
  every pack 0 unless told otherwise.
- Clear the override afterwards. With no server and no App Store the app has no pack and stays on the
  bundled copy.
