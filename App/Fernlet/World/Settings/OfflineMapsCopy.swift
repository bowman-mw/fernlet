import Foundation

/// The words of Settings › Home map › Offline maps and its Add a place screen (watch plan step 10c, build step 10). All
/// but the ones marked otherwise are the owner's, approved with the drawings on 2026-12-29 (build step 6), English and
/// Spanish.
nonisolated enum OfflineMapsCopy {
    /// The page's name, and its row on Home map.
    static let title = LocalizedStringResource("offlineMaps.title", defaultValue: "Offline maps",
                                               comment: "Settings, Home map: the row and page that hold downloaded maps")
    /// The section of the Apple Watch's trail maps, and its line under "On this iPhone".
    static let trail = LocalizedStringResource("offlineMaps.trail", defaultValue: "Trail maps for Apple Watch",
                                               comment: "Offline maps: the section of topographic maps kept for the Apple Watch, and their storage line")
    /// The row of trail maps nobody added by hand.
    static let automatic = LocalizedStringResource("offlineMaps.automatic", defaultValue: "Near home and on trips",
                                                   comment: "Offline maps: the row for trail maps downloaded by themselves, round home and trips")
    /// What that row means.
    static let automaticDetail = LocalizedStringResource("offlineMaps.automatic.detail", defaultValue: "Trail maps come by themselves.",
                                                         comment: "Offline maps: under 'Near home and on trips'")
    /// Under the section while downloads are on.
    static let note = LocalizedStringResource(
        "offlineMaps.note",
        defaultValue: "Trail maps for your Apple Watch, for places you plan to hike. Each stays until you delete it. The list stays on this iPhone.",
        comment: "Offline maps: the note under the trail maps section")
    /// Under the section while downloads are off.
    static let offNote = LocalizedStringResource(
        "offlineMaps.note.off",
        defaultValue: "Turn on Download maps to add a place. Trail maps already here still work on your watch.",
        comment: "Offline maps: the note under the trail maps section while the Download maps switch is off. 'Download maps' is the switch's name")
    /// The storage section.
    static let onThisPhone = LocalizedStringResource("offlineMaps.here", defaultValue: "On this iPhone",
                                                     comment: "Offline maps: the section that says how much room the maps take")
    /// The World map's regions and land files.
    static let world = LocalizedStringResource("offlineMaps.world", defaultValue: "World map",
                                               comment: "Offline maps: the storage line of the World map's downloaded regions")
    /// A place still waiting for a connection.
    static let waiting = LocalizedStringResource("offlineMaps.waiting", defaultValue: "Waiting for a connection",
                                                 comment: "Offline maps: a place whose trail map can't download without a connection")
    /// A place whose download failed.
    static let failed = LocalizedStringResource("offlineMaps.failed", defaultValue: "Couldn't download",
                                                comment: "Offline maps: a place whose trail map failed to download")
    /// Asks again after a failed download.
    static let retry = LocalizedStringResource("offlineMaps.retry", defaultValue: "Try again",
                                               comment: "Offline maps: the button beside a failed download")
    /// What deleting one place's map means.
    static let deleteDetail = LocalizedStringResource(
        "offlineMaps.delete.detail", defaultValue: "Your watch won't have it for your next hike there. You can add it again.",
        comment: "Offline maps: the message under 'Delete the trail map for …?'")
    /// Deletes one place's map.
    static let deleteMap = LocalizedStringResource("offlineMaps.delete.confirm", defaultValue: "Delete map",
                                                   comment: "Offline maps: the button that deletes one place's trail map")
    /// Keeps it.
    static let keepMap = LocalizedStringResource("offlineMaps.delete.keep", defaultValue: "Keep map",
                                                 comment: "Offline maps: the button that keeps one place's trail map")
    /// Approved by the owner 2027-01-01: what "Delete maps" on this page takes.
    static let deleteAllDetail = LocalizedStringResource(
        "offlineMaps.deleteAll.detail",
        defaultValue: "This deletes the maps on this iPhone and the places you added. With Download maps on, maps come again as you need them.",
        comment: "Offline maps: the message under 'Delete downloaded maps?' when asked from this page. 'Download maps' is the switch's name")

    // MARK: Add a place

    /// The row that opens the Add a place screen, and the screen's name.
    static let add = LocalizedStringResource("offlineMaps.add", defaultValue: "Add a place",
                                             comment: "Offline maps: the row and screen where a place is added, so its trail map downloads for the Apple Watch")
    /// The search field's prompt.
    static let search = LocalizedStringResource("offlineMaps.add.search", defaultValue: "Search for a place",
                                                comment: "Add a place: the prompt in the search field over the map")
    /// Under the map before a pin is dropped.
    static let move = LocalizedStringResource(
        "offlineMaps.add.move", defaultValue: "Move the map under the pin. Nothing downloads until you tap Download.",
        comment: "Add a place: the line under the map before a pin is dropped. 'Download' is the button that comes next")
    /// Picks the place under the pin.
    static let dropPin = LocalizedStringResource("offlineMaps.add.drop", defaultValue: "Drop a pin here",
                                                 comment: "Add a place: the button that picks the place under the pin in the middle of the map")
    /// Under the name once the area is outlined.
    static let covers = LocalizedStringResource("offlineMaps.add.covers", defaultValue: "The trail map covers the outlined area.",
                                                comment: "Add a place: under the place's name, once the squares the trail map covers are outlined on the map")
    /// A place the edition has no square for.
    static let noMap = LocalizedStringResource("offlineMaps.add.none", defaultValue: "No trail map here",
                                               comment: "Add a place: the heading when there is no trail map for the place under the pin")
    /// Why there is none.
    static let noMapDetail = LocalizedStringResource(
        "offlineMaps.add.none.detail",
        defaultValue: "OpenStreetMap shows no hiking trails near this place, so there is nothing to download.",
        comment: "Add a place: under 'No trail map here'. OpenStreetMap is a name and is not translated")
    /// Back to moving the map.
    static let another = LocalizedStringResource("offlineMaps.add.other", defaultValue: "Choose another place",
                                                 comment: "Add a place: the button under 'No trail map here'")
    /// Approved by the owner 2027-01-01: while the edition is read for the place under the pin.
    static let checking = LocalizedStringResource("offlineMaps.add.checking", defaultValue: "Checking this place",
                                                  comment: "Add a place: shown for a moment after a pin is dropped, while Fernlet looks up whether a trail map exists there")
    /// Approved by the owner 2027-01-01: a search that found nothing.
    static let searchNone = LocalizedStringResource("offlineMaps.add.search.none", defaultValue: "No places found",
                                                    comment: "Add a place: under the search field when the search found no place")
    /// Approved by the owner 2027-01-01: a search that got no answer.
    static let searchFailed = LocalizedStringResource("offlineMaps.add.search.failed", defaultValue: "Couldn't search",
                                                      comment: "Add a place: under the search field when the search got no answer, for example without a connection")
    /// Approved by the owner 2027-01-01: VoiceOver's name for the map.
    static let mapLabel = LocalizedStringResource(
        "offlineMaps.add.map.label", defaultValue: "Map. Move it to put the pin on a place, or search for one.",
        comment: "Add a place, VoiceOver: the map with a pin fixed in its middle")

    /// The button that adds the place: "Download 5.3 MB".
    static func download(_ size: String) -> LocalizedStringResource {
        LocalizedStringResource("offlineMaps.add.download", defaultValue: "Download \(size)",
                                comment: "Add a place: the button that downloads the trail map. The size comes with its unit: 'Download 5.3 MB'")
    }

    // MARK: Sizes and questions

    /// A place's download under way: "Downloading, 1.5 of 5.3 MB".
    static func downloading(done: String, of total: String) -> LocalizedStringResource {
        LocalizedStringResource("offlineMaps.downloading", defaultValue: "Downloading, \(done) of \(total)",
                                comment: "Offline maps: a place's trail map downloading. First the size that arrived, then the whole size with its unit: 'Downloading, 1.5 of 5.3 MB'")
    }

    /// The question before one place's map is deleted.
    static func deleteQuestion(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("offlineMaps.delete.question", defaultValue: "Delete the trail map for \(name)?",
                                comment: "Offline maps: asks before deleting one place's trail map. The name is the place's")
    }

    /// Approved by the owner 2027-01-01: VoiceOver's name for a place's delete button.
    static func deleteLabel(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("offlineMaps.delete.label", defaultValue: "Delete the trail map for \(name)",
                                comment: "Offline maps, VoiceOver: the button that deletes one place's trail map. The name is the place's")
    }

    /// Approved by the owner 2027-01-01: VoiceOver's name for the row that shows all the maps' size, "Offline maps, 26.3 MB".
    static func rowValue(_ size: String) -> LocalizedStringResource {
        LocalizedStringResource("offlineMaps.row.value", defaultValue: "\(size) on this iPhone",
                                comment: "Home map, VoiceOver: the value of the Offline maps row, the room all downloaded maps take: '26.3 MB on this iPhone'")
    }

    /// A size as the page writes it: "5.3 MB", in the person's own number format.
    static func size(_ bytes: Int, locale: Locale = .autoupdatingCurrent) -> String {
        Int64(max(bytes, 0)).formatted(.byteCount(style: .file, spellsOutZero: false).locale(locale))
    }

    /// The two sizes of a download under way in megabytes, the first without its unit: ("1.5", "5.3 MB").
    static func progress(done: Int, of total: Int, locale: Locale = .autoupdatingCurrent) -> (done: String, total: String) {
        let megabytes = { (bytes: Int) in Double(max(bytes, 0)) / 1_000_000 }
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)).locale(locale)
        let whole = Measurement(value: megabytes(max(total, done)), unit: UnitInformationStorage.megabytes)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: number).locale(locale))
        return (megabytes(done).formatted(number), whole)
    }
}
