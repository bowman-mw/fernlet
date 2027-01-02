import CryptoKit
@testable import FernletCoachLink
import FernletDomainModel
import Foundation
import Testing

/// The coach link format, version 1: what the writer makes, what the reader gives back, and every way a link
/// can arrive wrong. ``CoachLinkFixtures`` holds the pinned links and ``CoachLinkSamples`` what is in them.
struct CoachLinkFormatTests {

    // MARK: Helpers

    /// The reader's answer at the time the samples were made, unless told otherwise.
    private static func outcome(_ url: URL, now: Date = CoachLinkSamples.made) -> Result<CoachLink, CoachLinkReadFailure> {
        do throws(CoachLinkReadFailure) {
            return .success(try CoachLinkReader.read(url, now: now))
        } catch {
            return .failure(error)
        }
    }

    /// A frame put together here byte by byte, compressed by Foundation, so the reader is checked against
    /// something other than its own writer.
    private static func frame(_ document: Data, kind: UInt8 = 0x50, version: UInt8 = 1, declared: Int? = nil) throws -> Data {
        let length = declared ?? document.count
        var bytes = Data([0x43, version, kind, UInt8(length >> 8 & 0xFF), UInt8(length & 0xFF)])
        bytes.append(contentsOf: SHA256.hash(data: document).prefix(4))
        bytes.append(try (document as NSData).compressed(using: .zlib) as Data)
        return bytes
    }

    /// The address holding `frame`.
    private static func url(_ frame: Data, path: String = "plan", prefix: String = "v1.") throws -> URL {
        try #require(URL(string: "https://fernlet.com/\(path)/#\(prefix)\(CoachLinkPacking.text(for: frame))"))
    }

    /// The JSON inside `link`, as text.
    private static func documentText(of link: CoachLink) throws -> String {
        let url = try CoachLinkWriter.url(for: link)
        let packed = try #require(url.absoluteString.components(separatedBy: "#v1.").last)
        let frame = try #require(CoachLinkPacking.data(from: packed))
        return String(decoding: try CoachLinkFrame.document(in: frame, kind: link.kind), as: UTF8.self)
    }

    /// The outcome of the plan sample's document with `old` put as `new`, its checksum made right again.
    private static func outcome(replacing old: String, with new: String) throws -> Result<CoachLink, CoachLinkReadFailure> {
        let text = try documentText(of: CoachLinkSamples.planLink)
        try #require(text.contains(old), "the document has no \(old)")
        return outcome(try url(frame(Data(text.replacingOccurrences(of: old, with: new).utf8))))
    }

    /// Whether the system's own link finder takes the whole of `address` out of `before` + it + `after`.
    private static func found(_ address: String, by detector: NSDataDetector, before: String = "", after: String = "") -> Bool {
        let text = before + address + after
        let matches = detector.matches(in: text, range: NSRange(location: 0, length: text.utf16.count))
        return matches.count == 1
            && matches.first?.range == NSRange(location: before.utf16.count, length: address.utf16.count)
    }

    private static func detector() throws -> NSDataDetector {
        try NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    }

    /// `count` bytes that follow from `seed`.
    private static func filler(_ count: Int, seed: UInt64) -> Data {
        var state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
        return Data((0..<count).map { _ in
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return UInt8(truncatingIfNeeded: state >> 24)
        })
    }

    // MARK: There and back

    @Test("A plan and a recipe come back as they were sent")
    func roundTrips() throws {
        for link in [CoachLinkSamples.planLink, CoachLinkSamples.recipeLink] {
            let url = try CoachLinkWriter.url(for: link)
            #expect(CoachLinkReader.isCoachLink(url))
            #expect(Self.outcome(url) == .success(link))
        }
        guard case .plan(let plan) = CoachLinkSamples.planLink.content else { Issue.record("no plan"); return }
        #expect(plan == CoachLinkSamples.plan)
        #expect(plan.schemaVersion == 2)
    }

    @Test("A coach's weight is in the link as entered; a wrong one costs only itself, and no weight is no key")
    func weights() throws {
        let url = try CoachLinkWriter.url(for: CoachLinkSamples.weightedLink)
        #expect(Self.outcome(url) == .success(CoachLinkSamples.weightedLink))
        let text = try Self.documentText(of: CoachLinkSamples.weightedLink)
        for key in [#""weight":{"unit":"kg","value":60}"#, #""weight":{"unit":"lb","value":45}"#,
                    #""weight":{"unit":"kg","value":7.25}"#, #""schemaVersion":2"#] {
            #expect(text.contains(key), "\(key)")
        }
        #expect(text.components(separatedBy: #""weight""#).count == 4, "the plank has none, and no key")
        #expect(!(try Self.documentText(of: CoachLinkSamples.planLink)).contains(#""weight""#))
        // The same document with one weight in a unit nobody reads: the plan opens, that exercise has none.
        let broken = text.replacingOccurrences(of: #"{"unit":"lb","value":45}"#, with: #"{"unit":"stone","value":45}"#)
        guard case .success(let link) = Self.outcome(try Self.url(Self.frame(Data(broken.utf8)))),
              case .plan(let plan) = link.content else { Issue.record("the plan did not open"); return }
        #expect(plan.days[0].sessions[0].exercises.map { $0.weight?.text } == ["60 kg", nil, "7.25 kg", nil])
    }

    @Test("The pinned links still open, to exactly what they were made from")
    func pinnedLinks() throws {
        let plan = try #require(URL(string: CoachLinkFixtures.plan))
        let recipe = try #require(URL(string: CoachLinkFixtures.recipe))
        #expect(Self.outcome(plan) == .success(CoachLinkSamples.planLink))
        #expect(Self.outcome(recipe) == .success(CoachLinkSamples.recipeLink))
        #expect(CoachLinkReader.digest(plan) == "4649714bed10497ab5b26f47c45b567d5b7933e244050000072b13563a26ac8a")
        #expect(CoachLinkReader.digest(recipe) == "546be400d6745abf044da37f5925d0632b6fa4aa92007152c2c90629869ba974")
    }

    @Test("The https and fernlet:// forms are one link, with or without the last slash")
    func bothForms() throws {
        for (address, kind) in [(CoachLinkFixtures.plan, "plan"), (CoachLinkFixtures.recipe, "recipe")] {
            let https = try #require(URL(string: address))
            let fragment = try #require(address.components(separatedBy: "#").last)
            for other in ["fernlet://\(kind)/#", "fernlet://\(kind)#", "https://fernlet.com/\(kind)#", "HTTPS://Fernlet.com/\(kind)/#"] {
                let url = try #require(URL(string: other + fragment))
                #expect(Self.outcome(url) == Self.outcome(https), "\(other)")
                #expect(CoachLinkReader.digest(url) == CoachLinkReader.digest(https), "\(other)")
            }
        }
        let plan = try #require(URL(string: CoachLinkFixtures.plan)), recipe = try #require(URL(string: CoachLinkFixtures.recipe))
        #expect(CoachLinkReader.digest(plan) != CoachLinkReader.digest(recipe))
    }

    // MARK: The coach

    @Test("The coach is written once, by id, and fills the plan when read")
    func coachIsWrittenOnce() throws {
        let text = try Self.documentText(of: CoachLinkSamples.planLink)
        #expect(text.components(separatedBy: "\"Sam\"").count == 2, "the coach's name is in the document more than once")
        #expect(text.components(separatedBy: CoachLinkSamples.coachID.uuidString).count == 2)
        // A plan that names another coach inside is still the link's coach's.
        let claimed = try Self.outcome(replacing: "\"coachDisplayName\":\"\"", with: "\"coachDisplayName\":\"Riley\"").get()
        guard case .plan(let plan) = claimed.content else { Issue.record("no plan"); return }
        #expect(plan.coachDisplayName == "Sam")
        #expect(plan.coachID == CoachLinkSamples.coachID)
    }

    @Test("An id is a UUID and never a name, the coach's and the addressee's")
    func idsAreNeverNames() throws {
        let addressed = CoachLink(id: CoachLinkSamples.id(9), made: CoachLinkSamples.made, coach: CoachLinkSamples.coach,
                                  addressee: CoachLinkSamples.id(0xAD), content: .plan(CoachLinkSamples.plan))
        #expect(try Self.documentText(of: addressed).contains("\"to\":\"\(CoachLinkSamples.id(0xAD).uuidString)\""))
        #expect(Self.outcome(try CoachLinkWriter.url(for: addressed)) == .success(addressed))
        #expect(try !Self.documentText(of: CoachLinkSamples.planLink).contains("\"to\""))
        #expect(try Self.outcome(replacing: "\"newVideos\":2", with: "\"newVideos\":2,\"to\":\"Michael\"") == .failure(.incomplete))
        #expect(try Self.outcome(replacing: CoachLinkSamples.coachID.uuidString, with: "Sam") == .failure(.incomplete))
    }

    @Test("A name from a link is one short line with nothing hidden in it")
    func namesAreCleaned() {
        #expect(CoachLinkCoach(name: "  Sam\n\u{202E}Lee\u{0007} ").name == "Sam Lee")
        #expect(CoachLinkCoach(name: String(repeating: "a", count: 500)).name.count == CoachLinkLimits.maxCoachNameCharacters)
        let nameless = CoachLink(coach: CoachLinkCoach(name: " \n"), content: .recipe(CoachLinkSamples.recipe))
        #expect(nameless.coach == nil)
    }

    // MARK: Length

    @Test("A link is at most 3,400 characters, and a plan that needs more is refused with its length")
    func lengthLimit() throws {
        var made = 0, refused = 0
        for size in stride(from: 2, through: 40, by: 2) {
            let days = (1...2).map { day in
                CoachPlanDay(dayIndex: day, title: "Day", sessions: [CoachSession(title: "Day", exercises: (0..<(size / 2)).map {
                    CoachExercise(name: "Lift \($0)", sets: 3, reps: "8",
                                  guidance: Self.filler(60, seed: UInt64(size * 100 + day * 50 + $0)).base64EncodedString())
                })])
            }
            let plan = CoachPlan(planID: CoachLinkSamples.id(size), title: "Long", coachDisplayName: "", days: days)
            do throws(CoachLinkMakeFailure) {
                let url = try CoachLinkWriter.url(for: CoachLink(made: CoachLinkSamples.made, content: .plan(plan)))
                #expect(url.absoluteString.count <= 3_400)
                made += 1
            } catch {
                guard case .tooLong(let characters) = error else { Issue.record("\(error)"); continue }
                #expect(characters > 3_400)
                refused += 1
            }
        }
        #expect(made > 3 && refused > 3, "made \(made), refused \(refused)")
    }

    @Test("Content a phone would refuse never becomes a link")
    func invalidContent() {
        var noServings = CoachLinkSamples.recipe, longName = CoachLinkSamples.recipe
        noServings.servings = 0
        longName.name = String(repeating: "a", count: 150)
        var newer = CoachLinkSamples.plan
        newer.schemaVersion = 3
        let empty = CoachPlan(title: "Empty", coachDisplayName: "", days: [])
        for content in [CoachLinkContent.recipe(noServings), .recipe(longName), .plan(empty), .plan(newer)] {
            #expect(throws: CoachLinkMakeFailure.invalidContent) { try CoachLinkWriter.url(for: CoachLink(content: content)) }
        }
    }

    // MARK: Separators and Messages

    @Test("A \"_\" stands after every 64 characters, and any other character there is refused")
    func separators() throws {
        let packed = try #require(CoachLinkFixtures.plan.components(separatedBy: "#v1.").last)
        let places = Array(stride(from: 64, to: packed.count, by: 65))
        #expect(places.count > 5)
        for place in places {
            var characters = Array(packed)
            #expect(characters[place] == "_")
            characters[place] = "A"
            let url = try #require(URL(string: "https://fernlet.com/plan/#v1." + String(characters)))
            #expect(Self.outcome(url) == .failure(.incomplete), "separator at \(place)")
        }
        // Never one after the last characters, and lengths either side of a whole run come back.
        for count in [1, 63, 64, 65, 128, 129, 192] {
            let plain = String(repeating: "_", count: count)
            let text = CoachLinkPacking.separated(plain)
            #expect(text.count == count + (count - 1) / 64)
            #expect(CoachLinkPacking.unseparated(text) == plain)
        }
        #expect(CoachLinkPacking.unseparated(String(repeating: "_", count: 65)) == nil)
    }

    @Test("The system's link finder takes the whole address, alone and in a sentence")
    func foundWhole() throws {
        let detector = try Self.detector()
        var addresses = [CoachLinkFixtures.plan, CoachLinkFixtures.recipe, CoachLinkFixtures.separatedShort, CoachLinkFixtures.separatedLong]
        for seed in 1...200 {
            addresses.append(try CoachLinkWriter.url(for: CoachLinkSamples.variedLink(seed)).absoluteString)
            // Longer ones, up to the limit, whatever a frame might hold.
            addresses.append(try Self.url(Self.filler(400 + seed * 10, seed: UInt64(seed))).absoluteString)
        }
        #expect(Set(addresses).count == 404)
        let cut = addresses.filter { address in
            !(Self.found(address, by: detector)
                && Self.found(address, by: detector, before: "Here is your week: ", after: " Tell me how it goes."))
        }
        #expect(cut.isEmpty, "\(cut.count) of \(addresses.count) addresses were not found whole")
    }

    @Test("The check can fail: a long link without separators is cut")
    func unseparatedIsCut() throws {
        #expect(CoachLinkFixtures.unseparated.count == 6_170)
        #expect(try !Self.found(CoachLinkFixtures.unseparated, by: Self.detector()))
        #expect(!CoachLinkMessageCheck.findsWhole(CoachLinkFixtures.unseparated))
        #expect(CoachLinkMessageCheck.findsWhole(CoachLinkFixtures.separatedLong))
    }

    // MARK: Damage

    @Test("A link cut short anywhere is incomplete")
    func cutLinks() throws {
        for address in [CoachLinkFixtures.plan, CoachLinkFixtures.recipe] {
            let start = try #require(address.firstIndex(of: "#"))
            let base = address.distance(from: address.startIndex, to: start)
            for length in [base, base + 1, base + 2, base + 3, base + 4] + Array(stride(from: 50, to: address.count, by: 50)) + [address.count - 1] {
                let url = try #require(URL(string: String(address.prefix(length))))
                #expect(CoachLinkReader.isCoachLink(url))
                #expect(Self.outcome(url) == .failure(.incomplete), "cut at \(length)")
                #expect(CoachLinkReader.digest(url).count == 64)
            }
        }
    }

    @Test("One changed character is never read as another plan")
    func changedCharacter() throws {
        let characters = Array(CoachLinkFixtures.plan)
        let start = try #require(characters.firstIndex(of: "#")) + 4
        for place in start..<characters.count {
            var changed = characters
            changed[place] = characters[place] == "A" ? "B" : "A"
            let url = try #require(URL(string: String(changed)))
            guard case .failure(let failure) = Self.outcome(url) else {
                // DEFLATE leaves the last byte's spare bits unread. What was read is still the same link.
                #expect(Self.outcome(url) == .success(CoachLinkSamples.planLink), "a changed character at \(place) was read")
                #expect(place >= characters.count - 2, "a changed character at \(place) was read")
                continue
            }
            // Only the frame's version byte can turn into something else that means anything.
            #expect(failure == .incomplete || place < start + 4, "\(failure) at \(place)")
        }
    }

    @Test("A length that lies, and a small link that would inflate to megabytes, are refused")
    func boundedInflate() throws {
        let document = Data(try Self.documentText(of: CoachLinkSamples.planLink).utf8)
        #expect(try Self.outcome(Self.url(Self.frame(document))) == .success(CoachLinkSamples.planLink))
        for declared in [0, 1, document.count - 1, document.count + 1, CoachLinkLimits.maxDocumentBytes, 0xFFFF] {
            #expect(try Self.outcome(Self.url(Self.frame(document, declared: declared))) == .failure(.incomplete), "\(declared)")
        }
        let bomb = try Self.frame(Data(count: 3_000_000), declared: CoachLinkLimits.maxDocumentBytes)
        #expect(bomb.count < 3_719, "the bomb is \(bomb.count) bytes, too large to reach the inflater")
        #expect(try Self.outcome(Self.url(bomb)) == .failure(.incomplete))
        // An honest length past the limit is refused as well.
        let long = Data((String(repeating: " ", count: CoachLinkLimits.maxDocumentBytes) + "{}").utf8)
        #expect(try Self.outcome(Self.url(Self.frame(long))) == .failure(.incomplete))
    }

    // MARK: Versions and age

    @Test("Something newer, at any level, asks for an update")
    func newerVersions() throws {
        let document = Data(try Self.documentText(of: CoachLinkSamples.planLink).utf8)
        let frame = try Self.frame(document)
        #expect(try Self.outcome(Self.url(frame, prefix: "v2.")) == .failure(.needsUpdate))
        #expect(try Self.outcome(Self.url(frame, prefix: "v12.")) == .failure(.needsUpdate))
        #expect(try Self.outcome(Self.url(Self.frame(document, version: 2))) == .failure(.needsUpdate))
        #expect(try Self.outcome(replacing: "\"version\":1}", with: "\"version\":2}") == .failure(.needsUpdate))
        #expect(try Self.outcome(replacing: "\"schemaVersion\":2", with: "\"schemaVersion\":3") == .failure(.needsUpdate))
        let recipe = try Self.documentText(of: CoachLinkSamples.recipeLink)
            .replacingOccurrences(of: "\"version\":1},\"version\":1}", with: "\"version\":2},\"version\":1}")
        #expect(try Self.outcome(Self.url(Self.frame(Data(recipe.utf8), kind: 0x52), path: "recipe")) == .failure(.needsUpdate))
        for prefix in ["v0.", "v.", "1.", "V1.", "v1", "vx.", "v-1.", "v99999."] {
            #expect(try Self.outcome(Self.url(frame, prefix: prefix)) == .failure(.incomplete), "\(prefix)")
        }
    }

    @Test("A link opens for 90 days and not a second more; one from the future opens")
    func expiry() throws {
        let plan = try #require(URL(string: CoachLinkFixtures.plan)), recipe = try #require(URL(string: CoachLinkFixtures.recipe))
        let last = CoachLinkSamples.made.addingTimeInterval(Double(CoachLinkLimits.daysBeforeExpiry) * 86_400)
        #expect(Self.outcome(plan, now: last) == .success(CoachLinkSamples.planLink))
        #expect(Self.outcome(plan, now: last.addingTimeInterval(1)) == .failure(.expired(kind: .plan)))
        #expect(Self.outcome(recipe, now: last.addingTimeInterval(1)) == .failure(.expired(kind: .recipe)))
        #expect(Self.outcome(plan, now: CoachLinkSamples.made.addingTimeInterval(-400 * 86_400)) == .success(CoachLinkSamples.planLink))
    }

    // MARK: Addresses

    @Test("Only the exact addresses are coach links")
    func addresses() throws {
        let packed = try #require(CoachLinkFixtures.plan.components(separatedBy: "#").last)
        for start in ["http://fernlet.com/plan/", "https://www.fernlet.com/plan/", "https://fernlet.com.example.org/plan/",
                      "https://fernlet.com/plan/?a=1", "https://fernlet.com/plan/?", "https://fernlet.com:8443/plan/",
                      "https://sam@fernlet.com/plan/", "https://fernlet.com/", "https://fernlet.com/plans/",
                      "https://fernlet.com/plan/week/", "https://fernlet.com/Plan/", "https://coach.fernlet.com/plan/",
                      "fernlet://plan/week", "fernlet://messages/recipe", "fernlet://plan/?id=1", "fernletcoach://plan/"] {
            let url = try #require(URL(string: "\(start)#\(packed)"))
            #expect(!CoachLinkReader.isCoachLink(url), "\(start)")
            #expect(Self.outcome(url) == .failure(.notACoachLink), "\(start)")
        }
    }

    @Test("The address, the frame and the document have to agree on what is inside")
    func kindsAgree() throws {
        let text = try Self.documentText(of: CoachLinkSamples.planLink)
        let plan = Data(text.utf8)
        #expect(try Self.outcome(Self.url(Self.frame(plan), path: "recipe")) == .failure(.incomplete))
        #expect(try Self.outcome(Self.url(Self.frame(plan, kind: 0x52), path: "recipe")) == .failure(.incomplete))
        #expect(try Self.outcome(Self.url(Self.frame(plan, kind: 0x51))) == .failure(.incomplete))
        #expect(try Self.outcome(replacing: "fernlet.coach.link", with: "fernlet.coach.other") == .failure(.incomplete))
        #expect(try Self.outcome(replacing: "\"planID\"", with: "\"planId\"") == .failure(.incomplete))
        #expect(try Self.outcome(Self.url(Self.frame(Data("[]".utf8)))) == .failure(.incomplete))
    }

    // MARK: The module

    @Test("The module reaches the domain values, the exchange core and the pairing rules, and nothing else")
    func dependencies() throws {
        #expect(try MessagesExtensionBoundaryTests.linkedModuleClosure(of: ["FernletCoachLink"]).sorted()
                == ["FernletCoachLink", "FernletCoachPairing", "FernletDomainCore", "FernletDomainModel", "FernletDomainWire", "FernletDomainWords", "FernletExchange", "FernletExchangeWire", "FernletFoundation"])
    }
}
