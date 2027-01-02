import FernletFoundation
import MapKit
import SwiftUI
import UIKit
import WorldMapStore

/// Phase 1's base map: Apple's map, muted, with every point of interest hidden.
///
/// **The only file in the app that imports MapKit** (`MapAndLocationConfinementBoundaryTests`). MapKit
/// fetches Apple's map tiles for the visible area; with the place lookups below (``ApplePlaceLookup``),
/// two still pictures (``AppleMapSnapshot``: the map widget's, round 6b, and an opened workout route's, watch plan step 6)
/// and the Add a place screen's search and map (``ApplePlaceSearch``, ``AppleWidePinMap``; watch plan step 10c)
/// that is the whole of what Apple receives (`Docs/No-Tracking-Wall.md` §4a, "Apple Maps (MapKit)").
/// Fernlet's fog, trails, pins and location are drawn on top by Fernlet and never handed to MapKit.
///
/// MapKit draws its own "Maps" logo and "Legal" link inside the map's layout margins, so the bottom
/// inset lifts them clear of the item bar and they stay visible (MapKit terms). Pitch and rotation are
/// off, so the map stays north-up and flat and Fernlet's layers can place themselves from the visible
/// viewport alone (the whole view's, ``AppleMapGeometry``).
///
/// It is an `MKMapView` (not SwiftUI's `Map`) because only the UIKit map says how its tiles are doing:
/// it reports loading, loaded, failed and every visible tile drawn to the Home's ``WorldTileStatus`` (designs
/// `b1-home-loading` and `b1-home-offline`), when one is in the environment.
struct AppleMutedBaseMap: WorldBaseMap {
    var drawsOwnCredit: Bool { true }

    func makeBody(camera: Binding<WorldCamera>, darkStyle: Bool, bottomInset: CGFloat,
                  onViewport: @escaping (MapViewport) -> Void) -> some View {
        AppleMutedMapView(camera: camera, darkStyle: darkStyle, bottomInset: bottomInset, onViewport: onViewport)
    }
}

extension EnvironmentValues {
    /// Where the base map reports its tiles' progress (the World Home's), or nil for nowhere.
    @Entry var worldTileStatus: WorldTileStatus? = nil
    /// The farthest the base map lets the person zoom out, in metres: `WorldCamera.distanceRange`'s upper bound, or
    /// farther on Home while the person is at an airport or on high ground (``WorldAirportZoom``).
    @Entry var worldMapFarthest: Double = WorldCamera.distanceRange.upperBound
}

/// The `MKMapView` behind ``AppleMutedBaseMap``.
private struct AppleMutedMapView: UIViewRepresentable {
    @Binding var camera: WorldCamera
    let darkStyle: Bool
    let bottomInset: CGFloat
    /// Where Home's credit stands (the iPhone Duo moves it clear of its bars).
    @Environment(\.worldMapCreditPlace) private var creditPlace
    let onViewport: (MapViewport) -> Void
    @Environment(\.worldTileStatus) private var tileStatus
    /// Sprout's glide (the World Home's), which the camera follows frame by frame while it follows the person.
    @Environment(\.worldFollowGlide) private var followGlide
    /// Reduce Motion: Fernlet's own camera moves (following, Back to Sprout) jump instead of gliding.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How far out the person may zoom (wider at an airport and on high ground).
    @Environment(\.worldMapFarthest) private var farthest

    func makeCoordinator() -> AppleMutedMapCoordinator {
        AppleMutedMapCoordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = configuration
        map.isPitchEnabled = false
        map.isRotateEnabled = false
        map.showsCompass = false
        map.showsScale = false
        map.showsUserLocation = false
        map.cameraZoomRange = AppleMapGeometry.zoomRange(farthest: Self.farthestDistance(farthest))
        map.insetsLayoutMarginsFromSafeArea = false
        let coordinator = context.coordinator
        coordinator.view = self
        coordinator.tileStatus = tileStatus
        coordinator.revision = camera.revision
        coordinator.follow.camera = { [weak coordinator] in coordinator?.view?.camera }
        coordinator.follow.isPersonMoving = { [weak coordinator] in coordinator?.isPersonMoving ?? false }
        coordinator.follow.attach(map)
        // W-15: MapKit reports this jump before `setCamera` returns; the gate holds it past SwiftUI's update.
        coordinator.gate.updating {
            map.delegate = coordinator
            map.setCamera(AppleMapGeometry.mapCamera(for: camera), animated: false)
        }
        return map
    }

    /// Every write to the map happens inside the gate's update stretch (W-15): a style, margin or camera
    /// change MapKit answers at once reports after SwiftUI's update, never during it.
    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.view = self
        coordinator.tileStatus = tileStatus
        coordinator.gate.updating { apply(to: map, coordinator: coordinator) }
    }

    /// The style, the credit's margins and Fernlet's latest camera request. A request MapKit already shows
    /// (a panel closing while the map follows) moves nothing. Following a gliding Sprout, the frame driver
    /// moves the camera (``AppleMapFollowDriver``, easing in from where the map stands: Back to Sprout, a zoom);
    /// following a jump (the first reading, a map behind a panel, Reduce Motion) the camera jumps; off following
    /// (a corner, a city) MapKit glides there, or jumps with Reduce Motion, while Sprout's own glide runs on.
    private func apply(to map: MKMapView, coordinator: AppleMutedMapCoordinator) {
        let style: UIUserInterfaceStyle = darkStyle ? .dark : .light
        if map.overrideUserInterfaceStyle != style { map.overrideUserInterfaceStyle = style }
        let margins = AppleMapGeometry.margins(bottomInset: bottomInset, leading: creditPlace.leading)
        if map.layoutMargins != margins { map.layoutMargins = margins }
        // Leaving an airport narrows the range again: MapKit then brings a camera beyond it back in.
        coordinator.follows = camera.follows
        coordinator.keepRange(on: map, farthest: Self.farthestDistance(farthest), animated: !reduceMotion)
        let requested = camera.revision != coordinator.revision
        let move = AppleMapGeometry.cameraMove(for: camera, applied: coordinator.revision, showing: map.camera)
        coordinator.revision = camera.revision
        coordinator.follow.glide = followGlide
        if camera.follows, !reduceMotion, let glide = followGlide, glide.shown != nil, glide.isSmooth {
            if requested { coordinator.follow.start(on: map) }
            return
        }
        coordinator.follow.letGo()
        guard let move else { return }
        // Only Home's map follows a glide; a map with none (a place sheet's) glides to its own requests as ever.
        map.setCamera(move, animated: !reduceMotion && !(camera.follows && followGlide != nil))
    }

    /// `farthest` kept between `WorldCamera.distanceRange`'s own farthest and `WorldCamera.farthestEver`.
    static func farthestDistance(_ farthest: Double) -> Double {
        min(max(farthest, WorldCamera.distanceRange.upperBound), WorldCamera.farthestEver)
    }

    /// The person moved the map (W-10): a pan that moves the centre takes the new place and stops
    /// following; a pinch or a double-tap zoom keeps following and takes only the new distance (Home
    /// re-centres on the companion at it). Off following, every move is taken whole. A camera MapKit reports
    /// mid-gesture with no finite height or a centre off the globe is never written back (W-20), so the
    /// re-centre never asks MapKit for one.
    func adopt(_ map: MKMapView, move: AppleMapGeometry.PersonMove) {
        let distance = map.camera.centerCoordinateDistance, centre = map.camera.centerCoordinate
        guard distance.isFinite, distance > 0, CLLocationCoordinate2DIsValid(centre) else { return }
        camera.distance = distance
        guard move == .pan || !camera.follows else { return }
        camera.center = GeoPoint(centre.latitude, centre.longitude)
        if move == .pan { camera.follows = false }
    }
}

/// How Apple's map lays itself out, in the plain values Fernlet's layers read (World build W-12, W-10).
///
/// MapKit keeps its "Maps" logo and "Legal" link inside the view's layout margins, and on iOS 26 its
/// `visibleMapRect` and camera centre describe only the area inside those margins while the tiles fill
/// the whole view. Fernlet's layers cover the whole view, so the viewport is built from the view's own
/// corners through MapKit's projection (`viewport(of:)` for a map view), never from `visibleMapRect`. The
/// camera's centre stays MapKit's (the middle of the area inside the margins), which
/// `WorldMapHome.lookAt(_:distance:)` allows for.
@MainActor
enum AppleMapGeometry {
    /// How far a person's move must carry the map's centre, in points, to count as a pan (a finger that
    /// only rests or jiggles keeps following).
    static let panDistance: CGFloat = 24
    /// How much the camera distance must change, as a share, for a move to count as a zoom.
    static let zoomShare = 0.02

    /// How far, in degrees of latitude, a map that follows the person may stand from where its zoom range was set before
    /// the range is set again.
    static let rangeDrift = 0.5

    /// MapKit's zoom range: `WorldCamera.distanceRange`'s nearest out to `farthest` metres.
    static func zoomRange(farthest: Double) -> MKMapView.CameraZoomRange? {
        MKMapView.CameraZoomRange(minCenterCoordinateDistance: WorldCamera.distanceRange.lowerBound, maxCenterCoordinateDistance: farthest)
    }

    /// Whether a zoom range set with the map's centre at latitude `setAt` (nil before the map had a size) must be set again
    /// now it is at `centre`. MapKit turns the range's metres into a zoom level where the map stands at that moment, and
    /// keeps the level: set at launch, before the map reaches the person, 16.0 km came out as 18.7 in Honolulu and 12.0 as
    /// 10.6 in Portland. Only while the map follows: on a map dragged away the kept level is the right one, since the
    /// fog's hexes keep their size in it.
    static func isRangeStale(setAt: Double?, centre: Double, follows: Bool) -> Bool {
        guard follows, centre.isFinite else { return false }
        return setAt.map { abs($0 - centre) > rangeDrift } ?? true
    }

    /// What a move by the person was (W-10).
    enum PersonMove: Equatable {
        /// The distance changed: a pinch, a double-tap or a one-handed zoom. Following stays on.
        case zoom
        /// The centre moved with the distance unchanged. Following stops.
        case pan
        /// Neither, past the thresholds (a resting finger).
        case none
    }

    /// The move from a camera `from` metres up to `to` metres up whose centre moved `centreMoved` points
    /// on screen. A zoom never counts as a pan, even when the fingers also carry the map.
    static func personMove(from: Double, to: Double, centreMoved: CGFloat) -> PersonMove {
        guard from > 0, to > 0 else { return .none }
        if abs(to - from) / from > zoomShare { return .zoom }
        return centreMoved >= panDistance ? .pan : .none
    }

    /// The map's layout margins: the bottom inset lifts MapKit's credit above the item bar.
    static func margins(bottomInset: CGFloat, leading: CGFloat = 8) -> UIEdgeInsets {
        UIEdgeInsets(top: 0, left: leading, bottom: bottomInset, right: 8)
    }

    /// MapKit's camera for Fernlet's camera: north-up, flat.
    static func mapCamera(for camera: WorldCamera) -> MKMapCamera {
        mapCamera(centre: camera.center, distance: camera.distance)
    }

    /// MapKit's north-up, flat camera over `centre` from `distance` metres up.
    static func mapCamera(centre: GeoPoint, distance: Double) -> MKMapCamera {
        let coordinate = CLLocationCoordinate2D(latitude: centre.latitude, longitude: centre.longitude)
        return MKMapCamera(lookingAtCenter: coordinate, fromDistance: distance, pitch: 0, heading: 0)
    }

    /// The camera to hand MapKit for `camera`, or nil when there is nothing to move (W-15): no request
    /// since revision `applied`, or MapKit's camera (`current`) already shows it, within
    /// `WorldCamera/stillMetres` of its centre and its height.
    static func cameraMove(for camera: WorldCamera, applied: Int, showing current: MKMapCamera) -> MKMapCamera? {
        guard camera.revision != applied else { return nil }
        let shown = GeoPoint(current.centerCoordinate.latitude, current.centerCoordinate.longitude)
        let still = shown.distance(to: camera.center) < WorldCamera.stillMetres
            && abs(current.centerCoordinateDistance - camera.distance) < WorldCamera.stillMetres
        return still ? nil : mapCamera(for: camera)
    }

    /// The whole view's area in normalised Web Mercator: its top-left and bottom-right corners through
    /// MapKit's own projection, so a layer placed from it lands on the tiles under it however large the
    /// layout margins are. Empty before the view has a size.
    static func viewport(of map: MKMapView) -> MapViewport {
        let bounds = map.bounds
        guard bounds.width > 0, bounds.height > 0 else { return MapViewport(minX: 0, minY: 0, width: 0, height: 0) }
        let topLeft = MKMapPoint(map.convert(CGPoint(x: bounds.minX, y: bounds.minY), toCoordinateFrom: map))
        let bottomRight = MKMapPoint(map.convert(CGPoint(x: bounds.maxX, y: bounds.maxY), toCoordinateFrom: map))
        return viewport(of: MKMapRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x,
                                      height: bottomRight.y - topLeft.y))
    }

    /// A map rect in normalised Web Mercator (MapKit's map points over the world's size).
    ///
    /// Over the 180-degree line the two corners come back either side of it, the right one a whole world to the
    /// left of the left one: the width is read a turn on, so the viewport starts on the world and runs past its end
    /// (``MapViewport/crossesTheLine``). A rect that starts off the world is brought back onto it the same way.
    static func viewport(of rect: MKMapRect) -> MapViewport {
        let world = MKMapSize.world
        guard world.width > 0, world.height > 0 else { return MapViewport(minX: 0, minY: 0, width: 0, height: 0) }
        var minX = rect.origin.x / world.width, width = rect.size.width / world.width
        if width < 0, width > -1 { width += 1 }
        if minX.isFinite, minX < 0 || minX >= 1 { minX -= minX.rounded(.down) }
        return MapViewport(minX: minX, minY: rect.origin.y / world.height, width: width, height: rect.size.height / world.height)
    }
}

/// A base picture: Apple's muted map for one area, as a still image, from `MKMapSnapshotter`. The same muted style as the live map, points of interest
/// hidden, north-up and flat, so Fernlet's own layers place themselves on it from the `MapViewport` alone.
///
/// Two callers, both to the live map's own destination (`Docs/No-Tracking-Wall.md` §4a):
/// - **The map widget's writer** (`WorldWidgetMapWriter`; owner's Q36, `b4-new-map`, round 6b), only while the World
///   Home's map is on screen and following the person, for the area around them that the map is already showing.
/// - **A workout's route** (`WorkoutRouteSheet`, watch plan step 6), only while the person has that route open, for the
///   rectangle that holds it. That can be an area they were in on another day, so Apple learns that this iPhone looked
///   at it. Never asked from the list of workouts.
///
/// Only the rectangle goes to Apple; the places, trails and lines drawn over the picture never do.
enum AppleMapSnapshot {
    /// The muted map of `viewport` at `size` points and `scale` pixels per point, light or `dark`; nil
    /// when the snapshot fails (offline, throttled) or the viewport is unusable.
    static func image(of viewport: MapViewport, size: CGSize, scale: CGFloat, dark: Bool) async -> UIImage? {
        guard viewport.isUsable, size.width > 0, size.height > 0, scale > 0 else { return nil }
        let world = MKMapSize.world
        let options = MKMapSnapshotter.Options()
        options.mapRect = MKMapRect(x: viewport.minX * world.width, y: viewport.minY * world.height,
                                    width: viewport.width * world.width, height: viewport.height * world.height)
        options.size = size
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = configuration
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = dark ? .dark : .light
            traits.displayScale = scale
        }
        do {
            return try await MKMapSnapshotter(options: options).start().image
        } catch {
            FernletAuditLog.log("worldMap.widgetSnapshot.failed", context: ["dark": dark ? "yes" : "no"])
            return nil
        }
    }
}

/// Phase 1's place lookup (``WorldPlaceLooking``; World build step 5c and round 5). Two requests, both to
/// Apple Maps, the map's own destination, and one hand-off to Apple's Maps app:
///
/// - **What is near** (``nearbyPlaces(around:)``): Apple's points of interest within 300 m of where the
///   person stands (a park's one point can be that far from someone inside it), asked in the foreground
///   while the map is on screen, to decide a stop or a solo photo's place. Only the point goes to Apple, as
///   the map's own tile requests for that area already do. What comes back is turned into Fernlet's own
///   kinds here and dropped once the device has decided; only an allowed place's reference
///   (`MKMapItem.identifier`) is kept.
/// - **A kept place's name again** (``placeName(for:)``): while Places is open, each place the person
///   returns to that has a reference is asked for by it (`MKMapItemRequest`); its name and kind are held in
///   memory only (`names`), never written (Apple's terms: the identifier may be kept, the place's data
///   only cached for a while), and forgotten with the wipes. Offline, nothing is named.
/// - **Open in Apple Maps** (``openInMaps(placeID:)``, round 6b, form answer 53): on the person's tap on a
///   kept place, the same request by its reference, and the item it returns opened in Maps, which shows
///   the name and address itself. Nothing that comes back is kept.
///
/// The kinds: food and drink (restaurant, café, bakery, brewery, winery, distillery, food market,
/// nightlife), gyms (fitness centre), parks (park, national park), beaches and campgrounds (campground,
/// RV park) are allowed; hospitals and pharmacies are refused; a park's outdoor amenities and anything Apple
/// gives no category (a lake, a trail) are features, which never block a park (round 6); everything else is
/// "other". Every name still goes through the refused words (`PlaceClassifier`). "Nothing here" is an answer (an empty list);
/// any other failure is none (nil).
final class ApplePlaceLookup: WorldPlaceLooking {
    /// How far around the point the lookup reaches, in metres.
    static let radius = 300.0
    /// The most places one answer keeps.
    static let maxPlaces = 40
    /// Names asked for again, by reference: in memory only, at most `PlaceLog.maxPlaces` of them.
    private var names: [String: WorldPlaceName] = [:]

    func nearbyPlaces(around point: GeoPoint) async -> [NearbyPlace]? {
        guard point.isValid else { return nil }
        let centre = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        let request = MKLocalPointsOfInterestRequest(center: centre, radius: Self.radius)
        request.pointOfInterestFilter = .includingAll
        do {
            let response = try await MKLocalSearch(request: request).start()
            return response.mapItems.prefix(Self.maxPlaces).map { item in
                let at = item.location.coordinate
                return NearbyPlace(name: item.name ?? "", kind: Self.kind(of: item.pointOfInterestCategory),
                                   metres: point.distance(to: GeoPoint(at.latitude, at.longitude)),
                                   placeID: item.identifier?.rawValue)
            }
        } catch let error as MKError where error.code == .placemarkNotFound {
            return []
        } catch {
            return nil
        }
    }

    func placeName(for placeID: String) async -> WorldPlaceName? {
        if let known = names[placeID] { return known }
        guard let identifier = MKMapItem.Identifier(rawValue: placeID) else { return nil }
        let item: MKMapItem
        do {
            item = try await MKMapItemRequest(mapItemIdentifier: identifier).mapItem
        } catch {
            // Offline, throttled or gone: nothing is named; the page falls back to the person's own name.
            return nil
        }
        let category = item.pointOfInterestCategory
        guard let shown = WorldPlaceName.shown(name: item.name ?? "", kind: Self.kind(of: category), building: Self.building(of: category)) else {
            return nil
        }
        if names.count >= PlaceLog.maxPlaces { names.removeAll() }
        names[placeID] = shown
        return shown
    }

    func forgetNames() {
        names.removeAll()
    }

    func openInMaps(placeID: String) async -> Bool {
        guard let identifier = MKMapItem.Identifier(rawValue: placeID) else { return false }
        do {
            // The same request as the name refresh; the item goes straight to Maps and is not kept.
            let item = try await MKMapItemRequest(mapItemIdentifier: identifier).mapItem
            return item.openInMaps()
        } catch {
            return false   // offline, throttled or gone: the page says Maps couldn't find it
        }
    }

    /// Fernlet's kind for one of Apple's categories. A place Apple gives no category (a lake, a pond, a
    /// trail) and the outdoor amenities a park holds are features (round 6): they never block a park, and
    /// alone they keep nothing.
    static func kind(of category: MKPointOfInterestCategory?) -> NearbyPlace.Kind {
        guard let category else { return .feature }
        if featureCategories.contains(category) { return .feature }
        switch category {
        case .restaurant, .cafe, .bakery, .brewery, .winery, .distillery, .foodMarket, .nightlife: return .allowed(.foodAndDrink)
        case .fitnessCenter: return .allowed(.gym)
        case .park, .nationalPark: return .allowed(.park)
        case .beach: return .allowed(.beach)
        case .campground, .rvPark: return .allowed(.campground)
        case .hospital, .pharmacy: return .refused
        default: return .other
        }
    }

    /// The building one of Apple's categories seeds for a kept place (place buildings, owner's pick A,
    /// 2026-12-01): read at the moment and dropped; only Fernlet's key is kept. Nil for any other kind.
    static func building(of category: MKPointOfInterestCategory?) -> PlaceBuilding? {
        switch category {
        case .cafe: .cafe
        case .bakery: .bakery
        case .brewery, .winery, .distillery, .nightlife: .bar
        case .restaurant, .foodMarket: .restaurant
        case .fitnessCenter: .gym
        default: nil
        }
    }

    /// The outdoor amenities a park, beach or campground holds or stands beside (World build round 6).
    static let featureCategories: Set<MKPointOfInterestCategory> = [
        .restroom, .parking, .publicTransport, .evCharger, .landmark, .nationalMonument, .marina, .hiking, .fishing,
        .kayaking, .swimming, .surfing, .skatePark, .skating, .soccer, .tennis, .basketball, .baseball, .volleyball,
        .golf, .miniGolf, .rockClimbing,
    ]
}

/// Whose move the map's region change is (W-10, follow smoothing 2026-11-01). The follow driver sets the camera on
/// every frame and MapKit calls the region delegates inside each set, so its own frames must neither count as the
/// person's move nor end one: a frame landing in a pan's glide after the finger lifted used to clear the mark, and
/// the pan was lost, the map snapping back to Sprout.
nonisolated struct AppleMapPersonMove: Equatable, Sendable {
    /// Whether a move of the person's is under way, from its first region change to its last.
    private(set) var isMoving = false

    /// A region change is starting; `touched` when a finger is on the map, `ownFrame` when the follow driver is the
    /// one setting the camera. True when it starts a new move, whose start the caller records.
    mutating func willChange(touched: Bool, ownFrame: Bool) -> Bool {
        guard !ownFrame else { return false }
        isMoving = touched
        return true
    }

    /// A region change ended. True when it ends a move of the person's, for the caller to adopt.
    mutating func didChange(ownFrame: Bool) -> Bool {
        guard isMoving, !ownFrame else { return false }
        isMoving = false
        return true
    }
}

/// What one frame of the follow driver moves (owner 2026-11-30: Sprout jittered on a drive when the map was moved).
nonisolated enum AppleMapFollowFrame: Equatable, Sendable {
    /// The camera follows Sprout, which keeps its spot as the map slides under it.
    case camera
    /// The map follows but the person holds it (a finger on it, a pan's or a pinch's glide): the camera stands
    /// and Sprout moves on along its glide, then the camera eases back once the finger lifts.
    case held
    /// The map no longer follows (a pan): Sprout moves on along its glide over a map that stands.
    case sprout

    /// The frame for a map that `follows` or not, with a finger on it (`touched`) or a move of the person's
    /// under way (`personMoving`).
    static func mode(follows: Bool, touched: Bool, personMoving: Bool) -> AppleMapFollowFrame {
        guard follows else { return .sprout }
        return touched || personMoving ? .held : .camera
    }
}

/// The map's delegate: the viewport on every move, the person's pans written back, and the tiles'
/// progress. Main actor, as MapKit calls it there. Every report goes through ``gate`` (W-15), so one raised
/// while SwiftUI makes or updates the map view waits for the next main-queue turn.
@MainActor
private final class AppleMutedMapCoordinator: NSObject, MKMapViewDelegate {
    /// The view as last updated (its binding and callbacks).
    var view: AppleMutedMapView?
    /// The last camera revision handed to MapKit.
    var revision = 0
    /// Where the tiles' progress goes (the Home's), read from the environment at each update.
    var tileStatus: WorldTileStatus?
    /// Holds the reports raised inside `makeUIView` and `updateUIView` until SwiftUI's update is over.
    let gate = WorldMapReportGate()
    /// Moves the camera with Sprout's glide while the map follows.
    let follow = AppleMapFollowDriver()
    /// Writes the audit line when a reported viewport is refused (W-20).
    private let rejections = WorldLayerRejections()
    /// Whether the move under way is the person's (through its glide after the finger lifts).
    private var personMove = AppleMapPersonMove()
    /// Where the map's centre was, and how far up its camera, when that move began.
    private var startCentre = CLLocationCoordinate2D()
    private var startDistance = 0.0

    /// Whether Fernlet's camera follows the person, and the farthest it may zoom out in metres, as last updated.
    var follows = false
    private var farthest: Double?
    /// The latitude the map stood at when its zoom range was last set; nil before it had a size.
    private var rangeLatitude: Double?

    /// Whether the person is moving the map: a finger on it, or the glide a pan or a pinch leaves behind.
    var isPersonMoving: Bool { personMove.isMoving }

    /// Keeps the zoom range at `farthest` metres where the map stands (``AppleMapGeometry/isRangeStale(setAt:centre:follows:)``).
    /// MapKit passes by a range equal to the one it has, so setting the same one again goes through one a metre farther.
    func keepRange(on map: MKMapView, farthest: Double, animated: Bool) {
        self.farthest = farthest
        let isNew = map.cameraZoomRange?.maxCenterCoordinateDistance != farthest
        let centre = map.centerCoordinate.latitude, hasSize = map.bounds.height > 0
        let isStale = hasSize && !isPersonMoving && AppleMapGeometry.isRangeStale(setAt: rangeLatitude, centre: centre, follows: follows)
        guard isNew || isStale else { return }
        // First, since MapKit may answer the change at once.
        rangeLatitude = hasSize ? centre : nil
        if !isNew { map.cameraZoomRange = AppleMapGeometry.zoomRange(farthest: farthest + 1) }
        map.setCameraZoomRange(AppleMapGeometry.zoomRange(farthest: farthest), animated: animated)
    }

    func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
        guard personMove.willChange(touched: Self.isTouched(mapView), ownFrame: follow.isSettingCamera) else { return }
        startCentre = mapView.centerCoordinate
        startDistance = mapView.camera.centerCoordinateDistance
    }

    func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
        report(mapView)
    }

    func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
        report(mapView)
        defer { if let farthest { keepRange(on: mapView, farthest: farthest, animated: false) } }
        guard personMove.didChange(ownFrame: follow.isSettingCamera) else { return }
        let then = mapView.convert(startCentre, toPointTo: mapView)
        let now = mapView.convert(mapView.centerCoordinate, toPointTo: mapView)
        let move = AppleMapGeometry.personMove(from: startDistance, to: mapView.camera.centerCoordinateDistance,
                                               centreMoved: hypot(now.x - then.x, now.y - then.y))
        gate.send(.camera) { [weak self, weak mapView] in
            guard let mapView else { return }
            self?.view?.adopt(mapView, move: move)
        }
    }

    /// Hands the layers the whole view's viewport (W-12), never `visibleMapRect`'s inset one. A usable one
    /// out of proportion with the view (W-20) is dropped, so every layer keeps the last good one.
    private func report(_ mapView: MKMapView) {
        let viewport = AppleMapGeometry.viewport(of: mapView)
        let sound = !viewport.isUsable || WorldLayerGuard.accepts(viewport, in: mapView.bounds.size)
        guard rejections.note(sound, at: .mapViewport) else { return }
        gate.report(viewport) { [weak self] viewport in self?.view?.onViewport(viewport) }
    }

    func mapViewWillStartLoadingMap(_ mapView: MKMapView) {
        gate.send(.tiles) { [weak self] in self?.tileStatus?.loading() }
    }

    func mapViewDidFinishLoadingMap(_ mapView: MKMapView) {
        gate.send(.tiles) { [weak self] in self?.tileStatus?.loaded() }
    }

    func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: any Error) {
        gate.send(.tiles) { [weak self] in self?.tileStatus?.failed() }
    }

    /// Every visible tile drawn: the tile status' second way out of offline (state map `map-tile-loading#0`). It never
    /// goes through the gate's tiles channel, where it would displace a held load report, and one raised while
    /// SwiftUI updates the map is passed by (MapKit says it again after the next draw).
    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        guard fullyRendered, !gate.isUpdating else { return }
        tileStatus?.rendered(fully: true)
    }

    /// Whether a finger is on the map now (one of its gesture recognisers has begun or is moving).
    static func isTouched(_ mapView: MKMapView) -> Bool {
        let recognisers = (mapView.subviews.first?.gestureRecognizers ?? []) + (mapView.gestureRecognizers ?? [])
        return recognisers.contains { $0.state == .began || $0.state == .changed || $0.state == .ended }
    }
}

/// Moves MapKit's camera with Sprout's glide (``WorldFollowGlide``), one display frame at a time, while the map
/// follows the person (follow smoothing, 2026-11-01): the camera and Sprout move as one, and the map slides under
/// a Sprout that keeps its spot. One display link, and only while there is something to move: it stops once Sprout
/// has come to rest, when following stops (a pan) and when the map leaves the window, and the next reading starts
/// it again. A move, never a transition: each frame is a camera set without animation, as a pan's frames are, so
/// the fog and the lines move their layers with it and repaint nothing, and nothing flashes.
///
/// - **Easing in.** Starting (Back to Sprout, the automatic re-follow, the first glide after a jump) or after a
///   zoom, the camera eases from where the map stands to Sprout over ``easeSeconds`` while Sprout moves on.
/// - **Never fighting the person.** While a finger is on the map, and through the glide a pan or a pinch leaves
///   after it lifts, the camera holds still (a pan then stops following, a pinch keeps it); a resting finger that
///   moved nothing lets it ease back. Its own camera sets never count as the person's move, nor end one.
/// - **Sprout never stops for the camera** (owner 2026-11-30). Held, or no longer following, the link runs on for
///   Sprout alone (``AppleMapFollowFrame``): each frame advances the glide and, when Sprout moved ``stepPoints``,
///   ticks ``WorldGlideFrames`` so Sprout's drawing moves over a map that stands. A glide's reading wakes the link
///   (``wake()``), and it stops once Sprout rests.
/// - **Cheap.** A frame whose move is under ``stepPoints`` of a point is skipped (a walker's Sprout moves about a
///   point a second at Home's zoom), and the link asks for no more than 60 frames a second.
@MainActor
private final class AppleMapFollowDriver {
    /// The glide the camera follows, as the view last had it; its readings wake this driver.
    var glide: WorldFollowGlide? {
        didSet {
            guard glide !== oldValue else { return }
            glide?.wake = { [weak self] in self?.wake() }
        }
    }
    /// Fernlet's camera as the view now has it: whether it still follows, and how far up it stands.
    var camera: () -> WorldCamera? = { nil }
    /// Whether the person is moving the map (a finger on it, or a pan's or a pinch's glide after it lifts).
    var isPersonMoving: () -> Bool = { false }
    /// Whether this driver is setting the camera now: the region changes MapKit reports inside are its own.
    private(set) var isSettingCamera = false
    private weak var map: MKMapView?
    private var link: CADisplayLink?
    /// Whether the link was last set to ``WorldFollowGlide/carFrameRate``.
    private var linkAtCarPace = false
    /// The camera's start when easing in: its centre, its height and when the ease began.
    private var ease: (centre: GeoPoint, distance: Double, began: CFTimeInterval)?
    /// Whether a finger held the camera last frame (it eases back once the finger lifts).
    private var heldByTouch = false
    /// The height the camera followed at last frame, to tell a zoom from the next reading.
    private var followedDistance: Double?
    /// Whether the camera followed Sprout last frame (it eases onto Sprout when it starts again).
    private var cameraFollowed = false
    /// Where Sprout stood when its drawing last ticked, while the camera doesn't carry it.
    private var tickedAt: GeoPoint?

    /// How long the camera takes to ease onto Sprout, in seconds.
    static let easeSeconds = 0.5
    /// The smallest move a frame makes, in points.
    static let stepPoints = 0.3

    /// The map the driver moves (set when the map is made, so a glide off following can wake it).
    func attach(_ map: MKMapView) {
        self.map = map
    }

    /// Starts following the glide on `map`, easing in; already running, the new reading just carries on (and the
    /// camera eases in on its first following frame).
    func start(on map: MKMapView) {
        self.map = map
        guard link == nil else { return }
        let link = CADisplayLink(target: AppleMapFrameTarget(driver: self), selector: #selector(AppleMapFrameTarget.frame(_:)))
        let carPace = glide?.isCarPace ?? false
        link.preferredFrameRateRange = WorldFollowGlide.frameRate(carPace: carPace)
        link.add(to: .main, forMode: .common)
        self.link = link
        linkAtCarPace = carPace
    }

    /// A reading started a glide: runs the link, following or not, until Sprout rests.
    func wake() {
        guard let map, map.window != nil, glide?.isSmooth == true else { return }
        start(on: map)
    }

    /// The map stopped following, or jumped: the camera is the map's own now. Sprout's glide keeps the link; a jump
    /// stops it.
    func letGo() {
        guard glide?.isSmooth == true, link != nil else {
            stop()
            return
        }
        ease = nil
    }

    /// Moves the link to ``WorldFollowGlide/frameRate(carPace:)`` when the glide's pace crossed a car's speed since it was last set.
    private func matchFrameRate(to glide: WorldFollowGlide) {
        let carPace = glide.isCarPace
        guard carPace != linkAtCarPace, let link else { return }
        link.preferredFrameRateRange = WorldFollowGlide.frameRate(carPace: carPace)
        linkAtCarPace = carPace
    }

    /// Stops the display link (nothing left to move, or the glide jumped).
    func stop() {
        link?.invalidate()
        link = nil
        ease = nil
        heldByTouch = false
        followedDistance = nil
        cameraFollowed = false
        tickedAt = nil
    }

    /// One display frame at `now`: Sprout's place, and the camera on it unless the person holds the map or it no
    /// longer follows (``AppleMapFollowFrame``).
    func frame(at now: CFTimeInterval) {
        guard let map, let glide, glide.isSmooth, map.window != nil else {
            stop()
            return
        }
        let camera = camera()
        matchFrameRate(to: glide)
        let mode = AppleMapFollowFrame.mode(follows: camera?.follows ?? false, touched: AppleMutedMapCoordinator.isTouched(map),
                                            personMoving: isPersonMoving())
        guard mode == .camera, let camera else {
            moveSprout(glide, on: map, held: mode == .held, now: now)
            return
        }
        let zoomed = followedDistance.map { abs($0 - camera.distance) >= WorldCamera.stillMetres } ?? false
        if heldByTouch || zoomed || !cameraFollowed {
            heldByTouch = false
            beginEase(from: map, now: now)
        }
        cameraFollowed = true
        tickedAt = nil
        glide.advance(to: now)
        guard let goal = glide.cameraCentre(distance: camera.distance) else {
            stop()
            return
        }
        let shot = eased(toward: goal, distance: camera.distance, now: now)
        place(map, centre: shot.centre, distance: shot.distance)
        followedDistance = camera.distance
        if ease == nil, glide.isSettled(at: now) { stop() }
    }

    /// A frame the camera doesn't carry Sprout: it moves on along its glide, its drawing ticked once it moved
    /// ``stepPoints`` on screen. `held` (the map still follows under a finger) keeps the link for the camera's ease
    /// back; let go, the link stops once Sprout rests.
    private func moveSprout(_ glide: WorldFollowGlide, on map: MKMapView, held: Bool, now: CFTimeInterval) {
        heldByTouch = held
        if !held {
            cameraFollowed = false
            followedDistance = nil
            ease = nil
        }
        guard let point = glide.advance(to: now) else { return }
        let metresPerPoint = map.camera.centerCoordinateDistance * PlainBaseMap.heightPerDistance / Double(max(map.bounds.height, 1))
        if tickedAt.map({ $0.distance(to: point) >= metresPerPoint * Self.stepPoints }) ?? true {
            tickedAt = point
            glide.frames.tick()
        }
        if !held, glide.isSettled(at: now) { stop() }
    }

    private func beginEase(from map: MKMapView, now: CFTimeInterval) {
        let centre = map.camera.centerCoordinate, distance = map.camera.centerCoordinateDistance
        guard CLLocationCoordinate2DIsValid(centre), distance.isFinite, distance > 0 else { return }
        ease = (GeoPoint(centre.latitude, centre.longitude), distance, now)
    }

    /// The camera at `now`: on `goal` at `distance`, or on its way there from the ease's start (smoothstep).
    private func eased(toward goal: GeoPoint, distance: Double, now: CFTimeInterval) -> (centre: GeoPoint, distance: Double) {
        guard let start = ease else { return (goal, distance) }
        let t = min(max((now - start.began) / Self.easeSeconds, 0), 1)
        guard t < 1 else {
            ease = nil
            return (goal, distance)
        }
        let s = t * t * (3 - 2 * t)
        return (start.centre.lerp(to: goal, s), start.distance + (distance - start.distance) * s)
    }

    /// Sets the camera without animation, unless it would move less than ``stepPoints``.
    private func place(_ map: MKMapView, centre: GeoPoint, distance: Double) {
        guard centre.isValid, distance.isFinite, distance > 0, map.bounds.height > 0 else { return }
        let shown = map.camera.centerCoordinate, shownDistance = map.camera.centerCoordinateDistance
        let metresPerPoint = distance * PlainBaseMap.heightPerDistance / Double(map.bounds.height)
        let moved = GeoPoint(shown.latitude, shown.longitude).distance(to: centre)
        guard moved >= metresPerPoint * Self.stepPoints || abs(shownDistance - distance) >= WorldCamera.stillMetres else { return }
        isSettingCamera = true
        map.setCamera(AppleMapGeometry.mapCamera(centre: centre, distance: distance), animated: false)
        isSettingCamera = false
    }
}

/// The display link's target, holding the driver weakly so the link never keeps a gone map's driver alive; with
/// the driver gone it stops its link.
@MainActor
private final class AppleMapFrameTarget: NSObject {
    private weak var driver: AppleMapFollowDriver?

    init(driver: AppleMapFollowDriver) {
        self.driver = driver
    }

    @objc func frame(_ link: CADisplayLink) {
        guard let driver else {
            link.invalidate()
            return
        }
        driver.frame(at: link.targetTimestamp)
    }
}

/// The nearby-places seam's Apple Maps side (``WorldNearbyFinding``; owner, 2026-11-15, the hotel check-in): one
/// `MKLocalPointsOfInterestRequest` round the point, filtered to the asked-for kinds. Only the point, the radius and
/// the filter go to Apple, the map's own destination; nothing about the person is attached. What comes back is turned
/// into plain values here (kind, name, point, and Apple's reference to the place) and nothing else of the answer is
/// held. All of it is in memory only; the reference alone may be written, for a restaurant a meal is logged at from
/// its offer (`WorldPlacesKeeper.noteArrivalMeals`).
final class AppleNearbyFinder: WorldNearbyFinding {
    /// The most places one answer hands on.
    static let maxPlaces = 20

    func places(around point: GeoPoint, radius: Double, categories: [WorldNearbyCategory]) async -> [WorldNearbyPlace]? {
        guard point.isValid, radius > 0, !categories.isEmpty else { return nil }
        let request = MKLocalPointsOfInterestRequest(center: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude),
                                                     radius: radius)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: categories.map(Self.appleCategory))
        let response: MKLocalSearch.Response
        do {
            response = try await MKLocalSearch(request: request).start()
        } catch let error as MKError where error.code == .placemarkNotFound {
            return []
        } catch {
            return nil   // offline or throttled: no answer, no offer
        }
        return response.mapItems.prefix(Self.maxPlaces).compactMap { item in
            guard let name = item.name, !name.isEmpty,
                  let category = item.pointOfInterestCategory.flatMap(Self.category(of:)) else { return nil }
            let at = item.location.coordinate
            return WorldNearbyPlace(category: category, name: name, point: GeoPoint(at.latitude, at.longitude),
                                    placeID: item.identifier?.rawValue)
        }
    }

    /// Apple's category for one of Fernlet's kinds.
    static func appleCategory(_ category: WorldNearbyCategory) -> MKPointOfInterestCategory {
        switch category {
        case .hotel: .hotel
        case .restaurant: .restaurant
        case .gym: .fitnessCenter
        case .station: .publicTransport
        }
    }

    /// Fernlet's kind for Apple's category, nil for one it never asks for.
    static func category(of apple: MKPointOfInterestCategory) -> WorldNearbyCategory? {
        WorldNearbyCategory.allCases.first { appleCategory($0) == apple }
    }
}

/// The place search's Apple side (``WorldPlaceSearching``; watch plan step 10c, build step 10; owner's pick 1, 2027-01-01):
/// one `MKLocalSearch` for the words the person typed on the Add a place screen and submitted with Return.
///
/// The words go to Apple, with the area that screen's map is showing as the search's region, which the map's own tile
/// requests already tell Apple. The region is always set, so MapKit never falls back on where the person is. Nothing
/// about the person is attached. What comes back is turned into plain values here (a name, a short address line and a
/// point, at most ``WorldPlaceSearchRules/maxHits``) and nothing else of the answer is held. None of it is written:
/// the screen holds the list in memory until a place is picked or the screen closes.
struct ApplePlaceSearch: WorldPlaceSearching {
    func places(matching words: String, within area: MapViewport?) async -> [WorldPlaceSearchHit]? {
        guard let words = WorldPlaceSearchRules.words(words) else { return nil }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = words
        request.resultTypes = [.address, .pointOfInterest]
        request.region = Self.region(of: area)
        let response: MKLocalSearch.Response
        do {
            response = try await MKLocalSearch(request: request).start()
        } catch let error as MKError where error.code == .placemarkNotFound {
            return []
        } catch {
            return nil   // offline or throttled: no answer
        }
        // Bounded: maxHits.
        let found = response.mapItems.compactMap { item -> (name: String, detail: String, point: GeoPoint)? in
            let at = item.location.coordinate, point = GeoPoint(at.latitude, at.longitude)
            guard let name = item.name, !name.isEmpty, point.isValid else { return nil }
            let detail = item.addressRepresentations?.cityWithContext ?? ""
            return (name, detail == name ? "" : detail, point)
        }
        return found.prefix(WorldPlaceSearchRules.maxHits).enumerated().map {
            WorldPlaceSearchHit(id: $0.offset, name: $0.element.name, detail: $0.element.detail, point: $0.element.point)
        }
    }

    /// The search's region: `area`, or the whole world when the map has not said what it shows.
    static func region(of area: MapViewport?) -> MKCoordinateRegion {
        guard let area, area.isUsable else { return MKCoordinateRegion(.world) }
        let world = MKMapSize.world
        return MKCoordinateRegion(MKMapRect(x: area.minX * world.width, y: area.minY * world.height,
                                            width: area.width * world.width, height: area.height * world.height))
    }
}

/// The Add a place screen's map (watch plan step 10c, build step 10; owner's pick 2, 2027-01-01): Apple's muted map
/// with no fog over it, which zooms from a street out to a whole country (``WidePinCamera/distanceRange``), so a place
/// far from anywhere the person has been can be found. On that screen only: Home's map and every other map keep their
/// fog and ``WorldCamera``'s range, and none of them is built from this view.
///
/// The same muted style as ``AppleMutedBaseMap``, points of interest hidden, north-up and flat. MapKit fetches the tiles
/// of the area on screen, so Apple learns the area the person looks at while choosing a place, as it does for a
/// workout's route (`Docs/No-Tracking-Wall.md` §4a). MapKit is handed a camera and nothing else: the pin and the
/// outline of the squares are drawn by Fernlet on top. The bottom inset lifts Apple's logo and "Legal" link clear of
/// the screen's sheet (MapKit terms). The screen places its pin from the viewport this reports, never from where
/// MapKit says its camera's centre is.
struct AppleWidePinMap: UIViewRepresentable {
    /// Where the screen asks the map to look. A new ``WidePinCamera/revision`` is a request; the person's own moves
    /// are never written back, the screen reads them from the viewport.
    let camera: WidePinCamera
    /// Whether the map is drawn dark.
    let darkStyle: Bool
    /// The height of what covers the map's bottom, in points.
    let bottomInset: CGFloat
    /// The whole view's area, on every move.
    let onViewport: (MapViewport) -> Void
    /// The person began moving the map with a finger.
    let onPersonMove: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeCoordinator() -> AppleWidePinCoordinator {
        AppleWidePinCoordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = configuration
        map.isPitchEnabled = false
        map.isRotateEnabled = false
        map.showsCompass = false
        map.showsScale = false
        map.showsUserLocation = false
        map.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: WidePinCamera.distanceRange.lowerBound,
                                                        maxCenterCoordinateDistance: WidePinCamera.distanceRange.upperBound)
        map.insetsLayoutMarginsFromSafeArea = false
        let coordinator = context.coordinator
        coordinator.view = self
        coordinator.revision = camera.revision
        // As the Home map's (W-15): a report MapKit raises inside a write waits until SwiftUI's update is over.
        coordinator.gate.updating {
            map.delegate = coordinator
            map.layoutMargins = AppleMapGeometry.margins(bottomInset: bottomInset)
            map.setCamera(AppleMapGeometry.mapCamera(centre: camera.centre, distance: camera.distance), animated: false)
        }
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.view = self
        coordinator.gate.updating {
            let style: UIUserInterfaceStyle = darkStyle ? .dark : .light
            if map.overrideUserInterfaceStyle != style { map.overrideUserInterfaceStyle = style }
            let margins = AppleMapGeometry.margins(bottomInset: bottomInset)
            if map.layoutMargins != margins { map.layoutMargins = margins }
            guard camera.revision != coordinator.revision else { return }
            coordinator.revision = camera.revision
            guard camera.centre.isValid else { return }
            map.setCamera(AppleMapGeometry.mapCamera(centre: camera.centre, distance: camera.distance), animated: !reduceMotion)
        }
    }
}

/// ``AppleWidePinMap``'s delegate: the viewport on every move, and word of a move the person began. Main actor, as
/// MapKit calls it there; every report goes through ``gate``.
@MainActor
final class AppleWidePinCoordinator: NSObject, MKMapViewDelegate {
    /// The view as last updated (its callbacks).
    fileprivate var view: AppleWidePinMap?
    /// The last camera revision handed to MapKit.
    fileprivate var revision = 0
    /// Holds the reports raised inside `makeUIView` and `updateUIView` until SwiftUI's update is over.
    fileprivate let gate = WorldMapReportGate()

    func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
        guard AppleMutedMapCoordinator.isTouched(mapView) else { return }
        gate.send(.camera) { [weak self] in self?.view?.onPersonMove() }
    }

    func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
        report(mapView)
    }

    func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
        report(mapView)
    }

    /// Hands the screen the whole view's viewport, when it is one a layer can be placed from.
    private func report(_ mapView: MKMapView) {
        let viewport = AppleMapGeometry.viewport(of: mapView)
        guard viewport.isUsable, WorldLayerGuard.accepts(viewport, in: mapView.bounds.size) else { return }
        gate.report(viewport) { [weak self] viewport in self?.view?.onViewport(viewport) }
    }
}
