import Foundation
import Testing
@testable import FernletHousehold

/// The bodies and values of plants and pets (household step 4b): frozen bytes, frozen items, what a body reads as, a look made
/// one a row may say, and the day number.
@Suite struct HouseholdPetsBodyTests {
    private typealias Sample = HouseholdPetsSample

    @Test func aDrinksBytesAndItemsAreFrozen() throws {
        let plant = Sample.item(0x11)
        let bytes = try #require(HouseholdPlantDrinkBody(plant: plant, day: 20_833).encoded())
        #expect(String(decoding: bytes, as: UTF8.self) == #"{"day":20833,"plant":"11111111111111111111111111111111","v":1}"#)
        #expect(HouseholdPlantDrinkBody.item(plant: plant, day: 20_833).hex == "75b070e47ac368a9cd56c6b15913444b")
        #expect(HouseholdPlantDrinkBody.grownItem(plant: plant).hex == "6039d95d43a1b885e2244967c251a2ae")
        #expect(HouseholdPlantDrinkBody(decoding: bytes)?.reading == .drink(plant: plant, day: 20_833))
    }

    @Test func aPetsBytesAreFrozen() throws {
        let dog = try #require(HouseholdPetBody(.fresh(.dog, name: "  Biscuit\n")).encoded())
        #expect(String(decoding: dog, as: UTF8.self)
            == #"{"coat":"plain","collar":0,"ears":"floppy","eyes":0,"kind":"dog","main":0,"name":"Biscuit","second":1,"size":"medium","v":1}"#)
        let bird = try #require(HouseholdPetBody(.fresh(.bird, name: "Kiwi")).encoded())
        #expect(String(decoding: bird, as: UTF8.self)
            == #"{"coat":"plain","collar":0,"eyes":0,"kind":"bird","main":0,"name":"Kiwi","second":1,"size":"small","v":1}"#)
    }

    /// A later version or a token this build doesn't know is a newer Fernlet's; a missing key or a name of nothing is none.
    @Test func whatAPetsBodyReadsAs() {
        func reading(_ text: String) -> HouseholdPetBody.Reading? { HouseholdPetBody(decoding: Data(text.utf8))?.reading }
        let base = #""collar":0,"eyes":0,"main":0,"name":"Mo","second":1,"size":"small""#
        #expect(reading(#"{\#(base),"coat":"tabby","kind":"cat","v":2}"#) == .newer)
        #expect(reading(#"{\#(base),"coat":"tabby","kind":"ferret","v":1}"#) == .newer)
        #expect(reading(#"{\#(base),"coat":"merle","kind":"dog","v":1}"#) == .newer)
        #expect(reading(#"{\#(base),"coat":"tabby","ears":"curly","kind":"cat","v":1}"#) == .newer)
        #expect(reading(#"{"coat":"tabby","kind":"cat","name":"Mo","size":"small","v":1}"#) == HouseholdPetBody.Reading.none)
        #expect(reading(#"{"collar":0,"eyes":0,"main":0,"name":"  ","second":1,"size":"small","coat":"tabby","kind":"cat","v":1}"#)
            == HouseholdPetBody.Reading.none)
        // A coat not of the kind reads as the kind's first; numbers out of range are brought into it; a cat has its ears.
        guard case .pet(let look)? = reading(#"{"collar":9,"eyes":-3,"main":7,"name":"Mo","second":1,"size":"small","coat":"saddle","kind":"cat","v":1}"#) else {
            Issue.record("not a pet")
            return
        }
        #expect(look.coat == .tuxedo && look.collar == 5 && look.eyes == 0 && look.main == 5 && look.ears == .pointy)
    }

    @Test func aLookIsMadeOneARowMaySay() {
        var look = HouseholdPetLook.fresh(.rabbit, name: "x")
        look.name = " \u{7}Clover the bunny who is far too long a name "
        look.ears = nil
        look.coat = .calico
        let normalized = look.normalized
        #expect(normalized.name == "Clover the bunny who is far to" && normalized.name.count == HouseholdBounds.maxPetNameCharacters)
        #expect(normalized.coat == .plain && normalized.ears == .pointy)
        var bird = HouseholdPetLook.fresh(.bird, name: "Kiwi")
        bird.ears = .floppy
        #expect(bird.normalized.ears == nil && HouseholdPetCoat.coats(for: .bird) == [.plain, .patches, .spots])
        #expect(!HouseholdPetLook.fresh(.cat, name: " \n ").isNamed)
    }

    @Test func aTokenIsNeverChanged() {
        #expect(HouseholdPetKind.allCases.map(\.rawValue) == ["dog", "cat", "rabbit", "bird"])
        #expect(HouseholdPetCoat.allCases.map(\.rawValue) == ["plain", "patches", "spots", "saddle", "tuxedo", "tabby", "calico", "ginger"])
        #expect(HouseholdPetEars.allCases.map(\.rawValue) == ["pointy", "floppy"])
        #expect(HouseholdPetSize.allCases.map(\.rawValue) == ["small", "medium", "large"])
        #expect(HouseholdPetCoat.coats(for: .dog) == [.plain, .patches, .spots, .saddle])
        #expect(HouseholdPetCoat.coats(for: .cat) == [.tuxedo, .tabby, .calico, .ginger])
    }

    /// A day is the date's start of day in the calendar given, counted from 1970-01-01.
    @Test func aDayIsCountedInTheCalendarGiven() throws {
        let instant = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15 08:00 UTC
        #expect(HouseholdDay.number(of: instant, calendar: Sample.calendar) == 20_833)
        var tokyo = Calendar(identifier: .gregorian), honolulu = Calendar(identifier: .gregorian)
        tokyo.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        honolulu.timeZone = try #require(TimeZone(identifier: "Pacific/Honolulu"))
        #expect(HouseholdDay.number(of: instant.addingTimeInterval(16 * 3_600), calendar: tokyo) == 20_834)
        #expect(HouseholdDay.number(of: instant, calendar: honolulu) == 20_832)
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = Sample.calendar.timeZone
        #expect(HouseholdDay.number(of: instant, calendar: japanese) == 20_833)
        #expect(HouseholdDay.number(of: Date(timeIntervalSince1970: -86_400 * 3), calendar: Sample.calendar) == 0)
    }

    /// A key a later Fernlet added stays through a change made here.
    @Test func aKeyOfALaterFernletSurvivesAChange() throws {
        let text = #"{"coat":"plain","collar":0,"ears":"floppy","eyes":0,"kind":"dog","main":0,"name":"Rex","second":1,"size":"medium","tail":"long","v":1}"#
        var body = try #require(HouseholdPetBody(decoding: Data(text.utf8)))
        var look = HouseholdPetLook.fresh(.dog, name: "Rex")
        look.collar = 3
        body.set(look)
        let written = try #require(body.encoded())
        #expect(String(decoding: written, as: UTF8.self).contains(#""tail":"long""#) && String(decoding: written, as: UTF8.self).contains(#""collar":3"#))
    }
}
