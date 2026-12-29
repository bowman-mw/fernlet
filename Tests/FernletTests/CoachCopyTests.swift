@testable import FernletCoachPairing
import Foundation
import Testing

/// What a trainee gets of their own. **The saved document is never changed.**
struct CoachCopyTests {
    private static func whole() throws -> CopyDocument {
        let day = try CheckInSamples.day(20)
        let marks: [CopyDocument.Mark] = [.init(.pen, .yellow, at: 0, points: [.init(x: 0, y: 1), .init(x: 10_000, y: 2)]), .init(.angle, .red, at: 1_500, points: [.init(x: 1, y: 2), .init(x: 3, y: 4), .init(x: 5, y: 6)]),
                                          .init(.circle, .white, at: 2_000, points: [.init(x: 1, y: 2), .init(x: 3, y: 4)])]
        let clip = CopyDocument.Clip(id: HandOverSamples.id(2), day: day, angle: .side, milliseconds: 12_000, marks: marks)
        return CopyDocument(id: HandOverSamples.id(1), made: 1_798_000_000, exercises: [.init(name: "Goblet squat", workOn: "Knees out.\nSlow on the way down.", clips: [clip]), .init(name: "Row")],
                            measurements: [try CheckInSamples.measured(.plank, 65_000, .second, on: 20)])
    }

    @Test func aCopyComesBackAsAnItem() throws {
        let copy = try Self.whole(), item = try copy.item()
        #expect(item.kind == .copy && item.id == copy.id && copy.clips.map(\.id) == [HandOverSamples.id(2)])
        #expect(try CopyDocument(item) == copy)
        #expect(String(decoding: item.document, as: UTF8.self) == Self.document)
    }

    /// The only text there is besides words of the format: an exercise's name and what to work on. Whoever adds a field has to come by here.
    @Test func thereIsNoPlaceForAnotherNote() throws {
        func texts(_ value: Any, at place: String, _ found: inout [String]) {
            if let all = value as? [String: Any] { for (key, inside) in all { texts(inside, at: place + "." + key, &found) } } else
            if let all = value as? [Any] { for inside in all { texts(inside, at: place, &found) } } else if value is String { found.append(place) }
        }
        var found: [String] = []
        texts(try JSONSerialization.jsonObject(with: try Self.whole().data()), at: "", &found)
        #expect(Set(found) == [".format", ".id", ".exercises.name", ".exercises.workOn", ".exercises.clips.id", ".exercises.clips.day", ".exercises.clips.angle", ".exercises.clips.marks.shape", ".exercises.clips.marks.ink",
                               ".measurements.what", ".measurements.day", ".measurements.amount.unit"])
        // Every field that can be missing is there in the sample.
        func hasNil(_ value: Any) -> Bool { Mirror(reflecting: value).children.contains { child in
            let inside = Mirror(reflecting: child.value)
            return inside.displayStyle == .optional && inside.children.isEmpty || hasNil(child.value)
        } }
        #expect(try !hasNil(Self.whole().exercises[0]))
    }

    @Test func aCopyIsBounded() throws {
        let changes: [(inout CopyDocument) -> Void] = [
            { $0.exercises[0].name = "a\nb" }, { $0.exercises[0].name = "" }, { $0.exercises[0].workOn = String(repeating: "a", count: 501) }, { $0.exercises[0].clips[0].milliseconds = 30_001 },
            { $0.exercises[0].clips[0].marks[0].points.removeLast() }, { $0.exercises[0].clips[0].marks[0].points[0].x = 10_001 }, { $0.exercises[0].clips[0].marks[0].at = 12_001 }, { $0.exercises[0].clips[0].marks[1].points.removeLast() },
            { $0.exercises[0].clips += $0.exercises[0].clips }, { $0.exercises += Array(repeating: $0.exercises[1], count: 49) }, { $0.measurements = Array(repeating: $0.measurements[0], count: 501) }, { $0.made = -1 }
        ]
        for change in changes {
            var copy = try Self.whole()
            change(&copy)
            #expect(throws: CopyDocument.NotMade.notValid) { try copy.item() }
            let document = try Self.written(copy), item = try #require(HandOverItem(id: copy.id, kind: .copy, document: document))
            #expect(throws: CopyDocument.Unreadable.cannotRead) { try CopyDocument(item) }
        }
        var large = try Self.whole()
        large.exercises[0].clips[0].marks = Array(repeating: .init(.pen, .red, at: 1, points: Array(repeating: .init(x: 9_999, y: 9_999), count: 2_000)), count: 13)
        #expect { try large.item() } throws: { if case CopyDocument.NotMade.tooLarge(let bytes) = $0 { bytes > HandOverItem.mostBytes } else { false } }
    }

    private static func written(_ copy: CopyDocument) throws -> Data {
        let body = String(decoding: try JSONEncoder().encode(copy), as: UTF8.self)
        return Data((#"{"format":"fernlet.coach.copy","version":1,"# + body.dropFirst()).utf8)
    }

    @Test func otherDocumentsAreToldApart() throws {
        let copy = try Self.whole(), good = try copy.item()
        #expect(throws: CopyDocument.Unreadable.cannotRead) { try CopyDocument(try #require(HandOverItem(id: UUID(), kind: .copy, document: good.document))) }
        #expect(throws: CopyDocument.Unreadable.cannotRead) { try CopyDocument(try #require(HandOverItem(id: copy.id, kind: .plan, document: good.document))) }
        for (text, failure) in [("{}", CopyDocument.Unreadable.cannotRead), (#"{"format":"x","version":1}"#, .cannotRead), (#"{"format":"fernlet.coach.copy","version":2}"#, .needsUpdate), (#"{"format":"fernlet.coach.copy","version":0}"#, .cannotRead)] {
            #expect(throws: failure) { try CopyDocument(try #require(HandOverItem(id: copy.id, kind: .copy, document: Data(text.utf8)))) }
        }
    }

    private static let document = #"{"exercises":[{"clips":[{"angle":"side","day":"2026-12-20","id":"02000000-0000-4000-8000-000000000002","marks":[{"at":0,"ink":"yellow","points":[0,1,10000,2],"shape":"pen"},{"at":1500,"ink":"red","points":[1,2,3,4,5,6],"shape":"angle"},{"at":2000,"ink":"white","points":[1,2,3,4],"shape":"circle"}],"milliseconds":12000}],"name":"Goblet squat","workOn":"Knees out.\nSlow on the way down."},{"clips":[],"name":"Row"}],"format":"fernlet.coach.copy","id":"01000000-0000-4000-8000-000000000001","made":1798000000,"measurements":[{"amount":{"thousandths":65000,"unit":"second"},"day":"2026-12-20","what":"plank"}],"version":1}"#
}
