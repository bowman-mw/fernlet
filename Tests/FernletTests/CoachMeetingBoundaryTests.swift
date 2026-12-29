import Foundation
import Testing

/// Grep-wall for meeting a coach near by: it is off in every shipping build, one file starts the radio, and no double ships.
struct CoachMeetingBoundaryTests {
    /// The Swift files of the app and of the package's modules.
    private static func shippingFiles() throws -> [(path: String, text: String)] {
        try ["App/Fernlet", "FernletKit/Sources"].flatMap { root in
            let found = try #require(FileManager.default.enumerator(at: RepoRoot.url(root), includingPropertiesForKeys: nil))
            return try found.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
                .map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
        }
    }

    @Test("Release reads the constant, the constant is false, and only DEBUG can say otherwise")
    func theSwitch() throws {
        let source = try RepoRoot.source("App/Fernlet/Coaches/CoachMeetingFeature.swift")
        #expect(source.contains("static let isOnInShippingBuilds = false\n"))
        let halves = source.components(separatedBy: "#else")
        #expect(halves.count == 2)
        let release = try #require(halves.last?.components(separatedBy: "#endif").first)
        #expect(release.contains("static var isOn: Bool { isOnInShippingBuilds }"))
        #expect(!release.contains("testOverride") && !release.contains("arguments"))
        let shared = try #require(halves.first?.components(separatedBy: "#if DEBUG").first)
        #expect(!shared.contains("testOverride") && !shared.contains("ProcessInfo"))
    }

    @Test("One file states the hosted session, one joins it, and nobody hosts one")
    func oneRadio() throws {
        let files = try Self.shippingFiles()
        #expect(files.count > 500, "the scan is not looking at the app and the package")
        func holders(_ text: String) -> [String] { files.filter { $0.text.contains(text) }.map(\.path) }
        #expect(holders("hostedSession: HostedSession(") == ["FernletCoachMeetingNamespace.swift"])
        #expect(holders("ProximityGuestSession(") == ["ProximityCoachRadio.swift"])
        #expect(holders("namespace: .coachMeeting") == ["ProximityCoachRadio.swift"])
        #expect(holders("ProximityHostedSession(").isEmpty)
        // The page for a coach's new key has a button of that name. It is about Fernlet's own number, so neither file may know ProximityKit.
        let ownNumber = ["CoachLinkCopy+NewKey.swift", "CoachLinkNewKeyView.swift"]
        #expect(Set(holders("checkNumber")).isSubset(of: ownNumber), "ProximityKit's own digits are never shown")
        #expect(Set(holders("import ProximityKit")).isDisjoint(with: ownNumber))
    }

    @Test("The doubles are in DEBUG builds only")
    func doubles() throws {
        for name in ["CoachMeetingDouble", "CoachDeviceDouble", "CoachMeetTestScenes"] {
            let source = try RepoRoot.source("App/Fernlet/Coaches/\(name).swift")
            #expect(source.hasPrefix("#if DEBUG\n") && source.hasSuffix("#endif\n"))
            #expect(source.components(separatedBy: "#endif").count == 2 && !source.contains("#else"))
        }
    }
}
