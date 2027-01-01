import Foundation
import FernletDomainModel
import WorldMapStore

/// The passport's fixed facts about each continent (World-Exploration-Spec §3, the mockup's `CONT` table): its
/// place in the passport's order, the key its stamp's tilt and wear are seeded from, its ink, the box its
/// silhouette is drawn from, and the country count the spec gives it. Display names are ``PassportCopy``'s.
extension AtlasContinent {
    /// The passport's order: the spreads, the progress and the stamp boards (the mockup's `CONT` order).
    nonisolated static let passportOrder: [AtlasContinent] = [.northAmerica, .southAmerica, .europe, .africa, .asia, .oceania,
                                                  .antarctica]

    /// The stamp's seed key, the mockup's own (`na`, `sa`, `eu`, `af`, `as`, `oc`, `an`): a frozen token, never
    /// shown, so a stamp lands at the tilt the approved drawing shows.
    nonisolated var stampKey: String {
        switch self {
        case .northAmerica: "na"
        case .southAmerica: "sa"
        case .europe: "eu"
        case .africa: "af"
        case .asia: "as"
        case .oceania: "oc"
        case .antarctica: "an"
        }
    }

    /// The stamp's ink in light mode (the spec's continent table).
    nonisolated var stampInk: UInt32 {
        switch self {
        case .northAmerica: 0x2F6FA3
        case .southAmerica: 0x2E8B57
        case .europe: 0x7B4BA8
        case .africa: 0xC2662D
        case .asia: 0xB3343A
        case .oceania: 0x1F8A8A
        case .antarctica: 0x5A7FA6
        }
    }

    /// The box the silhouette is drawn from, west, east, south, north in degrees (the mockup's `CONT` boxes); nil
    /// for Antarctica, which is drawn round the pole.
    nonisolated var silhouetteBox: (west: Double, east: Double, south: Double, north: Double)? {
        switch self {
        case .northAmerica: (-170, -15, 8, 84)
        case .southAmerica: (-82, -34, -56, 12)
        case .europe: (-25, 62, 34, 72)
        case .africa: (-18, 52, -35, 38)
        case .asia: (25, 180, -8, 78)
        case .oceania: (110, 180, -48, 0)
        case .antarctica: nil
        }
    }

    /// The silhouette's width in pixels: 22, Antarctica 18 (the mockup's `contStamp`).
    nonisolated var silhouetteWidth: Int { self == .antarctica ? 18 : 22 }

    /// The spec's country count (23, 12, 44, 54, 47, 14 and none: 194 in all, North Korea out). The screens count
    /// from the atlas; this is the fallback with no atlas and what the tests hold the atlas to.
    nonisolated var specCountryTotal: Int {
        switch self {
        case .northAmerica: 23
        case .southAmerica: 12
        case .europe: 44
        case .africa: 54
        case .asia: 47
        case .oceania: 14
        case .antarctica: 0
        }
    }

    /// The continent's name for the screen.
    nonisolated var passportName: LocalizedStringResource {
        switch self {
        case .northAmerica: LocalizedStringResource("North America", comment: "Passport: a continent's name")
        case .southAmerica: LocalizedStringResource("South America", comment: "Passport: a continent's name")
        case .europe: LocalizedStringResource("Europe", comment: "Passport: a continent's name")
        case .africa: LocalizedStringResource("Africa", comment: "Passport: a continent's name")
        case .asia: LocalizedStringResource("Asia", comment: "Passport: a continent's name")
        case .oceania: LocalizedStringResource("Oceania", comment: "Passport: a continent's name")
        case .antarctica: LocalizedStringResource("Antarctica", comment: "Passport: a continent's name")
        }
    }
}

/// The passport's fixed facts about each ocean (the mockup's `OCEAN` table): order, ink and name. Its sign is
/// ``PassportStampArt/oceanSign(_:)``.
extension AtlasOcean {
    /// The passport's order (the mockup's): Pacific, Atlantic, Indian, Southern, Arctic.
    nonisolated static let passportOrder: [AtlasOcean] = [.pacific, .atlantic, .indian, .southern, .arctic]

    /// The stamp's deep-blue ink in light mode (the spec's table; each 5:1 or more on both passport papers).
    nonisolated var stampInk: UInt32 {
        switch self {
        case .pacific: 0x1B3F8B
        case .atlantic: 0x17566F
        case .indian: 0x33409C
        case .southern: 0x24476B
        case .arctic: 0x3B6893
        }
    }

    /// The ocean's name for the screen ("Pacific").
    nonisolated var passportName: LocalizedStringResource {
        switch self {
        case .pacific: LocalizedStringResource("Pacific", comment: "Passport: an ocean's name on its stamp")
        case .atlantic: LocalizedStringResource("Atlantic", comment: "Passport: an ocean's name on its stamp")
        case .indian: LocalizedStringResource("Indian", comment: "Passport: an ocean's name on its stamp")
        case .southern: LocalizedStringResource("Southern", comment: "Passport: an ocean's name on its stamp")
        case .arctic: LocalizedStringResource("Arctic", comment: "Passport: an ocean's name on its stamp")
        }
    }
}

extension AtlasOcean {
    /// The ocean's full name, under its stamp on a page ("Pacific Ocean"; the mockup's caption).
    nonisolated var passportFullName: LocalizedStringResource {
        switch self {
        case .pacific: LocalizedStringResource("Pacific Ocean", comment: "Passport: the name under an ocean's stamp")
        case .atlantic: LocalizedStringResource("Atlantic Ocean", comment: "Passport: the name under an ocean's stamp")
        case .indian: LocalizedStringResource("Indian Ocean", comment: "Passport: the name under an ocean's stamp")
        case .southern: LocalizedStringResource("Southern Ocean", comment: "Passport: the name under an ocean's stamp")
        case .arctic: LocalizedStringResource("Arctic Ocean", comment: "Passport: the name under an ocean's stamp")
        }
    }
}

/// A stamp's date as the passport prints it (World-Passport-Spec §6 and §10): "14 AUG 2026" / "14 AGO 2026" in its
/// date box, and "2 September 2026" / "2 de septiembre de 2026" / "2. September 2026" / "2 septembre 2026" /
/// "2 tháng 9 năm 2026" / "2 de setembro de 2026" for VoiceOver. The month names are the spec's own
/// per-language tables (data like the atlas's names, so "SEP" never becomes ICU's "SEPT."), by `FernletLanguage`.
nonisolated enum PassportDates {
    /// The months in capitals, January first.
    static func shortMonths(_ language: FernletLanguage) -> [String] {
        switch language {
        case .english: ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
        case .spanish: ["ENE", "FEB", "MAR", "ABR", "MAY", "JUN", "JUL", "AGO", "SEP", "OCT", "NOV", "DIC"]
        case .german: ["JAN", "FEB", "MÄR", "APR", "MAI", "JUN", "JUL", "AUG", "SEP", "OKT", "NOV", "DEZ"]
        // As a Canadian passport prints its French months.
        case .french: ["JAN", "FÉV", "MARS", "AVR", "MAI", "JUIN", "JUIL", "AOÛT", "SEPT", "OCT", "NOV", "DÉC"]
        case .chinese: chineseMonths
        case .vietnamese: ["THG 1", "THG 2", "THG 3", "THG 4", "THG 5", "THG 6", "THG 7", "THG 8", "THG 9", "THG 10",
                           "THG 11", "THG 12"]
        // As a Brazilian passport prints its months.
        case .portuguese: ["JAN", "FEV", "MAR", "ABR", "MAI", "JUN", "JUL", "AGO", "SET", "OUT", "NOV", "DEZ"]
        }
    }

    /// The months in full, January first.
    static func longMonths(_ language: FernletLanguage) -> [String] {
        switch language {
        case .english: ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                        "October", "November", "December"]
        case .spanish: ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre",
                        "octubre", "noviembre", "diciembre"]
        case .german: ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September",
                       "Oktober", "November", "Dezember"]
        case .french: ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre",
                       "octobre", "novembre", "décembre"]
        case .chinese: chineseMonths
        case .vietnamese: ["tháng 1", "tháng 2", "tháng 3", "tháng 4", "tháng 5", "tháng 6", "tháng 7", "tháng 8",
                           "tháng 9", "tháng 10", "tháng 11", "tháng 12"]
        case .portuguese: ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro",
                           "outubro", "novembro", "dezembro"]
        }
    }

    /// Chinese months are numbers, the same in the date box and aloud: "3月".
    private static let chineseMonths = (1...12).map { "\($0)月" }

    /// The date box's words: "14 AUG 2026".
    static func short(_ date: Date, calendar: Calendar = .current, language: FernletLanguage = .app) -> String {
        let parts = calendar.dateComponents([.day, .month, .year], from: date)
        let months = shortMonths(language), month = min(max((parts.month ?? 1) - 1, 0), months.count - 1)
        if language == .chinese { return "\(parts.year ?? 0)年\(months[month])\(parts.day ?? 1)日" }
        return "\(parts.day ?? 1) \(months[month]) \(parts.year ?? 0)"
    }

    /// VoiceOver's words: "2 September 2026" / "2 de septiembre de 2026".
    static func long(_ date: Date, calendar: Calendar = .current, language: FernletLanguage = .app) -> String {
        let parts = calendar.dateComponents([.day, .month, .year], from: date)
        let months = longMonths(language), month = min(max((parts.month ?? 1) - 1, 0), months.count - 1)
        let day = parts.day ?? 1, year = parts.year ?? 0
        switch language {
        case .english: return "\(day) \(months[month]) \(year)"
        case .spanish, .portuguese: return "\(day) de \(months[month]) de \(year)"
        case .german: return "\(day). \(months[month]) \(year)"
        case .french: return "\(frenchDay(day)) \(months[month]) \(year)"
        case .chinese: return "\(year)年\(months[month])\(day)日"
        case .vietnamese: return "\(day) \(months[month]) năm \(year)"
        }
    }

    /// A day of the month as French writes it in a date: "1er" for the first, the number for the rest.
    static func frenchDay(_ day: Int) -> String {
        day == 1 ? "1er" : "\(day)"
    }
}

/// Names that come as data (a country's from the stamp file, a sea's from the atlas), in the app's language.
nonisolated enum PassportNames {
    /// `stamp`'s country name in the app's language: the stamp file's English or Spanish, and for a language the
    /// file does not carry, the system's own name for the country.
    static func country(_ stamp: CountryStamp, language: FernletLanguage = .app) -> String {
        switch language {
        case .english: stamp.englishName
        case .spanish: stamp.spanishName
        case .german: Locale(identifier: language.rawValue).localizedString(forRegionCode: stamp.code) ?? stamp.englishName
        case .french: Locale(identifier: "fr_CA").localizedString(forRegionCode: stamp.code) ?? stamp.englishName
        case .chinese: Locale(identifier: "zh-Hans").localizedString(forRegionCode: stamp.code) ?? stamp.englishName
        case .vietnamese: Locale(identifier: language.rawValue).localizedString(forRegionCode: stamp.code) ?? stamp.englishName
        case .portuguese: Locale(identifier: "pt_BR").localizedString(forRegionCode: stamp.code) ?? stamp.englishName
        }
    }

    /// `sea`'s name in the app's language (the atlas's Spanish where it has one, else English).
    static func sea(_ sea: AtlasSea, language: FernletLanguage = .app) -> String {
        language == .spanish && !sea.names.spanish.isEmpty ? sea.names.spanish : sea.names.english
    }
}
