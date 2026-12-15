import Foundation
import Testing
@testable import FernletHousehold

/// What a house row's body is (household step 4a): frozen tokens and bytes, what a newer Fernlet wrote, and keys this build
/// doesn't know, which an edit carries on.
@Suite struct HouseholdHouseBodyTests {
    private typealias Rig = HouseholdHouseSample

    private static func body(_ json: String) -> HouseholdHouseItemBody? { HouseholdHouseItemBody(decoding: Data(json.utf8)) }

    /// Inside every household's rows: a changed token is a thing nobody can draw any more.
    @Test func theThingsTokensAreFrozen() {
        #expect(HouseholdHouseThing.allCases.map(\.rawValue)
                == ["sofa", "bench", "lamp", "rug", "picture", "shelf", "basil", "monstera", "cactus", "daisy", "sprig"])
        #expect(HouseholdHouseThing.allCases.filter(\.hangsOnWall) == [.picture, .shelf])
        #expect(HouseholdHouseThing.allCases.filter(\.isPlant) == [.basil, .monstera, .cactus, .daisy, .sprig])
    }

    @Test func theBytesOfABodyAreFrozen() throws {
        let golden: [(HouseholdHouseThing, Int, Int, String)] = [
            (.sofa, 3, 1, #"{"col":3,"row":1,"thing":"sofa","v":1}"#),
            (.picture, 0, 0, #"{"col":0,"row":0,"thing":"picture","v":1}"#),
            (.sprig, 7, 3, #"{"col":7,"row":3,"thing":"sprig","v":1}"#)
        ]
        for (thing, col, row, json) in golden {
            let body = HouseholdHouseItemBody(thing, at: Rig.spot(col, row))
            #expect(String(decoding: try #require(body.encoded()), as: UTF8.self) == json)
            #expect(Self.body(json) == body)
            #expect(body.reading == .piece(thing, Rig.spot(col, row)))
        }
    }

    @Test func aKeyOfALaterFernletStaysInABodyThatIsMoved() throws {
        var body = try #require(Self.body(#"{"col":1,"colour":"red","row":2,"thing":"rug","v":1}"#))
        body.place(at: Rig.spot(4, 3))
        #expect(String(decoding: try #require(body.encoded()), as: UTF8.self) == #"{"col":4,"colour":"red","row":3,"thing":"rug","v":1}"#)
        #expect(body.reading == .piece(.rug, Rig.spot(4, 3)))
    }

    /// A later version, or a thing this build doesn't know: kept, never drawn.
    @Test func aNewerVersionOrAnUnknownThingIsANewerFernlets() throws {
        for json in [#"{"col":1,"row":1,"thing":"sofa","v":2}"#, #"{"col":1,"row":1,"thing":"armchair","v":1}"#, #"{"v":2}"#,
                     #"{"col":1,"row":1,"thing":"Sofa","v":1}"#] {
            let body = try #require(Self.body(json), "\(json)")
            #expect(body.reading == .newer, "\(json)")
        }
    }

    /// What no Fernlet writes is nothing: no version, off the grid, a number that isn't whole, too large.
    @Test func whatNoFernletWritesIsNothing() {
        for json in [#"{"col":1,"row":1,"thing":"sofa"}"#, #"{"col":1,"row":1,"thing":"sofa","v":0}"#, #"{"col":1,"row":1,"thing":"sofa","v":"1"}"#,
                     "[]", "{}", "sofa", ""] {
            #expect(Self.body(json) == nil, "\(json)")
        }
        for json in [#"{"col":8,"row":1,"thing":"sofa","v":1}"#, #"{"col":-1,"row":1,"thing":"sofa","v":1}"#, #"{"col":1,"row":4,"thing":"sofa","v":1}"#,
                     #"{"col":1.5,"row":1,"thing":"sofa","v":1}"#, #"{"row":1,"thing":"sofa","v":1}"#, #"{"col":1,"row":1,"v":1}"#,
                     #"{"col":1,"row":1,"thing":3,"v":1}"#] {
            #expect(Self.body(json)?.reading == HouseholdHouseItemBody.Reading.none, "\(json)")
        }
        let long = #"{"col":1,"row":1,"thing":"sofa","v":1,"note":""# + String(repeating: "x", count: 5_000) + #""}"#
        #expect(Self.body(long) == nil)
    }
}
