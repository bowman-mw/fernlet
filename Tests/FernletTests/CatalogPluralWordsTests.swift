import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet

/// The counts whose one-thing wording the code used to pick with `count == 1`, and the catalog now picks (2026-12-19).
///
/// The words on screen did not change, so each line is pinned whole, at 0, 1 and several, in every language the app ships
/// (es-419 reads Mexico's copy). They are read from the built bundles, as the app and the widgets read them, so a plural
/// form the catalog's compiler drops or misreads fails here too. `LocalizationBoundaryTests` (I4) holds the catalogs.
@MainActor
struct CatalogPluralWordsTests {
    /// One counted line: its key, what follows the count in its arguments, and how one and several read. `#` is the count.
    struct Line: Sendable, CustomTestStringConvertible {
        var bundle = Home.app
        let key: String
        var before: String?
        var after: After = .nothing
        let english: Forms, spain: Forms
        /// nil when Mexico says what Spain says.
        var mexico: Forms?
        var testDescription: String { key }
    }

    /// How a line reads with one thing, and with any other number of them.
    struct Forms: Sendable {
        let one: String, other: String
        init(_ one: String, _ other: String) { (self.one, self.other) = (one, other) }
    }

    /// The argument after the count.
    enum After: Sendable { case nothing, number(Int), text(String) }

    /// The bundle a line's catalog is built into.
    enum Home: Sendable { case app, lockUI, widgets }

    nonisolated static let lines: [Line] = [
        Line(key: "%lld bottles", english: Forms("1 bottle", "# bottles"), spain: Forms("1 botella", "# botellas")),
        Line(key: "%lld bottles · %lld oz", after: .number(16),
             english: Forms("1 bottle · 16 oz", "# bottles · 16 oz"), spain: Forms("1 botella · 16 oz", "# botellas · 16 oz")),
        Line(key: "%lld countries", english: Forms("1 country", "# countries"), spain: Forms("1 país", "# países")),
        Line(key: "%lld layovers", english: Forms("1 layover", "# layovers"), spain: Forms("1 escala", "# escalas")),
        Line(key: "%lld exercises · ~%lld min", after: .number(45),
             english: Forms("1 exercise · ~45 min", "# exercises · ~45 min"),
             spain: Forms("1 ejercicio · ~45 min", "# ejercicios · ~45 min")),
        Line(key: "%lld meals added to this day.",
             english: Forms("Meal added to this day.", "# meals added to this day."),
             spain: Forms("Comida añadida a este día.", "# comidas añadidas a este día."),
             mexico: Forms("Comida agregada a este día.", "# comidas agregadas a este día.")),
        Line(key: "%lld meals logged. Undo is at the bottom of the screen.",
             english: Forms("Meal logged. Undo is at the bottom of the screen.", "# meals logged. Undo is at the bottom of the screen."),
             spain: Forms("Comida registrada. El botón Deshacer está en la parte inferior de la pantalla.",
                          "# comidas registradas. El botón Deshacer está en la parte inferior de la pantalla.")),
        Line(key: "%lld meals removed.", english: Forms("Meal removed.", "# meals removed."),
             spain: Forms("Se ha quitado la comida.", "Se han quitado # comidas."),
             mexico: Forms("Se quitó la comida.", "Se quitaron # comidas.")),
        Line(key: "%lld photos", english: Forms("1 photo", "# photos"), spain: Forms("1 foto", "# fotos")),
        Line(key: "%lld photos from today appear tonight, after %@ goes to sleep.", after: .text("Maple"),
             english: Forms("1 photo from today appears tonight, after Maple goes to sleep.",
                            "# photos from today appear tonight, after Maple goes to sleep."),
             spain: Forms("1 foto de hoy aparece esta noche, cuando Maple se duerma.",
                          "# fotos de hoy aparecen esta noche, cuando Maple se duerma.")),
        Line(key: "Just you, %lld photos from today. They appear tonight.",
             english: Forms("Just you, 1 photo from today. It appears tonight.", "Just you, # photos from today. They appear tonight."),
             spain: Forms("Solo tú, 1 foto de hoy. Aparece esta noche.", "Solo tú, # fotos de hoy. Aparecen esta noche.")),
        Line(key: "%lld spaces saved.", english: Forms("One space saved.", "# spaces saved."),
             spain: Forms("Un espacio guardado.", "# espacios guardados.")),
        Line(key: "Logged %lld times · first on %@", after: .text("2/3/26"),
             english: Forms("Logged once", "Logged # times · first on 2/3/26"),
             spain: Forms("Registrado una vez", "Registrado # veces · desde el 2/3/26")),
        Line(key: "This deletes the location and the %lld pieces of equipment you picked for it. Your logged workouts are not affected.",
             english: Forms("This deletes the location and the 1 piece of equipment you picked for it. Your logged workouts are not affected.",
                            "This deletes the location and the # pieces of equipment you picked for it. Your logged workouts are not affected."),
             spain: Forms("Esto elimina el lugar y el único elemento de equipo que elegiste para él. Tus entrenamientos registrados no se ven afectados.",
                          "Esto elimina el lugar y los # elementos de equipo que elegiste para él. Tus entrenamientos registrados no se ven afectados.")),
        Line(key: "worldView.cities", english: Forms("1 city", "# cities"), spain: Forms("1 ciudad", "# ciudades")),
        Line(key: "worldView.countries", english: Forms("1 country", "# countries"), spain: Forms("1 país", "# países")),
        Line(key: "worldView.marker.spoken", before: "Seattle",
             english: Forms("Seattle and 1 more city", "Seattle and # more cities"),
             spain: Forms("Seattle y 1 ciudad más", "Seattle y # ciudades más")),
        Line(key: "worldView.flights.count", english: Forms("1 flight", "# flights"), spain: Forms("1 vuelo", "# vuelos")),
        Line(key: "worldView.airports.count", english: Forms("1 airport", "# airports"), spain: Forms("1 aeropuerto", "# aeropuertos")),
        Line(bundle: .widgets, key: "widget.drive.spoken.tiles",
             english: Forms("1 new tile", "# new tiles"), spain: Forms("1 casilla nueva", "# casillas nuevas")),
        Line(bundle: .lockUI, key: "lock.unlock.attemptsRemaining",
             english: Forms("1 attempt remaining before lockout", "# attempts remaining before lockout"),
             spain: Forms("Te queda un intento antes del bloqueo temporal", "Te quedan # intentos antes del bloqueo temporal"))
    ]

    @Test(arguments: lines)
    func oneAndSeveralReadAsBefore(line: Line) throws {
        let mexico = line.mexico ?? line.spain
        for (language, forms) in [("en", line.english), ("es", line.spain), ("es-MX", mexico), ("es-419", mexico)] {
            let format = try Self.format(line.key, in: line.bundle, language: language)
            for count in [0, 1, 2, 5, 12] {
                var arguments: [any CVarArg] = [count]
                if let before = line.before { arguments.insert(before, at: 0) }
                switch line.after {
                case .nothing: break
                case .number(let number): arguments.append(number)
                case .text(let text): arguments.append(text)
                }
                let drawn = String(format: format, locale: Locale(identifier: language), arguments: arguments)
                let expected = count == 1 ? forms.one : forms.other.replacingOccurrences(of: "#", with: "\(count)")
                #expect(drawn == expected, "\(language), \(count)")
            }
        }
    }

    /// The same words through the app's own copy, which reads some of them as Markdown (`AddressedCopy`).
    @Test func theAppsCopyPicksTheForm() {
        #expect(WorldViewCopy.found(cities: 1, countries: 1) == "1 city, 1 country found")
        #expect(WorldViewCopy.found(cities: 0, countries: 4) == "0 cities, 4 countries found")
        #expect(WorldViewCopy.clusterSpoken(name: "St. Paul", others: 1) == "St. Paul and 1 more city")
        #expect(WorldViewCopy.clusterSpoken(name: "St. Paul", others: 2) == "St. Paul and 2 more cities")
        #expect(WorldFlightCopy.plate(airports: 1, flights: 1) == "1 airport · 1 flight")
        #expect(WorldFlightCopy.plate(airports: 6, flights: 0) == "6 airports · 0 flights")
        #expect([0, 1, 3].map { String(localized: PassportPageCopy.layovers($0)) } == ["0 layovers", "1 layover", "3 layovers"])
        #expect([0, 1, 6].map { String(localized: PassportPageCopy.countriesFound($0)) } == ["0 countries", "1 country", "6 countries"])
        #expect([1, 3].map { String(localized: TaskConfirmation.mealLogged(count: $0).sentence) }
            == ["Meal logged. Undo is at the bottom of the screen.", "3 meals logged. Undo is at the bottom of the screen."])
        #expect([1, 3].map { String(localized: TaskConfirmation.mealUndone(count: $0).sentence) } == ["Meal removed.", "3 meals removed."])
    }

    /// The format a built bundle holds for `key` in `language`.
    private static func format(_ key: String, in home: Home, language: String) throws -> String {
        let url = switch home {
        case .app: Bundle.main.bundleURL
        case .lockUI: try #require(Bundle.main.url(forResource: "FernletKit_FernletLockUI", withExtension: "bundle"))
        case .widgets: try #require(Bundle.main.builtInPlugInsURL).appendingPathComponent("FernletWidgets.appex")
        }
        let table = try #require(Bundle(url: url.appendingPathComponent("\(language).lproj")), "no \(language).lproj in \(url.lastPathComponent)")
        let format = table.localizedString(forKey: key, value: "missing", table: nil)
        try #require(format != "missing", "\(key) has no \(language) entry in \(url.lastPathComponent)")
        return format
    }
}
