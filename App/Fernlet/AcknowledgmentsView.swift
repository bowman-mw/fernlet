//
//  AcknowledgmentsView.swift
//  Fernlet
//
//  Settings → Privacy & data → Acknowledgments (the owner's pick, 2026-10-25): the notices the
//  licenses of Fernlet's software, fonts and data ask it to carry. CryptoSwift's license requires an
//  acknowledgment in the product and asks every binary distribution to keep its notice, so the screen
//  draws the required sentence and the whole license; the five font families get their copyright
//  lines and their OFL texts; the food data gets where it comes from.
//
//  The notices are read from the files the app bundle carries — `Acknowledgments/CryptoSwift-
//  LICENSE.txt`, copied unaltered from the fork tag Fernlet pins, and FernletUI's `Resources/Fonts/LICENSES/
//  *-OFL.txt`, in that module's bundle — never retyped here. So they stay word for word in English, as their authors wrote them, and their
//  URLs stay out of Swift source, where `NoTrackingBoundaryTests` would read them as destinations.
//  No notice is a link. The weather section (added 2026-10-25, the owner's pick of WeatherKit
//  attribution placements) credits Apple Weather as WeatherKit's terms ask and carries the screen's one
//  link, Apple's legal page of weather data sources, which Safari opens (`AppleWeatherAttribution`;
//  `AppleWeatherAttributionTests` pins it). The OFL texts are hard-wrapped at about 70 columns, which broke
//  twice on a phone (seen on the simulator, 2026-10-25), so their line breaks are rejoined for the
//  screen; their words are not touched. `AcknowledgmentsTests` pins the files, the sentence, NOTICE and
//  the website's copy (Site/technical/index.html).
//
//  World build (integration main merge 2, 2026-10-26): a page in the Settings panel, like Privacy
//  Policy and Safety & reporting beside it. The plate carries the title and Back
//  (`fernletPushedPage`), the dotted page shows through (`fernletPageBackground`), and each section is
//  one `FernletFramedSection` under the frame rule, its label the section's heading. The words and the
//  one link are main's, unchanged.
//

import SwiftUI
import os
import FernletUI

/// The license notices Fernlet carries, read from the files the app bundle ships.
///
/// Pure and `nonisolated`, so tests drive it with any bundle. Nothing here retypes license text: the
/// screen draws only what these functions read from a bundled file.
nonisolated enum AcknowledgmentNotices {
    /// One bundled font family: the name the screen draws and its OFL file (`<licenseResource>.txt`).
    struct FontFamily: Sendable, Equatable {
        let name: String
        let licenseResource: String
    }

    /// CryptoSwift's LICENSE (`CryptoSwift-LICENSE.txt`), copied unaltered from the fork tag
    /// FernletKit pins, `1.10.0-fernlet.2`, whose LICENSE is upstream 1.10.0's.
    static let cryptoSwiftLicenseResource = "CryptoSwift-LICENSE"

    /// The BIP39 English word list's notice and MIT License (`BIP39-LICENSE.txt`, G9-2): the 2,048
    /// words recovery codes are written in (`RecoveryCodeWordList`), used unaltered.
    static let bip39LicenseResource = "BIP39-LICENSE"

    /// The families FernletUI bundles (``FernletFonts``), in the order the screen lists them. The screen's copy
    /// says "five"; `AcknowledgmentsTests` holds this table to the OFL files that bundle carries.
    static let fontFamilies: [FontFamily] = [
        FontFamily(name: "Fraunces", licenseResource: "Fraunces-OFL"),
        FontFamily(name: "DM Serif Display", licenseResource: "DMSerifDisplay-OFL"),
        FontFamily(name: "Instrument Serif", licenseResource: "InstrumentSerif-OFL"),
        FontFamily(name: "DM Sans", licenseResource: "DMSans-OFL"),
        FontFamily(name: "Plus Jakarta Sans", licenseResource: "PlusJakartaSans-OFL"),
    ]

    /// The opening words of the sentence CryptoSwift's license tells every redistribution to keep.
    private static let acknowledgmentOpening = "This product includes software developed by"

    private static let log = Logger(subsystem: "com.fernlet", category: "acknowledgments")

    /// The text of `<resource>.txt` in `bundle`, or nil (logged) when the file is missing or
    /// unreadable; the screen then says so instead of drawing a notice.
    static func bundledText(_ resource: String, in bundle: Bundle) -> String? {
        guard !resource.isEmpty, let url = bundle.url(forResource: resource, withExtension: "txt") else {
            log.error("\(resource, privacy: .public).txt is not in the bundle")
            return nil
        }
        do {
            return try String(contentsOf: url, encoding: .utf8)
        } catch {
            log.error("\(resource, privacy: .public).txt is unreadable: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// The sentence a license's "must retain the following acknowledgment: '…'" clause quotes, without
    /// its closing quote mark; nil when the license has no such sentence.
    static func requiredAcknowledgment(in license: String) -> String? {
        guard let start = license.range(of: acknowledgmentOpening) else { return nil }
        let line = license[start.lowerBound...].prefix { !$0.isNewline }
        let sentence = line.trimmingCharacters(in: .whitespaces)
        return sentence.hasSuffix("'") ? String(sentence.dropLast()) : sentence
    }

    /// A font license's copyright notice: its opening paragraph, up to the first blank line.
    static func copyrightNotice(in license: String) -> String {
        let paragraph = license.components(separatedBy: "\n\n").first ?? license
        return paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One block of a hard-wrapped license as the screen lays it out.
    enum LicenseBlock: Equatable, Sendable {
        /// A paragraph, its hard wraps rejoined; a heading or a copyright line keeps its own line.
        case paragraph(String)
        /// A line of dashes, drawn as a divider.
        case rule
    }

    /// A line shorter than this ends where its author ended it (a heading, a paragraph's last line);
    /// a longer one is a hard wrap. The OFL files wrap at about 70 columns; their headings run to 23.
    private static let hardWrapMinimum = 40

    /// A hard-wrapped license laid out for a phone, so it wraps once, to the screen, instead of
    /// breaking twice. Only line breaks change: within each blank-line paragraph a hard-wrapped line
    /// rejoins the next with a space, a short line and a line opening "Copyright" keep their break,
    /// and a line of dashes becomes a ``LicenseBlock/rule``. Every word stays, in order
    /// (`AcknowledgmentsTests` folds both and compares).
    static func readableBlocks(of license: String) -> [LicenseBlock] {
        var blocks: [LicenseBlock] = []
        var paragraph = ""
        var previousLength = 0
        // R2: bounded by the license's line count.
        for raw in license.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let isRule = !line.isEmpty && line.allSatisfy { $0 == "-" }
            if line.isEmpty || isRule {
                if !paragraph.isEmpty { blocks.append(.paragraph(paragraph)) }
                if isRule { blocks.append(.rule) }
                paragraph = ""
            } else if paragraph.isEmpty {
                paragraph = line
            } else {
                let rejoins = previousLength >= hardWrapMinimum && !line.hasPrefix("Copyright")
                paragraph += (rejoins ? " " : "\n") + line
            }
            previousLength = line.count
        }
        if !paragraph.isEmpty { blocks.append(.paragraph(paragraph)) }
        return blocks
    }
}

/// One font family's row on the screen: its name and its bundled license, nil when unreadable.
private struct FontNotice: Identifiable {
    let family: AcknowledgmentNotices.FontFamily
    let license: String?
    var id: String { family.name }
}

/// Settings → Privacy & data → Acknowledgments: the notices Fernlet's software, fonts and data
/// licenses ask it to carry.
///
/// Pushed from ``SettingsSheet`` via `SettingsRoute.acknowledgments`. The explanations localize; the
/// notices are drawn `verbatim` from the files the bundle carries (``AcknowledgmentNotices``), word
/// for word in English (the font licenses' hard wraps rejoined), selectable, and never a link. The one
/// link is the weather section's Apple legal page, which Safari opens; the app fetches nothing. In the
/// World build each section is a framed card (`FernletFramedSection`) whose label is its heading.
struct AcknowledgmentsView: View {
    private let cryptoSwiftLicense = AcknowledgmentNotices.bundledText(
        AcknowledgmentNotices.cryptoSwiftLicenseResource, in: .main)
    private let bip39License = AcknowledgmentNotices.bundledText(
        AcknowledgmentNotices.bip39LicenseResource, in: .main)
    private let fontNotices = AcknowledgmentNotices.fontFamilies.map {
        FontNotice(family: $0, license: AcknowledgmentNotices.bundledText($0.licenseResource, in: FernletFonts.bundle))
    }

    var body: some View {
        ScrollView {
            // The frame rule: one frame per section, 16 pt between them.
            VStack(alignment: .leading, spacing: 16) {
                FernletFramedSection(header: nil) {
                    paragraph(Text("Fernlet is built with software, fonts and data made by other people. Their licenses ask Fernlet to carry these notices, so they appear here word for word, in English, as their authors wrote them."))
                }
                cryptoSwiftSection
                recoveryWordsSection
                fontsSection
                foodDataSection
                mapDataSection
                airportsSection
                livePlanesSection
                weatherSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 30)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fernletPageBackground()
        // A page in the Settings panel: the plate carries the title and Back.
        .fernletPushedPage("Acknowledgments")
    }

    // MARK: - Sections

    /// The required acknowledgment, then CryptoSwift's whole license: one framed section, each its own row.
    private var cryptoSwiftSection: some View {
        FernletFramedSection(header: Text(verbatim: "CryptoSwift")) {
            paragraph(Text("The passcode lock uses CryptoSwift's scrypt to turn your passcode into a key. Fernlet builds it from a copy that changes one line of its package file (the oldest iOS it builds for) and none of its code. Its license asks every copy of Fernlet to say:"))
            if let license = cryptoSwiftLicense, let sentence = AcknowledgmentNotices.requiredAcknowledgment(in: license) {
                Text(verbatim: sentence)
                    .font(.fernlet(.body))
                    .italic()
                    .foregroundStyle(Color.bark)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                notice(license)
            } else {
                unreadableNotice
            }
        }
    }

    /// The recovery code's word list (G9-2): the BIP39 English list under the MIT License, its notice
    /// folded under a disclosure like a font's.
    private var recoveryWordsSection: some View {
        FernletFramedSection(header: Text("Recovery code words")) {
            paragraph(Text("Recovery codes are written with the BIP39 English word list by Marek Palatinus, Pavol Rusnak, Aaron Voisine and Sean Bowe, used unaltered under the MIT License. Fernlet uses only the words, not the rest of BIP39."))
            if let license = bip39License {
                DisclosureGroup {
                    licenseText(license).padding(.top, 6)
                } label: {
                    Text("License text")
                        .font(.fernlet(.label))
                        .foregroundStyle(Color.bark)
                }
                .tint(Color.bark)
                .accessibilityIdentifier("acknowledgments.bip39License")
            } else {
                unreadableNotice
            }
        }
    }

    /// Each family's copyright lines, with its whole license folded under a disclosure: one framed
    /// section, a row per family.
    private var fontsSection: some View {
        FernletFramedSection(header: Text("Fonts")) {
            paragraph(Text("Fernlet's lettering uses five font families under the SIL Open Font License 1.1. Each license travels inside the app beside its font."))
            ForEach(fontNotices) { font in
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: font.family.name)
                        .font(.fernlet(.label))
                        .foregroundStyle(Color.bark)
                    if let license = font.license {
                        notice(AcknowledgmentNotices.copyrightNotice(in: license))
                        DisclosureGroup {
                            licenseText(license).padding(.top, 6)
                        } label: {
                            Text("License text")
                                .font(.fernlet(.label))
                                .foregroundStyle(Color.bark)
                        }
                        .tint(Color.bark)
                    } else {
                        unreadableNotice
                    }
                }
            }
        }
    }

    /// Where the food data comes from. Open Food Facts is also credited wherever its data appears, and
    /// so are AESAN's foods (``aesanNotice``), Taiwan's (``taiwanFDANotice``) and the Canadian Nutrient File (its Open Government Licence – Canada line, a notice kept in
    /// English here like the others, then a link to the licence, a "not fetched" row of
    /// `NoTrackingBoundaryTests.permittedDestinations`).
    private var foodDataSection: some View {
        FernletFramedSection(header: Text("Food data")) {
            paragraph(Text("Products found with a barcode lookup come from Open Food Facts, under the Open Database License (ODbL). Most foods built into Fernlet come from USDA FoodData Central (SR Legacy, Foundation Foods, and the Food and Nutrient Database for Dietary Studies, FNDDS 2021–2023), which is in the public domain."))
            paragraph(Text("Some built-in foods come from Health Canada's Canadian Nutrient File 2026: the foods that are Canadian rather than copies of USDA data. Fernlet rounds their protein, carbohydrate and fat to whole grams and keeps the other values as published."))
            Text(verbatim: Self.canadianNutrientFileNotice)
                .font(.fernlet(.body))
                .italic()
                .foregroundStyle(Color.bark)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if let url = Self.openGovernmentLicenceCanadaURL {
                Link(destination: url) {
                    HStack(spacing: 6) {
                        Text(verbatim: "Open Government Licence – Canada")
                            .font(.fernlet(.label))
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(Color.mossInk)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityHint(Text("Opens the licence in Safari",
                                        comment: "VoiceOver hint on the Open Government Licence – Canada link in Acknowledgments: it leaves Fernlet for the Government of Canada's licence page in Safari."))
                .accessibilityIdentifier("acknowledgments.openGovernmentLicenceCanada")
            }
            paragraph(Text("Spain's everyday foods come from the 2022 database of foods sold in Spain published by AESAN, Spain's food safety agency. Fernlet changed the data: each food is the middle value of its products' labels, rounded to whole grams of protein, carbohydrate and fat."))
            Text(verbatim: Self.aesanNotice)
                .font(.fernlet(.body))
                .italic()
                .foregroundStyle(Color.bark)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            paragraph(Text("Some Chinese foods come from the food composition data published by Taiwan's Food and Drug Administration. Fernlet changed the data: protein, carbohydrate and fat are rounded to whole grams, vitamin A is worked out from retinol and carotene, and hairtail is the average of two samples."))
            Text(verbatim: Self.taiwanFDANotice)
                .font(.fernlet(.body))
                .italic()
                .foregroundStyle(Color.bark)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            paragraph(Text("Fernlet worked out the regional dishes itself, from a list of ingredients and USDA's values for each one. They are estimates. The food names in other languages are Fernlet's own translations."))
        }
    }

    /// AESAN's credit as its reuse notice asks, with the date the file was read (a notice, never translated
    /// here; food rows carry the localized `FoodItemSource.attributionLine`).
    static let aesanNotice = "Fuente: AESAN, Base de datos de alimentos y bebidas comercializados en España en 2022 (consultada el 2 de diciembre de 2026)."

    /// The statement Taiwan's Open Government Data License, version 1.0, asks for: the publisher, the year, the
    /// data set and the licence (a notice in the licence's own words, never translated here).
    static let taiwanFDANotice = "衛生福利部食品藥物管理署 2026 食品營養成分資料集。此開放資料依政府資料開放授權條款 (Open Government Data License) 進行公眾釋出，使用者於遵守本條款各項規定之前提下，得利用之。政府資料開放授權條款：data.gov.tw/license"

    /// The attribution the Open Government Licence – Canada asks for, as the licence words it (a notice,
    /// never translated here; food rows carry the localized `FoodItemSource.attributionLine`).
    static let canadianNutrientFileNotice = "Contains information licensed under the Open Government Licence – Canada."

    /// The licence's own page. A constant, checked by the host wall; Safari opens it, the app sends it nothing.
    static let openGovernmentLicenceCanadaURL = URL(string: "https://open.canada.ca/en/open-government-licence-canada")

    /// Where the World map's data comes from: the land and water pack (`Docs/World-Shore-Pack.md`), OpenStreetMap
    /// under the ODbL, credited as "© OpenStreetMap contributors" with the licence's name and a note that Fernlet
    /// changed the data, beside the same linked credit the map draws; the regions Download maps fetches
    /// (`Scripts/map-store/`), OpenStreetMap's too, with where their public copy is (ODbL 4.6); the Apple Watch map, whose own credit goes after five
    /// seconds and can't be a link; and the atlas (round 7,
    /// `Docs/World-Atlas-Pack.md`): Natural Earth, public domain, credited though it asks for none; and Beck et al.'s Köppen-Geiger maps under CC BY 4.0, whose
    /// licence asks for the credit, the licence's name and a note that Fernlet changed the data. The
    /// citation stays in English, as its authors wrote it; the licence's address is in NOTICE, not here.
    /// The land heights, bundled in `WorldHeights.pack` and finer in the land files Download maps fetches, are NOAA's
    /// ETOPO 2022, in the public domain (CC0), which asks for no credit; the paragraph and NOAA's own citation are a
    /// courtesy (round 2's pick 22, with the owner's yes to its final wording on 2027-01-01). The highest peak of each
    /// state or province (`WorldHighPoints.tsv`) is OpenStreetMap's, checked against Wikidata, and has its own
    /// paragraph; the land files' peaks and park outlines are named with the regions.
    /// The topographic squares (the Apple Watch's map, and Home's trails) are credited by ``topoCredit``, only where
    /// they are switched on.
    private var mapDataSection: some View {
        FernletFramedSection(header: Text("Map data")) {
            paragraph(Text("The land, coasts, lakes and rivers on the World map and in the passport's land rules come from OpenStreetMap, © OpenStreetMap contributors, under the Open Database License (ODbL). Fernlet changed the data: it turned the shapes into grids of land and water and left out small and seasonal water. That database and how it's made are public in Fernlet's source repository."))
            paragraph(Text("With Download maps on, Fernlet downloads map regions from maps.fernlet.com. Their land, water, rivers, small lakes, highways, main roads, mountain peaks and park outlines come from OpenStreetMap too, © OpenStreetMap contributors, under the ODbL. Fernlet changed the data: it picked out rivers, lakes and roads by kind and size, simplified them and cut them into squares. The app downloads encrypted files; the same regions, not encrypted, are free to download from the releases of Fernlet's source repository."))
            paragraph(Text("The water on the Apple Watch map comes from the same OpenStreetMap data."))
            WorldOpenStreetMapCredit()
            paragraph(Text("The land heights that shade the World map come from ETOPO 2022, a model of the Earth's surface from the US National Oceanic and Atmospheric Administration (NOAA), which is in the public domain. Fernlet changed the data: it kept the land, reduced the heights to coarser grids and cut them into squares. A coarse copy travels inside the app; with Download maps on, finer heights come with the map regions."))
            citation(Self.etopoCitation)
            paragraph(Text("The highest peak of each state or province, with its name and height, comes from OpenStreetMap too, © OpenStreetMap contributors, under the ODbL, and was checked against Wikidata. Fernlet changed the data: it kept one peak for each state or province and left out the states where it could not tell."))
            if WatchTopoFeature.isOn { topoCredit }
            paragraph(Text("The countries, states and provinces, seas, cities, railways and ferry routes, the major roads built into the app, and the coarser land and lakes the passport's rules start from, come from Natural Earth, which is in the public domain and asks for no credit. All of these travel inside the app."))
            paragraph(Text("The climate zones that pick the map's terrain and plants come from this work, under the Creative Commons Attribution 4.0 International license (CC BY 4.0). Fernlet changed the data: it reduced the map to cells a tenth of a degree wide and turned its climate classes into terrain."))
            citation(Self.koppenCitation)
        }
    }

    /// A source's own citation or notice, word for word and never translated: italic, and selectable.
    private func citation(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.fernlet(.body))
            .italic()
            .foregroundStyle(Color.bark)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }

    /// Where the airports come from (World-Airports-Spec §1.3): OurAirports, Wikidata and the tz database for the
    /// list, and for the outlines Fernlet draws itself, the public outline sets they start from and the pictures
    /// they were traced over. CORINE's and EOX's terms ask for their credit as written, so those lines are
    /// notices, never translated (``airportCredits``). Only sources an approved outline actually used are listed.
    private var airportsSection: some View {
        FernletFramedSection(header: Text("Airports")) {
            paragraph(Text("The airports, their codes, positions and runways come from OurAirports, which is in the public domain. Their Spanish names and the cities they serve come from Wikidata, under CC0, and their time zones from the tz database, which is in the public domain. All of it travels inside the app: Fernlet never downloads airport data."))
            paragraph(Text("Fernlet draws its own outlines of some airports' grounds. They start from the US Census Bureau's TIGER/Line 2015 airport areas, which are in the public domain, or from CORINE Land Cover 2018, and were traced by eye over the pictures below. Fernlet changed the data: it simplified the outlines and kept only their points; the pictures aren't in the app."))
            ForEach(Self.airportCredits, id: \.self) { credit in
                Text(verbatim: credit)
                    .font(.fernlet(.body))
                    .italic()
                    .foregroundStyle(Color.bark)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    /// Where live planes come from (owner 2026-11-19): adsb.lol's feed, under the ODbL, with the same linked credit the
    /// map shows while they are on. The credit is a notice, kept as written.
    private var livePlanesSection: some View {
        FernletFramedSection(header: Text("Live planes")) {
            paragraph(Text("When Live planes nearby is on, the planes on the World map come from adsb.lol, a community flight tracker fed by volunteers, under the Open Database License (ODbL). Fernlet draws them and keeps nothing about them."))
            LiveAircraftCredit()
        }
    }

    /// The airport outlines' credits, as their sources ask (notices, never translated), in a fixed order.
    static let airportCredits = [
        "CORINE Land Cover 2018: © European Union, Copernicus Land Monitoring Service 2018, European Environment Agency (EEA)",
        "US Census Bureau, TIGER/Line Shapefiles 2015 (public domain)",
        "Sentinel-2 cloudless 2016 by EOX IT Services GmbH (CC BY 4.0), contains modified Copernicus Sentinel data 2016",
        "USGS The National Map: Orthoimagery (public domain)",
        "Copernicus Sentinel-2 L2A: contains modified Copernicus Sentinel data 2023–2025",
    ]

    /// Where the topographic squares come from (heights build plan, step 13; the watch plan's pick 14): their lines
    /// are OpenStreetMap's, under the ODbL; their heights are the Copernicus DEM's, whose licence asks for the notices
    /// below word for word where the data was changed, or the US Geological Survey's, which is in the public domain
    /// and asks for a credit. Shown only where the squares are switched on (``WatchTopoFeature``), so a build that
    /// never downloads one credits none. A person checks the wording and the licences before launch.
    @ViewBuilder private var topoCredit: some View {
        paragraph(Text("The Apple Watch's topographic map and the hiking trails on the Home map come from map squares that Fernlet downloads when Download maps is on. Their trails, roads, water, woods, park edges and peaks come from OpenStreetMap too, © OpenStreetMap contributors, under the ODbL. Their heights come from the Copernicus DEM and, in the United States, from the US Geological Survey's 3D Elevation Program, which is in the public domain. Fernlet changed the data: it picked out the lines by kind, simplified them, kept a height every 30 or 90 meters and cut everything into squares."))
        // Bounded: the four notices.
        ForEach(Self.topoNotices, id: \.self) { notice in citation(notice) }
    }

    /// The notices the topographic squares' heights carry, as their sources word them (never translated): the
    /// Copernicus DEM licences' two for heights that were changed, GLO-30 and GLO-90, and their sentence on liability,
    /// the same words as in the public copy of the squares (release `world-topo-v1`, `WorldTopo.LICENSE.txt`); and
    /// the credit the US Geological Survey asks for
    /// (https://www.usgs.gov/information-policies-and-instructions/copyrights-and-credits). Read 2027-01-01.
    static let topoNotices = [
        "produced using Copernicus WorldDEM-30 © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved",
        "produced using Copernicus WorldDEM-90 © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved",
        "The organisations in charge of the Copernicus programme by law or by delegation do not incur any liability for any use of the Copernicus WorldDEM-30. The organisations in charge of the Copernicus programme by law or by delegation do not incur any liability for any use of the Copernicus WorldDEM-90.",
        "Credit: U.S. Geological Survey",
    ]

    /// NOAA's citation for ETOPO 2022, as the record asks to be cited (a notice, never translated).
    static let etopoCitation = "NOAA National Centers for Environmental Information. 2022: ETOPO 2022 15 Arc-Second Global Relief Model. NOAA National Centers for Environmental Information. https://doi.org/10.25921/fd45-gt74"

    /// Beck et al.'s citation, as the dataset asks to be cited (a notice, never translated).
    static let koppenCitation = "Beck, H. E., Zimmermann, N. E., McVicar, T. R., Vergopolan, N., Berg, A., & Wood, E. F. (2018). Present and future Köppen-Geiger climate classification maps at 1-km resolution. Scientific Data, 5, 180214."

    /// Where the weather comes from: the Apple Weather mark, the notice that Fernlet modifies Apple's
    /// data, and Apple's legal page, as WeatherKit's terms ask (``AppleWeatherAttribution``). "Ten" is
    /// `WeatherRequestBudget.dailyLimit`; `AppleWeatherAttributionTests` holds the two together.
    /// One framed section: the mark over the paragraph in one row, the link in its own.
    private var weatherSection: some View {
        FernletFramedSection(header: Text("Weather")) {
            VStack(alignment: .leading, spacing: 6) {
                AppleWeatherAttribution.markText(.body)
                    .foregroundStyle(Color.bark)
                paragraph(Text("When weather-aware recovery prompts are on, Fernlet asks Apple Weather for the current conditions near you, at most ten times a day. Fernlet modifies the data Apple provides: it becomes the weather on your map, the gentler-day note and the short-walk idea, never a forecast."))
            }
            AppleWeatherSourcesLink()
        }
    }

    // MARK: - Pieces

    /// A localized explanation.
    private func paragraph(_ text: Text) -> some View {
        text
            .font(.fernlet(.body))
            .foregroundStyle(Color.bark)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A license notice, word for word from its bundled file.
    private func notice(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.fernlet(.labelSmall))
            .foregroundStyle(Color.bark)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }

    /// A hard-wrapped font license, its paragraphs rejoined to wrap to the screen
    /// (``AcknowledgmentNotices/readableBlocks(of:)``) and its dashed lines drawn as dividers.
    private func licenseText(_ license: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(AcknowledgmentNotices.readableBlocks(of: license).enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let text):
                    notice(text)
                case .rule:
                    Divider()
                }
            }
        }
    }

    /// Drawn in place of a notice whose file the bundle lacks; `AcknowledgmentsTests` keeps it unseen.
    private var unreadableNotice: some View {
        paragraph(Text("Fernlet couldn't read this notice from the app. It is also in the NOTICE file of Fernlet's source code."))
    }
}

#Preview {
    NavigationStack { AcknowledgmentsView() }
}
