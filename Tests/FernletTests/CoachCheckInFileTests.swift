import CryptoKit
@testable import FernletCoachPairing
import Foundation
import Testing

/// What the check-in tests send.
enum CheckInSamples {
    static func day(_ day: Int) throws -> CalendarDay { try #require(CalendarDay(year: 2026, month: 12, day: day)) }

    static func amount(_ thousandths: Int, _ unit: Amount.Unit) throws -> Amount { try #require(Amount(thousandths: thousandths, unit: unit)) }
    static func measured(_ what: Measured.What, _ thousandths: Int, _ unit: Amount.Unit, on day: Int) throws -> Measured {
        let amount = try amount(thousandths, unit), day = try Self.day(day)
        return try #require(Measured(what, amount, on: day))
    }

    /// Every field there is, once.
    static func whole() throws -> CheckIn {
        var one = CheckIn(made: 1_798_000_000, since: try day(12), until: try day(26), name: "Alex", switchedOn: Set(CheckIn.Part.allCases))
        one.weight = try measured(.bodyWeight, 164_200, .pound, on: 26)
        (one.age, one.injuryNotes, one.avoid) = (34, .init(areas: [.init("knee", .severe)], note: "Left knee, since May"), .init(movements: ["lunge"], muscles: ["quads"], exercises: ["Lunge"]))
        let set = CheckIn.Exercise.Set(reps: 10, seconds: 40, weight: try amount(45_000, .pound), distance: try amount(400_000, .meter))
        one.workouts = [.init(id: HandOverSamples.id(1), day: try day(14), title: "Lower body", plan: HandOverSamples.id(2), planDay: 0, minutes: 48,
                              exercises: [.init(name: "Leg press", insteadOf: "Goblet squat", sets: [set]), .init(name: "Plank", isSkipped: true)])]
        one.food = [.init(day: try day(13), meals: [.init("Oatmeal", time: .breakfast, calories: 320, protein: 12, carbs: 54, fat: 6)])]
        one.measurements = [try measured(.waist, 31_500, .inch, on: 20)]
        (one.sleep, one.water, one.goal, one.note) = (.init(minutes: 430, nights: 13), Amount(thousandths: 56_000, unit: .fluidOunce), "Run 5 km", "Long week.\nKnee is fine.")
        (one.savedPlans, one.savedVideos) = ([HandOverSamples.id(2)], [HandOverSamples.id(3)])
        return one
    }

    static func receivingKey(_ seed: UInt8) throws -> ReceivingPrivateKey {
        ReceivingPrivateKey(try XWingMLKEM768X25519.PrivateKey(seedRepresentation: WireSamples.bytes(seed), publicKey: nil))
    }
}

/// The check-in as one file. **The saved file and document are never changed**: files made by a released app have to open for good.
struct CoachCheckInFileTests {
    private typealias File = CheckInFile
    private static let id = HandOverSamples.id(0x1D)
    /// The version, the checksum and the rest start here.
    private static let versionAt = 4, checksumAt = 6, lockedAt = 38

    private struct Bench {
        let phone = Curve25519.Signing.PrivateKey(), coach: ReceivingPrivateKey, checkIn: CheckIn
        init() throws { (coach, checkIn) = (try CheckInSamples.receivingKey(1), try CheckInSamples.whole()) }
        func file() throws -> Data { try File.make(checkIn, id: CoachCheckInFileTests.id, signedBy: PhoneLastingKey(phone), for: coach.publicHalf) }
    }

    /// With the checksum made good again, as someone who changes a file on purpose would.
    private static func mended(_ file: Data) -> Data { file.prefix(checksumAt) + Data(SHA256.hash(data: file.dropFirst(lockedAt))) + file.dropFirst(lockedAt) }
    /// Everything of a small file but the document is made as given.
    private static func small(_ document: Data, photos: Data = Data([0]), phone: Curve25519.Signing.PrivateKey = .init(), for key: ReceivingKey) throws -> Data {
        try File.make(document, id: id, photos: photos, signedBy: PhoneLastingKey(phone), for: key, step: 2_048)
    }

    // MARK: There and back

    @Test func aCheckInComesBackAsItWasSent() throws {
        let bench = try Bench(), file = try bench.file()
        let opened = try File.open(file, with: [try CheckInSamples.receivingKey(2), bench.coach])
        #expect(opened == File.Opened(id: Self.id, sender: bench.phone.publicKey.rawRepresentation, checkIn: bench.checkIn, receivingKey: bench.coach.publicHalf))
        #expect(HandOverFile(id: Self.id, kind: .checkIn, bytes: file.count, hash: WireSamples.bytes(1)) != nil)
        // An empty one is a check-in too, and says that nothing was sent.
        let empty = CheckIn(made: 1), none = try File.open(try File.make(empty, id: Self.id, signedBy: PhoneLastingKey(bench.phone), for: bench.coach.publicHalf), with: [bench.coach])
        #expect(none.checkIn == empty && none.checkIn.workouts == nil && none.checkIn.parts.isEmpty)
    }

    /// The size is always a multiple of 256 KiB, whatever is inside, and nothing of it can be read outside.
    @Test func theSizeSaysLittle() throws {
        #expect(File.step == 262_144 && File.mostBytes == 33_554_432)
        let bench = try Bench(), empty = try File.make(CheckIn(made: 1), id: Self.id, signedBy: PhoneLastingKey(bench.phone), for: bench.coach.publicHalf), whole = try bench.file()
        #expect(empty.count == File.step && whole.count == File.step)
        for secret in [Data("Alex".utf8), Data("Oatmeal".utf8), Self.id.wireBytes, bench.phone.publicKey.rawRepresentation, bench.coach.publicHalf.bytes.prefix(32)] { #expect(whole.range(of: secret) == nil) }
        // The same one twice gives two files, and what they start with is the same for everyone.
        #expect(try bench.file() != whole && whole.prefix(6) == Data("FCKI".utf8) + [0, 1])
        // At the edge of a step.
        for (count, steps) in [(2_048 - 1_174 - 117, 1), (2_048 - 1_174 - 116, 2)] {
            #expect(try Self.small(Data(count: count), for: bench.coach.publicHalf).count == steps * 2_048)
        }
    }

    // MARK: Files that don't open

    @Test func damageIsToldApartFromAWrongKey() throws {
        let bench = try Bench(), file = try bench.file(), other = try CheckInSamples.receivingKey(2)
        #expect(throws: File.Unopened.noKeyHere) { try File.open(file, with: []) }
        #expect(throws: File.Unopened.otherKey) { try File.open(file, with: [other]) }
        for place in [Self.checksumAt, Self.lockedAt, Self.lockedAt + 1_120, file.count - 1] {
            var bad = file
            bad[place] ^= 1
            #expect(throws: File.Unopened.damaged) { try File.open(bad, with: [bench.coach]) }
            #expect(throws: File.Unopened.damaged) { try File.open(bad, with: []) }
            // With a good checksum it is still never opened.
            if place >= Self.lockedAt { #expect(throws: File.Unopened.otherKey) { try File.open(Self.mended(bad), with: [bench.coach]) } }
        }
        for cut in [file.count - 1, File.step / 2, 38, 7] { #expect(throws: File.Unopened.damaged) { try File.open(file.prefix(cut), with: [bench.coach]) } }
        #expect(throws: File.Unopened.damaged) { try File.open(file + Data(count: File.step), with: [bench.coach]) }
    }

    @Test func otherThingsAndNewerOnesAreToldApart() throws {
        let bench = try Bench(), file = try bench.file()
        for junk in [Data(), Data("FCK".utf8), Data("%PDF-1.7 and more".utf8), Data("FCKI".utf8), Data("FCKI".utf8) + [0, 0] + file.dropFirst(6), Data(count: File.mostBytes + 1)] {
            #expect(throws: File.Unopened.notACheckIn) { try File.open(junk, with: [bench.coach]) }
        }
        var newer = file
        newer[Self.versionAt + 1] = 2
        #expect(throws: File.Unopened.needsUpdate) { try File.open(newer, with: [bench.coach]) }
        // A newer one may look different from here on.
        #expect(throws: File.Unopened.needsUpdate) { try File.open(Data("FCKI".utf8) + [0, 2, 9], with: []) }
        // One with photos is known and not read, whatever comes after their number.
        let photos = try Self.small(try #require(bench.checkIn.document()?.prefix(200)), photos: Data([3, 1, 2, 3]), for: bench.coach.publicHalf)
        #expect(throws: File.Unopened.needsUpdate) { try File.open(photos, with: [bench.coach], step: 2_048) }
    }

    // MARK: Forgeries

    /// A coach who got a check-in locks its inside for another coach. The signature names the key it was made for.
    @Test func itCantBePassedOnToAnotherCoach() throws {
        let bench = try Bench(), other = try CheckInSamples.receivingKey(2), document = try #require(CheckIn(made: 1).document())
        let forFirst = try Self.inside(try Self.small(document, phone: bench.phone, for: bench.coach.publicHalf), key: bench.coach)
        #expect(throws: Never.self) { try File.open(try Self.locked(forFirst, for: bench.coach.publicHalf), with: [bench.coach], step: 2_048) }
        #expect(throws: File.Unopened.notGenuine) { try File.open(try Self.locked(forFirst, for: other.publicHalf), with: [other], step: 2_048) }
    }

    /// Someone who knows the coach's receiving key can lock anything for it. Only a phone's own signature makes a check-in, and every part is under it.
    @Test func nothingInsideCanBeChanged() throws {
        let bench = try Bench(), document = try #require(CheckIn(made: 1).document())
        let good = try Self.inside(try Self.small(document, phone: bench.phone, for: bench.coach.publicHalf), key: bench.coach)
        for place in [0, 32, 96, 116 + 5] {
            var bad = good
            bad[place] ^= 1
            #expect(throws: File.Unopened.notGenuine) { try File.open(try Self.locked(bad, for: bench.coach.publicHalf), with: [bench.coach], step: 2_048) }
        }
        // Another phone's key over this phone's signature.
        let stranger = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation + good.dropFirst(32)
        #expect(throws: File.Unopened.notGenuine) { try File.open(try Self.locked(stranger, for: bench.coach.publicHalf), with: [bench.coach], step: 2_048) }
        // Something behind the end, which has to be nothing, and a length beyond it, which no signature can hold for.
        var hidden = good
        hidden[hidden.count - 1] = 1
        #expect(throws: File.Unopened.unreadable) { try File.open(try Self.locked(hidden, for: bench.coach.publicHalf), with: [bench.coach], step: 2_048) }
        var long = good
        long[112] = 0xFF
        #expect(throws: File.Unopened.notGenuine) { try File.open(try Self.locked(long, for: bench.coach.publicHalf), with: [bench.coach], step: 2_048) }
    }

    /// Signed by the phone, and still not a check-in.
    @Test func aGenuineFileMayBeUnreadable() throws {
        let bench = try Bench()
        for text in ["", "[]", "{}", #"{"made":1,"switchedOn":["mood"]}"#, #"{"made":1,"switchedOn":[],"age":34}"#] {
            let file = try Self.small(Data(text.utf8), for: bench.coach.publicHalf)
            #expect(throws: File.Unopened.unreadable) { try File.open(file, with: [bench.coach], step: 2_048) }
        }
        // A field from later is left out.
        let later = try File.open(try Self.small(Data(#"{"made":1,"switchedOn":[],"mood":"fine"}"#.utf8), for: bench.coach.publicHalf), with: [bench.coach], step: 2_048)
        #expect(later.checkIn == CheckIn(made: 1))
    }

    private static let info = PairingText(.checkInLock, version: 1).bytes, suite = HPKE.Ciphersuite.XWingMLKEM768X25519_SHA256_AES_GCM_256

    private static func inside(_ file: Data, key: ReceivingPrivateKey) throws -> Data {
        var lock = try HPKE.Recipient(privateKey: key.own, ciphersuite: suite, info: info, encapsulatedKey: Data(file.dropFirst(lockedAt).prefix(1_120)))
        return try lock.open(Data(file.dropFirst(lockedAt + 1_120)), authenticating: Data(file.prefix(6)))
    }

    private static func locked(_ inside: Data, for key: ReceivingKey) throws -> Data {
        var lock = try HPKE.Sender(recipientKey: XWingMLKEM768X25519.PublicKey(rawRepresentation: key.bytes), ciphersuite: suite, info: info)
        let start = Data("FCKI".utf8) + [0, 1]
        return mended(start + Data(count: 32) + (try lock.encapsulatedKey + lock.seal(inside, authenticating: start)))
    }

    // MARK: What may be in it

    @Test func onlyWhatIsSwitchedOnIsSent() throws {
        for part in CheckIn.Part.allCases where part != .photos {
            var one = try CheckInSamples.whole()
            #expect(one.parts.contains(part))
            one.switchedOn.remove(part)
            #expect(one.document() == nil, "\(part)")
        }
        // Switched on, with nothing to show for it, is something the coach may know.
        #expect(CheckIn(made: 1, switchedOn: Set(CheckIn.Part.allCases)).document() != nil)
    }

    @Test func everythingIsBounded() throws {
        let long = String(repeating: "a", count: 2_001), day = try CheckInSamples.day(1), meal = CheckIn.FoodDay.Meal("Soup", calories: 200), pound = try CheckInSamples.amount(1, .pound)
        let changes: [(String, (inout CheckIn) throws -> Void)] = [
            ("age", { $0.age = 0 }), ("age", { $0.age = 121 }), ("made", { $0.made = -1 }), ("name", { $0.name = "Al\nex" }), ("name", { $0.name = "\u{202E}xelA" }), ("name", { $0.name = " " }), ("name", { $0.name = "\u{200B}\u{2060}" }), ("name", { $0.name = "\u{2800}" }),
            ("goal", { $0.goal = String(long.prefix(501)) }), ("note", { $0.note = long }), ("note", { $0.note = "a\u{0}" }), ("areas", { $0.injuryNotes = .init(areas: Array(repeating: .init("knee", .mild), count: 2)) }), ("area", { $0.injuryNotes?.areas[0].area = "left knee" }), ("injury", { $0.injuryNotes?.note = long }),
            ("movement", { $0.avoid?.movements = [String(repeating: "a", count: 41)] }), ("muscle", { $0.avoid?.muscles = [""] }), ("until", { $0.until = day }),
            ("avoid", { $0.avoid = .init(exercises: Array(repeating: "Lunge", count: 101)) }), ("sleep", { $0.sleep = .init(minutes: 1_441, nights: 1) }), ("sleep", { $0.sleep = .init(minutes: 1, nights: 0) }),
            ("water", { $0.water = pound }), ("weight", { $0.weight = $0.measurements?.first }), ("measurements", { $0.measurements = [$0.weight].compactMap(\.self) }),
            ("plans", { $0.savedPlans = (0...500).map { _ in UUID() } }), ("workouts", { $0.workouts = Array(repeating: $0.workouts?.first, count: 101).compactMap(\.self) }),
            ("skipped", { $0.workouts?[0].exercises[0].isSkipped = true }), ("reps", { $0.workouts?[0].exercises[0].sets[0].reps = -1 }), ("lifted", { $0.workouts?[0].exercises[0].sets[0].weight = $0.water }),
            ("sets", { $0.workouts?[0].exercises[0].sets = Array(repeating: .init(reps: 1), count: 41) }), ("title", { $0.workouts?[0].title = "" }),
            ("meals", { $0.food = [.init(day: day, meals: Array(repeating: meal, count: 201))] }), ("twice", { $0.food = [.init(day: day, meals: []), .init(day: day, meals: [])] }),
            ("days", { $0.food = [.init(day: day, meals: []), .init(day: try CheckInSamples.day(15), meals: [])] }), ("calories", { $0.food?[0].meals[0].calories = -5 })
        ]
        for (name, change) in changes {
            var one = try CheckInSamples.whole()
            try change(&one)
            #expect(one.document() == nil, "\(name)")
            // Nor is one read that another app wrote so.
            let written = try JSONEncoder().encode(one)
            #expect(CheckIn(document: written) == nil, "\(name)")
        }
        var most = try CheckInSamples.whole()
        most.food = [.init(day: day, meals: Array(repeating: meal, count: 200)), .init(day: try CheckInSamples.day(14), meals: [])]
        #expect(most.document() != nil)
        #expect(CheckIn(document: Data(count: CheckInLimits.documentBytes + 1)) == nil)
    }

    /// Every list within its limit, and too much together. The app hears that this is why, and leaves days out.
    @Test func tooMuchTogetherIsSaid() throws {
        var one = try CheckInSamples.whole()
        let set = CheckIn.Exercise.Set(reps: 10, seconds: 40, weight: try CheckInSamples.amount(45_000, .pound)), exercise = CheckIn.Exercise(name: "Leg press", sets: Array(repeating: set, count: 40))
        one.workouts = [.init(id: UUID(), day: try CheckInSamples.day(1), title: "Legs", exercises: Array(repeating: exercise, count: 40))]
        #expect(throws: Never.self) { try File.make(one, id: Self.id, signedBy: PhoneLastingKey(.init()), for: try CheckInSamples.receivingKey(1).publicHalf) }
        one.workouts = Array(repeating: try #require(one.workouts?.first), count: 10)
        #expect(throws: File.NotMade.tooLarge) { try File.make(one, id: Self.id, signedBy: PhoneLastingKey(.init()), for: try CheckInSamples.receivingKey(1).publicHalf) }
        one.age = 0
        #expect(throws: File.NotMade.notValid) { try File.make(one, id: Self.id, signedBy: PhoneLastingKey(.init()), for: try CheckInSamples.receivingKey(1).publicHalf) }
    }

    /// The most a log may have, with the longest names, leaves room for the rest.
    @Test func aFullFoodLogFits() throws {
        var one = try CheckInSamples.whole()
        let name = String(repeating: "ñ", count: CheckInLimits.nameLength), meal = CheckIn.FoodDay.Meal(name, time: .breakfast, calories: 99_999, protein: 99_999, carbs: 99_999, fat: 99_999)
        one.food = [.init(day: try CheckInSamples.day(1), meals: Array(repeating: meal, count: CheckInLimits.meals))]
        let bytes = try #require(one.document()).count
        #expect(bytes < 100_000)
    }

    @Test func daysAndAmounts() throws {
        #expect(CalendarDay(year: 2028, month: 2, day: 29) != nil && CalendarDay(year: 2027, month: 2, day: 29) == nil && CalendarDay(year: 2100, month: 2, day: 29) == nil && CalendarDay(year: 2026, month: 4, day: 31) == nil)
        let newYear = try #require(CalendarDay(year: 2027, month: 1, day: 1)), leap = try #require(CalendarDay(year: 2028, month: 3, day: 1)), before = try #require(CalendarDay(year: 2028, month: 2, day: 28))
        #expect(try newYear.number - CheckInSamples.day(31).number == 1 && leap.number - before.number == 2)
        for text in ["2026-1-01", "2026-13-01", "2026-12", "2026-12-01 ", "+2026-12-01", "2026-12--1"] {
            #expect(throws: (any Error).self) { try JSONDecoder().decode([CalendarDay].self, from: Data("[\"\(text)\"]".utf8)) }
        }
        #expect(Amount(thousandths: -1, unit: .pound) == nil && Amount(thousandths: Amount.mostThousandths + 1, unit: .pound) == nil)
        #expect(Measured(.waist, try CheckInSamples.amount(1, .pound), on: newYear) == nil)
    }

    // MARK: Saved samples

    @Test func theDocumentIsFixed() throws {
        let document = try #require(try CheckInSamples.whole().document())
        #expect(String(decoding: document, as: UTF8.self) == Self.document)
        #expect(try CheckIn(document: Data(Self.document.utf8)) == CheckInSamples.whole())
    }

    /// A file saved when this version was new. It has a smaller step so that it fits in here, and is the same in every other way.
    @Test func aSavedFileStillOpens() throws {
        let file = try #require(Data(base64Encoded: Self.file, options: .ignoreUnknownCharacters)), phone = try Curve25519.Signing.PrivateKey(rawRepresentation: WireSamples.bytes(2))
        let opened = try CheckInFile.open(file, with: [try CheckInSamples.receivingKey(1)], step: 2_048)
        #expect(opened.id == Self.id && opened.sender == phone.publicKey.rawRepresentation && opened.checkIn == CheckIn(made: 1_798_000_000, name: "Alex", switchedOn: [.age]))
        #expect(WireSamples.hex(PairingText(.checkInLock, version: 1).adding(Data([7])).hash) == "b3d169439887f74cc7fa73feb1dcc34b64fc6808bfc2d6deb17514b38b24ab26" && WireSamples.hex(PairingText(.checkIn, version: 1).hash) == "1d1e24c6bc2c930b2ad9f21d2a1d4aad198b6cc5614569eaac7a50cdf250a438")
    }

    private static let document = #"{"age":34,"avoid":{"exercises":["Lunge"],"movements":["lunge"],"muscles":["quads"]},"food":[{"day":"2026-12-13","meals":[{"calories":320,"carbs":54,"fat":6,"name":"Oatmeal","protein":12,"time":"breakfast"}]}],"goal":"Run 5 km","injuryNotes":{"areas":[{"area":"knee","severity":"severe"}],"note":"Left knee, since May"},"made":1798000000,"measurements":[{"amount":{"thousandths":31500,"unit":"inch"},"day":"2026-12-20","what":"waist"}],"name":"Alex","note":"Long week.\nKnee is fine.","savedPlans":["02000000-0000-4000-8000-000000000002"],"savedVideos":["03000000-0000-4000-8000-000000000003"],"since":"2026-12-12","sleep":{"minutes":430,"nights":13},"switchedOn":["age","avoid","food","goal","injuryNotes","measurements","note","photos","sleep","water","weight","workouts"],"until":"2026-12-26","water":{"thousandths":56000,"unit":"fluidOunce"},"weight":{"amount":{"thousandths":164200,"unit":"pound"},"day":"2026-12-26","what":"bodyWeight"},"workouts":[{"day":"2026-12-14","exercises":[{"insteadOf":"Goblet squat","isSkipped":false,"name":"Leg press","sets":[{"distance":{"thousandths":400000,"unit":"meter"},"reps":10,"seconds":40,"weight":{"thousandths":45000,"unit":"pound"}}]},{"isSkipped":true,"name":"Plank","sets":[]}],"id":"01000000-0000-4000-8000-000000000001","minutes":48,"plan":"02000000-0000-4000-8000-000000000002","planDay":0,"title":"Lower body"}]}"#

    private static let file = """
        RkNLSQABWTDYv3Saq5QC4ALLJ9pRMXvr1SRHgXwZ2dLrhHXKufu1mQYO7JzHA/YDwOyd9XlLc/Kh
        DTsurjXwZpEQDITAL9fTso+jxGofQwfmmhpAeXjhYtI8dnigQitSL8JpHAFQIZrgNiiWs1lIJfmR
        fr1pVZue/x8XGWckvRn3cAVbfAyh3yQK2gWMq/Cy+wUwlPcvjvL0FS2rqdq1KB+fxM8J0skapRL2
        MetxbOM22v1Frub7ZrTlx5Bzc9as8UeSBNqw/QabeH7iidA6ePPyzJUWNjXrTN1UWl8rcmspdjYo
        xX00kEkU6HdhpZx6Dx1YCEZwR2JOFDnwihoCPeng4Anu3b/3PmJLJYXvtmYENQPWV+S9Dvs8evz+
        D7N8nkr8I0CwAUdaKCunROSK3PXTQzZZ+87B47C+CxmeV0igLoRr6OYt8XKYk39tDObs7jiBT7J6
        Kf3gMxS2gk/ZUTnJC0E1kbTxGXf2UbUvxabH5hR4smd78TXH03WBjfEP1YnfuWA8+RzBqQgY7W5X
        YRY9zTP4ELg/4Y7Xb5pge0pAF4/CYE09/IZkSQcXTZNJHY6aMkQSi4mN0dhh2pI55yjnRebLkYz1
        agEN3g5qfbnxgGkZMJPd3UjBghLinr6i6EW0T/D+1G4aMPjxzXO6eKOf0wG27YDXYNgTbbKf3Jcs
        WizLPMa3BCM0LZqefH6Cs16D4+nwJcNzYR307jP14yxO0SvFJJD3Fjt8OSKghDbkzrkuAHQxZfsf
        9dGS3eCJ/adCwfLKiYnsmfS3K4m2w+OsjFhJpMIi+wRlW5u7CUNw4iyHgUfywJ+B3ziw3wV8wkTp
        EcJSAq9day3YCLROMltCE0Ru2/90XzkXZUoPKF0q6RL0W9S3qH59yC1o3quT7zYIC4YP80UlbL+E
        qU7A8B00Rfe2M7bMVCZy3dyc0/Iq8eAyd4inJRQEWgck+PQ+VOJ1Ko0M6I8eAi9TmYywQv0OKhmU
        TpAKT2jh74OmTFROCzGLQmrdimbodQNHoYwpQtplPYy8+M6DKP7ixcqDqBrxAfCa/Bdj6Hr8KoUT
        n/Aga2McLU6x7vsvcdKoovvHKpnV6APE9+UAJakdXieP+TQ/X7w7xKXqH5HMcyciptccuxPgNU4u
        n5b4DH6qhXjqbv8fLRrGURC/ed7LXxlD1VkazTZX3H2PEq0OncZUNcCMASSCktWloq3jMFGUlxTJ
        QOEf5HIzrJzd66M793W9rAEhjtgFN6YgaSJ12q32obUxVX/t7LmL24DpTYqoXSBOx4r/QvQdukoK
        ClzSc3RLw9knKKjwL3jCs673ip76jT44XGuAAH/2iaRvppkbzyxQOroCa7jzvPs8xOpGg5MsAyBY
        1S8Q7KPYk0p3g5Ktxm1ytBNhHiNpR22XEO8H3qeQGqdpvXT85GyD2D+GVMUlTxXMWDGA/PLuIygr
        8iY4H0uPggVfyE3wRa6ti0J4PU/seT45tgohKHmWqEvxf9lTcI/a/aBRsE3cEK+pGtt9Hlo00swg
        05EwA8RZxsU/trZzkIlzqFB3bmqpEOp9ReN+HZoyfrkcDHgMRPhA18sWOL1TYsbMsLQq4taEyB1w
        V41R011CDXr9BlQlryDrQOlNN238DaxVIfeGilZbHBQI/6ygc2PeGxdWd1q1p7Tqo9r4UsdZ1eLc
        Eg04S0mNm1cJkC7zzx0TCkrsWnLf2O660s4Dh3ZvFFRjfrD6UooB+yMKG7CFUgPw2SYyNBLO9nVd
        puD5yE3UcjqdsG+xd0iXM4cnztumBIqixwtOtCeJmvUpWU39RTd9w1Z800H+/xC32PFP0zJFoo9h
        lznEuMIrjkl7FUYap9X4wnAfMeyPv/qo4TNOhX5JH2vSOeAdIhj752iyOcgoFjupmx/Yp4X2g+8l
        2rdaKnKtwJmUfioaWIk+uVcKy73B9gzwQeCZzr4yz08A8GZ5rTH1+FI2EHVnaNhJxkZdnL7tc4kI
        mkW17wAqxVFXOH6G3r3RBRBSFX+goVHWVDFXHmVCzMcQjtbQ0IYam9oezFKlxWiw9WDxbQBgnfR2
        T5/qFWjZzVN5Q+GuSuOFXL/HYdYSGhQ+aacpVF8CzaSsmvamyan/OJPNmToZCsFER4iky8YT8eca
        V2VAgu2cB5HL8tUYb7tadap6srzKoggdtSs09FJtQJaB2AR0t1fI8iwjbDNei5XPsXg10Gu7xhMd
        nN9cyt4Lsxjkmm6QRi48CAAfCv7y0yRw+I/edo+X7t2D6kdhVqMY/98Yor1RLCalJXilcqpoCB9t
        pL4D6rqXKpGLQeK90NSXWZErSRDdZ04R+KRS4sx2ZR1Sr4J7wqTEqL/5jHKrC3F0pUea2hJbuHD8
        X/+0g9wHj08+het/hcCk2bZ6nmhNMqJv/a5sQC+lsf3VJJhJFMJN3KiG8AFVwuSLp/mGkhQuZI+4
        Z2J0IiQtwe156lZyIu0e26BVQ7h8uKfYwMBZ4bXvFrWjLDVdDf+fS8OMKRdEMmS3P+LlC6TY0LNb
        KVo651FAjnhsHoQNCt0QVnDrMEJsL8Ssv64LJmzt9wCX8Kye16fbwiJwruPylnY2R024EqjTLjhk
        I1qS2ix7bq/q4b+hJI+GoZ3RsNcYTBeSPntExIwXQfoEpYyAe5yzdabE1y/P4WASLUvxuIKgYgVE
        0APXRBx5PV8AbLI6402sOh6qfXhSxlA1GEAxWeqS7Y/cemRw3NWW82uEEBXcl3eszFaOMEE=
        """
}
