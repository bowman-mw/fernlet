// HouseholdFlows.swift
// Fernlet
//
// What the store holds while a household is being begun on this device or added to (household step 2c):
// the household to found at the first yes, the founding under way (two yeses at once get the same household),
// the name this phone answered an ask with, the carrier a newcomer's shelf was made with, and the run of the
// four device codes on either side. Memory only, like the rest of `HouseholdState`: a decoy and every wipe
// drop it (``forget()``), and nothing of it is written down.

import FernletDomainModel
import FernletHousehold
import Foundation

/// The household to found at the first yes ("Maple Street starts with the first yes").
struct HouseholdFoundingPlan {
    /// Its name.
    let name: String
    /// How it shares food.
    let sharing: HouseholdSharing
    /// The ask round it was asked in.
    let round: UUID
    /// The carrier the account was asked through, kept for the household.
    let carrier: HouseholdFreshCarrier
}

/// What a newcomer's shelf was made with while the hand-over was checked, for the household it joins.
struct HouseholdJoinCarrier {
    /// The household handed over.
    let household: HouseholdID
    /// The carrier the shelf was made with.
    let carrier: HouseholdFreshCarrier
}

/// The household's flows in progress on this device.
@MainActor
final class HouseholdFlows {
    /// The most answers remembered at once (asks an asked phone keeps open: the exchange's own bound).
    static let maxAnswers = 8

    /// The household to found at the first yes, while its ask is open.
    var plan: HouseholdFoundingPlan?
    /// The founding under way, which every yes that comes meanwhile waits for.
    var founding: Task<HouseholdSession?, Never>?
    /// Whether a household this phone joined is being opened here now.
    var isOpeningJoined = false
    /// Whether a household is beginning on this device: founded at a first yes, or joined and opening.
    var isBeginning: Bool { founding != nil || isOpeningJoined }
    /// The name and look this phone said yes with, by ask: written as its own row once it is in.
    private(set) var answers: [UUID: HouseholdJoinAnswerMemory] = [:]
    /// The carrier a newcomer's shelf was made with, for the household being joined.
    var joinCarrier: HouseholdJoinCarrier?
    /// The carrier the account was asked through before a Join (`e_has`), kept for the shelf.
    var answerCarrier: HouseholdFreshCarrier?
    /// The run of the four device codes on this device, on either side, while one is up.
    var codes: HouseholdCodeCeremony?

    isolated deinit {
        founding?.cancel()
    }

    /// Notes the answer this phone gave ask `id`.
    func noteAnswer(_ answer: HouseholdJoinAnswerMemory, for id: UUID) {
        if answers.count >= Self.maxAnswers, answers[id] == nil, let oldest = answers.min(by: { $0.value.at < $1.value.at }) {
            answers[oldest.key] = nil
        }
        answers[id] = answer
    }

    /// The answer this phone gave ask `id`, taken.
    func takeAnswer(for id: UUID) -> HouseholdJoinAnswerMemory? {
        answers.removeValue(forKey: id)
    }

    /// Drops everything in progress.
    func forget() {
        founding?.cancel()
        founding = nil
        isOpeningJoined = false
        plan = nil
        answers = [:]
        joinCarrier = nil
        answerCarrier = nil
        codes?.close()
        codes = nil
    }
}

/// The name this phone joined as, and the household it was asked into.
struct HouseholdJoinAnswerMemory {
    /// The first name this phone said yes with: its own row says it once it is in.
    let name: String
    /// The household's name as the ask said it, for "You're in Maple Street".
    let householdName: String
    /// Whether the ask was for a new device of someone who lives there: their name is in already.
    let isForANewDevice: Bool
    /// When it was given.
    let at: Date
}

/// Whether the refresh somebody waits for is over.
@MainActor
final class HouseholdRefreshWait {
    /// Whether it is.
    var isOver = false
}
