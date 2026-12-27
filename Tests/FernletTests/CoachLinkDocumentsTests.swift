import FernletCoachLink
import FernletCoachPairing
import FernletDomainModel
import Foundation
import Testing

/// A plan or a recipe as the document that is handed over in person, and the module that carries it.
struct CoachLinkDocumentsTests {
    private static func outcome(_ data: Data, _ kind: CoachLinkKind = .plan, id: UUID = CoachLinkSamples.planLink.id,
                                from coach: UUID = CoachLinkSamples.coachID) -> Result<CoachLink, CoachLinkReadFailure> {
        do throws(CoachLinkReadFailure) {
            return .success(try CoachLinkDocuments.link(in: data, kind: kind, id: id, from: coach))
        } catch {
            return .failure(error)
        }
    }

    @Test("What is handed over is what a link holds")
    func roundTrip() throws {
        for link in [CoachLinkSamples.planLink, CoachLinkSamples.recipeLink, CoachLinkSamples.weightedLink] {
            #expect(try Self.outcome(CoachLinkDocuments.data(for: link), link.kind, id: link.id) == .success(link))
        }
    }

    @Test("Another coach, another id, another kind and a changed document are refused")
    func refusals() throws {
        let data = try CoachLinkDocuments.data(for: CoachLinkSamples.planLink), text = String(decoding: data, as: UTF8.self)
        #expect(Self.outcome(data, from: CoachLinkSamples.id(9)) == .failure(.incomplete))
        #expect(Self.outcome(data, id: CoachLinkSamples.id(9)) == .failure(.incomplete))
        #expect(Self.outcome(data, .recipe) == .failure(.incomplete))
        #expect(Self.outcome(data.dropLast()) == .failure(.incomplete))
        #expect(Self.outcome(Data(count: CoachLinkDocuments.maxBytes + 1)) == .failure(.incomplete))
        // A newer plan asks for an update, as a link does.
        let newer = text.replacingOccurrences(of: "\"schemaVersion\":2", with: "\"schemaVersion\":99")
        try #require(newer != text)
        #expect(Self.outcome(Data(newer.utf8)) == .failure(.needsUpdate))
    }

    @Test("A link that names no coach by id isn't handed over")
    func namesTheCoach() {
        let nobody = CoachLink(coach: CoachLinkCoach(name: "Sam"), content: .recipe(CoachLinkSamples.recipe))
        #expect(throws: CoachLinkMakeFailure.invalidContent) { try CoachLinkDocuments.data(for: nobody) }
    }

    @Test("A plan too long for a link can still be handed over")
    func longerThanALink() throws {
        let days = (1...30).map { day in
            CoachPlanDay(dayIndex: day, title: "Day \(day)", sessions: [CoachSession(title: "Session", exercises: (1...8).map {
                CoachExercise(name: "Lift \(day * $0)", sets: 3, reps: "8", guidance: "Slow on the way down, cue \(day * 31 + $0 * 7)")
            })])
        }
        let plan = CoachPlan(title: "A month", coachDisplayName: "", days: days), link = CoachLink(coach: CoachLinkSamples.coach, content: .plan(plan))
        #expect(throws: CoachLinkMakeFailure.self) { try CoachLinkWriter.url(for: link) }
        let data = try CoachLinkDocuments.data(for: link)
        #expect(data.count > CoachLinkLimits.maxDocumentBytes && Self.outcome(data, id: link.id) == .success(link))
        #expect(HandOverItem(id: link.id, kind: .plan, document: data) != nil)
    }

    // MARK: The modules

    @Test("The document and the item have the same limit")
    func sameLimit() {
        #expect(CoachLinkDocuments.maxBytes == HandOverItem.mostBytes)
    }

    @Test("The pairing module reaches nothing else, and imports only Foundation and CryptoKit")
    func dependencies() throws {
        #expect(try MessagesExtensionBoundaryTests.linkedModuleClosure(of: ["FernletCoachPairing"]) == ["FernletCoachPairing"])
        let folder = RepoRoot.url.appending(path: "FernletKit/Sources/FernletCoachPairing")
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        var imports: Set<String> = [], count = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            count += 1
            let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
            imports.formUnion(lines.filter { $0.contains("import ") && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.map(String.init))
        }
        #expect(count >= 17 && imports == ["import Foundation", "import CryptoKit"])
    }
}
