# The shore pack

The World map's full coast and water (`WorldShore.pack`, 30 MB, OpenStreetMap data under the ODbL) is not part of the app
install. It is an **Apple-hosted asset pack** (Background Assets, like `BrandedFoodPack/`): the App Store hosts it and iOS
brings it to the phone. The app ships a small basic file in its place (`App/Fernlet/World/Atlas/WorldShoreBasic.pack`,
7 MB), so the maps draw land and water on a first launch, offline, and until the pack arrives. Then the full file is swapped
in while the app runs. [Docs/World-Shore-Pack.md](../Docs/World-Shore-Pack.md) has the file layout and the licence.

| File | What |
|---|---|
| `Manifest.json` | The pack: its id (`world-shore`), that it is on demand, and the folder it holds. |
| `Shore/WorldShore.pack` | The full file, unchanged from the one the app used to ship. Gitignored, put here by `Scripts/fetch-world-shore.sh`. |
| `Shore/WorldShore.LICENSE.txt` | The ODbL notice that travels with the file. Copied in by the script below. |
| `world-shore.aar` | The pack to upload, about 30 MB. Gitignored, built by the script below. |

```sh
Scripts/shore-pack/make-pack.sh
```

fetches the full file when it is not here (GitHub Release `world-shore-v1`, hash pinned), checks its hash, and packages it.
**No build of the app needs the archive.** The tests read `Shore/WorldShore.pack` from this folder.

**The pack's id, `world-shore`, is permanent** (owner, 2027-01-01). App Store Connect never lets an id be used again, so never archive this pack.

## How the app is wired

- `App/Fernlet/World/Atlas/WorldShorePack.swift`: `AppleHostedShorePack`, the one file that talks to `AssetPackManager` for
  this pack. `WorldShorePackRequest` asks for it while the app is open (at launch, on every return to the app, and when the
  person picks "Use standard maps") until it is open. iOS can drop a download (offline, Low Power Mode), so it keeps asking.
- **Who is asked for.** People on standard maps, and people who have not answered the maps question yet. People who chose
  "Download maps" are not: their regions carry coast and water. A pack already on the phone is used whatever the choice.
- **One file, the same for everyone**, from Apple and no other host, so asking for it says nothing about a person or a
  place ([Docs/No-Tracking-Wall.md](../Docs/No-Tracking-Wall.md)).
- **The passport never reads it.** Stamps come from the basic file in the app, on every phone, so they cannot depend on
  whether the pack arrived (`WorldAtlasKeeper.openedShore`).
- The file is mapped and checked for its exact length and detail before it is used. Anything else is refused and the maps
  stay on the basic file.

## Versions

Every installed version of the app is served the same live pack. The app takes only a file named `WorldShore.pack` of
exactly `WorldShoreMask.expectedByteCount` bytes. So a regenerated full file is a new file name in this folder and a new
app build that asks for it, and the pack keeps the old file while app versions that ask for it are in use. The public
ODbL copy of each shipped file stays a GitHub release for ever (`world-shore-v1`).

## Upload

As the other packs: in App Store Connect the pack is uploaded separately from the app (Transporter, or the App Store
Connect API), used for internal TestFlight testing, and sent to review when it goes to external testers or the App Store
(`BrandedFoodPack/README.md`, "Upload"). Upload it **before** an app build without the full file reaches people, or their
maps stay on the basic file.

## Trying it without App Store Connect

- A simulator: launch with `FERNLET_UI_TEST_FULL_SHORE=<path to Shore/WorldShore.pack>` and the app reads that file as
  if Apple had delivered it. Without it, a simulator shows what a phone shows before the pack arrives.
- `xcrun ba-serve world-shore.aar` serves the real pack to a simulator or a phone (Settings > Developer > Development
  Overrides).
