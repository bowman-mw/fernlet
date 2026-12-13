//
//  ArtworkTermsTests.swift
//  FernletTests
//
//  The artwork terms (the owner's eight picks, 2026-12-13): new artwork is reserved, everything else
//  is under the Mozilla Public License 2.0, and versions published before keep the Apache-2.0 license
//  they went out with.
//

import Foundation
import Testing

/// Pins the licence text's promises and its links: what the terms take back (nothing), what anyone
/// may do with the artwork, that every place the terms name exists, and that each file a reader may
/// start from points at them.
struct ArtworkTermsTests {

    private static let termsFile = "ARTWORK-LICENSE.md"

    /// `path` with every run of white space as one space, so a re-wrapped line still matches.
    private static func flat(_ path: String) throws -> String {
        try RepoRoot.source(path).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Apache-2.0 is irrevocable, so the terms must never claim the artwork already published.
    @Test func olderVersionsStayUnderApache() throws {
        let terms = try Self.flat(Self.termsFile)
        #expect(terms.contains("Versions published before it was added were released under the Apache License 2.0, artwork included."))
        #expect(terms.contains("These terms take nothing back."))
        #expect(terms.contains("these terms claim only the rights the law gives"))
        #expect(try Self.flat("NOTICE").contains("Versions published before the License replaced the Apache License, Version 2.0 in the LICENSE file remain under the Apache License, artwork included."))
    }

    /// The uses the owner allowed without asking, and the code staying open.
    @Test func theAllowedUsesAreStated() throws {
        let terms = try Self.flat(Self.termsFile)
        for promise in ["for yourself, changed or unchanged", "to prepare a contribution to Fernlet",
                        "Share screenshots and recordings of Fernlet", "is under the [Mozilla Public License 2.0](LICENSE)"] {
            #expect(terms.contains(promise), "the artwork terms lost \"\(promise)\"")
        }
    }

    /// Every place the terms' table names is in the repository.
    @Test func everyNamedPlaceExists() throws {
        let rows = try RepoRoot.source(Self.termsFile).components(separatedBy: "\n").filter { $0.hasPrefix("| ") }
        let places = rows.flatMap { row in
            row.components(separatedBy: "`").enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
        }
        #expect(places.count >= 20, "only \(places.count) places read out of the table")
        for place in places {
            let path = place.hasSuffix("*.wav") ? String(place.dropLast("*.wav".count)) : place
            #expect(FileManager.default.fileExists(atPath: RepoRoot.url(path).path), "\(place) is gone; update the artwork terms")
        }
    }

    /// The README, NOTICE and TRADEMARKS lead to the terms, and LICENSE is the plain MPL 2.0,
    /// with its notice in NOTICE for every file (MPL Exhibit A lets one file carry it).
    @Test func everyLicenceFileLeadsToTheTerms() throws {
        for file in ["README.md", "NOTICE", "TRADEMARKS.md"] {
            #expect(try RepoRoot.source(file).contains(Self.termsFile), "\(file) does not mention the artwork terms")
        }
        let readme = try Self.flat("README.md")
        #expect(readme.contains("These are commitments rather than launch pricing"))
        #expect(readme.contains("Everything here is licensed under the [Mozilla Public License 2.0](LICENSE), except:"))
        let license = try RepoRoot.source("LICENSE")
        #expect(license.hasPrefix("Mozilla Public License Version 2.0") && !license.contains("artwork"))
        #expect(try Self.flat("NOTICE").contains("This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0."))
    }
}
