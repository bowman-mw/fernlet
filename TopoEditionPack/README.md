# The topographic edition pack

The key, the list of groups and squares and their checksums for the Apple Watch's offline topographic map, in one small
file. It reaches the iPhone through Apple (a Background Assets pack, like `MapEditionPack/`), so the map host is never given
the key. `App/Fernlet/World/MapStore/MapStoreEditionPack.swift` is the only file that asks for it. The pack is `onDemand`, and
the iPhone asks only when all of these hold: the person chose "Download maps", the Fernlet watch app is installed, this is
no decoy, and `WatchTopoFeature` is on. That switch is off in every shipping build, so none asks for it. Version 1 of the pack (edition 2) is on App Store Connect.

**The pack's id, `topo-edition`, is permanent** (owner, 2026-12-29). App Store Connect never lets an id be used again, so
never archive this pack.

**The file is never committed or put on the map host.** It holds the key. `TopoMaps/` and `*.aar` are ignored by git.

To make a pack, on the owner's word:

1. Build the edition with `Scripts/map-store/build_edition.py --topo`. Its files go to the map host, in their own folder
   beside the World map's; its edition file does not.
2. Copy `edition-topo-v1.bin` (the app's `AppleHostedTopoEdition.fileName`) to `TopoEditionPack/TopoMaps/`. The folder's name differs
   from `MapEditionPack/Maps` because iOS shows an app all its packs as one tree. Never rename the file: apps ask for it by name.
3. From this folder, `xcrun ba-package Manifest.json --output-path topo-edition.aar`, then upload it to App Store Connect as the
   other packs are (`BrandedFoodPack/README.md`).

It has its own key and number, so a new edition of the World map never makes these files be fetched again, nor the other way
round. Never put it in `MapEditionPack/`, nor that pack's files in this one.

Upload the edition's files to the map host first, and keep the last edition's files there until phones have the new
pack: a phone whose edition is gone (404) asks Apple for the newest one, once.
