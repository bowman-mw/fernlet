@testable import FernletCoachPairing
import Foundation
import Testing

/// "Who is this?" and "Join these two?".
struct CoachPairingJoiningTests {
    private let phone = PairedPhone(key: OwnKey().publicHalf, name: .alex)
    private let alex = KnownTrainee(id: UUID(), name: "Alex", phoneKey: nil), nico = KnownTrainee(id: UUID(), name: "Nico", phoneKey: nil)
    private let robin = KnownTrainee(id: UUID(), name: "Robin", phoneKey: OwnKey().publicHalf.bytes)
    private var everyone: [KnownTrainee] { [nico, robin, alex] }

    private func yes(_ trainee: KnownTrainee) -> JoinConfirmation { JoinConfirmation(trainee: trainee.id, traineeName: trainee.name, phoneName: phone.name) }
    private func failure(_ join: () throws(JoinFailure) -> JoinedPhone) -> JoinFailure? {
        do throws(JoinFailure) { _ = try join(); return nil } catch { return error }
    }

    @Test func theTraineeKeepsTheirID() throws {
        #expect(try PhoneJoining.join(phone, confirmed: yes(alex), among: everyone) == JoinedPhone(trainee: alex.id, phone: phone))
        #expect(try PhoneJoining.join(phone, confirmed: yes(nico), among: everyone).trainee == nico.id, "the coach picks, whatever the names are")
    }

    /// The trainee called the same as the phone isn't put first or marked.
    @Test func nobodyIsSuggested() {
        #expect(PhoneJoining.choices(among: everyone) == [nico, alex])
    }

    @Test func aTraineeWithAPhoneIsRefused() {
        #expect(failure { () throws(JoinFailure) in try PhoneJoining.join(phone, confirmed: yes(robin), among: everyone) } == .traineeHasAPhone)
    }

    /// Whoever is picked, and also for someone new.
    @Test func aPhoneThatIsPairedIsRefused() {
        let sam = KnownTrainee(id: UUID(), name: "Alex", phoneKey: phone.key)
        #expect(failure { () throws(JoinFailure) in try PhoneJoining.join(phone, confirmed: yes(alex), among: everyone + [sam]) } == .phoneIsTaken(by: sam.id))
        #expect(failure { () throws(JoinFailure) in try PhoneJoining.addSomeoneNew(phone, among: everyone + [sam]) } == .phoneIsTaken(by: sam.id))
    }

    /// The sheet was open while something changed, or it showed something else.
    @Test func theYesIsForWhatWasShown() {
        let renamed = KnownTrainee(id: alex.id, name: "Alexis", phoneKey: nil)
        #expect(failure { () throws(JoinFailure) in try PhoneJoining.join(phone, confirmed: yes(alex), among: [nico, renamed]) } == .notWhatWasShown)
        let other = JoinConfirmation(trainee: alex.id, traineeName: "Alex", phoneName: ShownName("Robin")!)
        #expect(failure { () throws(JoinFailure) in try PhoneJoining.join(phone, confirmed: other, among: everyone) } == .notWhatWasShown)
        #expect(failure { () throws(JoinFailure) in try PhoneJoining.join(phone, confirmed: yes(alex), among: [nico]) } == .noSuchTrainee)
    }

    @Test func someoneNewGetsAnIDOfTheirOwn() throws {
        let new = try PhoneJoining.addSomeoneNew(phone, among: everyone)
        #expect(new.phone == phone && !everyone.map(\.id).contains(new.trainee))
    }

    /// What the coach's app saved of a phone nobody was picked for yet.
    @Test func aPhoneComesBackFromWhatWasSaved() throws {
        #expect(PairedPhone(kept: phone.key, name: phone.name.text) == phone)
        #expect(PairedPhone(kept: phone.key.dropLast(), name: "Alex") == nil && PairedPhone(kept: Data(), name: "Alex") == nil)
        for name in ["", " ", "Al\nex", "\u{202E}xelA", String(repeating: "a", count: ShownName.longest + 1)] { #expect(PairedPhone(kept: phone.key, name: name) == nil) }
    }
}
