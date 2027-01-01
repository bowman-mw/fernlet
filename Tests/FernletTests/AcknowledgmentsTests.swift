//
//  AcknowledgmentsTests.swift
//  FernletTests
//
//  Settings → Privacy & data → Acknowledgments (the owner's pick, 2026-10-25). CryptoSwift's license
//  requires an acknowledgment in the product, asks every binary distribution to keep its notice, and
//  quotes one sentence every redistribution must retain; until this screen, nothing a user could see
//  carried any of it (NOTICE did, in the repository only). The website's technical page carries the
//  sentence too, and the Pages workflow checks that half without Xcode.
//

import FernletUI
import Foundation
import CryptoKit
import Testing
import FernletDomainModel
@testable import Fernlet

/// Pins what the acknowledgments screen draws: the bundled CryptoSwift license is the pinned fork
/// tag's file unaltered, the required sentence reads out of it and matches NOTICE and the website,
/// every bundled font license is listed with its copyright, and Settings links and finds the screen.
@MainActor
@Suite
struct AcknowledgmentsTests {

    /// The sentence CryptoSwift's license tells every redistribution to retain, exactly.
    private static let requiredSentence =
        #"This product includes software developed by the "Marcin Krzyzanowski" (http://krzyzanowskim.com/)."#

    /// The fork tag the bundled license was copied from; its LICENSE is upstream 1.10.0's.
    private static let copiedFromTag = "1.10.0-fernlet.2"

    /// SHA-256 of LICENSE at bowman-mw/CryptoSwift tag 1.10.0-fernlet.2, measured 2026-10-25 (1,045
    /// bytes, byte-identical to krzyzanowskim/CryptoSwift's at 1.10.0).
    private static let forkLicenseSHA256 = "e4ea9188602dd4217309aec044481b0a7d2f9d539b1d1673b9a1809709c804e0"

    private static func bundledCryptoSwiftLicense() throws -> String {
        try #require(AcknowledgmentNotices.bundledText(AcknowledgmentNotices.cryptoSwiftLicenseResource, in: .main),
                     "CryptoSwift-LICENSE.txt is not in the app bundle; the synchronized Fernlet folder should copy it")
    }

    // MARK: - CryptoSwift

    /// "This notice may not be removed or altered from any source or binary distribution": the app
    /// bundle carries the fork tag's LICENSE byte for byte, the same file the repository holds.
    @Test func theBundledCryptoSwiftLicenseIsTheForkTagsFileUnaltered() throws {
        let bundled = try Self.bundledCryptoSwiftLicense()
        let digest = SHA256.hash(data: Data(bundled.utf8)).map { String(format: "%02x", $0) }.joined()
        #expect(digest == Self.forkLicenseSHA256,
                "the bundled CryptoSwift license is not the \(Self.copiedFromTag) file; re-copy it unaltered from the tag")
        let repositoryCopy = try RepoRoot.source("App/Fernlet/Acknowledgments/CryptoSwift-LICENSE.txt")
        #expect(bundled == repositoryCopy, "the bundle and App/Fernlet/Acknowledgments disagree; rebuild")
    }

    /// The license was copied from the tag FernletKit pins. Moving to another CryptoSwift release
    /// re-copies LICENSE from the new tag and re-measures ``forkLicenseSHA256`` in the same commit.
    @Test func theBundledLicenseCameFromThePinnedTag() throws {
        let manifest = try RepoRoot.source("FernletKit/Package.swift")
        let pin = #".package(url: "https://github.com/bowman-mw/CryptoSwift", exact: "\#(Self.copiedFromTag)")"#
        #expect(manifest.contains(pin), """
            FernletKit no longer pins CryptoSwift at \(Self.copiedFromTag): copy LICENSE from the new tag into \
            App/Fernlet/Acknowledgments/CryptoSwift-LICENSE.txt, unaltered, and update this suite's tag and hash
            """)
    }

    /// The screen's sentence is read out of the bundled license, and NOTICE and fernlet.com/technical
    /// carry it word for word (whitespace folded, since NOTICE wraps it; the Pages workflow folds the same).
    @Test func theRequiredSentenceComesFromTheLicenseAndNoticeAndTheSiteCarryIt() throws {
        let license = try Self.bundledCryptoSwiftLicense()
        #expect(AcknowledgmentNotices.requiredAcknowledgment(in: license) == Self.requiredSentence)
        // R2: bounded by the two documents.
        for path in ["NOTICE", "Site/technical/index.html"] {
            let folded = try RepoRoot.source(path).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            #expect(folded.contains(Self.requiredSentence), "\(path) lacks CryptoSwift's required acknowledgment")
        }
    }

    /// The reader takes the quoted sentence alone, without its closing quote or the next line, finds
    /// nothing in a license without one, and a font license's copyright paragraph stops at the first
    /// blank line.
    @Test func theNoticeReadersTakeOnlyTheirPart() {
        let clause = "- Redistributions must retain: 'This product includes software developed by X (Y).'\nNext line."
        #expect(AcknowledgmentNotices.requiredAcknowledgment(in: clause)
                == "This product includes software developed by X (Y).")
        #expect(AcknowledgmentNotices.requiredAcknowledgment(in: "Permission is granted to anyone.") == nil)
        #expect(AcknowledgmentNotices.copyrightNotice(in: "Copyright 2020 A (a)\nCopyright 2021 B\n\nThis Font Software is licensed")
                == "Copyright 2020 A (a)\nCopyright 2021 B")
    }

    /// A file the bundle lacks reads as nil, so the screen says it couldn't read the notice rather
    /// than drawing nothing.
    @Test func aMissingNoticeReadsAsNil() {
        #expect(AcknowledgmentNotices.bundledText("No-Such-License", in: .main) == nil)
        #expect(AcknowledgmentNotices.bundledText("", in: .main) == nil)
    }

    // MARK: - Fonts

    /// The screen lists exactly the OFL files FernletUI's bundle carries, each with a copyright paragraph
    /// of its own, and there are five of them: the screen's copy must say five.
    @Test func everyBundledFontLicenseIsListedWithItsCopyright() throws {
        let bundledOFL = Set((FernletFonts.bundle.urls(forResourcesWithExtension: "txt", subdirectory: nil) ?? [])
            .map { $0.deletingPathExtension().lastPathComponent }
            .filter { $0.hasSuffix("-OFL") })
        let listed = AcknowledgmentNotices.fontFamilies.map(\.licenseResource)
        #expect(Set(listed) == bundledOFL, "the bundle's OFL files \(bundledOFL.sorted()) and the screen's \(listed) disagree")
        #expect(listed.count == 5, "the screen's copy names a count of font families; it lists \(listed.count) — reword it")
        // R2: bounded by the family table.
        for family in AcknowledgmentNotices.fontFamilies {
            let license = try #require(AcknowledgmentNotices.bundledText(family.licenseResource, in: FernletFonts.bundle))
            let notice = AcknowledgmentNotices.copyrightNotice(in: license)
            #expect(notice.hasPrefix("Copyright"), "\(family.licenseResource)'s notice does not open with its copyright")
            #expect(!notice.contains("SIL Open Font License"), "\(family.licenseResource)'s copyright paragraph ran into the license")
        }
    }

    /// Laying an OFL text out for the phone changes line breaks only: every word of the file, its
    /// dashed lines aside, comes back in order; the two dashed lines become rules; a heading keeps its
    /// own line; and a second copyright line is not run into the first.
    @Test func laidOutLicensesKeepEveryWordInOrder() throws {
        // R2: bounded by the family table.
        for family in AcknowledgmentNotices.fontFamilies {
            let license = try #require(AcknowledgmentNotices.bundledText(family.licenseResource, in: FernletFonts.bundle))
            let blocks = AcknowledgmentNotices.readableBlocks(of: license)
            let drawn = blocks.compactMap { block -> String? in
                if case .paragraph(let text) = block { return text }
                return nil
            }
            let undashed = license.components(separatedBy: .newlines)
                .filter { line in !(line.contains("-") && line.allSatisfy { $0 == "-" }) }
            #expect(drawn.joined(separator: " ").split(whereSeparator: \.isWhitespace)
                    == undashed.joined(separator: " ").split(whereSeparator: \.isWhitespace),
                    "\(family.licenseResource): laying it out lost, added or moved a word")
            #expect(blocks.filter { $0 == .rule }.count == 2, "\(family.licenseResource): the two dashed lines are not rules")
            #expect(drawn.contains { $0.hasPrefix("PREAMBLE\nThe goals of the Open Font License (OFL) are to stimulate worldwide development") },
                    "\(family.licenseResource): the PREAMBLE heading lost its line or the paragraph was not rejoined")
        }
        let twoHolders = "Copyright 2014 The DM Serif Project Authors (https://github.com/googlefonts/dm-fonts)\nCopyright 2014-2018 Adobe"
        #expect(AcknowledgmentNotices.readableBlocks(of: twoHolders + "\n\nNext.") == [.paragraph(twoHolders), .paragraph("Next.")])
    }

    // MARK: - Map data

    /// The World map's land and water pack is OpenStreetMap data under the ODbL (`Docs/World-Shore-Pack.md`):
    /// the screen credits "© OpenStreetMap contributors" and names the licence, the map's own credit links
    /// OpenStreetMap's copyright page, and NOTICE, the pack's licence file and the website carry the same
    /// credit, so no one of them can drop it on its own.
    /// The map's own credit line (owner's option 4, 2026-11-19): the notices are as their sources word them and never
    /// localized, each name keeps its own link, and on Home the line sits in the strip under the item bar, so it never
    /// shares a place with Apple's "Maps Legal" above the bar.
    @Test func theMapCreditLineKeepsItsNoticesAndItsStrip() throws {
        #expect(WorldOpenStreetMapCredit.notice == "© OpenStreetMap")
        #expect(LiveAircraftCopy.credit == "© adsb.lol contributors")
        #expect(LiveAircraftCopy.creditAfterOpenStreetMap == "adsb.lol")
        #expect(LiveAircraftCredit.licenceURL?.absoluteString == "https://www.adsb.lol/docs/privacy-license")
        #expect(WorldMapHome.ownCreditInset > 0 && WorldMapHome.ownCreditInset < WorldItemBar.bottomGap)
        #expect(WorldMapHome.ownCreditInset < WorldMapHome.creditInset)
        let line = try RepoRoot.source("App/Fernlet/World/Map/WorldMapCredits.swift")
        #expect(line.contains("WorldOpenStreetMapCredit()") && line.contains("LiveAircraftCredit("),
                "the credit line lost one of its links")
        #expect(!line.contains("String(localized") && !line.contains("LocalizedStringKey"),
                "a credit notice must stay as written in every language")
    }

    @Test func theMapDataSectionCreditsOpenStreetMapUnderTheODbL() throws {
        let screen = try RepoRoot.source("App/Fernlet/AcknowledgmentsView.swift")
        let map = try #require(screen.range(of: "private var mapDataSection"))
        let end = try #require(screen.range(of: "private var airportsSection"))
        let section = screen[map.lowerBound..<end.lowerBound]
        #expect(section.contains("© OpenStreetMap contributors, under the Open Database License (ODbL)"),
                "the Map data section lost OpenStreetMap's credit or the licence's name")
        #expect(section.contains("WorldOpenStreetMapCredit()"), "the Map data section lost the © OpenStreetMap link")
        #expect(WorldOpenStreetMapCredit.copyrightURL?.absoluteString == "https://www.openstreetmap.org/copyright")
        // R2: bounded by the four documents.
        for path in ["NOTICE", "App/Fernlet/World/Atlas/WorldShore.LICENSE.txt", "Site/technical/index.html",
                     "Docs/World-Shore-Pack.md"] {
            let folded = try RepoRoot.source(path).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            #expect(folded.contains("© OpenStreetMap contributors"), "\(path) lacks OpenStreetMap's credit")
            #expect(folded.contains("ODbL") || folded.contains("Open Database License"), "\(path) does not name the ODbL")
        }
    }

    /// Downloaded map regions are OpenStreetMap's under the ODbL too: the screen and NOTICE say where they come from and
    /// where their public copy is, and neither says any more that the app never downloads map data.
    @Test func theMapDataSectionCreditsTheDownloadedRegions() throws {
        let screen = try RepoRoot.source("App/Fernlet/AcknowledgmentsView.swift")
        #expect(screen.contains("With Download maps on, Fernlet downloads map regions from maps.fernlet.com."))
        #expect(screen.contains("highways, main roads, mountain peaks and park outlines come from OpenStreetMap too, © OpenStreetMap contributors, under the ODbL"))
        #expect(screen.contains("from the releases of Fernlet's source repository"))
        let notice = try RepoRoot.source("NOTICE").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        #expect(notice.contains("the app downloads from maps.fernlet.com when Download maps is on"))
        #expect(notice.contains("https://github.com/bowman-mw/fernlet/releases/tag/world-regions-v1"))
        // R2: bounded by the two texts.
        for text in [screen, notice] { #expect(!text.contains("never downloads map data")) }
    }

    /// The topographic squares (the Apple Watch's map, Home's trails) carry OpenStreetMap's lines and heights that are
    /// Copernicus's or the US Geological Survey's. The screen credits them only where the squares are switched on,
    /// with the Copernicus DEM's two notices, its sentence on liability and the Survey's credit word for word; the
    /// paragraph has Spanish in all three copies; NOTICE carries the same notices and names the public copy. The land
    /// files' heights are NOAA's, which NOTICE says beside their OpenStreetMap peaks and parks. A person checks the
    /// wording and the licences before launch.
    @Test func theMapDataSectionCreditsTheTopographicSquaresWhereTheyAreOn() throws {
        let screen = try RepoRoot.source("App/Fernlet/AcknowledgmentsView.swift")
        let map = try #require(screen.range(of: "private var mapDataSection"))
        let end = try #require(screen.range(of: "private var airportsSection"))
        #expect(screen[map.lowerBound..<end.lowerBound].contains("if WatchTopoFeature.isOn { topoCredit }"))
        let tail = "provided under COPERNICUS by the European Union and ESA; all rights reserved"
        let holders = "© DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018"
        let noLiability = "The organisations in charge of the Copernicus programme by law or by delegation do not incur any liability for any use of the Copernicus"
        let liability = "\(noLiability) WorldDEM-30. \(noLiability) WorldDEM-90."
        #expect(AcknowledgmentsView.topoNotices == [
            "produced using Copernicus WorldDEM-30 \(holders) \(tail)",
            "produced using Copernicus WorldDEM-90 \(holders) \(tail)",
            liability,
            "Credit: U.S. Geological Survey",
        ])
        let catalog = try RepoRoot.source("App/Fernlet/Localizable.xcstrings")
        let entry = try #require(catalog.range(of: "\n    \"The Apple Watch's topographic map and the hiking trails on the Home map come from"))
        let rest = catalog[entry.upperBound...]
        let close = try #require(rest.range(of: "\n    },"))
        let spanish = rest[..<close.lowerBound].components(separatedBy: "\"value\" : \"El mapa topográfico del Apple Watch y los senderos del mapa de inicio")
        #expect(spanish.count == 4, "es, es-MX and es-419 each carry the Spanish paragraph")
        let notice = try RepoRoot.source("NOTICE").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        #expect(notice.contains("Map data (the topographic squares the app downloads from maps.fernlet.com"))
        #expect(notice.contains("produced using Copernicus WorldDEM-30 \(holders) \(tail)."))
        #expect(notice.contains("produced using Copernicus WorldDEM-90 \(holders) \(tail)."))
        #expect(notice.contains(liability) && notice.contains("https://github.com/bowman-mw/fernlet/releases/tag/world-topo-v1"))
        #expect(notice.contains("Credit: U.S. Geological Survey") && notice.contains("Their heights are not OpenStreetMap's"))
        #expect(notice.contains("Map data (the land files the app downloads from maps.fernlet.com when Download maps is on)"))
        #expect(notice.contains("https://github.com/bowman-mw/fernlet/releases/tag/world-land-v1"))
        #expect(notice.contains("Their heights are NOAA's ETOPO 2022") && notice.contains("Their named peaks and park outlines come from"))
    }

    /// The land heights, in `WorldHeights.pack` and finer in the land files, are NOAA's ETOPO 2022: the Map data section
    /// carries the approved paragraph, NOAA's citation word for word, and the paragraph on each state's highest peak
    /// (OpenStreetMap, checked against Wikidata), each with its Spanish in all three copies; NOTICE carries NOAA's
    /// citation, the public-domain dedication and what Fernlet changed. A person checks the wording and the licence
    /// before launch.
    @Test func theMapDataSectionCreditsTheLandHeights() throws {
        let screen = try RepoRoot.source("App/Fernlet/AcknowledgmentsView.swift")
        let map = try #require(screen.range(of: "private var mapDataSection"))
        let end = try #require(screen.range(of: "private var airportsSection"))
        let section = screen[map.lowerBound..<end.lowerBound]
        let heights = "The land heights that shade the World map come from ETOPO 2022, a model of the Earth's surface"
        let peaks = "The highest peak of each state or province, with its name and height, comes from OpenStreetMap too"
        #expect(section.contains("paragraph(Text(\"\(heights)") && section.contains("citation(Self.etopoCitation)"))
        #expect(section.contains("it kept the land, reduced the heights to coarser grids and cut them into squares. A coarse copy travels inside the app; with Download maps on, finer heights come with the map regions."))
        #expect(section.contains("paragraph(Text(\"\(peaks), © OpenStreetMap contributors, under the ODbL, and was checked against Wikidata."))
        #expect(!screen.contains("Land heights: NOAA ETOPO 2022."), "the short line gave way to the paragraph")
        #expect(AcknowledgmentsView.etopoCitation == "NOAA National Centers for Environmental Information. 2022: ETOPO 2022 15 Arc-Second Global Relief Model. NOAA National Centers for Environmental Information. https://doi.org/10.25921/fd45-gt74")
        let catalog = try RepoRoot.source("App/Fernlet/Localizable.xcstrings")
        let spanish = [(heights, "Las alturas del terreno que dan relieve al mapa del Mundo vienen de ETOPO 2022"),
                       (peaks, "El pico más alto de cada estado o provincia, con su nombre y su altura, también viene de OpenStreetMap")]
        // Bounded: the two paragraphs.
        for (english, start) in spanish {
            let entry = try #require(catalog.range(of: "\n    \"\(english)"))
            let rest = catalog[entry.upperBound...]
            let close = try #require(rest.range(of: "\n    },"))
            let copies = rest[..<close.lowerBound].components(separatedBy: "\"state\" : \"translated\",\n            \"value\" : \"\(start)")
            #expect(copies.count == 4, "es, es-MX and es-419 each carry the approved Spanish of: \(english)")
        }
        let notice = try RepoRoot.source("NOTICE").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        #expect(notice.contains("Map data (the land heights, App/Fernlet/World/Atlas/WorldHeights.pack)"))
        #expect(notice.contains("ETOPO 2022 15 Arc-Second Global Relief Model") && notice.contains("https://doi.org/10.25921/fd45-gt74"))
        #expect(notice.contains("Creative Commons Zero 1.0 Universal") && notice.contains("Fernlet changed the data: it kept the land only"))
    }

    // MARK: - Settings

    /// Settings → Privacy & data links the screen right under Privacy Policy, the route builds it, and
    /// search finds it by what people type, in English and in Spanish.
    /// The airports' sources (World-Airports-Spec §1.3): the list's three sources are named, the outline credits
    /// CORINE's and EOX's terms ask for are carried as written and in order, and the section sits after the map
    /// data and before the weather.
    @Test func theAirportsSectionCreditsEverySourceTheOutlinesUsed() throws {
        let source = try RepoRoot.source("App/Fernlet/AcknowledgmentsView.swift")
        for name in ["OurAirports", "Wikidata, under CC0", "tz database", "TIGER/Line 2015", "CORINE Land Cover 2018"] {
            #expect(source.contains(name), "the Airports section names \(name)")
        }
        #expect(AcknowledgmentsView.airportCredits.count == 5)
        #expect(AcknowledgmentsView.airportCredits.last == "Copernicus Sentinel-2 L2A: contains modified Copernicus Sentinel data 2023–2025")
        #expect(AcknowledgmentsView.airportCredits.first?.contains("© European Union, Copernicus Land Monitoring Service") == true)
        #expect(AcknowledgmentsView.airportCredits.contains {
            $0.contains("EOX IT Services GmbH (CC BY 4.0)") && $0.contains("contains modified Copernicus Sentinel data 2016")
        })
        let map = try #require(source.range(of: "                mapDataSection\n"))
        let airports = try #require(source.range(of: "                airportsSection\n"))
        let weather = try #require(source.range(of: "                weatherSection\n"))
        #expect(map.lowerBound < airports.lowerBound && airports.lowerBound < weather.lowerBound)
    }

    @Test func settingsLinksAndFindsTheScreen() throws {
        let sheet = try RepoRoot.source("App/Fernlet/SettingsSheet.swift")
        let policy = try #require(sheet.range(of: #"hubLink("Privacy Policy", .privacyPolicy)"#))
        let row = try #require(sheet.range(of: #"hubLink("Acknowledgments", .acknowledgments)"#))
        #expect(policy.upperBound < row.lowerBound, "the Acknowledgments row left its place under Privacy Policy")
        #expect(sheet.contains("case .acknowledgments:\n            AcknowledgmentsView()"))
        let queries: [(query: String, languages: InputLanguages)] = [
            ("licenses", InputLanguages([.english])), ("open source", InputLanguages([.english])),
            ("cryptoswift", InputLanguages([.english])), ("licencias", InputLanguages([.spanish])),
            ("reconocimientos", InputLanguages([.spanish]))
        ]
        // R2: bounded by the query table.
        for (query, languages) in queries {
            #expect(SettingsSearchIndex.results(for: query, languages: languages).contains { $0.route == .acknowledgments },
                    "searching \"\(query)\" does not find Acknowledgments")
        }
    }
}

// MARK: - G9-2: the BIP39 word list

extension AcknowledgmentsTests {
    /// The recovery code's word list is MIT-licensed: the bundle carries its notice and the license,
    /// the screen shows it, and NOTICE and the website name it.
    @Test func theBIP39WordListIsCreditedInTheBundleNoticeAndSite() throws {
        let bundled = try #require(AcknowledgmentNotices.bundledText(AcknowledgmentNotices.bip39LicenseResource, in: .main),
                                   "BIP39-LICENSE.txt is not in the app bundle")
        #expect(bundled == (try RepoRoot.source("App/Fernlet/Acknowledgments/BIP39-LICENSE.txt")))
        #expect(bundled.contains("MIT License") && bundled.contains("Marek Palatinus, Pavol Rusnak, Aaron Voisine, Sean Bowe"))
        #expect(try RepoRoot.source("App/Fernlet/AcknowledgmentsView.swift").contains("recoveryWordsSection"))
        #expect(try RepoRoot.source("NOTICE").contains("BIP39 English word list"))
        #expect(try RepoRoot.source("Site/technical/index.html").contains("BIP39 English word list"))
    }
}
