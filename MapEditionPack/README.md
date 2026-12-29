# The map edition pack

The key, the list of regions and their checksums for Fernlet's downloadable maps, in one small file. It reaches phones
through Apple (a Background Assets pack, like `BrandedFoodPack/`), so the map host is never given the key.
`App/Fernlet/World/MapStore/MapStoreEditionPack.swift` is the only file that asks for it, and only after the person
chose "Download maps": the pack is `onDemand`.

**The file is never committed or put on the map host.** It holds the key. `Maps/` and `*.aar` are ignored by git.

To make a pack:

1. Build an edition with `Scripts/map-store/build_edition.py`. Its files go to the map host, its two edition files do not.
2. Copy both to `MapEditionPack/Maps/`: `edition-v1.bin` (the app's `AppleHostedMapEdition.fileName`), which every app
   reads, and `edition-v2.bin` (`landFileName`), which also lists the land files. An app from before land files refuses a
   whole list that names them, so a pack without `edition-v1.bin` would leave it with no maps. Never mix two runs: the
   two files share one key and one folder on the host.
3. From this folder, `xcrun ba-package Manifest.json --output-path map-edition.aar`, then upload it to App Store Connect as the
   other packs are (`BrandedFoodPack/README.md`).

The watch's topographic edition (`build_edition.py --topo`, `edition-topo-v1.bin`) has its own key and a pack of its own
(`TopoEditionPack/`), not made yet. It never goes into this one.

Upload the edition's files to the map host first, and keep the last edition's files there until phones have the new
pack: a phone whose edition is gone (404) asks Apple for the newest one, once.
