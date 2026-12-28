import FernletFoundation
import Foundation

/// The World map's device-only settings (World app plan steps 5a and 5b; design page answers 4 and 20).
///
/// - **Uncover the map as you go** (on by default): whether precise readings lift the fog. The fog
///   starts on its own from the first open, with no prompt of its own beyond iOS's location prompt.
/// - **Always, low power** (off by default): iOS's visit and significant-change updates fill the fog
///   along the day. Needs the Always permission, asked only when the person turns this on.
/// - **Tracker diary** (off by default; owner, 2026-11-21): whether `WorldTrackerDiary` keeps the last 48 hours of
///   what background mapping did and when, events only, in the map's vault. Off forgets it.
/// - **Save new routes** (on by default; owner, 2026-10-22): whether a finished walk keeps its line on
///   this iPhone. Off stops new lines only: the walk still lifts the fog and logs its distance.
/// - **Remember where your workout spaces are** (asked once, in workout-space setup; step 6a): not asked
///   (nil), yes or no. Until it is yes nothing pins a space.
/// - **Remember places I stop at** (on by default; owner, World build round 5): whether Where you've been
///   notes new visits and timeline stops. Off notes nothing new and asks no lookup; what is kept stays until
///   it is deleted (the fog and the walk lines have their own switches).
/// - **Remember places I eat out** (on by default, as `b1-settings-map` draws it; World build round 6): whether
///   the meals logged at a place to eat are noted there. Off notes no meal; the places kept stay.
/// - **Log my bike rides** (off by default; round 7, `b1-settings-map`): whether car and bike detection reads
///   the motion coprocessor, so bike rides log as exercise. Motion & Fitness is asked only when it is turned on.
/// - **Bike rides checked through** (round 7): the moment the motion history was last looked through for
///   bike rides, so a ride is logged once and never one from before the switch was turned on. A time only;
///   no motion data is kept.
/// - **Airports and flights** (on by default; World-Airports-Spec §11, screen 13): whether airport stamps,
///   flights and layovers are kept. Off keeps no new ones and stops the calendar's look; what is kept stays until
///   the person deletes it.
/// - **Flights from Calendar** (off by default; spec §10.1, screen 25): whether Fernlet looks through the
///   calendar for flights. On only once iOS gave full access; never read in a decoy.
/// - **The map intro answered** (step 5c, `b1-loc-intro`): the intro shows once, before iOS asks; Turn on
///   location and Not now both answer it.
/// - **The companion hint shown** (`ref-hint`): "Tap me to say hi!" shows once on this iPhone.
/// - **Background mapping's marker** (owner 2026-11-09, the locked launch): an empty file in Application Support that
///   mirrors the Always switch for the app's own defaults, because a launch the locked phone refuses can't trust what
///   it reads; ``clearAll(in:)`` removes it with the rest.
/// - **The last Home shown** (owner 2026-11-18, the boarding hop): the map or the plane, so the scene between them
///   plays once per switch, even one that happened while the app was closed.
/// - **The car book and its salt** (owner 2026-11-09, car signals): which Bluetooth devices are the person's cars
///   (``WorldCarBook``, kept by ``WorldCarKeeper``), and the random salt their scrambled tags are made with, so a wipe
///   makes every old tag meaningless as well as deleting it. Since 2026-11-19 both live in the car file
///   (``WorldCarFile``), not here: the two keys are read once to move them and then removed, and ``clearAll(in:)``
///   removes the file with the keys.
/// - **Live planes nearby** (off by default; owner 2026-11-19): whether Home's map asks adsb.lol for the planes in the
///   0.5° cell it shows (``LiveAircraftWatch``); whether its one-time disclosure has been shown (the onboarding question
///   counts); and this iPhone's own tally of fetches for the day (``LiveAircraftBudget``): a day, a number and a rest
///   after a 429, nothing about where the map looked.
///
/// - **Downloaded maps** (owner 2026-12-27): the answer to "Download better maps?" (``MapsChoice``), from setup or
///   Settings. Not answered counts as standard maps, and nothing is asked for until it is yes (``MapStoreKeeper``).
///
/// Device-only `UserDefaults`, never in the synced settings: they describe this phone's location
/// behaviour. Every key is cleared by the delete funnel (``clearAll(in:)``,
/// `PersistedSurfaceWipeBoundaryTests`).
nonisolated enum WorldMapPreferences {
    /// The keys (frozen tokens).
    enum Key {
        static let uncoverAsYouGo = "fernlet.worldMap.uncoverAsYouGo"
        static let alwaysLowPower = "fernlet.worldMap.alwaysLowPower"
        static let saveNewRoutes = "fernlet.worldMap.saveNewRoutes"
        static let showWornPaths = "fernlet.worldMap.showWornPaths"
        static let trackerDiary = "fernlet.worldMap.trackerDiary"
        static let rememberSpaces = "fernlet.worldMap.rememberSpaces"
        static let remembersPlaces = "fernlet.worldMap.rememberPlaces"
        static let remembersEatingOut = "fernlet.worldMap.rememberEatingOut"
        static let locationIntroAnswered = "fernlet.worldMap.locationIntroAnswered"
        static let companionHintShown = "fernlet.worldMap.companionHintShown"
        static let logBikeRides = "fernlet.worldMap.logBikeRides"
        static let bikeRidesCheckedThrough = "fernlet.worldMap.bikeRidesCheckedThrough"
        static let airportsAndFlights = "fernlet.worldMap.airportsAndFlights"
        static let flightsFromCalendar = "fernlet.worldMap.flightsFromCalendar"
        static let calendarFlightsUpgraded = "fernlet.worldMap.calendarFlightsUpgraded"
        static let carBook = "fernlet.worldMap.carBook"
        static let carTagSalt = "fernlet.worldMap.carTagSalt"
        static let livePlanes = "fernlet.worldMap.livePlanes"
        static let livePlanesDisclosed = "fernlet.worldMap.livePlanesDisclosed"
        static let livePlanesDay = "fernlet.worldMap.livePlanesDay"
        static let livePlanesUsed = "fernlet.worldMap.livePlanesUsed"
        static let livePlanesRestUntil = "fernlet.worldMap.livePlanesRestUntil"
        static let livePlanesStrikes = "fernlet.worldMap.livePlanesStrikes"
        static let lastHomeSky = "fernlet.worldMap.lastHomeSky"
        static let mapsChoice = "fernlet.worldMap.mapsChoice"
    }

    /// The answer to "Download better maps?": not asked until there is one that reads.
    static func mapsChoice(in defaults: UserDefaults = .standard) -> MapsChoice {
        defaults.string(forKey: Key.mapsChoice).flatMap(MapsChoice.init(rawValue:)) ?? .notAsked
    }

    /// Records the answer to "Download better maps?".
    static func setMapsChoice(_ choice: MapsChoice, in defaults: UserDefaults = .standard) {
        defaults.set(choice.rawValue, forKey: Key.mapsChoice)
    }

    /// Whether "Live planes nearby" is on (default off).
    static func showsLivePlanes(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Key.livePlanes)
    }

    /// Sets "Live planes nearby"; turning it on also records that its disclosure was seen.
    static func setShowsLivePlanes(_ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: Key.livePlanes)
        if on { defaults.set(true, forKey: Key.livePlanesDisclosed) }
    }

    /// Whether the person has seen the live-planes disclosure (in onboarding or Settings' first-time confirmation).
    static func livePlanesDisclosed(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Key.livePlanesDisclosed)
    }

    /// Records that the live-planes disclosure was seen (answered either way).
    static func setLivePlanesDisclosed(in defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: Key.livePlanesDisclosed)
    }

    /// Today's live-planes tally as of `now` (a new day starts from nothing).
    static func livePlanesBudget(in defaults: UserDefaults = .standard, now: Date = Date()) -> LiveAircraftBudget {
        let stored = LiveAircraftBudget(
            day: defaults.string(forKey: Key.livePlanesDay) ?? "", used: max(0, defaults.integer(forKey: Key.livePlanesUsed)),
            restUntil: defaults.object(forKey: Key.livePlanesRestUntil) as? Date,
            strikes: max(0, defaults.integer(forKey: Key.livePlanesStrikes)))
        return stored.rolled(to: now)
    }

    /// Saves the live-planes tally.
    static func setLivePlanesBudget(_ budget: LiveAircraftBudget, in defaults: UserDefaults = .standard) {
        defaults.set(budget.day, forKey: Key.livePlanesDay)
        defaults.set(budget.used, forKey: Key.livePlanesUsed)
        defaults.set(budget.strikes, forKey: Key.livePlanesStrikes)
        guard let rest = budget.restUntil else {
            defaults.removeObject(forKey: Key.livePlanesRestUntil)
            return
        }
        defaults.set(rest, forKey: Key.livePlanesRestUntil)
    }

    /// The car book's bytes as builds before the car file saved them (``WorldCarFile``, 2026-11-19); nil when none
    /// reads. **Read-only, and only for the one-time move**: before the phone's first unlock the defaults read as
    /// empty with no error, so nil may mean "can't be read"; only bytes that are present can be trusted.
    static func legacyCarBookData(in defaults: UserDefaults = .standard) -> Data? {
        defaults.data(forKey: Key.carBook)
    }

    /// The car book's salt as builds before the car file saved it; nil when none reads (see
    /// ``legacyCarBookData(in:)``: nil is never proof there was none).
    static func legacyCarTagSalt(in defaults: UserDefaults = .standard) -> String? {
        guard let salt = defaults.string(forKey: Key.carTagSalt), !salt.isEmpty else { return nil }
        return salt
    }

    /// Removes the two keys the car book and its salt lived under, once ``WorldCarKeeper`` has them in the car file.
    static func removeLegacyCarKeys(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: Key.carBook)
        defaults.removeObject(forKey: Key.carTagSalt)
    }

    /// Whether "Airports and flights" is on (default on).
    static func keepsAirportsAndFlights(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: Key.airportsAndFlights) != nil else { return true }
        return defaults.bool(forKey: Key.airportsAndFlights)
    }

    /// Sets "Airports and flights".
    static func setKeepsAirportsAndFlights(_ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: Key.airportsAndFlights)
    }

    /// Whether "Flights from Calendar" is on (default off).
    static func readsCalendarFlights(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Key.flightsFromCalendar)
    }

    /// Sets "Flights from Calendar".
    static func setReadsCalendarFlights(_ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: Key.flightsFromCalendar)
    }

    /// Whether the passport went through the calendar flights' upgrade (owner 2026-11-19: a calendar flight
    /// counts only once the trip is confirmed; `FernletStore.upgradeUnconfirmedCalendarFlights`). Default false.
    static func calendarFlightsUpgraded(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Key.calendarFlightsUpgraded)
    }

    /// Records that the calendar flights' upgrade ran.
    static func setCalendarFlightsUpgraded(in defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: Key.calendarFlightsUpgraded)
    }

    /// Whether the tracker diary is on (owner 2026-11-21; default off): `WorldTrackerDiary` keeps 48 hours of what
    /// background mapping did, events only.
    static func trackerDiary(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Key.trackerDiary)
    }

    /// Sets the tracker diary's switch.
    static func setTrackerDiary(_ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: Key.trackerDiary)
    }

    /// Whether "Log my bike rides" is on (default off).
    static func logsBikeRides(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Key.logBikeRides)
    }

    /// Sets "Log my bike rides".
    static func setLogsBikeRides(_ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: Key.logBikeRides)
    }

    /// When the motion history was last looked through for bike rides; nil before the first look.
    static func bikeRidesCheckedThrough(in defaults: UserDefaults = .standard) -> Date? {
        defaults.object(forKey: Key.bikeRidesCheckedThrough) as? Date
    }

    /// Records how far the motion history has been looked through for bike rides (nil forgets it).
    static func setBikeRidesCheckedThrough(_ date: Date?, in defaults: UserDefaults = .standard) {
        guard let date else {
            defaults.removeObject(forKey: Key.bikeRidesCheckedThrough)
            return
        }
        defaults.set(date, forKey: Key.bikeRidesCheckedThrough)
    }

    /// Whether the meals logged at a place to eat are noted there, so it becomes a favourite after three
    /// ("Remember places I eat out", `b1-settings-map`; default on, as drawn).
    static func remembersEatingOut(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: Key.remembersEatingOut) != nil else { return true }
        return defaults.bool(forKey: Key.remembersEatingOut)
    }

    /// Sets "Remember places I eat out".
    static func setRemembersEatingOut(_ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: Key.remembersEatingOut)
    }

    /// Whether Where you've been notes the places the person stops at (default on).
    static func remembersPlaces(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: Key.remembersPlaces) != nil else { return true }
        return defaults.bool(forKey: Key.remembersPlaces)
    }

    /// Sets "Remember places I stop at".
    static func setRemembersPlaces(_ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: Key.remembersPlaces)
    }

    /// Whether the map intro has been answered on this iPhone (Turn on location or Not now).
    static func locationIntroAnswered(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Key.locationIntroAnswered)
    }

    /// Records that the map intro was answered.
    static func setLocationIntroAnswered(in defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: Key.locationIntroAnswered)
    }

    /// Whether the one-time "Tap me to say hi!" hint has had its turn on this iPhone.
    static func companionHintShown(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Key.companionHintShown)
    }

    /// Which Home this iPhone last showed, the map (`ground`) or the plane (`air`), for the boarding hop
    /// (``WorldBoardingHopGate``); nil before the first look.
    static func lastHomeSky(in defaults: UserDefaults = .standard) -> WorldHomeSky? {
        defaults.string(forKey: Key.lastHomeSky).flatMap(WorldHomeSky.init(rawValue:))
    }

    /// Records the Home this iPhone shows now.
    static func setLastHomeSky(_ sky: WorldHomeSky, in defaults: UserDefaults = .standard) {
        defaults.set(sky.rawValue, forKey: Key.lastHomeSky)
    }

    /// Records that the companion hint has had its turn.
    static func setCompanionHintShown(in defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: Key.companionHintShown)
    }

    /// Whether the fog lifts as you go (default on).
    static func uncoverAsYouGo(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: Key.uncoverAsYouGo) != nil else { return true }
        return defaults.bool(forKey: Key.uncoverAsYouGo)
    }

    /// Sets "Uncover the map as you go".
    static func setUncoverAsYouGo(_ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: Key.uncoverAsYouGo)
    }

    /// Whether the low-power Always mode is on (default off).
    static func alwaysLowPower(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Key.alwaysLowPower)
    }

    /// Sets the low-power Always mode; for the app's own defaults, its marker too (``backgroundMappingMarked(in:)``).
    static func setAlwaysLowPower(_ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: Key.alwaysLowPower)
        if defaults === UserDefaults.standard { setBackgroundMarker(on) }
    }

    // MARK: Background mapping's marker (owner 2026-11-09, the locked launch)

    /// The marker's name in Application Support (a frozen token).
    static let backgroundMarkerName = "WorldMapBackground.on"

    /// Where the marker lives: Application Support, or `directory` (tests).
    static func backgroundMarkerURL(in directory: URL? = nil) -> URL? {
        let folder = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return folder?.appendingPathComponent(backgroundMarkerName, isDirectory: false)
    }

    /// Whether background mapping's marker is there: an empty file that mirrors the switch, so a launch the locked
    /// phone refuses (iOS relaunching a closed Fernlet for a fence, a significant change or a Focus filter) can still
    /// tell background mapping is on and start the map's location (`WorldLockedMapping`). Being there is readable
    /// whatever the lock; the file holds nothing.
    static func backgroundMappingMarked(in directory: URL? = nil) -> Bool {
        guard let url = backgroundMarkerURL(in: directory) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Writes the marker to match the switch in the app's own defaults (a launch the phone allowed reads the switch
    /// itself, so an install from before the marker gets one).
    static func syncBackgroundMarker() {
        setBackgroundMarker(alwaysLowPower())
    }

    /// Puts the marker in place (readable after the first unlock, never backed up) or removes it, in `directory` when
    /// given; a failure is logged and leaves things as they were.
    static func setBackgroundMarker(_ on: Bool, in directory: URL? = nil) {
        guard let url = backgroundMarkerURL(in: directory) else { return }
        let files = FileManager.default
        do {
            guard on else {
                if files.fileExists(atPath: url.path) { try files.removeItem(at: url) }
                return
            }
            guard !files.fileExists(atPath: url.path) else { return }
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var marked = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try marked.setResourceValues(values)
        } catch {
            FernletAuditLog.log("worldMap.backgroundMarker.failed")
        }
    }

    /// Whether a finished walk keeps its line on this iPhone (default on).
    static func saveNewRoutes(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: Key.saveNewRoutes) != nil else { return true }
        return defaults.bool(forKey: Key.saveNewRoutes)
    }

    /// Sets "Save new routes".
    static func setSaveNewRoutes(_ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: Key.saveNewRoutes)
    }

    /// Whether the map draws worn paths and frequent roads (default on; owner 2026-11-15, call 5). Display only: off
    /// hides them on Home, Your world and the map widget, and the saved trails draw whole again; nothing is deleted.
    static func showWornPaths(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: Key.showWornPaths) != nil else { return true }
        return defaults.bool(forKey: Key.showWornPaths)
    }

    /// Sets "Show worn paths".
    static func setShowWornPaths(_ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: Key.showWornPaths)
    }

    /// The answer to "Remember where your workout spaces are?": nil until it has been asked.
    static func rememberSpaces(in defaults: UserDefaults = .standard) -> Bool? {
        guard defaults.object(forKey: Key.rememberSpaces) != nil else { return nil }
        return defaults.bool(forKey: Key.rememberSpaces)
    }

    /// Records the answer to "Remember where your workout spaces are?".
    static func setRememberSpaces(_ yes: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(yes, forKey: Key.rememberSpaces)
    }

    /// Removes every setting (the delete funnel), so the next launch starts from the defaults.
    static func clearAll(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: Key.uncoverAsYouGo)
        defaults.removeObject(forKey: Key.alwaysLowPower)
        defaults.removeObject(forKey: Key.saveNewRoutes)
        defaults.removeObject(forKey: Key.showWornPaths)
        defaults.removeObject(forKey: Key.trackerDiary)
        defaults.removeObject(forKey: Key.rememberSpaces)
        defaults.removeObject(forKey: Key.remembersPlaces)
        defaults.removeObject(forKey: Key.remembersEatingOut)
        defaults.removeObject(forKey: Key.locationIntroAnswered)
        defaults.removeObject(forKey: Key.companionHintShown)
        defaults.removeObject(forKey: Key.logBikeRides)
        defaults.removeObject(forKey: Key.bikeRidesCheckedThrough)
        defaults.removeObject(forKey: Key.airportsAndFlights)
        defaults.removeObject(forKey: Key.flightsFromCalendar)
        defaults.removeObject(forKey: Key.calendarFlightsUpgraded)
        defaults.removeObject(forKey: Key.carBook)
        defaults.removeObject(forKey: Key.carTagSalt)
        defaults.removeObject(forKey: Key.livePlanes)
        defaults.removeObject(forKey: Key.livePlanesDisclosed)
        defaults.removeObject(forKey: Key.livePlanesDay)
        defaults.removeObject(forKey: Key.livePlanesUsed)
        defaults.removeObject(forKey: Key.livePlanesRestUntil)
        defaults.removeObject(forKey: Key.livePlanesStrikes)
        defaults.removeObject(forKey: Key.lastHomeSky)
        defaults.removeObject(forKey: Key.mapsChoice)
        guard defaults === UserDefaults.standard else { return }
        setBackgroundMarker(false)
        WorldCarFile.production().remove()
    }
}
