# ``WorldMapStore``

The live-map Home's ground truth: plain geometry for Fernlet's own map layers, and the sealed, device-only stores that remember where the fog has lifted. **World build only (branch `world-ui`, never main).**

## Overview

The World build's Home is a live map ("A World for Fernlet", design page v9). Apple's muted map sits behind a small seam in the app target (`App/Fernlet/World/Map/`), and Fernlet draws its own layers on top: the fog, trails, the companion and pins. This module holds everything those layers know about the ground, and nothing about any map provider.

**No map types, ever.** Every position is a ``GeoPoint`` (plain latitude and longitude). A base map reports what it shows as a ``MapViewport`` in normalised Web Mercator, and the layers place themselves from that alone. Phase 2 swaps Apple's map for MapLibre by adding one conformer to the seam; nothing stored here changes. MapKit is imported in exactly one app file, `AppleMutedBaseMap.swift`, which `MapAndLocationConfinementBoundaryTests` pins.

**One fog grid for the whole world.** ``MercatorHexGrid`` lays regular hexagons over Web Mercator, so they stay regular on any north-up map and every ``HexCell`` keeps one stable `Int64` ID. A cell is about 35 m across at 45° (about 25 m radius at the equator, 12 m at 60°): coarse on purpose, so the fog says "you've been round here" and never which door you went in.

**Bounded.** ``Polyline`` keeps at most 50,000 points and samples at most 4,000; a cell query returns at most ``MercatorHexGrid/maxCellsPerQuery``; one fix lifts at most 12 rings. These are the Power of 10 bounds the layers rely on.

### The sealed history

``WorldMapVault`` is the only place the map's history is written. Every file is AES-GCM sealed with its own authenticated purpose (`FernletCryptoPurpose.AEAD.worldMapFogV1`, `worldMapPendingV1`, `worldMapRouteV1`, `worldMapPinsV1`, `worldMapPlacesV1`, `worldMapPlacesDeviceV1`, `worldMapPhotoPlacesV1`, `worldMapPassportV1`, `worldMapCornerV1`), plus any per-file context (a walk line's workout id), written with file protection, and kept in `Application Support/WorldMap`, a folder excluded from device backups (the flag is re-asserted on every write and when the app opens the vault, not only when the folder is created: `reassertBackupExclusion()`, round 6b). Its two keys (``WorldMapKeys``, ``WorldMapKeyRole``) are this-device-only rows under `com.fernlet.world-map`:

- the **store** key is `WhenUnlockedThisDeviceOnly`, so the fog can only be read or written while the phone is unlocked;
- the **buffer** key is `AfterFirstUnlockThisDeviceOnly`, for the small locked-phone buffer alone: a walk with the screen off, or Always mode's visits, lift cells while the phone is locked, and those wait there until the next unlock drains them into the store. The same split as `PendingNarrativeBuffer`, for the same reason.

**"Can't read it now" never deletes** (release review F3, 2026-11-18). A file that exists but can't be read right now (the phone is locked and the file's protection shuts it, or the phone has not been unlocked since it restarted) throws ``WorldMapVault/VaultError/fileUnavailable``; a key that can't be read right now throws ``WorldMapVault/VaultError/keyUnavailable``. Both are ``WorldMapVault/VaultError/isTryAgainLater`` (``WorldMapVault/isTryAgainLater(_:)`` for any error), and every store passes them up untouched and leaves the file where it is, to be read again after unlock. Only bytes that are really bad (``WorldMapVault/VaultError/unopenable``, ``WorldMapVault/VaultError/tooLarge``, ``WorldMapVault/VaultError/keyMalformed``, or a decoder that refuses them) may lead to a file's removal. A locked-phone buffer is emptied only after what it was merged into is saved (``DrivenFogStore/pending()`` then ``DrivenFogStore/clearPending()``, the same in ``WornWayStore``), so a failed save loses nothing. Tests inject the read failure through the vault's ``WorldMapVault/FileReader``.

**Walk lines** (``WorldRouteStore``, ``WorldRouteCodec``, ``RoutePoint``) are one sealed file per workout, bound to the workout's id, shaped like the watch build's planned `DeviceRouteStore` so a later move to it is a straight copy. A line is thinned (Ramer–Douglas–Peucker at 2.5 m), quantised (1e-5°, 0.5 m) and delta-coded as zigzag varints; at most 50,000 points, at most 2,000 lines. Only the workout's duration, distance and climb (a guided run's, and a map walk's since 2026-12-30) reach the synced diary; the line stays here.

**Reading a line** (watch plan step 6, 2026-12-19). A guided run outdoors saves its line as a walk does, with its points' heights when every one has one (a map walk's too since 2026-12-30). Three pure helpers read any line, and none stores anything: ``RouteClimb`` measures the metres climbed and gone down (smoothed heights, 3 m before a rise or a drop counts, nil when fewer than half of the points have a height; ``RouteClimb/Tally`` counts the same as the heights come, with a settled part that never goes down, for a walk's live climb), ``RouteFrame`` gives the ``MapViewport`` that shows the whole line, and ``RouteShape`` says whether it was a loop or one way and which of the eight ``CompassPoint``s it set off towards. The line and its points stay on this side of the wall; the caller decides what is shown.

**Workout-space pins** (``SpacePinStore``) are one small sealed file: a point per space, keyed by the space's `WorkoutLocation.id`, matched within 100 m on the phone. A space's name and setup stay in the synced settings; only its place on the map lives here. At most 200 pins.

**Where you've been** (step 5c; ``PlaceLogStore``, ``PlaceLog``, ``PlaceDeviceState``) is two files. The log (`places.bin`, `AEAD.worldMapPlacesV1`) is sealed with the **Private tab's hub key**, passed per call while Private is open (``WorldMapVault/read(_:sealedWith:)``, ``WorldMapVault/write(_:to:sealedWith:)``): the rolling 30-day timeline of ``PlaceStop``s and Places you return to (``PlaceRecord``: the person's own point, Apple's reference to the place when it gave one, the person's own name once they rename it, and a visit count, never dates). Since round 5 (the MapKit terms: a place's identifier may be kept, its data only cached) nothing of Apple's answer is kept but that reference: never its name or kind; the app asks for the name again by the reference when the person looks, in memory only. Format 2; a format-1 log (which held the lookup's name and kind) is read with both dropped and sealed again at once. A log the current hub key can't open (the app lock was reset) is removed, with what waited on the device side. The device side (`places-device.bin`, `AEAD.worldMapPlacesDeviceV1`, the buffer key) holds what was captured while Private was closed and the allowed places' points and references (``KnownPlace``, no names) that visits are matched against; a fold moves it under the hub key, each stop once. ``PlaceClassifier`` is the device's rule at capture: a visit is kept only at the nearest place, only an allowed kind (food and drink, gyms, parks, beaches, campgrounds), and a refused place (medical, legal, therapy, by kind or by the words in its name) refuses the visit; nothing of a lookup's answer (``NearbyPlace``) is stored but the decision (``PlaceVerdict``) and an allowed place's reference. At most 300 places, 2,000 stops and 500 waiting.

**Remember this place's marks** (round 7, ``WorldMapVault/File/placeMarks``, `places-marks.bin`): the spots the person said "Not here" to and the places they remembered themselves, written by the app (`WorldPlaceMarksStore`) under the device side's purpose and buffer key, bound to its own context so it never opens as `places-device.bin`. Bounded; removed with the vault by every wipe.

**Road trips** (owner-approved 2026-11-10; ``WorldMapVault/File/roadTrips``, ``WorldMapVault/File/roadTripLine(trip:chunk:)``, ``WorldMapVault/File/roadTripLinePrefix(trip:)``): the app's `RoadTripStore` keeps the trips in `road-trips.bin` (members by a stable id and a first name, who maps, the last catch-up, the end) and each trip's timed line in pieces, `road-trip-line-<trip>-<piece>.bin`, so appending rewrites one small piece. Both are under the buffer key, since the iPhone that maps is in a pocket and a locked launch must know whether to trace: the trips reuse the device side's purpose under their own context (the `places-marks.bin` precedent), and each piece the walk lines' purpose bound to its trip and its piece number, so no file opens as another. The app bounds them (at most 100 trips, 200 pieces of 500 points a trip) and every wipe removes them with the folder. Since PR 4 a trip's record also holds its end's numbers (days, road, new tiles, towns passed, photos) and whether Home's summary card has shown, so they go with it.

**Solo photos' places** (``PhotoPlaceStore``, `photo-places.bin`, `AEAD.worldMapPhotoPlacesV1`): a point per solo camera photo id, kept only where a visit would be kept (an everyday place, or inside a park, beach or campground; ``PlaceClassifier/photoMayKeepPlace(_:)``, owner, round 5), never anywhere else or with no lookup answer, unless the person puts the photo on the map themselves (round 6). Deleting a photo deletes its point. At most 3,650.

**Road trip photos' places** (World-RoadTrip-Spec PR 3, owner-approved 2026-11-10; a second ``PhotoPlaceStore`` over ``WorldMapVault/File/roadTripPhotoPlaces``, `road-trip-photo-places.bin`, the same purpose bound to its own context): a point per road trip photo, this iPhone's and friends' (the spec's one exception to "never a friend's photo on the map", for trip photos only), at the trip's road at its capture time, anywhere on that road. Deleted with the photo, map history and every wipe; never in a decoy. At most 3,000.

**Round 6** (owner-approved 2026-10-25). A park's own features (``NearbyPlace/Kind/feature``: a lake, a restroom, a bike dock, a playground) no longer block the park around them. A place the person adds themselves is an ordinary ``PlaceRecord`` with their name and no reference. The device side gains two optional parts the map reads with Private closed, never folded into the log: the person's **homes and hotel** (``HomeBook``, ``HomePlace``, ``HomeKind``): up to two homes and one hotel stay, the hotels stayed at before (for a welcome back), and where the person was last seen (``HomePresence``), so leaving and getting back join the timeline (``PlaceStop/Kind/leftHome``, ``PlaceStop/Kind/cameHome``, ``PlaceLog/outAndAbout(on:calendar:)``) and getting home after an hour leaves Sprout one greeting (``HomeGreeting``); and the **places the person eats out at** (``EatingPlace``, ``EatingMeal``): Apple's reference, their own name, Fernlet's point and the meals logged there (no dates), a favourite after three (``PlaceClassifier/eatingPlaceID(_:)`` decides food and drink at the moment). "Delete all of it" keeps the homes and hotel (they stay until removed in Settings › Home map); an app-lock reset and every wipe take them. **One place or one stop** (W-14, owner-approved 2026-10-26) goes on its own: ``PlaceLog/deletingPlace(_:)`` removes a place and every visit to it on any day, ``PlaceLog/deletingStop(_:)`` one stop by ``PlaceLog/deletingDay(_:calendar:)``'s count rule (a walk's or run's workout id comes back so its saved line can go), and ``PlaceDeviceState/forgettingPlaces(_:)`` drops a removed place from matching and its place to eat (its map icon) by id or reference; the homes and hotel are never touched. ``MercatorHexGrid/disc(around:radius:)`` gives the circles drawn clear round homes (1 km) and kept places (about 300 m): drawn, never written into the fog.

**Place buildings** (owner-approved draft 3, 2026-12-01). A kept place to eat or train stands on the map as one of eleven little buildings (``PlaceBuilding``: seven for food, four for training). Its first building is seeded from the kind of place Apple Maps reports, read at the moment and dropped; only Fernlet's own key is kept (``EatingPlace/building``), never Apple's name or category. What's logged there refines it (``PlaceBuilding/refined(seed:family:votes:)``): meal names for a place to eat (``PlaceBuilding/vote(forMeal:)``, ``EatingPlace/standingBuilding``), and the workouts logged at a kept gym or workout space (``TrainingPlaceVotes``, kept on the device side as ``PlaceDeviceState/trainingVotes`` with only each workout's id and its building token). It takes at least two matching meals or workouts and two in five of all of them, so one odd meal never flips a building. The person's own picks from the Customize sheet (owner-approved 2026-12-01) always win: a building of the place's own family, a wall and an awning (``PlaceBuildingChoice``, kept as ``PlaceDeviceState/buildingChoices`` and dropped when everything is automatic again). Building tokens are frozen English and read tolerantly (``PlaceBuilding/token(_:)``): a token a newer build wrote reads as none, so no places file ever fails to read over one. Nothing here syncs. **Lumpy clearings** (D1): round homes and the hotel the clearing is soft lumps, not a circle (``LumpyClearing``, ``MercatorHexGrid/lumpyDisc(around:radius:shape:)``): the reach varies with direction between 75 % and 125 % of the radius in three or four broad lobes, seeded from the place's id (``Foundation/UUID/stableSeed``), so its shape never changes. A kept place's 300 m clearing stays a circle.

**Meals at known places** (owner-approved 2026-12-02, option A). A meal logged at a home, the hotel of a stay, a place the person remembered or a workout space keeps its id and name with that place (``PlaceMealBook``, kept on the device side as ``PlaceDeviceState/placeMeals``): never a time, a day or a coordinate, at most 30 meals a place and 100 places. Log meal's usual meals lean toward the names kept where the person is. A place to eat keeps its own meals as before (``EatingPlace/meals``). A meal is noted once anywhere; a deleted meal is taken back (``PlaceDeviceState/forgettingPlaceMeal(_:)``); a home or hotel that no longer stands takes its meals (``PlaceDeviceState/withHomes(_:)``), as does a forgotten place (``PlaceDeviceState/forgetting(_:)``) and a workout space that is deleted or loses its pin (``PlaceDeviceState/forgettingPlaceMeals(at:)``). A fold keeps them on the device side; "Delete all of it" keeps the homes and not their meals. A device side sealed before the field existed reads with none, and a state with none writes no field. Nothing here syncs.

**The passport** (round 7, owner 2026-10-29; ``PassportStore``, ``PassportBook``, `passport.bin`, `AEAD.worldMapPassportV1`, the store key) is every country or territory, continent, ocean, sea, city, landmark and terrain class the person has been to, each by its frozen token (``AtlasDiscovery``) with the date of the first visit; a sea is its own entry, never its ocean. It is sealed on the iPhone like journal text, and the same versioned bytes (``PassportBook/encoded()``, ``PassportBook/init(data:)``) are the passport's on-device format; Fernlet's sealed iCloud backup carries the same entries as a payload of its own behind its own switch (``PassportBook/init(discoveries:lastSeen:airportLastSeen:transits:flights:upcomingFlights:keptBackupRecords:)`` rebuilds a restored book, refusing what this build can't hold; this module never reaches CloudKit itself); a restore merges by token and keeps the earliest date (``PassportStore/restore(_:)``). ``PassportBook/record(_:at:)`` returns only first visits, in a fixed order (country, continent, ocean, sea, city, landmark, terrain), and the store saves before it reports one. The app's `WorldAtlasKeeper` reads only the fixes the fog keeper accepted, unlocked and never in a decoy, through ``AtlasVisitResolving`` (the bundled atlas conforms); a decoy shows an empty passport and keeps nothing, and every wipe reaches it through the fog keeper and the vault. At most 300 countries and territories, 7 continents, 5 oceans, 250 seas, 20,000 cities, 5,000 landmarks and 20 terrain classes: past a cap a first visit is refused and counted, never an eviction.

**Airports and flights** (round 7, World-Airports-Spec §3–§11). Each ``WorldAirport`` carries its open land ``WorldRunway``s, read from the airports pack's optional `RWYS` section, for the runways the map clears and the planes that use them. An airport is kind `airport`, by its frozen ``WorldAirport/token``, never found from a visit: the app calls ``PassportBook/recordAirport(token:at:by:)`` (a dwell, a ticket or a landing), and a landing 7 days or more after the airport's clock is a new trip, kept in the book's own `airportReturns` and `airportLastSeen` keys (never the countries' `returns` and `lastSeen`, which a build from before airports would refuse). A layover marks its trip (``PassportBook/setTransit(_:atAirport:trip:)``) and its stamp says transit. Flights (``PassportFlight``: two IATA codes, the UTC times, the sources and, from a Flighty file, the aircraft type and tail number (``PassportFlight/tailKey(_:)`` matches tails), never an airline, flight number, seat or booking code) are kept one flight once across Fernlet, Flighty and the calendar (``PassportBook/addFlights(_:)``), with the calendar's upcoming flights beside them. A file's flights are planned before they're added (``FlightImportPlan``: what the passport already holds, and what Undo takes back with ``PassportBook/removeSource(_:fromFlightsMatching:)``); imported flights are records only and never stamp or lift fog. **The calendar** (spec §10): ``CalendarFlightLook`` reads the events a reader hands over through the parser and sorts them into flights flown (an import, ``CalendarFlightLook/plan(against:)``, with ``FlightImportPlan/init(flights:source:book:)`` keeping each flight's salted event hash) and upcoming ones (``PassportBook/setUpcomingFlights(_:)``; each later look's through ``PassportBook/keepCalendarFlights(_:)``), counting the flight events with no airport codes; its windows (``CalendarFlightLook/firstLookWindow(now:)`` back to 2019, ``CalendarFlightLook/watchWindow(now:)`` 2 days back and 60 ahead) are cut into pieces under EventKit's four-year limit and capped at 50,000 events. A calendar flight is never flown on its own (owner 2026-11-19: it may be a friend's): one that has left waits among the upcoming flights until a flight Fernlet saw, or a Flighty record, is the same flight and takes it in (``PassportBook/addFlights(_:)``), and lapses at a later look otherwise; ``PassportFlight/isCalendarOnly`` names one the app must not act on, and ``PassportBook/demoteCalendarOnlyFlights(since:)`` is the upgrade for builds that counted them flown. ``PassportBook/calendarFlightToday(from:now:in:)`` answers the blue button's "Trip to Honolulu". The "Airports and flights" switch's delete is ``PassportBook/forgetAirportsAndFlights()``: every airport visit, trip, layover mark and flight goes; countries and the rest stay. A key of the book this build does not know is kept as it was read (``PassportJSONValue``) and written back, and so are the sealed backup's records of kinds it does not know.

**Home's place summary** (owner's P1-A, 2026-11-27; ``PlaceVisitSummary``, `places-summary.bin`, the device side's purpose and the buffer key, its own context). Each fold under the hub key also counts the visits it adds into a small summary that Home's quiet-place card reads with Private closed, through its one reader, ``PlaceVisitSummaryReader`` (read-only, no hub key, no other file): per place, the person's own name or Fernlet's kind token, the day of the last visit and a 60-day visit count (``PlaceVisitSummary/Entry/visits60``: visits that kept coming within 60 days of each other; a longer gap starts it again). It is the one exception to "never its kind": the token comes from Fernlet's own record of a place to eat at the fold, or from the kind the app's name lookup reports while Private is open (``PlaceLogStore/notePlaceKind(_:for:)``); never Apple's name, a point, Apple's reference or the timeline. Never written in a decoy (it has no hub key); a deleted place, day or stop forgets its places (``PlaceLogStore/forgetInVisitSummary(_:)``); "Delete all of it", an app-lock reset and every wipe remove it. At most 300 entries, none kept a year after its last visit.

**Bike rides on the timeline** (round 7, Refinements group 19, owner-approved 2026-10-29). ``PlaceStop/Kind/ride`` (raw value `ride`, the one additive change to the frozen enum) is a bike ride Fernlet logged: `at` its start, `metres` its distance when known, `workoutID` its cycling workout, whose line (if kept) is saved like a walk's. It is kept 30 days, goes with Delete a day and Delete this stop as a walk does (its line goes, the workout stays), and ``PlaceLog/deletingOuting(workoutID:)`` and ``PlaceDeviceState/removingOuting(workoutID:)`` take it off for the ride note's Undo. Both files read their stops one by one, so a stop of a kind this build doesn't know (a newer build's, then restored) is skipped instead of failing the whole log.

**One new corner a week** (round 7, spec §5, owner's option 1; ``FogCornerNudge``, ``FogCornerStore``, ``FogCornerState``, `corner.bin`, `AEAD.worldMapCornerV1`, the store key). Once a week Sprout points at the nearest still-fogged patch within 1 km of home: a cell 120 m to 1 km from the home point that is not in the fog history (the 1 km circle Home draws clear is drawn, never written, so it does not count as walked) and at least four of whose six neighbours are fogged too, so a one-cell gap never qualifies. The nearest 100 m band wins and a SplitMix64 hash of the week and the cell picks within it, so a week always picks the same cell and weeks differ; a new week passes over last week's corner when it can. Weeks run Monday to Monday in the calendar's time zone, identified by a rounded count of weeks since 1970-01-05 that every zone agrees on. The sealed file holds only that week's start, the cell and whether it was reached (18 bytes), so the pick survives a relaunch; there is no history of corners, no streak and no penalty. A corner is done when the fog keeper lifts it and lapses when the week ends. ``FogCornerNudge/bearingAndDistance(from:to:)`` gives the metres and a frozen ``CompassPoint`` token for VoiceOver. One pick examines at most ``FogCornerNudge/maxExamined`` disc cells. The app's `WorldCornerNudgeKeeper` picks only from the loaded history, never in a decoy, and every wipe reaches the file through the fog keeper and the vault.

A key that can't be read right now is an error, never a reason to mint a new one over it; a file that can't be opened (its key gone, its bytes damaged) is removed, so the map starts fresh rather than carrying noise.

``FogCellStore`` holds the lifted cells: at most ``FogCellStore/maxCells`` (a lifetime of walking one city), with ``FogCellStore/maxPendingCells`` waiting in the buffer, stored in ``FogCellCodec``'s compact delta form. Past a cap new cells are refused and counted, never an eviction of old history. It never decides whether to lift: the app's `WorldFogKeeper` does (precise location, "Uncover the map as you go" on, no decoy session).

``DrivenFogStore`` (2026-11-09) holds the lifted cells only driven past, never walked, which the app draws as see-through fog: a drive adds the cells it newly uncovers, a walk or a bike ride takes them out for good, and every one of them stays in ``FogCellStore`` too. Its own locked-phone buffer holds a drive's cells until the app merges them with what was walked meanwhile; the app buffers only the drive's new tiles, and every locked-phone buffer holds up to ``FogCellStore/maxPendingCells`` (200,000, about 3,000 km of new road, the drive widget's locked count too; 2026-12-01). A cell already waiting is kept once, and an append with nothing new rewrites nothing. `fog-driven.bin` and `fog-pending-driven.bin` reuse the fog's and the buffer's purposes and keys under their own context, so no file opens as another. ``FogCellStore/lastDrained`` says what the fog buffer held at its last drain.

``WornWayStore`` (2026-11-16, frequent roads) counts, for each cell a drive passed along, how many trips and the day of the last, keyed by ``WornWayKey`` (cell and ``WornWayKind``; only roads are written, rail and ferry are reserved). ``WornTally`` turns a count and a day into a ``WornLevel`` that fades one level every 30 idle days. Its own locked-phone buffer holds a trip's cells with their day until the next unlock. `fog-ways.bin` and `fog-pending-ways.bin` reuse the fog's and the buffer's purposes and keys under their own context, in ``WornWayCodec``'s fixed-size records. Device-only like the rest of the vault: never synced, exported, given to the AI or sent to friends.

**Ferry and train paths** (2026-11-17): ``WornRideClassifier`` tells a ferry (1 km over water at 8–70 km/h, not along a major road) or a train (rail layer, learned rail cells, sustained speed; never with a car connected) from a drive when a drive-speed trip ends, over a ``WornTransitGeography`` the app supplies, and splits a drive with a crossing into ``WornRideSegment``s. ``WornTripStore`` keeps every such ride as a ``WornTrip`` (kind, day, start and end, the thinned line on 1/100,000-degree steps, ``WornTripCodec``) forever, until it is forgotten or the map is cleared, in pieces of 200 (`worn-trips-<piece>.bin`), with Home's question state in `worn-trip-meta.bin` and a ride in progress in `worn-trip-ride.bin` (``WornRideCheckpointCodec``). All three use the walk lines' purpose under the buffer key (a drive ends locked), bound to their own context. Bounded at 100,000 trips (refused and counted past it, never evicted); memory holds only ``WornTripSummary``s. Device-only like the rest of the vault: never synced, exported, given to the AI or sent to friends.

**Said on the blue button** (owner, 2026-11-30): a drive the person says is really a train, a bus or a boat carries a ``WornRideLabel`` in its ``WornRideCheckpoint`` (bits 1 and 2 of the checkpoint's flags byte). When the ride ends it is kept whole as the label's kind (rail, road or ferry), confirmed and never asked about, a train marked Train so it teaches the person's rail lines; nothing is classified or queued for it.

**Subway hops** (2026-11-20, owner's pick of 2026-11-21): ``WornWayKind/subway`` is a fourth kind, raw value 4. A hop is a ride with no GPS, kept in ``WornTripStore`` as a trip whose line is two points (the last good reading before it and the first after); the app target finds it from a gap in good readings and the motion history. ``WornWayStore`` never holds a subway key, so a hop wears no way; ``WornTripStore/trips(kind:limit:)`` reads the hops for the map, which draws each as a straight dotted line.

**Wipes.** ``WorldMapVault/clearAll()`` removes the folder and both keys. Delete everything and the duress silent wipe reach it through `FernletStore.resetAll()`; the duress recovery lock through its own purge hook (design page answer 16). A decoy session never reads or writes it.

### The atlas

Round 7 (ideas 1, 2, 4, 7, A and B; built by `Scripts/world-atlas/build_world_atlas.py`). The app bundles one file, `WorldAtlas.pack`, and never fetches anything for it. ``WorldAtlasPack`` opens it: the `FWA1` header and section table, each body raw DEFLATE inflated through Apple's Compression framework into a buffer of exactly its stated length (the module's one unsafe-pointer seam, `WorldAtlasInflate.swift`, allowlisted). It refuses, with a ``WorldAtlasPackError`` and never a trap, a file over ``WorldAtlasPack/maxPackBytes`` (6 MiB), a wrong magic or version, a section past the end, a `rawLength` over 64 MiB or one that disagrees with the body, and a missing section. ``WorldAtlasPack/expectedSHA256`` pins the shipped file and stays "unpinned" until the pack is generated.

``WorldAtlas`` is the parsed pack, immutable and `Sendable`. Its ``AtlasGrid`` size comes from the `LAND` header (0.1° when shipped, 10° or 5° in tests). It answers ``WorldAtlas/isLand(at:)`` (coast cells read their 16 × 16 sub-mask), ``WorldAtlas/climateCode(at:)``, ``WorldAtlas/continent(at:)``, ``WorldAtlas/country(at:)`` (an ``AtlasPolygon`` box first, then the even-odd rule, so holes work; only the countries whose boxes touch the fix's one-degree cell are tried, and each tests only the edges of the fix's latitude band, an index built the first time that polygon is tested, so a lookup costs well under a microsecond and gives the very answer the whole walk did — the states and the urban boundaries are looked up the same way) and ``WorldAtlas/city(at:)``. ``WorldAtlas/water(near:within:)`` returns the nearest ocean or sea (``AtlasWater``) within ``WorldAtlas/oceanReachMetres``. ``WorldAtlas/visit(at:)`` applies all the rules to one accepted fix:

- the ocean or sea within 2 km, never both, since a sea is its own passport entry;
- Antarctica anywhere south of ``WorldAtlas/antarcticaLatitude`` (60°S, on land, ice or sea);
- the nearest city whose point lies within its ``WorldAtlas/cityReachMetres(for:)`` of a fix inside any urban boundary, or within its ``WorldAtlas/cityCoreRadiusMetres(for:)`` of any fix (``WorldAtlas/isUrban(_:)``; ``WorldAtlas/urbanArea(of:)`` gives the boundary holding a city's own point, for the screens).

``WorldAtlas/city(token:)``, ``WorldAtlas/country(code:)`` and ``WorldAtlas/sea(token:)`` turn a passport's frozen tokens back into the pack's entries (one dictionary read each, built once when the atlas opens). ``WorldAtlas/seaNeighbours()`` says which seas' water touches on the grid (one pass over the `OCEA` raster), so the passport's sea stamps can keep neighbouring seas in different blues.

**The shore mask** (``WorldShoreMask``; contract in `Docs/World-Shore-Pack.md`). Two files share one layout and hold the land and water the fog and Your world draw: OpenStreetMap's coast and water, far finer than `LAND`, under the ODbL. The basic one, `WorldShoreBasic.pack`, is bundled (coast 32 and water 16 bits a side of a 0.1° cell); the full one, `WorldShore.pack` (128 and 64), comes as an Apple-hosted asset pack, and ``WorldLayeredShore`` draws it over the basic one from the moment it is adopted. The passport's land rules read the basic one alone, on every iPhone (``WorldAtlas/visit(at:shore:)``): terrain follows it, a continent comes from the nearest `CONT` cell, and a country from the nearest outline within ``WorldAtlas/shoreCountryReachMetres``, refused near another sovereign state or away from water. They only add to ``WorldAtlas/visit(at:)``, so nothing earned changes. Without the pack the map falls back to `LAND` and the passport reads the atlas alone. Opening it reads its table and half-degree overview and refuses a bad file with a ``WorldShoreMaskError``. ``WorldShoreMask/isLand(at:)`` decodes at most two 1° tiles, outside its lock, into a cache held to ``WorldShoreMask/maxCachedTiles`` and ``WorldShoreMask/maxCachedBytes``; ``WorldShoreMask/landShare(at:)`` opens no tile. A bad tile never traps (a coast tile answers from the overview, a water tile as no water). Its xz seam, `WorldShoreXZ.swift`, is allowlisted like `WorldAtlasInflate.swift`. Land the mask finds where the atlas has water takes its climate from ``AtlasTerrainClassifier/nearbyClimateCode(at:)`` or ``AtlasTerrainClassifier/landTerrain(at:)``, which the passport never asks.

**The rail pack** (``WorldRail``; built by `Scripts/world-atlas/build_world_rail.py`, 2026-11-16, the ferry and train paths build). A third bundled file, `WorldRail.pack` (`FWR1`, at most 2 MiB, pinned by ``WorldRail/expectedSHA256``), holds Natural Earth's rail lines and ferry routes (public domain), thinned at about 110 m and indexed by one-degree cell. ``WorldRail/isNearRail(_:within:)`` and ``WorldRail/isNearFerryRoute(_:within:)`` measure point-to-segment distance over the few cells near a point; ``WorldAtlas/isNearMajorRoad(_:within:)`` does the same for the atlas's roads. The app joins them with the shore mask into a ``WornTransitGeography`` for the trip classifier. A bad pack decodes to nil (``WorldRail/decode(_:)``), and every trip is then a road.

**The heights overview** (``WorldHeightOverview``; built by `Scripts/map-store/build_heights_overview.py`, whose docstring is the format's contract; heights on the World map, 2026-12-28). A bundled file, `WorldHeights.pack` (`FWH1`, at most 12 MiB, pinned by ``WorldHeightOverview/expectedSHA256``), holds the land's height all over the world from NOAA's ETOPO 2022 (public domain, CC0-1.0): a copy every 2 arc-minutes (3.7 km at the equator) and three coarser ones (8 and 32 arc-minutes, 2 degrees), so a wide zoom reads cells near the size of what it draws (``WorldHeightOverview/level(nearestArcSeconds:)``). Land only, by the shore pack's land; sea and lakes answer nil. A cell holds one value in 10 m steps that leans toward the top (45 % of the average and 55 % of the highest source height in it), so a mountain range keeps its height from far away; land below the sea stays below it, and nothing under 450 m below the sea is kept. Each copy is cut into tiles of 150 by 150 cells, each an xz stream through the shore pack's seam (`WorldShoreXZ`): land bits where a tile has sea, then each cell's step from the cell to its west. ``WorldHeightOverview/height(at:level:)`` opens one tile on first use and keeps at most ``WorldHeightOverview/maxCachedTiles``. The reader refuses at opening what the format does not allow (``WorldHeightOverviewError``) and a damaged tile answers nil; it never traps. `Scripts/map-store/check_maps.swift heights` and the builder's `--check` print the same SHA-256 of everything decoded, and `WorldHeightOverviewPackTests` pins a sample of it (every coarse tile, every eighth fine one), so the two readers agree byte for byte. Nothing draws from it yet.

**The land file and the height field** (``WorldLandRegion``, ``WorldHeightField``; built by `Scripts/map-store/build_land_region.py`; the contract is `Scripts/map-store/FWL1-Format.md`; heights on the World map, 2026-12-29). The second file a 10 by 10 degree square of Download maps can have, `FWL1`: the land's height every 15 arc-seconds (460 m) in 10 m steps, one ``WorldLandTile`` a square degree, and the named peaks (``WorldLandRegion/Peak``) and park outlines (``WorldLandRegion/Park``) in it. Heights are Copernicus's or the USGS's, names and outlines OpenStreetMap's (ODbL). Opening checks the head, the CRC-32 and every length, reads the peaks and parks, and refuses a bad file with a ``WorldLandError``; a tile unpacks when it is asked for, through the topographic square's checked xz seam, and one that is damaged answers nil and spoils no other. ``WorldHeightField`` is the one place a map asks for the ground's height: the land file where one is on the phone, ``WorldHeightOverview`` elsewhere, a lake at the height it is held at, the sea at 0 m. The list of files (``MapStoreEdition``) names land files in a second edition beside the first, which stays as it was, so an app that knows no land files reads on. `Scripts/map-store/check_maps.swift land` and `build_land_region.py --check` print the same SHA-256 of everything decoded, and `WorldLandRegionTests` pins it for a small sample. Your world's closest zooms draw from it (below), and with `WorldHeightsFeature` off no land file is asked for. It is on since 2026-12-30. Land files come only as downloads (World edition 4, 2027-01-01): none ships in the app, so where none is downloaded the maps draw from the heights overview alone.

**The topographic square** (``WorldTopoSquare``; built by `Scripts/map-store/build_topo_square.py`; the contract is `Scripts/map-store/FWT1-Format.md`; the watch's offline topographic map, 2026-12-29). One downloaded file format, `FWT1`: 1 by 1 degree in 100 cells of 0.1 degree, each with its own ``WorldTopoSquare/Tier``, holding ground heights (``WorldTopoHeights``, every 30 m or 90 m), map lines with their names (``WorldTopoMapLines``: ways, streams and park edges, woods and water, peaks) and the hiking routes the ways carry (``WorldTopoRoute``). Lines are OpenStreetMap's (ODbL), heights Copernicus's or the USGS's. Opening checks the head, the CRC-32 and the list of cells, and refuses a bad square with a ``WorldTopoError``; each cell's heights and lines unpack on their own when asked for, through the shore pack's seam (`WorldShoreXZ`) behind a check that the xz stream is whole, which Apple's decoder does not make. A damaged part answers nil, spoils no other and is not unpacked again; at most ``WorldTopoSquare/maxCachedCells`` cells of each kind are held. Neighbouring squares are stored together, and ``WorldTopoGroup`` reads the list (`FWG1`) at the front of a group's first stored file. `Scripts/map-store/check_maps.swift topo` and `read_topo_square.py` print the same SHA-256 of everything decoded, and `WorldTopoGroupTests` pins it for a small sample group from the builder. The groups have an edition of their own, with its own key (``MapStoreTopoEdition``, written by `build_edition.py --topo`; the layout is in that script's docstring): it lists every square with its checksum and its place in its group, so a phone knows without asking whether there is a square, fetches only the files it lies in, and holds what came to that checksum. Layer ``MapStoreSquare/Layer/topo`` appears in no other list, and the World map's two edition files are what they were. `edition_selftest.py` and `MapStoreTopoEditionTests` hold the two sides together. The app's `MapStoreTopoKeeper` downloads single squares for the places the World map uses and those within 10 km of them, and opens one with `square(_:)`; it asks only with Download maps on, the Fernlet watch app installed and no decoy, and with `WatchTopoFeature` off not at all (it is on in shipping builds since 2027-01-01). With it on, the app cuts the ground round a workout from the squares (`WatchTopoCutter`) and sends it to the Apple Watch, which draws the cut (`WatchTopoPainter`). On the iPhone the squares are listed and deleted on Settings › Home map › Offline maps (`OfflineMapsPage`, with the person's added places, `OfflinePlaceBook`), and Home's trails read them (next section); both are off with their switches.

**The height look** (``WorldHeightLook``). The pure rules both maps will share, so Your world and the Home fog never disagree: the tree line by latitude in three columns approved on 2026-12-28 (north of the equator west of 100° W, north everywhere else, blended from 105° W to 95° W, and the south), the colour band (0 to 7) of a height as a share of the tree line, and the shade step (-2 to +2) of a slope under a light from the upper left. Whole numbers out, no colours and no drawing.

**A hex's look** (``WorldHeightSampler``, ``WorldHeightHexLook``). Your world reads one look per land hex: the band from the height at the hex's centre, the shade from the heights one hex to its east, west, north and south. A sampler reads the copy of the overview whose cells are closest in size to the hexes, between cells (the sea counts as 0 m), and holds the tiles one drawing touches so a read takes no lock. The same hex gets the same look wherever the map looks from, so the app keeps it per hex as one byte. The fill colours themselves live with the screen (`WorldViewInk`), and the look is on in shipping builds since 2026-12-30, for a field trial (`WorldHeightsFeature`).

**Close in, over a land file** (``WorldFineHeightSampler``, ``WorldParkIndex``, ``WorldParkRows``). At the three closest hex grids a ``WorldFineHeightSampler`` reads the 460 m cells instead, in blocks no wider than a hex (4 by 4, 2 by 2, then single cells) so the picture is not noisy; a block leans toward its top as the overview's cells do. It answers nil where no land file is, and the map asks the overview there. A lake counts at the height the file holds for it. ``WorldParkIndex`` says which hexes of a screen are in a park, one row of hexes at a time (``WorldParkRows``), and which named park a place is in; ``WorldHeightHexLook/isPark`` carries the answer in the look's top bit, below the rock only.

**The Home fog** (``WorldHeightLook/FogGround``, ``WorldHeightLook/fogGround(height:treeLine:isFine:)``, ``WorldHeightLook/fogShadeStep(_:)``; heights on Home, 2026-12-29). A fog hex on Home is 17.5 m wide or so, far finer than any height kept, so ``WorldFineHeightSampler/ground(x:y:across:)`` gives it a height and a slope read smoothly between the 460 m cells. From 120 m below the tree line up it is rock, from 380 m above the tree line up snow, and below that what the climate says. Ground under 120 m is never rock, so a flat coast in the far north stays tundra. Where only the overview covers the ground it gives rock alone, never snow and no shade. Inside a park no hex is town, but for a protected area over 100 km² (``WorldLandRegion/Park/clearsTowns``), which can hold whole towns. The drawing itself is the app's (`NatureFogTerrain`, `NatureFogHeights`).

**High points** (``WorldHighPoints``; built by `Scripts/map-store/build_high_points.py`, whose docstring is the rule; 2026-12-31). The highest named peak of each state or province, for Your world, which shows no other peak and names no park (the owner's decision). A bundled list of 1,724, from the whole world's land files (OpenStreetMap, ODbL) and checked against Wikidata; a state is left out when the peak can't be told from one just over its border. It is not worked out on the phone, because the land files there cover squares and seldom a whole state.

**High ground** (``HighGround``; 2026-12-31). Standing 60 m or more above the average ground within 1 km, which lets Home zoom out farther, as at an airport, while its fog is still big enough to draw (``WorldCamera/highGroundFarthest`` at the very most), until the person is under 40 m above it. It asks ``WorldHeightField/meanHeight(around:radius:)``, so with no land file there is none. It clears no fog: what clears depends on no height and on nothing downloaded.

**Trails** (``WorldTrailNet``, ``WorldTrailSteps``, ``WorldTrailWear``; heights build plan, step 12, 2027-01-01). Home's hiking trails come from the topographic squares already on the iPhone, never from a land file and never by asking for a square. ``WorldTrailNet`` keeps the ways that count as a trail (``WorldTrailNet/isTrail(_:)``: a path, bridleway, steps or via ferrata; a footway with a name or with a hiking route on it, which takes in named cycleways and named footpaths in towns, the owner's decision of 2027-01-01; and a forest road that a hiking route follows; never a street) and cuts them into pieces of ``WorldTrailNet/pieceMetres``, at most ``WorldTrailNet/maxPieces`` from ``WorldTrailNet/maxCells`` cells. ``WorldTrailSteps`` counts, in squares of about 10 m and only in memory, how many saved walks, runs and rides passed (at most ``WorldTrailSteps/maxSteps`` squares), and ``WorldTrailWear`` turns that into the worn paths' three levels: a walk counts for a piece when it stays within ``WorldTrailWear/matchMetres`` of it for ``WorldTrailWear/matchShare`` of its length, and a walked trail never fades. Nothing here is stored or synced, and the passport reads none of it. The app's `WorldTrailsModel` reads the squares off the main actor and `WornHikingTrails` draws them; both do nothing with `WorldTrailsFeature` off or in a decoy. It is on in shipping builds since 2027-01-01; an iPhone with no Fernlet watch app paired has no square, so it shows no trail.

**Landmarks** (World-Exploration-Spec §2; ``WorldLandmarks``, ``AtlasLandmark``). A hand-written list in its own bundled file, `WorldLandmarks.json`, beside the pack and not in it (never an OpenStreetMap import, never fetched). Two tiers (``AtlasLandmarkTier``): a famous landmark has its own pixel art, named by an art id (``WorldLandmarks/famousArtIDs``: 28 drawn, all approved 2026-10-29: `eiffel`, `empire`, `opera`, `colosseum` and the owner's 24 more; a future famous landmark waits in ``WorldLandmarks/placeholderArtIDs``, which ``AtlasLandmarkTier/drawable`` draws with a generic icon until its art is approved); the art itself is ``WorldLandmarkArt`` (the design session's sprites, palette, halos, not-found greys and scales, bundled as `WorldLandmarkArt.json`; ``WorldLandmarkArt/sprite(for:)`` picks what a landmark draws now); every other one a generic icon (``AtlasLandmarkKind``: park, bridge, lighthouse, stadium, castle, tower). Each entry has a frozen lowerCamel token, an English and a Spanish name (data, shown only once found), its city's atlas token, a point and a find radius of 50 to 600 m. ``WorldLandmarks/init(data:)`` refuses a whole file for any broken entry, an unknown key, a second use of a token, a version it does not read, or more than ``WorldLandmarks/maxLandmarks`` (5,000). An accepted fix within a landmark's radius finds it: ``AtlasWithLandmarks`` puts the tokens into ``AtlasVisit/landmarks`` (at most ``AtlasVisit/maxLandmarks``), and the passport keeps each one once as kind `landmark`, after the city and before the terrain. The city card reads ``PassportBook/foundLandmarkCount(inCity:of:)`` against ``WorldLandmarks/landmarks(inCity:)``, and the map asks ``PassportBook/isFound(_:)``; before it is found a landmark is drawn grey and unnamed through the fog, even in a decoy, since the list is public data and a decoy's empty book finds nothing.

**States and provinces, and the world view's zoom** (World-Exploration-Spec, "The world view", answers 9 and 13). The pack's `ADM1` section holds Natural Earth's admin-1 states and provinces (``AtlasAdmin1``: a frozen token, its ISO 3166-2 code or `ne:<id>`; the country's alpha-2; English and Spanish names; an outline at 0.008°). Where Natural Earth's admin-1 is second-level (Britain's council areas, France's départements, Italy's and Spain's provinces, Ireland's counties, and Belgium, the Philippines, Uganda, Sri Lanka, Guinea, Burkina Faso and Malawi), each entry names its first-level region, its plate group (``AtlasAdmin1Group``: England, Île-de-France); elsewhere an entry is its own group. ``WorldAtlas/admin1(at:)`` tests only the entries of the country under the fix when there is one, ``WorldAtlas/admin1Group(at:)`` gives its group, and ``WorldAtlas/placeName(at:)`` gives the plate's place (``AtlasPlaceName``: the group's names and the country code, the screen naming the country). The screen draws lines on hex edges: ``WorldAtlas/placeName(of:in:)`` names a hex and ``WorldAtlas/border(between:and:)`` says whether an edge carries a country line, a state line (two groups of one country) or none (``AtlasHexBorder``). ``AtlasPolygon/ring(_:)``, ``WorldAtlas/admin1s(overlapping:)`` and ``WorldAtlas/countries(overlapping:)`` hand over the outlines too. No county data, ever. ``AtlasZoomLevel`` is the ladder World → Country → State → City (about 4.97, 20.7, 86.3 and 360 pt a degree of latitude at 45°; the ends from the mockup, a geometric ladder between), with + and − availability, country lines from Country, state lines and the plate's place from State, and VoiceOver naming the country from Country and the group from State. The view zooms freely between the levels; ``AtlasZoomDetail`` is the ladder's half steps, which pick the hexes (10 pt where a detail starts, about 20 where the next takes over) and the named level. ``WorldViewHexGrid`` lays a detail's hexes over Web Mercator and ``WorldViewHexGrid/uncovered(by:)`` maps the lifted fog cells to the hexes they uncover, so one fog store drives every detail; ``WorldAtlas/zoomDescription(level:centre:)`` gives the zoom control's VoiceOver parts.

**Major roads** (World-Exploration-Spec §2, `ex-roads`). The pack's `ROAD` section holds Natural Earth's motorways, trunk and main roads (``AtlasRoad``, ``AtlasRoadKind``); ``WorldAtlas/roads(overlapping:)`` hands a screen the roads near its view and ``WorldAtlas/roadsCrossed(from:to:)`` tests one route segment. What the screens draw comes from ``AtlasRoadCrossings``: a road is crossed when one of the person's lifted fog cells lies on its line (its centre within a cell radius of a segment). It is derived from the fog history and never stored, so it needs no file, key or backup, follows every wipe, and in a decoy reads only the decoy's own cells; it reads only the one-degree cells of the road index that hold lifted cells, and keeps each one's answer until its cells change. It reads ``WorldDrawnRoads``: the atlas's roads, or a downloaded region's own (``WorldMapRegion/Road``, from OpenStreetMap) inside its square, where the atlas's lines are cut away. A road in parts across a square's edge is one road, crossed whole. ``WorldAtlas/isNearMajorRoad(_:within:)`` keeps to the atlas, since its answers feed saved trips.

``AtlasTerrainClassifier`` maps the Köppen-Geiger code and the latitude to an ``AtlasTerrain``, and picks a few ``AtlasFlora`` (cacti only in the Americas). ``AtlasSeason`` gives meteorological seasons, flipped south of the equator, and none of the four inside the tropics.

Bounded throughout:

- at most 250 seas, 512 countries, 16,384 urban boundaries, 16,384 cities and 8,192 states and provinces;
- the admin-1 search tests one country's entries (or, the country unknown, one pass over the table); the world-view aggregation reads at most ``WorldViewHexGrid/maxLiftedCells`` fog cells;
- at most 10,000 rings a feature and 200,000 points a ring, with every varint capped at ten bytes;
- the reach search walks at most 81 cells of 256 sub-cells each;
- the city search reads at most 51 one-degree cells of the city index, then at most one pass over the urban boundaries.

### Its place on the walls

This module holds location history (the lifted fog cells, saved walk and run lines, workout-space pins, Where you've been, the solo photos' places, the passport, the week's corner and the road trips' files), so it sits on the far side of the S3 wall from every module that sends data anywhere. `CloudKitSync`, `AIProviders`, `AIContext`, `FernletSocial` and `FernletConnections` do not depend on it, and the strict build (`Scripts/spm-wall-check.sh`, `DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR`) fails any of them that imports it. It holds no display strings, so it has no string catalog.

## Topics

### Geometry

- ``GeoPoint``
- ``WebMercator``
- ``MapViewport``
- ``WorldCamera``
- ``Polyline``

### The fog grid

- ``MercatorHexGrid``
- ``HexCell``
- ``FogGapCloser``
- ``FogGapScan``

### The sealed history

- ``WorldMapVault``
- ``WorldMapKeys``
- ``WorldMapKeyRole``
- ``FogCellStore``
- ``DrivenFogStore``
- ``WornWayStore``
- ``WornWayCodec``
- ``WornTripStore``
- ``WornTripCodec``
- ``WornTripSummary``
- ``WornTrip``
- ``WornRideCheckpointCodec``
- ``WornRideCheckpoint``
- ``WornRideLabel``
- ``WornRideClassifier``
- ``WornRideSegment``
- ``WornRideSample``
- ``WornRideVerdict``
- ``WornRideConfidence``
- ``WornTransitGeography``
- ``FogCellCodec``
- ``WorldRouteStore``
- ``WorldRouteCodec``
- ``RoutePoint``
- ``RouteClimb``
- ``RouteFrame``
- ``RouteShape``
- ``SpacePinStore``
- ``PassportStore``
- ``PassportBook``
- ``PassportFlight``
- ``FlightImportPlan``
- ``CalendarFlightLook``
- ``CalendarFlightToday``
- ``PassportJSONValue``
- ``AtlasVisitResolving``
- ``FogCornerNudge``
- ``FogCornerBearing``
- ``CompassPoint``
- ``FogCornerStore``
- ``FogCornerState``

### Where you've been and photo places

- ``PlaceLogStore``
- ``PlaceLog``
- ``PlaceDeviceState``
- ``PlaceRecord``
- ``PlaceStop``
- ``KnownPlace``
- ``PlaceCategory``
- ``PlaceClassifier``
- ``PlaceVerdict``
- ``NearbyPlace``
- ``PhotoPlaceStore``
- ``PlaceVisitSummary``
- ``PlaceVisitSummaryReader``

### Homes, hotels and places to eat

- ``HomeBook``
- ``HomePlace``
- ``HomeKind``
- ``HomePresence``
- ``HomeGreeting``
- ``HomeGreetingKind``
- ``HomeMove``
- ``EatingPlace``
- ``EatingMeal``
- ``PlaceBuilding``
- ``TrainingPlaceVotes``
- ``PlaceBuildingChoice``
- ``PlaceMealBook``
- ``LumpyClearing``

### The atlas

- ``WorldAtlasPack``
- ``WorldAtlasPackError``
- ``WorldAtlas``
- ``WorldShoreMask``
- ``WorldShoreMaskError``
- ``WorldRail``
- ``WorldHeightOverview``
- ``WorldHeightOverviewError``
- ``WorldHeightTile``
- ``WorldHeightLook``
- ``WorldHeightSampler``
- ``WorldFineHeightSampler``
- ``WorldHeightHexLook``
- ``AtlasGrid``
- ``AtlasPolygon``
- ``AtlasCountry``
- ``AtlasWater``
- ``AtlasTerrainClassifier``
- ``AtlasRoad``
- ``AtlasRoadKind``
- ``AtlasRoadCrossings``
- ``AtlasFlora``
- ``AtlasSeason``
- ``AtlasVisit``
- ``AtlasContinent``
- ``AtlasOcean``
- ``AtlasSea``
- ``AtlasCity``
- ``AtlasCityNames``
- ``AtlasCitySize``
- ``AtlasTerrain``
- ``AtlasDiscovery``
- ``AtlasDiscoveryKind``

### Downloaded maps

- ``MapStoreEdition``
- ``MapStoreTopoEdition``
- ``MapStoreSquare``
- ``MapStoreFormatError``
- ``WorldMapRegion``
- ``WorldRiverTiles``
- ``WorldLandRegion``
- ``WorldLandTile``
- ``WorldLandError``
- ``WorldHeightField``
- ``HighGround``
- ``WorldHighPoints``
- ``WorldParkIndex``
- ``WorldParkRows``
- ``WorldTopoSquare``
- ``WorldTopoHeights``
- ``WorldTopoMapLines``
- ``WorldTopoRoute``
- ``WorldTopoGroup``
- ``WorldTopoError``
- ``WorldTrailNet``
- ``WorldTrailSteps``
- ``WorldTrailWear``
- ``WorldDrawnShore``
- ``WorldLayeredShore``
- ``WorldDrawnRoads``
- ``WorldShoreReading``

### Landmarks

- ``WorldLandmarks``
- ``AtlasLandmark``
- ``AtlasLandmarkTier``
- ``AtlasLandmarkKind``
- ``AtlasWithLandmarks``

### States, provinces and the world view

- ``AtlasAdmin1``
- ``AtlasAdmin1Group``
- ``AtlasPlaceName``
- ``AtlasHexBorder``
- ``AtlasZoomLevel``
- ``AtlasZoomDetail``
- ``WorldViewHexGrid``
- ``AtlasZoomDescription``
