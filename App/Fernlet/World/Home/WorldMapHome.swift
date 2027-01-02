import AppServices
import FernletDomainModel
import FernletHousehold
import FernletFoundation
import FernletScoring
import FernletUI
import ProximityKit
import SwiftUI
import UIKit
import WorldMapStore

/// The World Home: the live map, full-bleed, with the status plate top left, the four photo prints top
/// right, the companion standing where the person is, and the blue quick-start button bottom right
/// (designs `b1-home-day` draft 3 and its approved states; World app plan steps 1b, 2b, 3 and 6b). The
/// item bar is laid over it by the root shell. The bottom-left corner stays free for the session
/// button a friend session puts there.
///
/// **The map.** Apple's muted map behind the map seam, following the person while location is allowed
/// (asked once by the map intro, `b1-loc-intro`, step 5c; a permission given earlier, for weather, counts too,
/// and the intro never shows). Without a reading yet the plain map stands in, the companion in its middle:
/// so it is before the person answers, behind the intro and iOS's prompt (`b1-home-first`, `b1-loc-prompt`).
/// With location off (denied, or the intro's Not now) there is no map: the open scene (``WorldOffMapHome``,
/// `b1-home-denied` draft 4). With approximate location the map zooms out to the area. With no
/// signal, parchment covers Apple's map and the fog and lines draw on it. Location updates run only
/// while this map is on screen and the app is active (`WorldLocationSource`), or while a walk records.
///
/// **On the map:** the fog (`WorldFogKeeper`, in a decoy only the decoy's own), the walk's line as it
/// records, the person's pinned workout spaces (``WorldMapMarker``), a friend the presence radio hears
/// nearby (first name only, never where they are), rain or snow (``WorldWeatherLayer``), and the time of
/// day's tint (`CompanionDayPhase`; night dims the light map under a navy tint, and only Dark Mode turns it dark).
/// Round 7 (World-Exploration-Spec §2, ``WorldExploreLayer``): the atlas's landmarks stand big over the fog, grey
/// and unnamed until the passport finds them; zoomed out a step, the passport's cities get skyline markers; zoomed
/// in on a found city, the city view's plate. Sprout says a line the first time the person finds a new kind of place
/// (§4, ``WorldDiscoveryRouter``, the passport's one discovery reader), and once a week a dashed gold hex marks a new
/// corner near home, which Sprout mentions once (§5, ``WorldCornerLayer``). The major roads the person's walks have
/// crossed draw whole in amber where the map is uncovered, and over the fog in the city view (§2, `ex-roads`,
/// ``WorldCrossedRoadsModel``: derived from the lifted fog, never stored). The paths walked and the roads driven most
/// draw as worn dirt and lit roads under the fog, a saved trail giving way where a worn path runs (``WornWaysModel``,
/// owner 2026-11-15; "Show worn paths" hides them). On a walk or hike, named mountains and the name of the park the
/// map is in stand over the fog where a land file is on the phone (heights build plan, step 9, ``WorldPeakLayer``; on in shipping builds since 2027-01-01).
///
/// **The companion** (``WorldMapCompanion``) is Home's: a tap or a hold opens Sprout's passport on page 1, the book
/// rising from where Sprout stands (World-Passport-Spec §1); a new stamp's banner opens it on the stamp's page, and
/// the world view's city tap brings Home's camera to that city (``WorldHomePassportHook``). Its line is the map's
/// own when it has one (``WorldMapLine``).
///
/// **The blue button** (``WorldQuickStart``) quick-starts what the person does where they stand; Walk
/// together puts the walk bar under the status plate, and End logs the walk with a note that has Undo.
struct WorldMapHome: View {
    @Bindable var store: FernletStore
    /// Whether the map is what the person sees (no panel or sheet over it).
    let isFrontmost: Bool
    /// Whether the launch screen has lifted. The map's location runs from then while Fernlet is open, a
    /// panel or sheet over the map or not (W-09 (i)), and stops when the app leaves the foreground.
    var isLaunched = true
    /// The opt-in body-signal reading for the companion's feeling, as Home reads it.
    var bodySignal: CompanionBodySignal?
    /// Opens a panel: Today from the status plate, the Album from an empty photo print.
    let onOpen: (WorldPanel) -> Void
    /// Opens a page of the Album panel: Friends nearby or Activities from the blue button's friend
    /// choices (`b4-mem-blue-*`), or a print's photo from the photo wall (`ref-wall-photo`).
    var onFriends: (FriendsRoute) -> Void = { _ in }
    /// Opens one of the app's sheets (Move's workout suggestion, from the quick start).
    var onSheet: (FernletSheet) -> Void = { _ in }
    /// Whether a stamp's banner is showing over the map: the prints step aside for it, as the approved
    /// banner design draws it (`b1-stamp-banner`).
    var stampBannerShowing = false
    /// Reports whether the disposable camera is open full screen, or the person is riding along
    /// (`b1-home-car`: banners pause until they're on foot); the root holds the session button's prompts,
    /// the stamp banner and the keep-as-friends prompt back meanwhile.
    var isCameraOpen: Binding<Bool> = .constant(false)
    /// Where a meal the blue button logs goes: the toast (round 6, "Log your usual"; the root's reporter).
    var onMealsLogged: MealLogReporter = .none
    @State private var camera = WorldCamera(center: GeoPoint(0, 0), distance: 1_700)
    @State private var hasPlace = false
    /// A city the world view sent Home to (``WorldHomePassportHook``): the camera there, held from the ten
    /// seconds' re-follow until the person moves the map or goes Back to Sprout.
    @State private var cityVisit: WorldCamera?
    @State private var tiles = WorldTileStatus()
    @State private var loadingLong = false
    @State private var cardContext: WorldQuickStartContext?
    @State private var guidedSession: WorkoutProgram.SessionSuggestion?
    @State private var cameraMode: WorldDisposableCamera.Mode?
    @State private var loggedWalk: WorldLoggedWalk?
    @State private var markers: [WorldMapMarker] = []
    @State private var sky: AmbientSky?
    /// A saved walk starting near where the map last came to the front.
    @State private var savedLine: WorldSavedLine?
    /// The saved line being walked again, drawn to follow.
    @State private var guideLine: [GeoPoint] = []
    /// The latest loop from the door, read when the card opens at a home (`ref-home-blue`).
    @State private var loopLine: WorldSavedLine?
    /// The saved walk, run and ride lines Home draws (``FernletStore/worldHomeSavedLines(now:defaults:)``),
    /// read at each front edge and when a walk's or ride's note comes or goes.
    @State private var savedLines: [[GeoPoint]] = []
    /// Whether the map intro is up (`b1-loc-intro`, ``WorldLocationIntroPresenter``).
    @State private var isLocationIntroUp = false
    /// Where the person's shown solo photos were taken (``WorldPhotoPlace``), read when the map comes to
    /// the front, and the one whose photos are open.
    @State private var photoPlaces: [WorldPhotoPlace] = []
    @State private var openPhotoPlace: WorldPhotoPlace?
    /// The kept place whose building opened the photos now open (P1: their Customize button), and the place whose
    /// Customize sheet is open or waits for the photos to close (owner-approved 2026-12-01).
    @State private var photoMarker: WorldMapMarker?
    @State private var customizing: WorldMapMarker?
    @State private var pendingCustomize: WorldMapMarker?
    /// Where road trip photos were taken, this iPhone's and friends' (`rt-map`, World-RoadTrip-Spec PR 3), read with
    /// the places and whenever the trip roll changes, and the print whose photos are open.
    @State private var tripPhotoPlaces: [WorldPhotoPlace] = []
    @State private var openTripPhotos: WorldPhotoPlace?
    /// DEBUG `photo`: whether a photo taken where the person stands would keep its place.
    @State private var testPhotoKept = false
    /// Whether the one-time "Tap me to say hi!" hint is showing (`ref-hint`, ``WorldCompanionHint``).
    @State private var isHintShowing = false
    /// Round 6: Sprout's greeting at a home or hotel (said once), the map drawn clear round homes and kept
    /// places, the Remember this place sheet, and a menu search's meal sheet.
    @State private var homeGreeting: String?
    @State private var uncovered: Set<HexCell> = []
    @State private var placeSheet: WorldPlaceSheetMode?
    /// The household's house (step 4a): "Which home is Maple Street?" up, and Homes and hotels from its card's Manage.
    @State private var houseAsks = false
    /// The pets ticked under "Coming along?" on the card (household step 4b), by chip id, until a walk starts with them.
    @State private var walkPets: Set<String> = []
    /// How long the walk's note stays, and whether it was undone (household step 4b).
    @State private var walkHold: WorldWalkNoteHold?
    /// The walk to join that went while the card showed it, or was gone when tapped (household step 4c).
    @State private var walkGone: String?
    /// A walk chosen on the blue button's card, its questions asked in the card's place (owner, 2026-12-17).
    @State private var walkStart: WorldWalkStart?
    @State private var menuSearch: WorldMenuSearch?
    /// The map's last viewport, read back to tell when Sprout walks off the visible map (`ref-recenter-auto`).
    @State private var geometry = WorldMapGeometry()
    /// Where Sprout stands between readings, which the following camera tracks frame by frame (follow smoothing).
    @State private var glide = WorldFollowGlide()
    /// Sprout's hops along a walk or a run, over the glide's place (owner's picks 2026-11-30).
    @State private var hopper = WorldFootHopper()
    /// The land under the fog (round 7, World-Exploration-Spec §1), once the bundled atlas is open; nil: nature fog.
    @State private var terrain: NatureFogTerrain?
    /// Cities and landmarks (round 7, World-Exploration-Spec §2): the open cards, the viewport's memo, the art.
    @State private var explore = WorldExploreState()
    /// Mountain peaks and park names (heights build plan, step 9): what stands near the view, and where Home's buttons are.
    @State private var peaks = WorldPeakModel()
    /// The major roads the lifted fog has crossed (World-Exploration-Spec §2, `ex-roads`), derived, never stored.
    @State private var roads = WorldCrossedRoadsModel()
    /// The worn paths and frequent roads (owner 2026-11-15), worked out from the saved lines and the road counter,
    /// never stored; and which reading of ``savedLines`` they last cut.
    @State private var worn = WornWaysModel()
    @State private var savedLinesStamp = 0
    /// The hiking trails round the view (heights build plan, step 12), read from the topographic squares on the
    /// iPhone; and DEBUG `trails`' staged walks along them.
    @State private var hiking = WorldTrailsModel()
    @State private var trailScene: (drawing: WornWaysDrawing, cleared: Set<HexCell>)?
    /// Sprout's discovery lines and the new-stamp hook (round 7, World-Exploration-Spec §4): the one discovery reader.
    @State private var discoveries = WorldDiscoveryRouter()
    /// The airport banners (World-Airports-Spec §3, §6.3).
    @State private var airportHome = WorldAirportHomeState()
    /// The found airports' grounds, drawn as translucent fog.
    @State private var airportVeils = WorldAirportVeilMemo()
    /// Take a trip: the ticket, the boarding pass and today's calendar flight (World-Airports-Spec §5, §7, §10.7).
    @State private var trip = WorldTripHomeState()
    /// Sprout's mention of the week's new corner (§5), said once; nil once Home goes behind a panel.
    @State private var cornerLine: String?
    /// DEBUG `FERNLET_UI_TEST_CORNER`: a corner stood in where the person stands (display only).
    @State private var testCorner: HexCell?
    /// Meeting someone new by tapping phones (World Friends §1.2): the rings, the plate and Sprout's line.
    @State private var tapCue = TapToConnectHomeCue()
    /// Ferry and train build (owner's C2): a worn way's sheet, the tap waiting out a double-tap, and when the last
    /// map tap landed.
    @State private var wornWaySheet: WornWaySheetRoute?
    @State private var pendingWayTap: WornWayPendingTap?
    /// The kept subway hops the ground draws as dotted lines and a tap can open (owner 2026-11-21).
    @State private var subwayHops: [WorldSubwayHop] = []
    @State private var lastMapTap: Date?
    /// DEBUG `transitAsk`: a staged "Was that a train?" (display only); nil in release builds.
    @State private var testTransitQuestion: WornTransitQuestion?
    /// "Live planes nearby" (owner 2026-11-19): while on, the map carries adsb.lol's credit.
    @AppStorage(WorldMapPreferences.Key.livePlanes) private var livePlanesOn = false
    /// Live planes' fetch loop, tapped card and drawn places (a tap on a plane opens its card from ``tappedMap(at:)``).
    @State private var livePlanes = LiveAircraftHome()
    /// The scene between the map and the plane (owner 2026-11-18): the one playing, and where the in-flight view stands.
    @State private var boardingHop = WorldBoardingHopState()
    /// The status plate's and the prints' glide between the map and the plane Homes (owner 2026-11-18).
    @Namespace private var homeGlide
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Which iPhone Duo screen this is, and where its open bar goes; the iPhone layout everywhere else.
    @Environment(\.duoLayout) private var duo
    @AppStorage(DuoBarPlacement.storageKey) private var barPlacement: DuoBarPlacement = .split
    @Environment(\.openURL) private var openURL
    /// Reduce Motion: each reading is a jump for Sprout and the camera, not a glide.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Sprout's passport: while it is open only the map shows behind it (World-Passport-Spec §2).
    @Environment(WorldPassportPresenter.self) private var passport: WorldPassportPresenter?

    var body: some View {
        TimelineView(.everyMinute) { timeline in shownHome(date: timeline.date) }
        // DEBUG `FERNLET_UI_TEST_AIRPORT=cycle`: the made-up flight turns between ground and air while the app is open.
        .task { await turnTestSkyCycle() }
        .overlay {
            WorldBoardingHopLayer(store: store, hop: boardingHop, bodySignal: bodySignal, isNight: phase(at: Date()) == .night)
        }
        .accessibilityElement(children: .contain)
        // Round 7: Sprout's passport's new stamps and the world view's city tap (World-Passport-Spec §1, §6).
        .modifier(WorldHomePassportHook(store: store, passport: passport, router: discoveries, camera: $camera, cityVisit: $cityVisit))
        // The runner is a focused flow (`b3-runner-*`), presented full screen with no grabber as Move
        // presents it; its ✕ ends it.
        .fullScreenCover(item: $guidedSession) { session in
            GuidedWorkoutSheet(store: store, session: session, sessionsRemain: store.worldGuidedSessionsRemain(after: session))
        }
        .worldDisposableCamera(store: store, mode: $cameraMode)
        // The map intro, once, before iOS asks (`b1-loc-intro`).
        .modifier(WorldLocationIntroPresenter(store: store, isFrontmost: isFrontmost, isUp: $isLocationIntroUp))
        // A photo place's marker opens the photos taken there (World build step 5c); Customize a place
        // (owner-approved 2026-12-01) opens from a building's long press, its card or its photos.
        .modifier(WorldCustomizeHooks(store: store, openPhotoPlace: $openPhotoPlace, photoMarker: photoMarker,
                                      customizing: $customizing, pendingCustomize: $pendingCustomize) { if isFrontmost { readPlaces() } })
        // Road trip photos (World-RoadTrip-Spec PR 3, `rt-map`): a trip print opens its photos with their caption.
        .modifier(RoadTripPhotoPresenter(store: store, place: $openTripPhotos))
        .onChange(of: store.roadTripPhotos.revision) { if isFrontmost { readTripPhotos() } }
        // Round 6: Remember this place, and a place to eat's menu search.
        .modifier(WorldPlacesPresenter(store: store, placeSheet: $placeSheet, menuSearch: $menuSearch, onMealsLogged: onMealsLogged))
        // The household's house (step 4a): which home is the household's, asked once.
        .modifier(WorldHouseholdHousePresenter(store: store, asks: $houseAsks, onPicked: openHouse))
        // Round 7: a found landmark's card and a found city's card (World-Exploration-Spec §2).
        .modifier(WorldExplorePresenter(store: store, explore: explore))
        // Round 7: Sprout's lines on finding somewhere new (World-Exploration-Spec §4).
        .modifier(WorldDiscoveryLinesDriver(store: store, router: discoveries, isSaying: isFrontmost && !isBubbleQuiet))
        // Airports (World-Airports-Spec §3, §6.3): the found and landing banners, Sprout's landing line.
        .modifier(WorldAirportHomeDriver(store: store, router: discoveries, state: airportHome, passport: passport,
                                         holdsBanner: !isFrontmost || holdsRootBanners || stampBannerShowing
                                             || boardingHop.isPlaying))
        // Take a trip (World-Airports-Spec §5, §7, §10.7): the ticket, the boarding pass, the quick action, on the day.
        .modifier(WorldTripHomeDriver(store: store, trip: trip, greeting: $homeGreeting, isFrontmost: isFrontmost,
                                      openCard: { openCard(spaceID: hereSpaceID) }))
        // World Friends §1.2–1.4: the tap's rings, plate, haptic and question; the radio listens only while Home is in front.
        .modifier(TapToConnectLayer(store: store, cue: tapCue, page: .home, isFrontmost: isTapFrontPage))
        // Walks together (household step 4c): read again while the card or a walk is up.
        .modifier(WorldWalksWatch(store: store, isUp: cardContext != nil || isWalking, cardIsOpen: cardContext != nil, gone: $walkGone))
        .task(id: cornerLine) { await letCornerLineStand() }
        .environment(\.worldTileStatus, tiles)
        .task { await applyTestScenes() }
        // Again once the atlas, opening off the main actor at launch, is open, when the downloaded regions or land
        // files change, and when the full shore pack is swapped in.
        .task(id: [store.worldFog.atlas.isOpeningAtlas ? 1 : 0, store.worldFog.atlas.mapRegionsChange, store.worldFog.atlas.shoreChange,
                   WorldHeightsFeature.isOn ? store.worldFog.atlas.mapLandChange : 0]) { makeTerrain() }
        .onChange(of: roadsSource, initial: true) { roads.update(cells: store.worldRoadCells, roads: store.worldFog.atlas.drawnRoads) }
        // The road counter changes at most once a trip or an unlock; a decoy's start or end changes it too.
        .onChange(of: store.worldFog.wornWays) { updateWorn() }
        // Hiking trails: read again when the view reaches other cells, worn in again when they or the parks change.
        .onChange(of: trailsSource, initial: true) {
            hiking.show(trailCells, topo: store.worldMaps.topo, isDecoy: store.duressSessionActive)
        }
        .onChange(of: [hiking.trails.stamp, store.worldFog.atlas.mapLandChange]) { updateWorn() }
        // A subway hop changes no counter: the kept trips say when one came or went.
        .onChange(of: store.worldFog.wornTrips, initial: true) { updateSubwayHops() }
        .onChange(of: store.duressSessionActive) { updateWorn() }
        .task(id: isHintDue) { if isHintDue { isHintShowing = true } }
        .task(id: isFrontmost) { await refreshWeather() }
        .task(id: tiles.state) { await watchLoading() }
        // The map widget's picture (round 6b, Q36): only while this map is in front and following the person.
        .worldWidgetMap(store: store, isActive: isFrontmost && scenePhase == .active && hasPlace && camera.follows && !isOffline,
                        worn: worn)
        // Location keeps running while a panel or sheet is over the map (W-09 (i)); only the app leaving
        // the foreground stops it (`updateLocation()`, and the app's own background edge).
        .onAppear { updateLocation() }
        .onChange(of: isFrontmost) { _, front in frontmostChanged(front) }
        .onChange(of: passport?.isPresented == true) { store.worldLocation.setMapOnScreen(isMapFrontPage); stopHopsOffFront() }
        .onChange(of: isLaunched) { updateLocation() }
        .onChange(of: scenePhase) { scenePhaseChanged() }
        .onChange(of: store.worldLocation.latest) { old, fix in moved(from: old, to: fix) }
        // Round 7 (`ref-tag-named`): a restaurant or gym just remembered gets its icon at once.
        .onChange(of: store.worldPlaces.keptPlaces) { if isFrontmost { readPlaces() } }
        // A pinch or a double-tap zoom keeps following at the new distance (W-10).
        .onChange(of: camera.distance) { if camera.follows { follow(store.worldLocation.latest) } }
        // Ten seconds without a touch, off following: Sprout again (`ref-recenter-auto`).
        .task(id: camera) { await refollowWhenIdle() }
        .onChange(of: notice) { _, kind in announce(kind) }
        .onChange(of: holdsRootBanners, initial: true) { _, held in isCameraOpen.wrappedValue = held }
        // Riding along starts or ends: an open quick-start card goes, since its choices change (the drive card, owner
        // 2026-11-30; on a bike the button waits, `ref-ride-home`).
        .onChange(of: isRiding) { cardContext = nil }
        .onChange(of: loggedWalk?.id) { if isFrontmost { readSavedLines() } }
        .onChange(of: store.worldLocation.rides.loggedRide?.id) { if isFrontmost { readSavedLines() } }
        // A permission given (or taken back) in iOS's prompt or in Settings: start or stop following.
        .onChange(of: store.worldLocation.permission) { updateLocation() }
    }

    /// The land under the fog, made once and kept while it reads the same land, water and heights.
    private func makeTerrain() {
        let shore = store.worldFog.atlas.drawnShore, heights = NatureFogHeights.live(store.worldFog.atlas)
        guard terrain == nil || terrain?.shore !== shore || terrain?.heights != heights else { return }
        terrain = NatureFogTerrain.home(store.worldFog.atlas.openedAtlas, shore: shore, rivers: store.worldFog.atlas.drawnRivers, heights: heights) ?? terrain
    }

    /// Home at `date`: the plane's window in the air, the open scene with location off, else the map; and the
    /// boarding hop's gate asked about it (owner 2026-11-18: once per switch between the map and the plane, while
    /// Home is in front).
    private func shownHome(date: Date) -> some View {
        let flying = WorldFlyingHome.shows(store, at: date)
        return Group {
            if flying {
                // Airports §6.2: in the air, the location-off Home with Sprout at the plane's window in place of the map.
                WorldFlyingHome(store: store, date: date, onOpen: onOpen, onOpenPrint: openPrint, bodySignal: bodySignal,
                                isActive: isCompanionActive, isNight: phase(at: date) == .night,
                                onSceneFrame: { boardingHop.flightSceneFrame = $0 }, glide: homeGlideSpace)
                    .transition(.opacity)
            } else if presence == .off {
                offHome(date: date)
                    .transition(.opacity)
            } else {
                mapHome(date: date)
                    .transition(.opacity)
            }
        }
        // The switch between the map and the plane eases: the old Home fades as the new one comes, the plate and the
        // prints gliding between their places; with Reduce Motion, a short cross-fade only.
        .animation(reduceMotion ? .easeInOut(duration: 0.3) : .easeInOut(duration: WorldHomeGlide.duration), value: flying)
        .modifier(WorldBoardingHopTrigger(hop: boardingHop, sky: flying ? .air : .ground,
                                          canPlay: isFrontmost && scenePhase == .active,
                                          isDecoy: store.duressSessionActive, companion: store.worldCompanionName))
    }

    /// Re-reads the DEBUG sky cycle's gate state each second, so Home switches live; returns at once without it
    /// (release builds never have it). Bounded: at most a day of seconds; ends when Home goes.
    private func turnTestSkyCycle() async {
        guard UITestSupport.airportCycleSeconds != nil else { return }
        // Bounded: one tick a second for at most a day.
        for _ in 0..<86_400 {
            store.worldLocation.flights.republishTestScene()
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
        }
    }

    /// The glide's namespace, or nil under Reduce Motion (the switch is a cross-fade only).
    private var homeGlideSpace: Namespace.ID? {
        reduceMotion ? nil : homeGlide
    }

    // MARK: Location off

    /// The open scene with location off (`b1-home-denied`, draft 4).
    private func offHome(date: Date) -> some View {
        WorldOffMapHome(store: store, date: date, status: WorldStatus.current(store: store, date: date), onOpen: onOpen,
                        onOpenPrint: openPrint, glide: homeGlideSpace) {
            WorldMapCompanion(store: store, bodySignal: bodySignal, isActive: isCompanionActive,
                              mapLine: mapLine, pixelScale: dynamicTypeSize.isAccessibilitySize ? 6 : 7,
                              isNight: phase(at: date) == .night, hint: isHintShowing, onHintEnded: endHint,
                              onOpenPassport: openPassport)
        }
        .overlay(alignment: .top) {
            HouseholdTableAskSlot(household: store.household, see: seeTable)
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .opacity(passport?.isPresented == true ? 0 : 1)
        }
    }

    /// See the table, on the card that asks (household step 3b): the sheet for how much, of what it asked about.
    private func seeTable() { onSheet(.householdTable(store.household.table.table.toAsk)) }

    // MARK: The map

    /// The live map with everything on it, the plates over it, and the bottom controls.
    private func mapHome(date: Date) -> some View {
        // Sprout's line and bedtime are read here, once a minute or when Home's state changes, not on every frame
        // the overlay below is redrawn to follow the map (perf 2026-10-31: the bedtime asks for the day's score).
        let line = mapLine, pastBedtime = WorldMapCompanion.isPastBedtime(store: store, at: date)
        return ZStack(alignment: .topLeading) {
            DuoMapReach(extra: duo.mapReach, lead: duo.mapLead) {
            WorldMapStack(kind: hasPlace ? .appleMuted : .plain, camera: $camera, ground: ground, phase: phase(at: date),
                          darkMode: colorScheme == .dark, creditInset: duo.homeCreditInset,
                          veiled: isOffline, terrain: terrain, isFrontmost: isMapFrontPage,
                          livePlanesCredit: livePlanesOn && !store.duressSessionActive, ownCreditInset: duo.isOuter ? 4 : Self.ownCreditInset, overlay: { viewport, size in
                onMap(viewport: viewport, size: size, line: line, pastBedtime: pastBedtime)
            }, geometry: geometry, followGlide: glide)
            }
            .onGeometryChange(for: Double.self) { Double($0.size.height) } action: { hill.mapHeight = $0 }
            .ignoresSafeArea()
            .environment(\.worldMapCreditPlace, duo.creditPlace(barPlacement, hasCornerButton: hasCornerButton))
            // At an airport the map zooms out further, to watch the planes (owner 2026-12-16), and on high ground (2026-12-31).
            .environment(\.worldMapFarthest, mapFarthest)
            .modifier(WorldHillZoomReader(store: store, hill: hill, isFrontmost: isFrontmost && scenePhase == .active))
            // Simultaneous, so Apple's pans, pinches and double-tap zoom keep working (``tappedMap(at:)``).
            .simultaneousGesture(SpatialTapGesture(coordinateSpace: .global).onEnded { tappedMap(at: $0.location) })
            if let sky, sky == .rain || sky == .snow {
                WorldWeatherLayer(sky: sky, isActive: isFrontmost).ignoresSafeArea()
            }
            duoWall.opacity(passport?.isPresented == true ? 0 : 1)
            plates(date: date).opacity(passport?.isPresented == true ? 0 : 1)
        }
        .overlay { bottomControls.environment(peaks).opacity(passport?.isPresented == true ? 0 : 1) }
        // A new day: worn ways fade a level for every 30 days without a trip.
        .onChange(of: WornDay.number(for: date)) { updateWorn() }
        // Ferry and train build (owner's C2): a tap on a worn road, railway or ferry wake opens its sheet.
        .task(id: pendingWayTap) { await openPendingWayTap() }
        .sheet(item: $wornWaySheet) { route in
            WornWaySheet(route: route, book: WornTransitAskTestScenes.opensSheet ? WornTransitAskTestScenes.book() : .live(store))
        }
    }

    /// What stands on the map, placed from the viewport: the space markers, the companion (saying `line`) and any
    /// friend beside it, and its z's when it is `pastBedtime` at home.
    private func onMap(viewport: MapViewport, size: CGSize, line: String?, pastBedtime: Bool) -> some View {
        let point = companionPoint(viewport: viewport, size: size)
        return ZStack(alignment: .topLeading) {
            WorldHomesLayer(store: store, viewport: viewport, size: size, isNight: phase(at: Date()) == .night, onHouse: tappedHouse)
            WorldAirportLayer(store: store, viewport: viewport, size: size, companion: point,
                              onOpenPass: { trip.openPass(store, at: $0) })
            WorldExploreLayer(store: store, explore: explore, viewport: viewport, size: size,
                              showsCityPlate: !isWalking && loggedWalk == nil, companion: point)
            if let corner = shownCorner, let home = cornerHome {
                WorldCornerLayer(cell: corner, home: home, viewport: viewport, size: size) { panToCorner(corner) }
            }
            let tagged = WorldNameTagLayout.shown(shownMarkers.map { marker in
                (marker.id, viewport.screenPoint(for: marker.point, in: size), store.worldShownName(of: marker))
            })
            if WorldPeaksFeature.isOn {
                WorldPeakLayer(store: store, explore: explore, model: peaks, viewport: viewport, size: size, companion: point,
                               places: peakPlaces(viewport: viewport, size: size, companion: point, tagged: tagged),
                               barPlacement: barPlacement)
            }
            ForEach(shownMarkers) { marker in
                WorldMapMarkerView(marker: marker, resolvedName: store.worldPlaces.eatingNames[marker.id], showsTag: tagged.contains(marker.id),
                                   onOpen: { open(marker) }, onCustomize: { customizing = marker })
                    .fixedSize()
                    .position(viewport.screenPoint(for: marker.point, in: size))
            }
            ForEach(shownPhotoPlaces) { place in
                WorldPhotoMarkerView(place: place) { photoMarker = nil; openPhotoPlace = place }
                    .fixedSize()
                    .position(viewport.screenPoint(for: place.point, in: size))
            }
            ForEach(tripPhotoPlaces) { place in
                RoadTripPhotoMarkerView(place: place) { openTripPhotos = place }
                    .fixedSize()
                    .position(viewport.screenPoint(for: place.point, in: size))
            }
            // Live planes nearby (owner 2026-11-19): over the markers, under Sprout; fetched only while this map is in front.
            LiveAircraftLayer(store: store, viewport: viewport, size: size, isActive: isTapFrontPage, home: livePlanes)
            // Sprout and what stands with it also move on the glide's own frames, when the camera doesn't carry it.
            // On foot it hops (owner's picks 2026-11-30), on its own clock while a hop may be under way.
            WorldGlideFrameReader(frames: glide.frames) { _ in
                TimelineView(WorldHopSchedule(until: hopper.activeUntil)) { _ in
                    let hop = hopper.frame(at: CACurrentMediaTime())
                    withCompanion(at: hop.map { viewport.screenPoint(for: $0.point, in: size) } ?? companionPoint(viewport: viewport, size: size),
                                  hop: hop?.pose ?? .rest, size: size, line: line, pastBedtime: pastBedtime)
                }
            }
        }
    }

    /// The room the homes, the kept places with their tags, the photo prints on the map and the friends beside Sprout take,
    /// for ``WorldPeakLayer`` to keep clear of.
    private func peakPlaces(viewport: MapViewport, size: CGSize, companion: CGPoint, tagged: Set<UUID>) -> [CGRect] {
        let door = store.householdHouseHome
        let homes = store.worldHomes.bases.map { place in
            WorldPeakControls.home(at: viewport.screenPoint(for: place.point, in: size),
                                   house: place.kind == .home ? WorldHomesLayer.house(for: place.id, door: door, household: "") : nil)
        }
        let kept = shownMarkers.flatMap { marker in
            WorldPeakControls.place(at: viewport.screenPoint(for: marker.point, in: size),
                                    tag: tagged.contains(marker.id) ? store.worldShownName(of: marker) : nil)
        }
        let prints = (shownPhotoPlaces + tripPhotoPlaces).map { WorldPeakControls.square(48, at: viewport.screenPoint(for: $0.point, in: size)) }
        return homes + kept + prints + WorldPeakControls.friends(nearbyFriends.count, beside: companion)
    }

    /// Sprout at `point` (its body in `hop`'s pose) with its friends beside it, its extras and its travel look.
    private func withCompanion(at point: CGPoint, hop: WorldHopPose, size: CGSize, line: String?, pastBedtime: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(nearbyFriends.enumerated()), id: \.element.id) { index, friend in
                WorldNearbyFriendView(friend: friend)
                    .fixedSize()
                    .position(x: point.x + (index == 0 ? 92 : -92), y: point.y + 40)
            }
            companion(at: point, hop: hop, size: size, line: line)
            WorldCompanionExtras(store: store, point: point, isPastBedtime: pastBedtime)
            WorldTravelLook(store: store, point: point)
        }
    }

    /// A print on the photo wall: its photo in the Album's carousel (`ref-wall-photo`), or the Album for an
    /// empty print.
    private func openPrint(_ route: FriendsRoute?) {
        if let route { onFriends(route) } else { onOpen(.friends) }
    }

    /// The companion with its bubble saying `line` (``mapLine``), its feet on `point`.
    private func companion(at point: CGPoint, hop: WorldHopPose, size: CGSize, line: String?) -> some View {
        WorldMapCompanion(store: store, bodySignal: bodySignal, isActive: isCompanionActive, mapLine: line,
                          isQuiet: isBubbleQuiet, isNight: phase(at: Date()) == .night, hint: isHintShowing, ride: rideVehicle,
                          isOnScreen: Self.isOnScreen(point, in: size), hop: hop, onHintEnded: endHint, onOpenPassport: openPassport)
        // Rebuilt every map frame only to move it: its body runs when its inputs change (perf 2026-10-31).
        .equatable()
        // A hex tap can't be reached with VoiceOver: the worn ways near the person, from Sprout's actions.
        .accessibilityActions {
            if !store.wornYourWorldTallies().isEmpty {
                Button { openNearbyWays() } label: { Text(WornWayCopy.nearbyTitle) }
            }
        }
        // Measured at the bubble's own wrap width, so a line of two or three rows is measured as it is
        // drawn and the feet stay on `point` (an unbounded measure took one row and pushed the sprite
        // down by the rest, off the house, the z's and the suitcase that stand at `point`).
        .frame(width: 236)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 0, height: 0, alignment: Alignment.bottom)
        .position(point)
    }

    /// Whether Sprout, standing at `point`, is on a map `size` big or near enough to come on with the next move:
    /// the screen widened by the bubble's half-width either side, two bubbles' height above the feet and a sprite
    /// below them.
    static func isOnScreen(_ point: CGPoint, in size: CGSize) -> Bool {
        CGRect(x: -160, y: -240, width: size.width + 320, height: size.height + 320).contains(point)
    }

    /// The status plate and the prints along the top; the walk bar or the map's notice under them.
    private func plates(date: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                WorldStatusPlate(status: WorldStatus.current(store: store, date: date)) { onOpen(.today) }
                    .worldPeaksKeepClear(.status, peaks)
                    .worldHomeGlide(.plate, in: homeGlideSpace)
                Spacer(minLength: 0)
                if showsPrints && duo.foldX == nil {
                    WorldPhotoPrints(store: store, onOpen: openPrint)
                        .worldHomeGlide(.prints, in: homeGlideSpace)
                        // The closed Duo's strip is the iPhone's at four fifths, clear of the rail (`duo-outer-home`).
                        .scaleEffect(duo.isOuter ? 0.8 : 1, anchor: .topTrailing)
                        .frame(width: duo.isOuter ? WorldPhotoPrints.size.width * 0.8 : nil,
                               height: duo.isOuter ? WorldPhotoPrints.size.height * 0.8 : nil, alignment: .topTrailing)
                        .padding(.trailing, duo.isOuter ? 0 : -2)
                        .worldPeaksKeepClear(.prints, peaks)
                }
            }
            HouseholdTableAskSlot(household: store.household, see: seeTable)
            // A road trip (`rt-home`, owner-approved 2026-11-10): "Road trip · 3" under the status plate, Trip info on a tap.
            RoadTripChip(store: store)
            // Its catch-up (`rt-catchup`, PR 2): "Rae is here. Catch up the road trip?", asked once, and "Caught up: …".
            RoadTripHomeNotes(store: store)
            if isWalking {
                // Its line says so while precise location is off (the recorder keeps only precise readings).
                WorldWalkBar(metres: walkMetres, kind: store.worldWalk.kind, isPrecise: presence != .approximate,
                             cameAlong: store.duressSessionActive ? [] : store.worldWalk.cameAlong,
                             together: store.duressSessionActive ? HouseholdWalksBoard() : store.household.walks, onEnd: endWalk)
            }
            if let notice {
                // A decoy never shows the real session's label (owner, 2026-11-30).
                WorldMapNotice(kind: notice, rideLabel: store.duressSessionActive ? nil : store.worldLocation.rides.driveLabel,
                               onUsePrecise: openSettings)
                    .frame(maxWidth: .infinity)
            }
            // The airport banner sits over this column's top: the layover plate waits until it has gone.
            if airportHome.banner == nil { WorldLayoverPlate(store: store, date: date) }
            TapToConnectPlate()
        }
        .worldPeaksKeepClear(.column, peaks)
        .modifier(RoadTripQuestionRefresh(store: store, isFrontmost: isFrontmost && scenePhase == .active))
        // Its end (`rt-end`, PR 4): a quiet trip ended and the numbers worked out, and the summary card shown once.
        .modifier(RoadTripSummaryPresenter(store: store, isFrontmost: isFrontmost && scenePhase == .active))
        .padding(.top, duo.isPhone ? 6 : 14)
        .padding(.horizontal, duo.foldX == nil ? 12 : DuoLayout.sideGap)
        // The open Duo keeps the plate, the walk bar and the notices left of the fold.
        .frame(maxWidth: duo.foldX.map { $0 - DuoLayout.foldMargin }, alignment: .leading)
    }

    /// The open Duo's six prints along the top, across both halves and off the fold (`duo-home`).
    @ViewBuilder
    private var duoWall: some View {
        if let foldX = duo.foldX, !isWalking {
            WorldPhotoPrints(store: store, arrangement: .wall(foldX: foldX, showsRight: !stampBannerShowing && airportHome.banner == nil),
                             onOpen: openPrint)
                .worldHomeGlide(.prints, in: homeGlideSpace)
                .worldPeaksKeepClear(.prints, peaks)
                .padding(.top, 14)
                .onAppear { store.makeRoomForDuoPrints() }
        }
    }

    /// Whether the session or shop button stands bottom left, where the closed Duo's map credit would be.
    private var hasCornerButton: Bool {
        store.meshNetworkManager.isInSession || WorldShopButton.openCount(store: store, at: Date()) != nil
    }

    /// Whether the open Duo's blue button stands bottom left, over a bar on the left (`duo-home-side`).
    private var controlsLead: Bool { duo.foldX != nil && barPlacement == .left }

    /// The blue button and its card bottom right, and the walk's note bottom centre, above the item bar.
    private var bottomControls: some View {
        ZStack(alignment: controlsLead ? .bottomLeading : .bottomTrailing) {
            Color.clear
            VStack(alignment: controlsLead ? .leading : .trailing, spacing: 14) {
                if cardContext != nil, let walkStart {
                    walkStartCard(walkStart)
                } else if let card = cardContext.map({ withWalks($0) }).flatMap(WorldQuickStart.card(for:)) {
                    quickStartCard(card)
                } else if showsRecenter {
                    // `ref-recenter`: right 18, its bottom 206 pt up (the blue button's top plus the 14-pt gap).
                    WorldRecenterButton(store: store) { refollow(announce: false) }
                        .padding(.trailing, 6)
                        .transition(.opacity)
                }
                HStack(alignment: .bottom, spacing: 10) {
                    // Round 7 (`ref-tag-home` d2): beside the blue button anywhere the person stays.
                    if cardContext == nil, !isRiding, let code = WorldAirportTag.code(store) {
                        WorldAirportTag(code: code)
                    } else if cardContext == nil, !isRiding, let spot = store.worldRememberSpot(near: store.worldLocation.latest) {
                        // Above the blue button's label, which slides out over it for 30 s (form answer 28).
                        WorldTagPlaceButton(onRemember: { placeSheet = .spot(spot) }, onNotHere: store.dismissWorldRememberSpot)
                            .zIndex(1)
                    }
                    // On a bike ride (`ref-ride-home`) quick starts pause until the person is on foot; in a car the
                    // button is back with the drive card (owner, 2026-11-30): a passenger isn't driving.
                    if !isCycling, let glyph = WorldQuickStart.glyph(for: buttonContext) {
                        let buttonCard = WorldQuickStart.card(for: buttonContext)
                        WorldQuickStartButton(glyph: glyph, spokenStatus: WorldQuickStartCopy.spokenStatus(buttonCard),
                                              tripLabel: trip.todayLabel,
                                              checkInLabel: buttonCard.flatMap(WorldQuickStartCopy.offerLabel), action: toggleCard)
                    }
                }
            }
            .worldPeaksKeepClear(.buttons, peaks)
            .padding(controlsLead ? .leading : .trailing, duo.cornerTrailing)
            .padding(.bottom, duo.cornerLift)
            if let loggedWalk {
                walkNote(loggedWalk)
            } else if store.worldLocation.rides.loggedRide == nil, cardContext == nil, !isRiding,
                      let question = store.worldLocation.cars.askable {
                // Is this Bluetooth device your car? (owner 2026-11-09): never while riding along, so never to someone moving.
                WorldCarQuestionNote(question: question, companion: WorldRecenterCopy.companionName(store)) { isCar in
                    store.worldLocation.cars.answer(isCar: isCar)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, WorldWalkToast.bottomLift)
                .frame(maxWidth: .infinity)
                .transition(.opacity)
            } else if store.worldLocation.rides.loggedRide == nil, cardContext == nil, !isRiding, let question = transitQuestion {
                // Was that a train? (owner's C1): in the car question's place, on its terms, never to someone moving.
                WorldTransitQuestionNote(question: question, onAnswer: answerTransitQuestion)
                    .padding(.horizontal, 16)
                    .padding(.bottom, WorldWalkToast.bottomLift)
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
            } else {
                // A bike ride that logged itself (`b1-home-bike`, round 7).
                WorldRideNote(store: store, isFrontmost: isFrontmost && scenePhase == .active)
            }
        }
        // One half of the open Duo, so nothing here lies on the fold.
        .padding(controlsLead ? .trailing : .leading, controlsLead ? duo.size.width - duo.leadingHalf.upperBound : (duo.foldX == nil ? 0 : duo.trailingHalf.lowerBound))
        .ignoresSafeArea(edges: duo.isPhone ? .bottom : [.bottom, .trailing])
        .animation(.easeOut(duration: 0.18), value: cardContext)
        .animation(.easeOut(duration: 0.18), value: walkStart)
        .onChange(of: cardContext == nil) { _, isClosed in if isClosed { walkStart = nil } }
        .animation(.easeOut(duration: 0.18), value: showsRecenter)
        // A walk that ended by itself, or one an earlier launch saved (owner 2026-11-30): its note, as for End.
        .onChange(of: store.worldWalkEndedBySelf?.id, initial: true) { takeWalkEndedBySelf() }
    }

    /// Whether Back to Sprout shows: the map placed on the person and not following them.
    private var showsRecenter: Bool { hasPlace && !camera.follows && store.worldLocation.latest != nil }

    /// Whether the person stands on high ground, for ``mapFarthest``.
    @State private var hill = WorldHillZoom()

    /// How far out the map may zoom: further while the person is inside an airport's grounds or on high ground
    /// (``WorldAirportZoom``).
    private var mapFarthest: Double {
        let flights = store.worldLocation.flights
        return WorldAirportZoom.farthest(currentAirport: flights.currentAirport, layoverAirport: flights.layoverAirport,
                                         onHighGround: hill.isHigh, fogFarthest: hill.fogFarthest,
                                         isFlying: flights.isFlying, isDecoy: store.duressSessionActive)
    }

    /// The blue button's distance off the physical bottom: above the item bar with the design's gap.
    /// The session button bottom left mirrors it.
    static let bottomLift = WorldItemBar.height + WorldItemBar.bottomGap + 22

    /// Where Apple's "Maps" credit sits: just above the item bar, as the approved Home draws it, below
    /// the blue button and the session button's bottom edge, so neither covers it (MapKit terms).
    static let creditInset = WorldItemBar.height + WorldItemBar.bottomGap + 2

    /// Where Fernlet's own credits sit (owner's option 4, 2026-11-19): in the strip under the item bar, bottom right,
    /// above the home indicator's line and below the bar.
    static let ownCreditInset: CGFloat = 12

    // MARK: State read from the store

    /// On or off, precise or approximate (a DEBUG screenshot can ask for approximate). Before the person
    /// answers (the intro still to come, or iOS's prompt up) it is the first day's map, not the off scene.
    private var presence: WorldMapPresence {
        let location = store.worldLocation
        let awaits = !WorldMapPreferences.locationIntroAnswered() || location.awaitsAnswer
        let real = WorldMapPresence.make(permission: location.permission, isPrecise: location.isPrecise, awaitsAnswer: awaits)
        guard real != .off, testScenes.contains("approx") else { return real }
        return .approximate
    }

    /// Whether Apple's tiles failed to load (no signal).
    private var isOffline: Bool { tiles.state == .failed || testScenes.contains("offline") }

    /// The map's notice now, if any.
    private var notice: WorldMapNoticeKind? {
        if testScenes.contains("loading") { return .loading }
        return WorldMapNoticeKind.make(presence: presence, tiles: isOffline ? .failed : tiles.state, loadingLong: loadingLong,
                                       liftedCells: store.worldFog.visibleCells.count,
                                       uncovers: WorldMapPreferences.uncoverAsYouGo(), isDecoy: store.duressSessionActive,
                                       isWalking: isWalking, isDriving: isDriving, isCycling: isCycling)
    }

    /// The map's own line for the companion, if it has one.
    private var mapLine: String? {
        var facts = WorldMapLine.Facts()
        facts.stampWaiting = store.sillyStats.stampLine(todayKey: store.todayKey, latestJournal: store.todayJournals.last?.date) != nil
        facts.friendName = nearbyFriends.first?.firstName
        facts.isUnwell = store.isSick(on: store.todayKey)
        facts.sky = sky
        facts.presence = presence
        facts.isOffline = isOffline
        let now = Date()
        facts.friendShops = WorldShopCopy.sproutLine(WorldFriendShops.open(store: store, at: now))
        // DEBUG `FERNLET_UI_TEST_CORNER` (`ex-nudge`, a day scene) holds the night line back; nil in release builds.
        facts.isNight = testCorner == nil && (phase(at: now) == .night || WorldMapCompanion.isPastBedtime(store: store, at: now))
        facts.homeGreeting = homeGreeting
        facts.discovery = store.duressSessionActive ? nil : discoveries.line?.text
        facts.cornerNudge = store.duressSessionActive ? nil : cornerLine
        facts.tapToConnect = store.duressSessionActive ? nil : tapCue.line.map { AddressedCopy.plain($0.text) }
        // While a bike ride's note shows: "Wheee! That was a ride." (`b1-home-bike`).
        return WorldRideCopy.bubbleLine(noteShowing: store.worldLocation.rides.loggedRide != nil) ?? WorldMapLine.line(facts)
    }

    /// What the ground draws: the lifted fog, the saved walk, run and ride lines (`b1-home-bike`), the walk's
    /// line while it records, and a bike ride's line so far in the walk line's green (``WorldRideLine``; DEBUG
    /// `cycling` stages one and `keptride` a kept one, their fog drawn clear).
    private var ground: WorldGround {
        let trace = isWalking ? store.worldWalk.points.map(\.point) : []
        let ride = WorldRideLine.drawn(isCycling: isCycling, readings: rideReadings, isDecoy: store.duressSessionActive)
        let staged = WorldRideTestScenes.clearing(along: ride + (WorldRideTestScenes.keepsRide ? savedLines.flatMap { $0 } : []))
        let demo = WorldRoadTestScenes.isOn(decoy: store.duressSessionActive)
        let wornScene = wornTestScene ?? trailScene
        // A worn path replaces the saved trail where they overlap (owner's call 3); the walk's guide line and a ride
        // in progress stay whole. Zoomed out the trodden tier isn't drawn, so the trail isn't cut there either.
        let zoomedOut = geometry.viewport.map { WorldExploreSelection.isZoomedOut($0) } ?? false
        let kept = worn.drawing.trails(for: savedLines, stamp: savedLinesStamp, zoomedOut: zoomedOut)
        return WorldGround(lifted: store.worldFog.visibleCells,
                           uncovered: uncovered.union(staged).union(demo ? WorldRoadTestScenes.cells : []).union(wornScene?.cleared ?? []),
                           veils: airportVeils.veils(for: store), driven: store.worldFog.drivenCells,
                           trails: kept + (isWalking && guideLine.count >= 2 ? [guideLine] : []) + (ride.isEmpty ? [] : [ride])
                               + (demo ? [WorldRoadTestScenes.walk] : []),
                           traces: trace.count >= 2 ? [trace] : [], roads: roads.drawing, roadsOverFog: roadsOverFog,
                           worn: wornScene?.drawing ?? worn.drawing, hops: subwayHops.map { [$0.from, $0.to] })
    }

    /// What the crossed roads are worked out from: the lifted cells' count, whether a decoy shows, the atlas, and the
    /// downloaded regions.
    private var roadsSource: [Int] {
        [store.worldFog.visibleCells.count, store.worldFog.isDecoy ? 1 : 0, store.duressSessionActive ? 1 : 0,
         store.worldFog.atlas.isOpeningAtlas ? 1 : 0, store.worldFog.atlas.mapRegionsChange]
    }

    /// Whether the crossed roads draw over the fog: Home zoomed in on a found city (the city view, `ex-city-view`).
    private var roadsOverFog: Bool {
        guard roads.drawing.roadCount > 0, let viewport = geometry.viewport, !WorldExploreSelection.isZoomedOut(viewport),
              let atlas = store.worldFog.atlas.openedAtlas else { return false }
        return roads.cityMemo.foundCity(at: viewport.center, atlas: atlas, book: WorldExploreState.book(store)) != nil
    }

    /// Reads Home's saved lines again (DEBUG `keptride` stands the finished ride's kept line in), and the worn ways
    /// with them: a walk or ride just saved may wear a path.
    private func readSavedLines() {
        let here = store.worldLocation.latest?.point ?? WorldPlacesTestScenes.laurelhurst
        let lines = WorldRideTestScenes.keptRideLines(around: here) ?? store.worldHomeSavedLines()
        if lines != savedLines {
            savedLines = lines
            savedLinesStamp &+= 1
        }
        updateWorn()
    }

    /// Works the worn paths and frequent roads out again (off the main actor; "Show worn paths" is read here, so the
    /// switch takes effect when Home comes back to the front).
    private func updateWorn() {
        var request = store.wornWaysRequest(trails: savedLines, trailStamp: savedLinesStamp)
        request.hiking = hiking.trails
        request.hiking.land = store.worldFog.atlas.mapLand
        worn.update(request, store: store)
        let here = UITestSupport.homeMapPlace ?? store.worldLocation.latest?.point ?? WorldPlacesTestScenes.laurelhurst
        trailScene = WorldTrailTestScenes.scene(request.hiking, around: here, today: request.today, decoy: store.duressSessionActive)
        updateSubwayHops()
    }

    /// The topographic cells Home's view touches; none with ``WorldTrailsFeature`` off, when nothing is read.
    private var trailCells: Set<WorldTrailNet.Cell> {
        guard WorldTrailsFeature.isOn, let viewport = geometry.viewport else { return [] }
        return WorldTrailsModel.cells(in: viewport)
    }

    /// What the hiking trails are read for: the view's cells, a decoy's start or end, and the downloads, since a
    /// square may have come with them.
    private var trailsSource: [Int] {
        [trailCells.hashValue, store.duressSessionActive ? 1 : 0, store.worldFog.atlas.mapRegionsChange, isFrontmost ? 1 : 0]
    }

    /// Reads the kept subway hops again (owner 2026-11-21): none in a decoy, nor while "Show worn paths" is off.
    private func updateSubwayHops() {
        subwayHops = WorldMapPreferences.showWornPaths() ? store.worldFog.subwayHops() : []
    }

    /// DEBUG `worn`: a footpath and a road at each level round the person, display only; nil in release builds.
    private var wornTestScene: (drawing: WornWaysDrawing, cleared: Set<HexCell>)? {
        guard WornWaysTestScenes.isOn(decoy: store.duressSessionActive) else { return nil }
        let here = store.worldLocation.latest?.point ?? WorldPlacesTestScenes.laurelhurst
        return WornWaysTestScenes.scene(around: here, today: WornDay.number(for: Date()))
    }

    /// The bike ride's readings so far (``WorldRideKeeper/ridePoints``; DEBUG `cycling` stages a short ride).
    private var rideReadings: [RoutePoint] {
        let here = store.worldLocation.latest?.point ?? WorldPlacesTestScenes.laurelhurst
        return WorldRideTestScenes.stagedRide(endingAt: here) ?? store.worldLocation.rides.ridePoints
    }

    /// Whether a walk is recording.
    private var isWalking: Bool { store.worldLocation.isWalking }

    /// Whether the person is driving (round 7's car detection; DEBUG `car` stages it): riding along.
    private var isDriving: Bool { store.worldLocation.rides.isDriving || WorldRideTestScenes.drives }

    /// Whether the person is on a bike ride (the ride engine's; DEBUG `cycling` stages it): riding along on
    /// the bike (`ref-ride-home`).
    private var isCycling: Bool { store.worldLocation.rides.isCycling || WorldRideTestScenes.cycles }

    /// What the companion rides along in, if anything.
    private var rideVehicle: WorldRideVehicle? { WorldRideVehicle.current(isDriving: isDriving, isCycling: isCycling) }

    /// Whether the person is riding along, in the car or on the bike: the same things wait either way.
    private var isRiding: Bool { rideVehicle != nil }

    /// Whether the root's banners wait: the disposable camera or the map intro is up, or the person is
    /// riding along.
    private var holdsRootBanners: Bool { cameraMode != nil || isLocationIntroUp || isRiding }

    /// Whether the companion's bubble stays down: under the open quick-start card, while riding along (as
    /// `b1-home-car` and `ref-ride-home` draw it), and at accessibility sizes while a notice, the walk bar or
    /// a stamp's banner fills the top, so the large bubble never runs into them. Under the household table's
    /// card too, which reaches down to where the bubble stands.
    private var isBubbleQuiet: Bool {
        cardContext != nil || isRiding || store.household.table.showsAsk
            || (dynamicTypeSize.isAccessibilitySize && (notice != nil || isWalking || stampBannerShowing))
    }

    /// The walk's length so far, in metres.
    private var walkMetres: Double { WorldRouteCodec.length(of: store.worldWalk.points) }

    /// Whether the prints show: not at accessibility sizes (as Home's photo wall), not while walking (the
    /// walk bar takes their place), not under a stamp's banner.
    private var showsPrints: Bool {
        !dynamicTypeSize.isAccessibilitySize && !isWalking && !stampBannerShowing && airportHome.banner == nil
    }

    /// The markers on the map (a DEBUG screenshot can pin the first saved space near the companion).
    private var shownMarkers: [WorldMapMarker] {
        guard testScenes.contains("pin"), !store.duressSessionActive, let fix = store.worldLocation.latest,
              let space = store.settings.workoutLocations.first else { return markers }
        return markers + [WorldMapMarker(id: space.id, kind: .space, name: space.displayedName,
                                         point: fix.point.offset(east: -90, north: -170))]
    }

    /// The solo photos' places on the map (a DEBUG screenshot, `photo`, stands three photos in beside the
    /// companion, display only, where a photo taken here would keep its place).
    private var shownPhotoPlaces: [WorldPhotoPlace] {
        guard testScenes.contains("photo"), testPhotoKept, !store.duressSessionActive,
              let fix = store.worldLocation.latest else { return photoPlaces }
        return photoPlaces + [WorldPhotoPlace(id: UUID(uuidString: "5C000000-0000-0000-0000-000000000001") ?? UUID(),
                                              point: fix.point.offset(east: 110, north: 140), photoIDs: [UUID(), UUID(), UUID()])]
    }

    /// Friends nearby (a DEBUG screenshot can stand one in).
    private var nearbyFriends: [WorldNearbyFriend] {
        guard testScenes.contains("friend") else { return store.worldNearbyFriends }
        return [WorldNearbyFriend(id: "fixture", firstName: "Sam")]
    }

    /// The time of day (fixed for DEBUG screenshots by `FERNLET_UI_TEST_WORLD_MAP_PHASE`).
    private func phase(at date: Date) -> CompanionDayPhase {
        UITestSupport.worldMapHarnessPhase ?? CompanionDayPhase.current(date: date)
    }

    /// The DEBUG screenshot scenes (empty in release builds).
    private var testScenes: Set<String> { UITestSupport.worldHomeScenes }

    // MARK: The blue button

    /// What the button sees: cheap, for its icon (the space from the markers already read).
    private var buttonContext: WorldQuickStartContext {
        withWalks(staged(store.worldQuickStartContext(spaceID: hereSpaceID, arrivalSpaceID: arrivalSpaceID, includingPlans: false)))
    }

    /// Adds what the map holds to the store's reading (the saved walk starting here) and, for DEBUG
    /// screenshots only, `solo` (the camera of your own), `friend` (Sam nearby, as the map stands him in)
    /// or `session` (a session with Sam and Rae), display only; the scene list is empty in release builds.
    private func staged(_ context: WorldQuickStartContext) -> WorldQuickStartContext {
        var context = context
        context.savedLine = savedLineHere?.summary
        context.eatingPlace = store.worldEatingOut(near: store.worldLocation.latest)
        if testScenes.contains("restaurant"), !context.isDecoy { context.eatingPlace = WorldPlacesTestScenes.restaurant }
        if testScenes.contains("solo") { context.soloCameraAvailable = true }
        if testScenes.contains("run") { context.savedLine = WorldQuickStartContext.SavedLine(metres: 3_200, walks: 8, kind: .run) }
        context.loopMetres = context.base == nil ? nil : loopLine?.metres
        if testScenes.contains("loop"), context.base != nil { context.loopMetres = 2_100 }
        if testScenes.contains("friend"), context.canMeetFriends { context.nearbyFriends = nearbyFriends.map(\.firstName) }
        if WorldRideTestScenes.drives, context.activity == .none { context.activity = .driving }
        if testScenes.contains("session"), !context.isDecoy {
            context.session = WorldQuickStartContext.Session(names: ["Sam", "Rae"], shotsLeft: 3)
        }
        return context
    }

    /// The saved walk read when the map came to the front, while the person still stands at its start.
    private var savedLineHere: WorldSavedLine? {
        guard let savedLine, let start = savedLine.points.first, let fix = store.worldLocation.latest, fix.isPrecise,
              start.distance(to: fix.point) <= SpacePinStore.matchRadius else { return nil }
        return savedLine
    }

    /// The pinned space the person stands at, if any (a DEBUG screenshot stands the first space in).
    private var hereSpaceID: UUID? {
        if testScenes.contains("space"), !store.duressSessionActive { return store.settings.workoutLocations.first?.id }
        return WorldMapMarker.space(near: store.worldLocation.latest, in: markers)
    }

    /// The space standing at the gym the person arrived at, if any (the #276 link; owner 2026-12-02).
    private var arrivalSpaceID: UUID? {
        WorldMapMarker.space(atArrival: store.worldArrivalOffer, in: markers)
    }

    /// The button: opens the card for where the person stands, or closes it. Opening is felt, and with
    /// Game sounds on heard (game feel item 10); closing adds nothing.
    private func toggleCard() {
        guard cardContext == nil else {
            closeCard()
            return
        }
        FernletFeedback.system.play(.quickStart)
        openCard(spaceID: hereSpaceID)
    }

    /// Opens the card for `spaceID` (where the person stands, or a tapped marker's space), or for the
    /// place to eat `eatingID` whose icon was tapped.
    private func openCard(spaceID: UUID?, eatingID: UUID? = nil) {
        // Each opening starts with nobody ticked to come along (household step 4b), and no walk that went (step 4c).
        walkPets = []
        walkGone = nil
        readSavedLine()
        loopLine = isWalking ? nil : store.worldLoopFromDoor()
        var context = staged(store.worldQuickStartContext(spaceID: spaceID, arrivalSpaceID: arrivalSpaceID, includingPlans: true))
        if let eatingID { context.eatingPlace = store.worldEatingOut(id: eatingID) }
        cardContext = context
    }

    /// A kept place's icon (`ref-places-map`): the photos taken there when it holds any, else its card.
    private func open(_ marker: WorldMapMarker) {
        if let photos = marker.photos {
            photoMarker = marker
            openPhotoPlace = photos
            return
        }
        switch marker.kind {
        case .space: openCard(spaceID: marker.id)
        case .eatingPlace: openCard(spaceID: nil, eatingID: marker.id)
        case .keptGym: openCard(spaceID: nil)
        }
        // C1: the card ends with "Customize this place" for the building tapped.
        cardContext?.customizes = WorldQuickStartContext.Customizes(markerID: marker.id, name: store.worldShownName(of: marker),
                                                                    isEatingPlace: marker.kind.isEatingPlace)
    }

    /// A tap on a home that opens the household's house (step 4a): the house itself (owner, 2026-12-17), or with two homes and none
    /// picked yet the question first.
    private func tappedHouse(_ home: UUID) {
        switch store.householdHouseHome {
        case .home(let id) where id == home: openHouse()
        case .asks(let homes) where homes.contains(home): houseAsks = true
        default: return
        }
    }

    /// The household's house. Nothing where there is no house here.
    private func openHouse() {
        guard store.household.house != nil, !store.duressSessionActive else { return }
        closeCard()
        onSheet(.householdHouse)
    }

    /// Reads the saved walk that starts where the person stands now (a precise reading only; none while
    /// a walk records).
    private func readSavedLine() {
        guard let fix = store.worldLocation.latest, fix.isPrecise, !isWalking else { return }
        savedLine = store.worldSavedLine(startingNear: fix.point)
    }

    private func closeCard() {
        cardContext = nil
    }

    /// The household whose home gym the plan this card starts is for (step 3d), so that the card can ask what today's plan should do
    /// about something that is gone; nil for every other card.
    private func plansHousehold(on card: WorldQuickStartCard) -> HouseholdState? {
        guard store.household.gym.question != nil, let space = cardContext?.actingSpace?.id ?? cardContext?.homeSpace?.id,
              store.household.gym.isHouseholds(space),
              card.options.contains(where: { if case .todaysPlan = $0 { true } else { false } }) else { return nil }
        return store.household
    }

    /// Does what a choice says, then closes the card.
    private func choose(_ option: WorldQuickStartOption) {
        let spaceID = cardContext?.actingSpace?.id ?? cardContext?.homeSpace?.id
        let placeName = cardContext?.actingSpace?.name ?? cardContext?.homeSpace?.name
        let eatingID = cardContext?.eatingPlace?.id
        let customizeID = cardContext?.customizes?.markerID
        if let start = WorldWalkStart(option) { return chooseWalk(start) }
        closeCard()
        switch option {
        case .customizePlace: customizing = markers.first { $0.id == customizeID }
        case .logUsual:
            // The usual, logged again in one tap; it reaches the toast like any meal log.
            guard let eatingID, let usual = store.worldUsualMeal(at: eatingID) else { return }
            onMealsLogged([store.copyMeal(usual, mealType: store.worldUsualMealType(for: usual))])
        case .findMenu:
            menuSearch = eatingID.flatMap(store.worldMenuSearchSeed(at:)).map { WorldMenuSearch(seed: $0) }
        case .todaysPlan:
            if let spaceID { guidedSession = store.startTodaysPlan(at: spaceID) }
        case .suggestWorkout:
            if let spaceID { store.prepareSuggestion(at: spaceID) }
            onSheet(.workoutSuggestion)
        case .gentleStretch:
            guidedSession = store.todaysGentleStretch(committing: true)
        case .walkTogether, .walkSavedLine, .runSavedLine, .loopFromDoor: break // ``chooseWalk(_:)``, above.
        case .sessionCamera: cameraMode = .session
        case .joinWalk, .walkWith, .openWalk, .letPeopleJoin: chooseWalkTogether(option)
        case .soloCamera:
            cameraMode = .solo(placeName: placeName)
        case .backToWorkout:
            guidedSession = store.guidedSessionForResume()
        case .takeATrip:
            trip.openTicket(store)
        case .endTrip:
            trip.end(store)
        case .startSession, .friendsNearby:
            onFriends(.nearby)
        case .startActivity:
            onFriends(.activities)
        case .cookSomething:
            onSheet(.recipeBook)
        case .roomWorkout:
            store.prepareRoomWorkout()
            onSheet(.workoutSuggestion)
        case .checkIn:
            // The check-in sheet, its name filled in from Apple Maps for the person to keep or change (owner's pick
            // HOTEL-name, 2026-12-01); the stay starts on "Check in here" and the map greets the person once it sees
            // them there (`ref-hotel`).
            placeSheet = store.worldHotelOffer.map(WorldPlaceSheetMode.checkIn)
        case .arrival(let choice):
            chooseOnArrival(choice)
        case .endRide: store.worldLocation.endDriveByHand()
        case .rideKind: openRideKinds()
        case .rideIs(let label, let chosen):
            store.labelWorldRide(chosen ? nil : label)
        }
    }

    /// One row opening the three (owner's pick, 2026-11-30): the card again, with Train, Bus and Boat.
    private func openRideKinds() {
        var context = staged(store.worldQuickStartContext(spaceID: nil, includingPlans: false))
        context.picksRideKind = true
        cardContext = context
    }

    /// A choice at a restaurant or gym the person arrived at (owner's picks N2-A and N3-A, 2026-11-27). The offer
    /// goes once a meal is logged or a workout started from it (``FernletStore/worldArrivalOffer``).
    private func chooseOnArrival(_ choice: WorldArrivalChoice) {
        switch choice {
        case .logMeal:
            menuSearch = WorldMenuSearch(seed: store.worldArrivalMealSeed(), countsAt: store.worldArrivalMealPlace())
        case .findMenu:
            let place = store.worldArrivalMealPlace()
            menuSearch = store.worldArrivalMenuSeed().map { WorldMenuSearch(seed: $0, countsAt: place) }
        case .startPlan:
            guidedSession = store.startTodaysPlanAtArrival()
        case .logWorkout:
            onSheet(.workout)
        case .suggestWorkout:
            onSheet(.workoutSuggestion)
        }
    }

    // MARK: Walking together

    /// A walk or run was chosen: its questions first where there is something to ask (pets to tick, somebody who could join), else it
    /// starts straight away (owner, 2026-12-17).
    private func chooseWalk(_ start: WorldWalkStart) {
        if store.householdWalksMayRun { store.publishHouseholdWalks() }
        guard walkPetsPick != nil || walkLetJoin != nil else { return begin(start) }
        walkStart = start
    }

    /// Starts the walk `start`: Walk or run together (`ref-run-first`), where the pace decides which it is logged as, around the block
    /// again with the loop drawn to follow, or a saved walk or run again along its line.
    private func begin(_ start: WorldWalkStart) {
        switch start.option {
        case .walkSavedLine, .runSavedLine: guideLine = savedLineHere?.points ?? []
        case .loopFromDoor: guideLine = loopLine?.points ?? []
        default: break
        }
        startWalk(kind: start.kind, decidesByPace: start.decidesByPace)
        closeCard()
    }

    /// The question's card, in the blue button card's place.
    private func walkStartCard(_ start: WorldWalkStart) -> some View {
        WorldWalkStartCard(start: start, comingAlong: walkPetsPick, letJoin: walkLetJoin,
                           onLetJoin: { store.setHouseholdWalksLetJoin($0) }, onStart: { begin(start) }, onClose: { closeCard() })
            .transition(.opacity)
    }

    /// The switch "Let people join" as a walk starts; nil where nobody could join, and in a decoy.
    private var walkLetJoin: HouseholdWalksSwitch? {
        store.duressSessionActive ? nil : store.household.walks.letJoin
    }

    /// "Coming along?" as a walk starts, where there are pets (household step 4b).
    private var walkPetsPick: WorldWalkPetsPick? {
        let pets = store.householdWalkPets
        return pets.isEmpty ? nil : WorldWalkPetsPick(pets: pets, ticked: $walkPets)
    }

    /// Starts Walk or run together (or a saved walk or run again): the recorder, and location for it.
    private func startWalk(kind: WorldWalkRecorder.Kind = .walk, decidesByPace: Bool = false, walkedWith: [String] = []) {
        loggedWalk = nil
        let cameAlong = store.householdWalkNames(ticked: walkPets)
        walkPets = []
        store.startWorldWalk(kind: kind, decidesByPace: decidesByPace, cameAlong: cameAlong, walkedWith: walkedWith)
        follow(store.worldLocation.latest)
    }

    /// End: logs the walk (in a decoy, keeps nothing) and shows its note.
    private func endWalk() {
        guard let walk = store.endWorldWalk() else { return }
        FernletFeedback.system.play(.done)
        loggedWalk = walk
        guideLine = []
        // Ending the walk stops its updates; the map is still in front, so it follows again.
        updateLocation()
        FernletAnnouncer.system.announce(.success, resolved: WorldWalkCopy.logged(walk))
    }

    /// A walk the store logged without End (it ended by itself, or an earlier launch saved it): its note, as End's.
    private func takeWalkEndedBySelf() {
        guard let walk = store.worldWalkEndedBySelf else { return }
        store.worldWalkEndedBySelf = nil
        loggedWalk = walk
        guideLine = []
        // The walk's updates stopped; the map follows again while it is in front.
        updateLocation()
        FernletAnnouncer.system.announce(.status, resolved: WorldWalkCopy.logged(walk))
    }

    /// The note's Undo: the walk and its line go, and no walk line goes up for it.
    private func undo(_ walk: WorldLoggedWalk) {
        walkHold?.undo()
        loggedWalk = nil
        guard store.undoWorldWalk(walk) else { return }
        FernletAnnouncer.system.announce(.status, resolved: AddressedCopy.plain(walk.kind == .run ? WorldWalkCopy.undoneRun : WorldWalkCopy.undone))
    }

    /// Holds the walk's note for its window (four seconds, or the assistive one), the window starting again with each tick of
    /// "Did someone come along?", then lets it go. However the hold ends (its window, a new walk, the map leaving) but Undo, the
    /// pets that came along had a walk today (household step 4b); the store writes nothing for a walk that is gone.
    private func holdToast(_ walk: WorldLoggedWalk) async {
        let window = FernletDismissalWindow.system.window(standard: .seconds(4), assistive: FernletDismissalWindow.assistiveActionWindow)
        walkHold = WorldWalkNoteHold(walkID: walk.id, since: .now)
        // R2: one more wait per tick, at most WorldWalkNoteHold.maxWaits.
        for _ in 0 ..< WorldWalkNoteHold.maxWaits {
            let left = walkHold?.left(of: window, for: walk.id, now: .now) ?? .zero
            guard left > .zero else { break }
            do {
                try await Task.sleep(for: left)
            } catch {
                break
            }
        }
        if loggedWalk?.id == walk.id { loggedWalk = nil }
        guard walkHold?.writesLine(for: walk.id) ?? true else { return }
        store.householdWalkNoteEnded(walk)
    }

    /// The blue button's card.
    private func quickStartCard(_ card: WorldQuickStartCard) -> some View {
        WorldQuickStartCardView(card: card, onChoose: { chooseOnCard($0) }, onClose: { closeCard() }, household: plansHousehold(on: card))
            .transition(.opacity)
    }

    /// The walk's note, with "Did someone come along?" over it: a tick writes the names at once and holds the note again
    /// (household step 4b).
    private func walkNote(_ walk: WorldLoggedWalk) -> some View {
        WorldWalkToast(walk: walk) { undo(walk) }
            .walkPetsAsk(askedPets(for: walk)) { ticked in
                store.setCameAlong(workoutID: walk.id, dayKey: walk.dayKey, names: store.householdWalkNames(ticked: ticked))
                walkHold?.ticked(at: .now)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, WorldWalkToast.bottomLift)
            .frame(maxWidth: .infinity)
            .transition(.opacity)
            .task(id: walk.id) { await holdToast(walk) }
    }

    /// The card's choice: walks together's own (household step 4c) leave the card up until they are done; the rest are ``choose(_:)``.
    private func chooseOnCard(_ option: WorldQuickStartOption) {
        guard option.walker != nil || option == .openWalk || WorldWalkTogether.isSwitch(option) else { return choose(option) }
        chooseWalkTogether(option)
    }

    /// "Friends nearby" on a walk opens it to people close by (owner, 2026-12-17), then Friends nearby where there is no hangout yet
    /// to find them in; in one the card stays up, "Let people join" now on it. That switch, turned off, lets nobody else join. "Join
    /// Mike's walk" and "Walk with Mike" join.
    private func chooseWalkTogether(_ option: WorldQuickStartOption) {
        if option == .openWalk {
            store.openHouseholdWalk()
            guard !store.householdWalksHangoutIsGoing, store.worldCanMeetFriends else { return }
            closeCard()
            onFriends(.nearby)
        }
        if WorldWalkTogether.isSwitch(option) { store.stopLettingPeopleJoinWalk() }
        guard let walker = option.walker else { return }
        Task { await join(walker) }
    }

    /// Joins `walker`'s walk: not walking, one's own walk starts "With Mike"; walking, Mike is added to it. A walk that is no longer
    /// close by says so on the card (k3).
    private func join(_ walker: WorldWalkOfferRow) async {
        let wasWalking = isWalking
        guard let name = await store.joinHouseholdWalk(walker.id) else {
            walkGone = walker.name
            return
        }
        closeCard()
        if !wasWalking { startWalk(decidesByPace: true, walkedWith: [name]) }
    }

    /// The card's context with walks together as it stands now (household step 4c); none in a decoy.
    private func withWalks(_ context: WorldQuickStartContext) -> WorldQuickStartContext {
        guard !context.isDecoy, store.householdWalksMayRun else { return context }
        var context = context
        context.walks = WorldWalksTogether(store.household.walks, gone: walkGone)
        return context
    }

    /// The pets to ask "Did someone come along?" about on the walk's note: none when somebody was ticked at the start, or there
    /// are none (household step 4b).
    private func askedPets(for walk: WorldLoggedWalk) -> [HouseholdPetChipEntry] {
        guard walk.isKept, walk.cameAlong.isEmpty else { return [] }
        return store.householdWalkPets
    }
}

extension WorldMapHome {
    // MARK: Location, weather and loading

    /// Where the companion stands: on its glide between readings (where the following camera looks, so it
    /// keeps its spot on screen as the map slides under it), or the middle of the map without a reading.
    private func companionPoint(viewport: MapViewport, size: CGSize) -> CGPoint {
        guard hasPlace, let fix = store.worldLocation.latest else {
            return CGPoint(x: size.width / 2, y: size.height * 0.6)
        }
        return viewport.screenPoint(for: glide.shown ?? fix.point, in: size)
    }

    /// Location while Fernlet is open (W-09 (i), owner 2026-10-26): it starts once the launch screen lifts
    /// with the app active, keeps running under any panel or sheet and while the app is only inactive, and
    /// stops when the app goes to the background (a walk or background mapping keeps its own updates). Reads
    /// the space markers each time the map comes to the front; the lifted cells are saved whenever the map is
    /// covered.
    private func updateLocation() {
        stopHopsOffFront()
        let location = store.worldLocation
        location.setMapOnScreen(isMapFrontPage)
        if !isFrontmost || scenePhase != .active {
            store.worldFog.flush()
            // An open card goes when the map is covered or Fernlet goes to the background (owner 2026-11-30): what it
            // offered (Check in, Find the menu, the camera) may no longer hold when the person comes back.
            if !isFrontmost || scenePhase == .background { cardContext = nil }
            homeGreeting = nil
            cornerLine = nil
        }
        guard isLaunched, scenePhase != .background else {
            location.stopForeground()
            return
        }
        guard scenePhase == .active else { return }
        store.worldFog.load()
        if isFrontmost {
            readPlaces()
            readSavedLine()
            readSavedLines()
            readCorner()
        }
        location.startForeground()
        follow(location.latest)
    }

    /// The map came to the front (a panel or sheet closed: following again, `ref-recenter-auto`) or went
    /// behind one.
    private func frontmostChanged(_ front: Bool) {
        // A city the world view just sent the map to stays (its panel closing with the passport, round 7).
        if front, cityVisit == nil { refollow(announce: true) }
        // An Offline from before the map was covered may be stale: the map's next full draw ends it.
        if front { tiles.returnedToFront() }
        updateLocation()
    }

    /// Fernlet came to the front, or left it: an Offline from before may be stale (as above), and location follows.
    private func scenePhaseChanged() {
        if scenePhase == .active { tiles.returnedToFront() }
        updateLocation()
    }

    /// A new reading: off following, Sprout walking off the visible map brings following back
    /// (`ref-recenter-auto`); otherwise the camera follows as before.
    private func moved(from old: WorldFix?, to fix: WorldFix?) {
        if !camera.follows, isFrontmost, let old, let fix, geometry.shows(old.point), !geometry.shows(fix.point) {
            refollow(announce: true)
            return
        }
        follow(fix)
        mentionCorner()
    }

    /// Following again: Back to Sprout's tap, or by itself (`ref-recenter-auto`: ten seconds without a
    /// touch, Sprout off the visible map, a panel closing), the map gliding back (Reduce Motion: jumping,
    /// the base map's rule). By itself, VoiceOver hears "Following Sprout again" once, politely.
    private func refollow(announce: Bool) {
        guard !camera.follows, hasPlace, UITestSupport.homeMapPlace == nil else { return }
        cityVisit = nil
        camera.follows = true
        follow(store.worldLocation.latest)
        guard announce, isFrontmost else { return }
        FernletAnnouncer.system.announce(.status, resolved: WorldRecenterCopy.followingAgain(name: WorldRecenterCopy.companionName(store)))
    }

    /// Ten seconds after the person last moved the map (each move changes the camera and restarts this),
    /// following comes back while the map is in front.
    private func refollowWhenIdle() async {
        // A world-view city visit waits for the person: it holds until they move the map or go Back to Sprout.
        guard !camera.follows, hasPlace, !WorldHomePassportHook.isStillVisiting(cityVisit, camera: camera) else { return }
        do {
            try await Task.sleep(for: Self.idleRefollow)
        } catch {
            return
        }
        guard isFrontmost else { return }
        refollow(announce: true)
    }

    /// How long the map rests untouched, off following, before it follows again (`ref-recenter-auto`).
    static let idleRefollow = Duration.seconds(10)

    /// Reads the kept places as the map comes to the front (round 6): the meals just logged at a place to
    /// eat, the homes and hotel, every kept place's icon with its photos and the photos elsewhere, the
    /// circles drawn clear round them, and Sprout's greeting when one waits.
    private func readPlaces() {
        let latest = store.worldLocation.latest
        store.noteWorldMealsEatenOut()
        store.reloadWorldHomes()
        let placed = store.worldPlaceMarkers(near: latest)
        markers = placed.markers
        photoPlaces = placed.loosePhotos
        uncovered = store.worldUncoveredCells(markers: placed.markers)
        if let greeting = store.takeWorldHomeGreeting() { homeGreeting = greeting }
        // DEBUG `customize` / `customizeGym`: the Customize sheet open on the first place to eat or remembered gym.
        if customizing == nil, let kind = testScenes.contains("customizeGym") ? "gym" : testScenes.contains("customize") ? "eat" : nil {
            customizing = placed.markers.first { kind == "gym" ? $0.kind == .keptGym : $0.kind.isEatingPlace }
        }
        Task { await store.worldPlaces.resolveEatingNames() }
        readTripPhotos()
    }

    /// The road trip prints (`rt-map`): the trip on now's photos still without a place looked for on its line once
    /// more, then every shown trip photo with a place, grouped within 40 m. None in a decoy.
    private func readTripPhotos() {
        store.resolveActiveRoadTripPhotoPlaces()
        tripPhotoPlaces = store.roadTripPhotoMarkers(near: store.worldLocation.latest)
    }

    /// Moves Sprout and, while it follows the person, the camera to a new reading: a glide on the map in front
    /// (``WorldFollowGlide``), followed by the camera or not, and a jump for the first reading, behind a panel and
    /// with Reduce Motion. With approximate location the camera stands back to show the area, never a street.
    private func follow(_ fix: WorldFix?) {
        if homeGreeting == nil, isFrontmost, let greeting = store.takeWorldHomeGreeting() { homeGreeting = greeting }
        guard let fix else { return }
        let glides = WorldFollowGlide.glides(hasPlace: hasPlace, isMapFront: isMapFrontPage, reduceMotion: reduceMotion)
        glide.track(fix, smooth: glides)
        hopper.track(fix, onFoot: WorldFootHopper.isOnFoot(glides: glides, riding: isRiding, fix: fix),
                     readsMotion: store.worldRidesReadMotion())
        guard camera.follows else { return }
        let distance = presence == .approximate ? max(camera.distance, Self.areaDistance) : camera.distance
        if !hasPlace || distance != camera.distance {
            if !hasPlace { readSavedLine() }
            hasPlace = true
            camera = WorldCamera(center: Self.lookAt(fix.point, distance: distance), distance: distance,
                                 revision: camera.revision &+ 1)
            return
        }
        camera.move(to: Self.lookAt(fix.point, distance: camera.distance))
    }

    /// Lets the step counter go once Sprout can't hop on the map in front (covered, the app inactive or away).
    private func stopHopsOffFront() {
        if !isMapFrontPage || scenePhase != .active { hopper.stop() }
    }

    /// Where the camera looks so the person stands a little below the middle, as the approved Home
    /// stands the companion (about 58% of the way down), leaving room above for the plates and notices.
    static func lookAt(_ point: GeoPoint, distance: Double) -> GeoPoint {
        point.offset(east: 0, north: distance * PlainBaseMap.heightPerDistance * companionDrop)
    }

    /// How far south of the camera's centre the person stands, in ``PlainBaseMap/heightPerDistance`` units
    /// (W-12, retuned 2026-10-26). Apple's camera centre is the middle of the area above the credit's
    /// 112-pt inset, about 44% of the way down an iPhone 17's map; this carries the person from there to
    /// about 58% (`WorldDiscoveryTests` pins it on a real `MKMapView`). Before W-12 the layers were drawn
    /// stretched from the inset area, and 0.08 looked right only there.
    static let companionDrop = 0.147

    /// How far back the camera stands with approximate location: the area, not the street.
    static let areaDistance = 5_000.0

    /// Reads the weather for rain and snow while weather prompts are on, as Home's ambience does.
    private func refreshWeather() async {
        if testScenes.contains("rain") { sky = .rain; return }
        if testScenes.contains("snow") { sky = .snow; return }
        guard isFrontmost, store.settings.weatherPromptsEnabled else { return }
        sky = await WeatherKitService.shared.currentAmbient()?.sky
    }

    /// Shows the loading plate once tiles have been loading for a moment.
    private func watchLoading() async {
        loadingLong = false
        guard tiles.state == .loading else { return }
        do {
            try await Task.sleep(for: WorldMapNoticeKind.loadingDelay)
        } catch {
            return
        }
        loadingLong = tiles.state == .loading
    }

    /// Announces a notice when it appears (the loading plate only once it has lasted two seconds).
    private func announce(_ kind: WorldMapNoticeKind?) {
        guard let kind, isFrontmost else { return }
        guard kind == .loading else {
            FernletAnnouncer.system.announce(.status, resolved: WorldMapNotice.announcement(kind))
            return
        }
        Task {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            guard notice == .loading else { return }
            FernletAnnouncer.system.announce(.status, resolved: WorldMapNotice.announcement(kind))
        }
    }

    /// Whether the one-time companion hint should show (`ref-hint`): after the location question, never
    /// under the intro, iOS's prompt or a stamp banner, never in a decoy. Under a test harness only when a
    /// screenshot asks for it (`FERNLET_UI_TEST_WORLD_HOME=hint`).
    private var isHintDue: Bool {
        let asked = testScenes.contains("hint")
        guard !UITestSupport.isTestHarnessActive || asked else { return false }
        return WorldCompanionHint.isDue(alreadyShown: WorldMapPreferences.companionHintShown(),
                                        introAnswered: WorldMapPreferences.locationIntroAnswered() || asked,
                                        permission: store.worldLocation.permission, isAsking: store.worldLocation.awaitsAnswer,
                                        stampBannerShowing: stampBannerShowing || isRiding,
                                        isFrontmost: isFrontmost && scenePhase == .active && !isLocationIntroUp,
                                        isDecoy: store.duressSessionActive)
    }

    /// Whether the companion is live: the map in front and Sprout's passport not open over it.
    private var isCompanionActive: Bool { isFrontmost && passport?.isPresented != true }

    /// Whether the map is the page being used (perf review 2026-10-31): in front, and Sprout's passport not open
    /// over it. Behind the passport the map still shows round the book, so the fog keeps drawing the screen,
    /// but gives back its ring and spare scales and the location comes at the off-map pace (the "Your world"
    /// map's own lookups were starved by Home's fog painting behind it).
    private var isMapFrontPage: Bool { isFrontmost && passport?.isPresented != true }

    /// Whether Home (the map, or the location-off scene) is the front page of an active app with nothing of its own
    /// over it either: no runner, camera, map intro, photo place, place sheet, worn-way sheet, menu search or explore
    /// card. The tap rendezvous listens only then (World Friends §1.4), and live planes are asked for and glide only
    /// then (release review 2026-11-18, F7; the policy's "only while the map is in front"). The tapped plane's own
    /// card is the one exception: it is part of the planes and leaves the map showing above it, so they keep flying
    /// under it (the card lives in ``LiveAircraftLayer`` and is not counted here).
    private var isTapFrontPage: Bool {
        isMapFrontPage && scenePhase == .active && guidedSession == nil && cameraMode == nil && !isLocationIntroUp
            && openPhotoPlace == nil && openTripPhotos == nil && placeSheet == nil && wornWaySheet == nil
            && menuSearch == nil && explore.openCity == nil && explore.openLandmark == nil
    }

    /// A tap or hold on Sprout (World-Passport-Spec §1): the passport on page 1 (or, the first open after a new
    /// stamp, that stamp's page), the book rising from `anchor`, where Sprout stands.
    private func openPassport(from anchor: CGPoint?) {
        passport?.open(page: 1, from: anchor)
    }

    /// The hint ended (a tap, or its 12 seconds): it never shows again on this iPhone (a decoy keeps nothing).
    private func endHint() {
        isHintShowing = false
        guard !store.duressSessionActive else { return }
        WorldMapPreferences.setCompanionHintShown()
    }

    /// "Use precise": Fernlet's page in the Settings app, where Precise Location is. Fernlet's own ask
    /// for precise location (temporary full accuracy) arrives with the permission screens (step 5c).
    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    /// DEBUG screenshots: opens customize, marks today unwell, starts a walk or opens the card, as the
    /// scene list asks (nothing in release builds).
    private func applyTestScenes() async {
        // Customize is page 1 of Sprout's passport now (World-Passport-Spec §4).
        if UITestSupport.shouldOpenCustomize { passport?.open(page: 1) }
        // The camera on your own, as the blue button opens it (`FERNLET_UI_TEST_SOLO_CAMERA`).
        if FriendsUITestHooks.opensSoloCamera, !store.meshNetworkManager.isInSession { cameraMode = .solo(placeName: nil) }
        if let distance = UITestSupport.exploreCameraDistance { camera.distance = distance }
        if let place = UITestSupport.homeMapPlace { camera.move(to: Self.lookAt(place, distance: camera.distance), follows: false) }
        if UITestSupport.stagesCorner { Task { await stageTestCorner() } }
        let scenes = testScenes
        guard !scenes.isEmpty else { return }
        // `roadTrip`, `roadTripPassenger`: a road trip on, for the chip and Trip info (``RoadTripTestScenes``).
        store.stageRoadTripTestScene()
        if scenes.contains("sick") != store.isSick(on: store.todayKey) { store.setSick(scenes.contains("sick"), on: store.todayKey) }
        do {
            try await Task.sleep(for: .seconds(2))
        } catch {
            return
        }
        if scenes.contains("walk") { startWalk() }
        if scenes.contains("qs") { openCard(spaceID: hereSpaceID) }
        if scenes.contains("photo") { await checkTestPhotoPlace() }
        WorldRideTestScenes.stage(on: store.worldLocation.rides, dayKey: store.todayKey)
        // The discovery round's shots: the map zoomed in or out (W-12's fog at two zooms), and panned away
        // (Back to Sprout) once the map is in front.
        if scenes.contains("near") { camera.distance = 600 }
        if scenes.contains("far") { camera.distance = 3_000 }
        if scenes.contains("recenter") { await panAwayForTest() }
        applyPlacesTestScenes(scenes)
        applyTransitTestScenes()
    }

    /// DEBUG `recenter`: once the map is in front with a reading (waiting at most 15 s), moves it off the
    /// companion as a pan would, so Back to Sprout shows (until the ten seconds' re-follow).
    private func panAwayForTest() async {
        for _ in 0..<15 where !isFrontmost || store.worldLocation.latest == nil {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
        }
        guard let fix = store.worldLocation.latest else { return }
        camera.move(to: fix.point.offset(east: 260, north: 220), follows: false)
    }

    /// DEBUG round 6 scenes (``WorldPlacesTestScenes``): Sprout's welcome-home line, and the Remember this
    /// place / Put on the map sheet open where the person stands. Display only.
    private func applyPlacesTestScenes(_ scenes: Set<String>) {
        if scenes.contains("greeting") {
            let hotel = scenes.contains("hotel")
            homeGreeting = WorldHomeMapCopy.greeting(HomeGreeting(kind: hotel ? .hotelAgain : .cameHome, placeID: UUID()),
                                                     place: HomePlace(kind: hotel ? .hotel : .home, label: hotel ? "Ace" : "Home",
                                                                      point: WorldPlacesTestScenes.laurelhurst))
        }
        let here = store.worldLocation.latest?.point ?? WorldPlacesTestScenes.laurelhurst
        if scenes.contains("tagSheet") { placeSheet = .remember(start: here, kind: .place) }
        if scenes.contains("homeSheet") { placeSheet = .remember(start: here, kind: .home) }
        if scenes.contains("gymSheet") { placeSheet = .remember(start: here, kind: .gym) }
        if scenes.contains("photoSheet") { placeSheet = .photo(id: UUID(), start: here, takenAt: Date()) }
    }

    /// DEBUG `photo`: the stand-in photos sit on the map only where a photo taken here would keep its
    /// place: the camera's own lookup and rule at the shutter (``PlaceClassifier/photoMayKeepPlace(_:)``,
    /// round 5), asked once the first reading arrives (waiting at most 15 s for it).
    private func checkTestPhotoPlace() async {
        for _ in 0..<15 where store.worldLocation.latest == nil {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
        }
        guard let fix = store.worldLocation.latest else { return }
        let nearby = await store.worldPlaceLookup.nearbyPlaces(around: fix.point)
        testPhotoKept = PlaceClassifier.photoMayKeepPlace(nearby)
        FernletAuditLog.log("worldMap.photoPlace.testScene", context: ["kept": testPhotoKept ? "yes" : "no"])
    }
}

extension WorldMapHome {
    // MARK: The week's new corner (round 7, World-Exploration-Spec §5)

    /// The home the week's corner is picked near: the person's first home, never the hotel (DEBUG: where they stand).
    private var cornerHome: GeoPoint? {
        if testCorner != nil { return store.worldLocation.latest?.point }
        return store.worldHomes.homes.first?.point
    }

    /// The corner Home draws: this week's, until it is walked into or the week ends; none in a decoy or with no home.
    private var shownCorner: HexCell? {
        guard !store.duressSessionActive else { return nil }
        return testCorner ?? store.worldFog.cornerNudge.corner
    }

    /// How near the corner the person must stand for Sprout to call it "nearby", in metres.
    static let cornerNearMetres = 1_500.0

    /// Asks for this week's corner each time the map comes to the front (a new week picks again), then lets Sprout
    /// mention a new pick. No home, a decoy, or no fogged patch near home: nothing.
    private func readCorner() {
        guard !store.duressSessionActive, !UITestSupport.stagesCorner else { return }
        _ = store.worldFog.currentCorner(home: store.worldHomes.homes.first?.point)
        mentionCorner()
    }

    /// Sprout mentions a corner picked this session once: while the map is in front, the person within
    /// ``cornerNearMetres`` of it, and the map has no other line (so never at night, in rain or snow, or over a
    /// greeting or a discovery).
    private func mentionCorner() {
        let keeper = store.worldFog.cornerNudge
        guard cornerLine == nil, isFrontmost, !store.duressSessionActive, let cell = keeper.unannounced,
              let fix = store.worldLocation.latest,
              fix.point.distance(to: MercatorHexGrid.centreGeo(of: cell)) <= Self.cornerNearMetres,
              mapLine == nil, keeper.takeUnannounced() != nil else { return }
        cornerLine = AddressedCopy.plain(WorldCornerCopy.bubble)
    }

    /// Once said, the corner's mention stands ``WorldDiscoveryLinesDriver/standing`` and goes (Sprout says it once;
    /// the hex stays). DEBUG staging keeps it up for the screenshot.
    private func letCornerLineStand() async {
        guard cornerLine != nil, testCorner == nil else { return }
        do {
            try await Task.sleep(for: WorldDiscoveryLinesDriver.standing)
        } catch {
            return
        }
        cornerLine = nil
    }

    /// The hex's tap: the map pans to the corner (off following; Back to Sprout, or ten seconds, brings it back).
    private func panToCorner(_ cell: HexCell) {
        camera.move(to: MercatorHexGrid.centreGeo(of: cell), follows: false)
    }

    /// DEBUG `FERNLET_UI_TEST_CORNER`: once a reading arrives (at most 15 s), stands this week's pick round where
    /// the person stands in, as if it were home, and Sprout mentions it. Display only: nothing is picked or kept.
    private func stageTestCorner() async {
        for _ in 0..<15 where store.worldLocation.latest == nil {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
        }
        guard !store.duressSessionActive, let fix = store.worldLocation.latest else { return }
        let week = FogCornerNudge.weekStart(for: Date(), calendar: .current)
        testCorner = FogCornerNudge.pick(home: fix.point, revealed: store.worldFog.visibleCells, weekStart: week)
        if testCorner != nil { cornerLine = AddressedCopy.plain(WorldCornerCopy.bubble) }
    }
}

extension WorldMapHome {
    // MARK: Ferry and train paths (owner's C1 and C2, 2026-11-15)

    /// Home's transit question: the fog keeper's (none in a decoy), or DEBUG `transitAsk`'s staged one.
    private var transitQuestion: WornTransitQuestion? {
        testTransitQuestion ?? WornTransitQuestion(store.duressSessionActive ? nil : store.worldFog.transitQuestion)
    }

    /// An answer to the transit question (a staged one only goes away).
    private func answerTransitQuestion(_ kind: WornWayKind?) {
        guard testTransitQuestion == nil else {
            testTransitQuestion = nil
            return
        }
        store.worldFog.answerTransitQuestion(kind)
    }

    /// A tap on the map, in global points: when it lands on a drawn worn way (not on a marker or Sprout, whose own
    /// taps win), the way waits out a double-tap's second tap, then opens its sheet (``openPendingWayTap()``).
    private func tappedMap(at point: CGPoint) {
        // The closed iPhone Duo's map starts left of the screen (``DuoLayout/mapLead``).
        let location = CGPoint(x: point.x + duo.mapLead, y: point.y)
        let now = Date()
        defer { lastMapTap = now }
        if let last = lastMapTap, now.timeIntervalSince(last) < 0.35 {
            // A double tap zooms the map: its first tap's sheet stays shut.
            pendingWayTap = nil
            return
        }
        guard isFrontmost, passport?.isPresented != true, cardContext == nil,
              let viewport = geometry.viewport, viewport.isUsable else { return }
        // Live planes (owner 2026-11-19): a tap on a plane opens its card instead of a worn way, riding along too (owner
        // 2026-11-30: "you should be able to click on a plane and see the information while driving").
        if livePlanesOn, WorldMapTapRule.opensPlanes(isRiding: isRiding), livePlanes.open(at: location) { return }
        guard WorldMapTapRule.opensWays(isRiding: isRiding) else { return }
        let size = geometry.size
        let tallies = store.wornYourWorldTallies()
        guard !tallies.isEmpty || !subwayHops.isEmpty else { return }
        let anchors = shownMarkers.map(\.point) + shownPhotoPlaces.map(\.point) + tripPhotoPlaces.map(\.point)
        // The household's house is a button (step 4a): its tap is its own.
        let houses = WorldHomesLayer.housePoints(store: store, viewport: viewport, size: size)
        guard !WornWayLookup.isOnMarker(location, markers: anchors.map { viewport.screenPoint(for: $0, in: size) } + houses,
                                        companion: companionPoint(viewport: viewport, size: size)) else { return }
        let ground = viewport.geo(at: location, in: size)
        let reach = WornWayLookup.toleranceMetres(pointsPerMetre: viewport.pointsPerMetre(at: ground.latitude, in: size))
        // A subway hop's dotted line (owner 2026-11-21) lies over the fog, so its tap wins.
        if let hop = WorldSubwayHopLookup.hop(at: ground, within: reach, hops: subwayHops) {
            pendingWayTap = WornWayPendingTap(hop: hop, serial: (pendingWayTap?.serial ?? 0) &+ 1)
            return
        }
        guard let key = WornWayLookup.way(at: ground, within: reach, tallies: tallies, today: WornDay.number(for: now)) else { return }
        pendingWayTap = WornWayPendingTap(key: key, serial: (pendingWayTap?.serial ?? 0) &+ 1)
    }

    /// Opens a tapped way's sheet once no second tap came, unless the tap opened something else meanwhile (a
    /// landmark's or a city's card, photos, a place, the passport).
    private func openPendingWayTap() async {
        guard let tap = pendingWayTap else { return }
        do {
            try await Task.sleep(for: WornWayPendingTap.doubleTapWindow)
        } catch {
            return
        }
        pendingWayTap = nil
        guard isFrontmost, passport?.isPresented != true, explore.openLandmark == nil, explore.openCity == nil,
              openPhotoPlace == nil, openTripPhotos == nil, placeSheet == nil, wornWaySheet == nil else { return }
        wornWaySheet = tap.route
    }

    /// VoiceOver's "Paths near you" on Sprout: the worn ways within 200 m, or a spoken line when there are none.
    private func openNearbyWays() {
        let today = WornDay.number(for: Date())
        let ways = store.worldLocation.latest.map {
            WornWayLookup.nearby(around: $0.point, tallies: store.wornYourWorldTallies(), today: today)
        } ?? []
        guard !ways.isEmpty else {
            FernletAnnouncer.system.announce(.status, resolved: AddressedCopy.plain(WornWayCopy.noneNearby))
            return
        }
        wornWaySheet = .nearby(ways)
    }

    /// DEBUG `transitAsk` and `transitSheet`: the question, and a staged train path's sheet (display only).
    private func applyTransitTestScenes() {
        if WornTransitAskTestScenes.asks { testTransitQuestion = WornTransitAskTestScenes.question() }
        if WornTransitAskTestScenes.opensSheet {
            let here = store.worldLocation.latest?.point ?? WorldPlacesTestScenes.laurelhurst
            wornWaySheet = .way(WornTransitAskTestScenes.key(around: here))
        }
    }
}

