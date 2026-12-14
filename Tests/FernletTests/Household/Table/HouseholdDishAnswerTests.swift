import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// The drawer row that holds what one device's person said about one dish (household step 3b): its frozen bytes, the keys of a
/// later Fernlet, its bounds, and which of several answers counts.
@Suite struct HouseholdDishAnswerTests {
    private static let dish = HouseholdDishKey(cook: DishFixtures.cook, meal: DishFixtures.id(9))
    private static let here = HouseholdUnitBytes.run(0x01, 32), there = HouseholdUnitBytes.run(0x02, 32)

    private func meal(_ number: UInt8, _ servings: Double? = 1, _ amount: String? = nil) -> HouseholdTableMeal {
        HouseholdTableMeal(id: DishFixtures.id(number), dayKey: "2027-01-15", servings: servings, amount: amount)
    }

    private func had(_ meals: HouseholdTableMeal..., asked: Bool = true, seeing: [Data] = [], on device: Data = here) -> HouseholdDishAnswer {
        var answer = HouseholdDishAnswer(Self.dish, device: device, word: .had)
        for meal in meals { answer.had(meal, wasAsked: asked, seeing: seeing) }
        return answer
    }

    @Test func theBytesAreFrozen() throws {
        let answer = had(meal(1, 1.5), meal(2, nil, "200 g"), seeing: [Self.there])
        let bytes = try #require(answer.encoded())
        #expect(String(decoding: bytes, as: UTF8.self) == Self.frozen)
        let read = try #require(HouseholdDishAnswer(decoding: Data(Self.frozen.utf8), item: answer.item))
        #expect(read == answer && read.hadSome && read.wasAsked && read.saw(Self.there) && !read.saw(Self.here) && !read.keepsBoth)
        #expect(read.meals == [meal(1, 1.5), meal(2, nil, "200 g")])
        #expect(HouseholdDishAnswer.Word.later.rawValue == "later" && HouseholdDishAnswer.Word.none.rawValue == "none")
    }

    static let frozen = #"""
        {"answer":"had","asked":true,"device":"0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20","dish":{"by":"a0a1a2a3a4a5a6a7a8a9aaabacadaeaf","item":"13d35d4a06036e05f0322bc15dadeeae"},"meals":[{"day":"2027-01-15","id":"D15E0000-0000-4000-8000-000000000001","servings":1.5},{"amount":"200 g","day":"2027-01-15","id":"D15E0000-0000-4000-8000-000000000002"}],"saw":["02030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f2021"]}
        """#

    @Test func whatALaterFernletAddedStaysAndItsWordIsAnAnswer() throws {
        var object = try JSONDecoder().decode([String: JSONValue].self, from: Data(Self.frozen.utf8))
        object["tub"] = .string("later")
        object["answer"] = .string("froze-some")
        var answer = try #require(HouseholdDishAnswer(decoding: try JSONEncoder().encode(object), item: had().item))
        #expect(answer.word == .none && !answer.hadSome)
        answer.keepBoth()
        let text = String(decoding: try #require(answer.encoded()), as: UTF8.self)
        #expect(text.contains(#""tub":"later""#) && text.contains("froze-some") && text.contains(#""both":true"#))
    }

    @Test func whatIsNoAnswerOrStandsUnderAnothersIdIsNone() {
        let bytes = Data(Self.frozen.utf8)
        #expect(HouseholdDishAnswer(decoding: bytes, item: .random()) == nil)
        for text in ["", "{}", "[]", #"{"dish":{},"device":"01"}"#] { #expect(HouseholdDishAnswer(decoding: Data(text.utf8), item: had().item) == nil) }
        #expect(HouseholdDishAnswer(decoding: bytes + Data(repeating: 0x20, count: 16 * 1024), item: had().item) == nil)
    }

    /// However often somebody takes more, the row stays small, and the first meal stays the first.
    @Test func mealsAreBounded() throws {
        var answer = had(meal(1))
        for _ in 0 ..< 100 { answer.had(HouseholdTableMeal(id: UUID(), dayKey: String(repeating: "x", count: 500), servings: .infinity, amount: String(repeating: "g\n", count: 500)), wasAsked: false, seeing: []) }
        #expect(answer.meals.count == HouseholdDishAnswer.maxMeals && answer.meals.first == meal(1) && answer.wasAsked)
        #expect(answer.meals.last?.servings == nil && answer.meals.last?.amount?.contains("\n") == false)
        #expect(try #require(answer.encoded()).count <= HouseholdDishAnswer.maxBytes)
    }

    /// The same meal with another amount (Adjust) is the same meal.
    @Test func anAdjustedMealIsOneMeal() {
        var answer = had(meal(1), meal(2))
        answer.had(meal(1, 2.5), wasAsked: false, seeing: [Self.there])
        #expect(answer.meals == [meal(1, 2.5), meal(2)] && answer.wasAsked && !answer.saw(Self.there))
    }

    @Test func whichTwoAreAskedAboutIsTheSameOnEveryDevice() {
        func twice(_ answers: [HouseholdDishAnswer], on device: Data = Self.here) -> [HouseholdTableMeal]? {
            let rows = Dictionary(answers.map { ($0.item, $0.encoded() ?? Data()) }, uniquingKeysWith: { first, _ in first })
            return HouseholdDishAnswers(nil, unwritten: rows, now: DishFixtures.date).twice(Self.dish, on: device)?.meals
        }
        let mine = had(meal(1)), theirs = had(meal(2), on: Self.there), third = had(meal(3), on: HouseholdUnitBytes.run(0x03, 32))
        #expect(twice([mine, theirs]) == [meal(1), meal(2)] && twice([mine, theirs], on: Self.there) == [meal(2), meal(1)])
        #expect(twice([mine, theirs, third], on: HouseholdUnitBytes.run(0x04, 32)) == [meal(1), meal(2)])
        #expect(twice([mine]) == nil)
        #expect(twice([mine, had(meal(1), on: Self.there)]) == nil, "one meal is one meal")
        #expect(twice([mine, had(meal(2), seeing: [Self.here], on: Self.there)]) == nil && twice([mine, had(meal(2), asked: false, on: Self.there)]) == nil)
        #expect(twice([had(meal(1), seeing: [Self.there]), theirs]) == nil)
        var kept = theirs
        kept.keepBoth()
        #expect(twice([mine, kept]) == nil)
        var undone = theirs
        #expect(undone.drop(DishFixtures.id(2)) && !undone.drop(DishFixtures.id(2)) && twice([mine, undone]) == nil)
    }
}
