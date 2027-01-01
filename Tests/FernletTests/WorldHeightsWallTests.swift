import Foundation
import Testing

/// The walls round the heights work (heights build plan, step 13, "Words and walls"): the passport reads no height,
/// peak, park or trail; what draws trails and what reads high ground asks no host for anything; and the words the work
/// added carry their approved Spanish in all three Spanish copies.
///
/// A grep wall, like `S3BoundaryTests`: it reads the sources and the string catalog from the repository, with a floor
/// on what it found, so a moved file fails here instead of passing with nothing read.
struct WorldHeightsWallTests {
    /// The types the heights work added to `WorldMapStore`. None is the passport's business.
    private static let heightTypes = ["WorldHeightOverview", "WorldHeightLook", "WorldHeightSampler", "WorldFineHeightSampler",
                                      "WorldHeightField", "WorldLandRegion", "WorldParkIndex", "WorldHighPoints", "HighGround",
                                      "WorldTrailNet", "WorldTrailSteps", "WorldTrailWear", "WorldTopoSquare"]

    /// The passport's sources in `WorldMapStore`: every `Passport*.swift`. Bounded by the folder's file count.
    private static func passportSources() throws -> [String] {
        let folder = RepoRoot.url("FernletKit/Sources/WorldMapStore")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        return names.filter { $0.hasPrefix("Passport") && $0.hasSuffix(".swift") }.sorted()
    }

    /// Stamps and flights come from where the person went, never from a mountain, a park or a trail on the map: no
    /// passport source names a type of the heights work.
    @Test func thePassportReadsNoHeightPeakParkOrTrail() throws {
        let names = try Self.passportSources()
        #expect(names.count >= 6, "the passport's sources moved: found \(names)")
        for name in names {
            let source = try RepoRoot.source("FernletKit/Sources/WorldMapStore/\(name)")
            for word in Self.heightTypes { #expect(!source.contains(word), "\(name) names \(word)") }
        }
    }

    /// Trails and high ground only read what is already on the iPhone. None of their sources names the map host's
    /// client, a session, or the keepers' call that asks for files.
    @Test func trailsAndHighGroundAskNoHost() throws {
        let sources = ["App/Fernlet/World/Map/WorldTrailsModel.swift", "App/Fernlet/World/Map/WornHikingTrails.swift",
                       "App/Fernlet/World/Home/WorldHillZoom.swift", "FernletKit/Sources/WorldMapStore/WorldTrailNet.swift",
                       "FernletKit/Sources/WorldMapStore/HighGround.swift"]
        for path in sources {
            let source = try RepoRoot.source(path)
            #expect(source.count > 500, "\(path) is all but empty")
            for word in ["MapStoreClient", "URLSession", "EphemeralWebSession", ".want("] {
                #expect(!source.contains(word), "\(path) names \(word)")
            }
        }
    }

    /// The part of the app's catalog that belongs to `key`: from its entry to the next key at the same depth.
    private static func entry(_ key: String, in catalog: String) throws -> Substring {
        let start = try #require(catalog.range(of: "\n    \"\(key)\" : {"), "\(key) is not in the catalog")
        let rest = catalog[start.upperBound...]
        let end = try #require(rest.range(of: "\n    },"), "\(key) has no end")
        return rest[..<end.lowerBound]
    }

    /// The two VoiceOver phrases and the credit line carry the Spanish the owner approved, marked translated, in es,
    /// es-MX and es-419. A peak's or a park's own name is data and is never a catalog string.
    @Test(arguments: [("worldView.peak.spoken", "%@, montaña"), ("worldView.park.spoken", "%@, parque"),
                      ("Land heights: NOAA ETOPO 2022.", "Alturas del terreno: NOAA ETOPO 2022.")])
    func theHeightsWordsCarryTheirApprovedSpanish(key: String, spanish: String) throws {
        let catalog = try RepoRoot.source("App/Fernlet/Localizable.xcstrings")
        let entry = try Self.entry(key, in: catalog)
        for language in ["es", "es-419", "es-MX"] {
            let start = try #require(entry.range(of: "\"\(language)\" : {"), "\(key) has no \(language)")
            let unit = entry[start.upperBound...].prefix(240)
            #expect(unit.contains(#""state" : "translated""#), "\(key) is not marked translated in \(language)")
            #expect(unit.contains("\"value\" : \"\(spanish)\""), "\(key) reads differently in \(language)")
        }
    }

    /// The two phrases are asked for as catalog keys with the name put in, so the words around a name translate and
    /// the name itself does not.
    @Test func peakAndParkNamesAreSpokenThroughTheCatalog() throws {
        let copy = try RepoRoot.source("App/Fernlet/World/WorldView/WorldViewCopy.swift")
        #expect(copy.contains(#"LocalizedStringResource("worldView.peak.spoken", defaultValue: "\(name), mountain""#))
        #expect(copy.contains(#"LocalizedStringResource("worldView.park.spoken", defaultValue: "\(name), park""#))
    }
}
