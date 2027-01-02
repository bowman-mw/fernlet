import Foundation
import Testing

/// The walls round the Apple Watch's offline topographic map (watch plan step 10c, build step 12, "Words and walls"):
/// every line the work shows is in every language the app ships, with the Spanish the owner approved; one door leads
/// to the map host and the watch has none; the passport reads no square; and the switch cannot go on in a shipping
/// build before the privacy policy says how large a square is.
///
/// A grep wall, like `WorldHeightsWallTests`: it reads the sources, the string catalogs and the documents from the
/// repository, with a floor on what it found, so a moved file fails here instead of passing with nothing read. The
/// keys and files are found by their names (`offlineMaps.`, `Offline*.swift`, `WatchTopo*.swift`), so a screen added
/// later (Add a place) is held to the same rules without a change here.
struct WatchTopoWallTests {
    private static let spanish = ["es", "es-MX", "es-419"]
    private static let drafts = ["de", "fr-CA", "pt-BR", "vi", "zh-Hans"]

    /// One key's wording by language, and how each is marked.
    private struct Line {
        var values: [String: String] = [:]
        var states: [String: String] = [:]
    }

    /// The lines of a string catalog whose key starts with `prefix`.
    private static func lines(in path: String, prefix: String) throws -> [String: Line] {
        let data = try Data(contentsOf: RepoRoot.url(path))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        var found: [String: Line] = [:]
        for (key, entry) in strings where key.hasPrefix(prefix) {
            var line = Line()
            for (language, unit) in entry["localizations"] as? [String: [String: Any]] ?? [:] {
                guard let string = unit["stringUnit"] as? [String: String] else { continue }
                line.values[language] = string["value"]
                line.states[language] = string["state"]
            }
            found[key] = line
        }
        return found
    }

    /// What a line puts values into, in order of appearance, sorted: "%@", "%1$@".
    private static func placeholders(_ text: String) throws -> [String] {
        let pattern = try NSRegularExpression(pattern: #"%(\d+\$)?(@|lld|ld|d|f)"#)
        let whole = NSRange(text.startIndex..., in: text)
        return pattern.matches(in: text, range: whole).compactMap { Range($0.range, in: text).map { String(text[$0]) } }.sorted()
    }

    /// Holds one line to the rule for every language: Spanish approved (marked translated) in Spain's and Mexico's
    /// copies, Latin America's a copy of Mexico's, a wording in each of the five newer languages, and every wording
    /// with the values the English has.
    private static func check(_ key: String, _ line: Line, english: String) throws {
        for language in spanish {
            #expect(line.states[language] == "translated", "\(key) is not marked translated in \(language)")
        }
        #expect(line.values["es-419"] == line.values["es-MX"], "\(key): Latin America's copy is not Mexico's")
        let wanted = try placeholders(english)
        for language in spanish + drafts {
            let value = try #require(line.values[language], "\(key) has no \(language)")
            #expect(!value.isEmpty, "\(key) is empty in \(language)")
            #expect(try placeholders(value) == wanted, "\(key) takes other values in \(language)")
        }
    }

    /// Every line of the Offline maps page, and of any screen under it, is in all eight languages.
    @Test func everyOfflineMapsLineIsInEveryLanguage() throws {
        let lines = try Self.lines(in: "App/Fernlet/Localizable.xcstrings", prefix: "offlineMaps.")
        #expect(lines.count >= 32, "the Offline maps lines moved: found \(lines.keys.sorted())")
        for (key, line) in lines {
            try Self.check(key, line, english: try #require(line.values["en"], "\(key) has no English"))
        }
    }

    /// The Spanish the owner approved with the drawings (2026-12-29) and with the page (2027-01-01), word for word:
    /// Spain's, then Mexico's.
    private static let approved: [String: (spain: String, mexico: String)] = [
        "offlineMaps.title": ("Mapas sin conexión", "Mapas sin conexión"),
        "offlineMaps.trail": ("Mapas de senderos para el Apple Watch", "Mapas de senderos para el Apple Watch"),
        "offlineMaps.automatic": ("Cerca de casa y en viajes", "Cerca de casa y en viajes"),
        "offlineMaps.automatic.detail": ("Los mapas de senderos llegan solos.", "Los mapas de senderos llegan solos."),
        "offlineMaps.note": (
            "Mapas de senderos para tu Apple Watch, para los lugares donde piensas hacer senderismo. Cada uno se queda hasta que lo elimines. La lista se queda en este iPhone.",
            "Mapas de senderos para tu Apple Watch, para los lugares donde piensas ir de caminata. Cada uno se queda hasta que lo elimines. La lista se queda en este iPhone."),
        "offlineMaps.note.off": (
            "Activa Descargar mapas para añadir un lugar. Los mapas de senderos que ya están aquí siguen funcionando en tu reloj.",
            "Activa Descargar mapas para agregar un lugar. Los mapas de senderos que ya están aquí siguen funcionando en tu reloj."),
        "offlineMaps.here": ("En este iPhone", "En este iPhone"),
        "offlineMaps.world": ("Mapa del mundo", "Mapa del mundo"),
        "offlineMaps.downloading": ("Descargando, %1$@ de %2$@", "Descargando, %1$@ de %2$@"),
        "offlineMaps.waiting": ("Esperando conexión", "Esperando conexión"),
        "offlineMaps.failed": ("No se ha podido descargar", "No se pudo descargar"),
        "offlineMaps.retry": ("Reintentar", "Reintentar"),
        "offlineMaps.delete.question": ("¿Eliminar el mapa de senderos de %@?", "¿Eliminar el mapa de senderos de %@?"),
        "offlineMaps.delete.detail": (
            "Tu reloj no lo tendrá en tu próxima ruta allí. Puedes volver a añadirlo.",
            "Tu reloj no lo tendrá en tu próxima caminata allí. Puedes volver a agregarlo."),
        "offlineMaps.delete.confirm": ("Eliminar mapa", "Eliminar mapa"),
        "offlineMaps.delete.keep": ("Conservar mapa", "Conservar mapa"),
        "offlineMaps.deleteAll.detail": (
            "Se eliminan los mapas de este iPhone y los lugares que has añadido. Con Descargar mapas activado, los mapas vuelven a llegar a medida que los necesites.",
            "Se eliminan los mapas de este iPhone y los lugares que agregaste. Con Descargar mapas activado, los mapas vuelven a llegar a medida que los necesites."),
        "offlineMaps.delete.label": ("Eliminar el mapa de senderos de %@", "Eliminar el mapa de senderos de %@"),
        "offlineMaps.row.value": ("%@ en este iPhone", "%@ en este iPhone"),
        // Add a place: nine approved with the drawings, four (checking, the two search lines, the map's name) on 2027-01-01.
        "offlineMaps.add": ("Añadir un lugar", "Agregar un lugar"),
        "offlineMaps.add.search": ("Busca un lugar", "Busca un lugar"),
        "offlineMaps.add.move": (
            "Mueve el mapa bajo el pin. No se descarga nada hasta que toques Descargar.",
            "Mueve el mapa bajo el pin. No se descarga nada hasta que toques Descargar."),
        "offlineMaps.add.drop": ("Poner un pin aquí", "Poner un pin aquí"),
        "offlineMaps.add.covers": ("El mapa de senderos cubre la zona marcada.", "El mapa de senderos cubre la zona marcada."),
        "offlineMaps.add.download": ("Descargar %@", "Descargar %@"),
        "offlineMaps.add.none": ("Aquí no hay mapa de senderos", "Aquí no hay mapa de senderos"),
        "offlineMaps.add.none.detail": (
            "OpenStreetMap no muestra senderos cerca de este lugar, así que no hay nada que descargar.",
            "OpenStreetMap no muestra senderos cerca de este lugar, así que no hay nada que descargar."),
        "offlineMaps.add.other": ("Elegir otro lugar", "Elegir otro lugar"),
        "offlineMaps.add.checking": ("Comprobando este lugar", "Revisando este lugar"),
        "offlineMaps.add.search.none": ("No se han encontrado lugares", "No se encontraron lugares"),
        "offlineMaps.add.search.failed": ("No se ha podido buscar", "No se pudo buscar"),
        "offlineMaps.add.map.label": (
            "Mapa. Muévelo para poner el pin en un lugar, o busca uno.",
            "Mapa. Muévelo para poner el pin en un lugar, o busca uno.")
    ]

    /// The approved Spanish of the Offline maps page and of Add a place stands as approved, and no line of theirs is
    /// without an approved wording here.
    @Test func theOfflineMapsPageReadsItsApprovedSpanish() throws {
        let lines = try Self.lines(in: "App/Fernlet/Localizable.xcstrings", prefix: "offlineMaps.")
        #expect(Set(lines.keys) == Set(Self.approved.keys), "a line was added or removed without its approved Spanish")
        for (key, words) in Self.approved {
            let line = try #require(lines[key], "\(key) is not in the catalog")
            #expect(line.values["es"] == words.spain, "\(key) reads differently in es")
            #expect(line.values["es-MX"] == words.mexico, "\(key) reads differently in es-MX")
        }
    }

    /// The one line the topographic map added on the watch, VoiceOver's name for the mountain button, is in all eight
    /// languages with its approved Spanish. Names on the map are data, heights are numbers in the person's own
    /// format, and the credit is names (`WatchTopoRules.credit(for:)`): none of those is a catalog line.
    @Test func theMountainButtonsNameIsInEveryLanguage() throws {
        let lines = try Self.lines(in: "App/FernletWatch/Localizable.xcstrings", prefix: "Topographic map")
        let line = try #require(lines["Topographic map"], "the mountain button's name is not in the watch's catalog")
        try Self.check("Topographic map", line, english: "Topographic map")
        for language in Self.spanish { #expect(line.values[language] == "Mapa topográfico") }
        let words = try RepoRoot.source("App/FernletWatch/WatchWords.swift")
        #expect(words.contains(#"LocalizedStringResource("Topographic map", comment:"#))
    }

    /// Swift files straight under `folder` whose name starts with `prefix`, with their text.
    private static func sources(in folder: String, prefix: String) throws -> [String: String] {
        let names = try FileManager.default.contentsOfDirectory(atPath: RepoRoot.url(folder).path)
        var found: [String: String] = [:]
        for name in names where name.hasPrefix(prefix) && name.hasSuffix(".swift") {
            found[name] = try RepoRoot.source("\(folder)/\(name)")
        }
        return found
    }

    /// Every Swift file under `folder`, by its path from the repository's root. Bounded by the folder's own size.
    private static func allSources(under folder: String) throws -> [String: String] {
        let root = RepoRoot.url(folder)
        let walker = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var found: [String: String] = [:]
        for case let url as URL in walker where url.pathExtension == "swift" {
            found[folder + String(url.path.dropFirst(root.path.count))] = try String(contentsOf: url, encoding: .utf8)
        }
        return found
    }

    /// One door to the map host: the client is made in the two keepers and nowhere else in the iPhone app, and the
    /// page, the list of added places, the cutter and the sender name neither it nor a session.
    @Test func onlyTheKeepersReachTheMapHost() throws {
        let app = try Self.allSources(under: "App/Fernlet")
        #expect(app.count > 300, "the iPhone app's sources moved: found \(app.count)")
        let makers = app.filter { $0.value.contains("MapStoreClient(choice:") }.keys.sorted()
        #expect(makers == ["App/Fernlet/World/MapStore/MapStoreKeeper.swift", "App/Fernlet/World/MapStore/MapStoreTopoKeeper.swift"])

        var quiet = try Self.sources(in: "App/Fernlet/World/Settings", prefix: "Offline")
        #expect(quiet.count >= 5, "the Offline maps page's sources moved: found \(quiet.keys.sorted())")
        quiet["OfflinePlaces.swift"] = try RepoRoot.source("App/Fernlet/World/MapStore/OfflinePlaces.swift")
        quiet["WatchTopoCutter.swift"] = try RepoRoot.source("App/Fernlet/World/MapStore/WatchTopoCutter.swift")
        quiet["FernletStore+WatchTopo.swift"] = try RepoRoot.source("App/Fernlet/FernletStore+WatchTopo.swift")
        for (name, source) in quiet {
            #expect(source.count > 500, "\(name) is all but empty")
            for word in ["MapStoreClient", "URLSession", "EphemeralWebSession", "AssetPackManager"] {
                #expect(!source.contains(word), "\(name) names \(word)")
            }
        }
    }

    /// The watch draws what the iPhone sent and asks nobody for a square: its topographic sources name no host, no
    /// edition, no pack and no address. (`WatchBoundaryTests` holds every watch source to no session and no connection.)
    @Test func theWatchAsksNobodyForItsMap() throws {
        let sources = try Self.sources(in: "App/FernletWatch", prefix: "WatchTopo")
        #expect(sources.count >= 10, "the watch's topographic sources moved: found \(sources.keys.sorted())")
        for (name, source) in sources {
            for word in ["maps.fernlet.com", "MapStoreClient", "MapStoreEdition", "MapStoreTopoEdition", "AssetPack", "URL(string", "https://"] {
                #expect(!source.contains(word), "\(name) names \(word)")
            }
        }
    }

    /// Stamps and flights never come from a downloaded square: no passport source names a type of the topographic
    /// files. (`WorldHeightsWallTests` holds the same for heights, peaks, parks and trails.)
    @Test func thePassportReadsNoTopographicSquare() throws {
        let passport = try Self.sources(in: "FernletKit/Sources/WorldMapStore", prefix: "Passport")
        #expect(passport.count >= 6, "the passport's sources moved: found \(passport.keys.sorted())")
        for (name, source) in passport {
            for word in ["WorldTopo", "MapStoreTopoEdition", "Layer.topo"] { #expect(!source.contains(word), "\(name) names \(word)") }
        }
    }

    /// The list of added places stays with the maps on this iPhone: only the map store and the Offline maps screens
    /// name it, so nothing that syncs, exports or backs up can carry it.
    @Test func addedPlacesAreNamedOnlyByTheMapStoreAndItsScreens() throws {
        let namers = try Self.allSources(under: "App/Fernlet").filter { $0.value.contains("OfflinePlace") }.keys
        #expect(namers.count >= 4, "the added places moved: found \(namers.sorted())")
        for path in namers {
            let isMapStore = path.hasPrefix("App/Fernlet/World/MapStore/")
            let isScreen = path.hasPrefix("App/Fernlet/World/Settings/Offline")
            #expect(isMapStore || isScreen, "\(path) names the added places")
        }
        let kit = try Self.allSources(under: "FernletKit/Sources").filter { $0.value.contains("OfflinePlace") }.keys
        #expect(kit.isEmpty, "a module names the added places: \(kit.sorted())")
    }

    /// The No-Tracking Wall says what the topographic squares tell the host: their size, that the iPhone asks and
    /// never the watch, the added places, and the switch.
    @Test func theNoTrackingWallDescribesTheSquares() throws {
        let wall = try RepoRoot.source("Docs/No-Tracking-Wall.md")
        let row = try #require(wall.split(separator: "\n").first { $0.hasPrefix("| `maps.fernlet.com` |") }, "the map host's row is gone")
        for words in ["**Topographic squares**", "about 110 km from north to south", "the iPhone asks for them, never the watch",
                      "this is no decoy", "within 10 km of each place", "never by moving the map", "`OfflinePlaceBook`",
                      "an address which asks in that folder has a Fernlet watch app", "`WatchTopoFeature`", "`topo-edition`"] {
            #expect(row.contains(words), "the map host's row no longer says: \(words)")
        }
        #expect(wall.contains("A topographic square (asked for by shipping builds since 2027-01-01) says more: it is about 110 km"))
        // Add a place asks Apple, not the map host: item 8 of the Apple Maps row.
        let apple = try #require(wall.split(separator: "\n").first { $0.hasPrefix("| **Apple Maps (MapKit)**") }, "Apple Maps' row is gone")
        for words in ["**(8) Add a place**", "only where `WatchTopoFeature` is on, and never in a decoy", "Typing alone sends nothing",
                      "this screen does not read location", "without Fernlet's fog", "nothing is asked of the map host until Download"] {
            #expect(apple.contains(words), "Apple Maps' row no longer says: \(words)")
        }
    }

    /// The switch is on in shipping builds since 2027-01-01, and it could not go on before the words did: the privacy policy's three
    /// copies say a region is about 550 km from north to south, and a topographic square is about 110 km (watch plan,
    /// section 4). Turning the switch on while a copy does not say "110 km" fails here. Since 2027-01-01 all three
    /// copies say it, with the sentence the owner approved for Add a place's search, and both stay.
    @Test func theSwitchWaitsForThePrivacyPolicy() throws {
        let feature = try RepoRoot.source("App/Fernlet/World/MapStore/WatchTopoFeature.swift")
        #expect(feature.contains("static var isOn: Bool { isOnInShippingBuilds }"), "a Release build no longer reads the one constant")
        let isOff = feature.contains("static let isOnInShippingBuilds = false\n")
        #expect(isOff || feature.contains("static let isOnInShippingBuilds = true\n"), "the switch's constant moved")
        for path in ["App/Fernlet/PrivacyPolicyView.swift", "Docs/Privacy-Policy.md", "Site/privacy/index.html"] {
            let policy = try RepoRoot.source(path)
            #expect(policy.contains("550 km"), "\(path) no longer says how large a region is")
            #expect(isOff || policy.contains("110 km"), "\(path) must say a topographic square is about 110 km before the switch goes on")
            // In since 2027-01-01, whatever the switch says: Add a place sends Apple the words a person searches for.
            #expect(policy.contains("the words you type go to Apple Maps when you tap Search"),
                    "\(path) lost the approved sentence on searching for a place")
        }
    }
}
