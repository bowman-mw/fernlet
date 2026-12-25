import Foundation
import Testing

/// Grep-wall for coach links: they are off in every shipping build, and Fernlet has no sending side at all.
struct CoachLinksBoundaryTests {
    /// Everything the app target compiles or bundles that can hold code or words.
    private static func appFiles() throws -> [(path: String, text: String)] {
        let root = RepoRoot.url.appendingPathComponent("App")
        let found = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        let files = found.compactMap { $0 as? URL }.filter { ["swift", "xcstrings"].contains($0.pathExtension) && !$0.path.contains("/build/") }
        return try files.map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }

    @Test("Release reads the constant, the constant is false, and only DEBUG can say otherwise")
    func theSwitch() throws {
        let source = try RepoRoot.source("App/Fernlet/CoachLinks/CoachLinksFeature.swift")
        #expect(source.contains("static let isOnInShippingBuilds = false\n"))
        let halves = source.components(separatedBy: "#else")
        #expect(halves.count == 2)
        let release = try #require(halves.last?.components(separatedBy: "#endif").first)
        #expect(release.contains("static var isOn: Bool { isOnInShippingBuilds }"))
        #expect(!release.contains("testOverride") && !release.contains("arguments"))
        let shared = try #require(halves.first?.components(separatedBy: "#if DEBUG").first)
        #expect(!shared.contains("testOverride") && !shared.contains("ProcessInfo"))
    }

    @Test("Nothing in the app makes a link or offers to send one")
    func noSendingSide() throws {
        let files = try Self.appFiles()
        #expect(files.count > 300, "the scan is not looking at the app")
        #expect(files.contains { $0.path == "CoachLinkReceiver.swift" })
        #expect(files.contains { $0.path == "Localizable.xcstrings" })
        for banned in ["CoachLinkWriter", "Send as a text link", "Copy the link"] {
            let holders = files.filter { $0.text.contains(banned) }.map(\.path)
            #expect(holders.isEmpty, "'\(banned)' is in \(holders)")
        }
    }
}
