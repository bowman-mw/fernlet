# ``FernletWatch``

Fernlet on Apple Watch: it runs a workout the iPhone planned, shows a map of the ground near the person, and logs water, a feeling and breathing, while the iPhone stays the only place anything is saved.

## Overview

FernletWatch is the watchOS app that ships inside the iPhone app. Its `@main` entry point is ``FernletWatchApp``. It links one package product, `WatchReady` (the portable value types), and compiles the guided run's shared files, so both devices walk a workout by the same rules.

**What the watch may and may not do** (`WatchBoundaryTests` holds each):

- It has no network code of its own: no session, no connection, no web view, no CloudKit. Everything it knows came from the paired iPhone over ``WatchLink``, and everything it records goes back the same way and is removed from the watch once the iPhone has it.
- It stores nothing in Apple Health; only the iPhone saves a workout.
- Location is read in one file, the streets under the map are Apple's in one file (`WatchMapStreets.swift`), and no screen scrolls.
- Every line it shows is in ``WatchWords`` and the watch's own string catalog.

### The map

The map page (``WatchMapPage``, its rules in ``WatchMapRules``) draws the person's own map: the forest of what they have not walked yet, their worn paths, and the line of the workout under way (``WatchMapGround``). The iPhone sends the part near the person as a ``WatchMapPiece`` when the watch asks (``WatchMapAsk``); the watch keeps it only while Fernlet is open or a workout runs.

### The offline topographic map

Watch plan step 10c, behind the iPhone's `WatchTopoFeature`, which is on in shipping builds since 2027-01-01: with it off the iPhone sends no ground, and nothing here draws.

- **What comes.** With the map piece, the iPhone cuts the ground round the person from the topographic squares it downloaded and sends it as data, never as a picture: a ``WatchTopoCut`` (heights in ``WatchTopoPatch``es, trails and roads, hiking routes, streams, park edges, woods, water and peaks), at most ``WatchTopoCut/maxBytes``. What does not fit is left out in a fixed order (``WatchTopoOmission``). The bytes are read with every length checked and a bad cut is refused (``WatchTopoDamage``); nothing traps.
- **What is kept.** ``WatchTopoKeeper`` holds the cut in memory while Fernlet is open. During a workout outdoors it is also in a file of its own (``WatchTopoFile``), so a relaunch still has it; the file goes when the workout ends. The keeper's one stored task is cancelled in its `deinit` (the memory wall's ML1).
- **The watch asks nobody.** No topographic source names a host, an edition, a pack or an address (`WatchTopoWallTests`). With no connection and no iPhone near, the map still draws from the cut it has.
- **How it is drawn.** ``WatchTopoPlane`` puts the cut on a picture, ``WatchTopoGrid`` lays the heights out, ``WatchTopoContours`` finds the contour lines, ``WatchTopoScene`` gathers everything for one picture and ``WatchTopoPainter`` draws it, by the colours, widths and zoom steps in ``WatchTopoRules`` (the drawings approved 2026-12-29). ``WatchTopoBook`` keeps the pictures the page shows.
- **Names and numbers.** ``WatchTopoWords`` and ``WatchTopoWordPlacer`` place each trail, route, park and peak name once, clear of Sprout, the buttons and the plates, and never on ground without a map. Names are data and are shown as they are; a peak's height and a contour's number are written in the person's own number format, in metres or feet. None of these is a catalog line.
- **When it shows.** In a workout outdoors the map reveals itself once with a ripple from Sprout (``WatchTopoRipple``; a calm fade with Reduce Motion), then stays until the workout ends. The mountain button on the left edge switches between it and the forest (``WatchTopoChoice``, ``WatchTopoChange``). VoiceOver reads the button as a switch named "Topographic map", the one catalog line this work added to the watch.
- **The credit.** Under the place's name for five seconds: "© OpenStreetMap", with "USGS" or "Copernicus" after it for whoever measured the heights under the picture (``WatchTopoHeightSource``). Names of sources, never translated. The full notices are on the iPhone, in Settings › Privacy & data › Acknowledgments.

## Topics

### The app and its link to the iPhone

- ``FernletWatchApp``
- ``WatchLink``
- ``WatchWords``

### The map

- ``WatchMapPage``
- ``WatchMapGround``
- ``WatchMapRules``
- ``WatchMapPiece``
- ``WatchMapAsk``

### The offline topographic map

- ``WatchTopoKeeper``
- ``WatchTopoFile``
- ``WatchTopoCut``
- ``WatchTopoPatch``
- ``WatchTopoOmission``
- ``WatchTopoDamage``
- ``WatchTopoHeightSource``
- ``WatchTopoPlane``
- ``WatchTopoGrid``
- ``WatchTopoContours``
- ``WatchTopoScene``
- ``WatchTopoPainter``
- ``WatchTopoRules``
- ``WatchTopoWords``
- ``WatchTopoWordPlacer``
- ``WatchTopoBook``
- ``WatchTopoChoice``
- ``WatchTopoChange``
- ``WatchTopoRipple``
