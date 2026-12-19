// FernletStore+HouseholdScreens.swift
// Fernlet
//
// The small values the household's screens are handed (household step 2c): the hangout menu's row, the people
// here with you now as the joining sheets draw them, the residents a new device can be, the seats of an ask, the
// ask as the asked device draws it, the Block and Report context for Friends & Blocks and the hangout's info, and
// Delete Everything's card. Each is read from `household` (the screen model and the hangout's moments) and the
// hangout's people, never from the session; in a decoy every one is empty, so Settings and the hangout are
// exactly today's.

import FernletDomainModel
import FernletHousehold
import FernletSocial
import Foundation
import ProximityKit

extension FernletStore {
    // MARK: - The hangout menu

    /// What the hangout menu's household row says, or `nil` for no row: nothing where households are switched
    /// off (but in DEBUG, the `join` test scene), in a decoy, while paused by age or deleting, and on a device that can't
    /// meet people (an iPad; a phone without ultra-wideband is told only on the Household page). Start a household
    /// while this device is in none; Add to Maple Street while it is in one and may add.
    var householdMenuRowKind: HouseholdMenuRow.Kind? {
        guard householdJoiningIsOn, householdCanMeetPeople else { return nil }
        let model = household.model
        if !householdIsInAHousehold { return .start }
        return model.standing == .active ? .add(household: model.title.sentenceName) : nil
    }

    // MARK: - People

    /// Everyone in the hangout linked to this phone, as the start and add sheets draw them: their first name, their
    /// companion as their kept friend state shows it (Sprout's own look otherwise), and how they stand to this
    /// device and the household.
    func householdJoinCandidates() -> [HouseholdJoinCandidate] {
        household.actions.peopleHereNow().map { person in
            HouseholdJoinCandidate(id: person.fingerprint, face: householdFace(person.name, fingerprint: person.fingerprint),
                                   relation: householdRelation(person))
        }
    }

    /// How someone here stands: Lives here, Friend, New to this device, or nothing more to say. Somebody who was added and
    /// whose phone never heard of it (the link dropped) has not written their name in the household, so they don't say
    /// Lives here yet and can be asked again.
    private func householdRelation(_ person: HouseholdPersonHere) -> HouseholdJoinRelation {
        if person.member != nil, person.hasFinishedJoining { return .livesHere }
        if person.isFriend { return .friend }
        return person.hasMetBefore ? .linked : .newToThisDevice
    }

    /// A face for `name`: the companion look a kept friend's state carries, or Sprout's own.
    func householdFace(_ name: String, fingerprint: String) -> HouseholdJoinFace {
        HouseholdJoinFace(name: name, look: duressSessionActive ? nil : cachedFriendState(fingerprint: fingerprint)?.appearance)
    }

    /// This person's own face: their first name and their companion.
    var householdOwnFace: HouseholdJoinFace {
        HouseholdJoinFace(name: householdMyself.name, look: settings.companionAppearance.forFriends)
    }

    /// The others who live here, for "A person who lives here, on a new device" (`add1`, `new1`).
    func householdResidents() -> [HouseholdJoinResident] {
        household.model.others.map { person in
            HouseholdJoinResident(member: person.member,
                                  face: HouseholdJoinFace(name: HouseholdPageFormat.name(person), look: person.look))
        }
    }

    /// The people this phone asked, Joined or Not yet (`asked`).
    func householdAskedSeats() -> [HouseholdAskedSeat] {
        (household.askRound?.people ?? []).map { person in
            HouseholdAskedSeat(id: person.fingerprint, face: householdFace(person.name, fingerprint: person.fingerprint),
                               status: person.hasJoined ? .joined : .notYet)
        }
    }

    /// The faces of those who live in the household open here, for the joined dialog's room.
    func householdResidentFaces() -> [HouseholdJoinFace] {
        household.model.others.map { HouseholdJoinFace(name: HouseholdPageFormat.name($0), look: $0.look) }
    }

    // MARK: - The ask

    /// "You're in Cedar House" (`e_in`) for an ask this phone was sent while it is in another household: its own
    /// household, who asked and the one asked to. Only the person asked is told.
    func householdInAnotherPrompt(_ ask: HouseholdJoinIncomingAsk) -> HouseholdJoinProblem {
        .inAnotherHousehold(own: household.model.title.sentenceName, asker: HouseholdJoinFace(ask.ask.host).name,
                            asked: ask.ask.householdName)
    }

    // MARK: - Block, report and Delete Everything

    /// Who lives with the person holding this device, for Friends & Blocks' and the hangout's Block and Report
    /// prompts; `nil` (nobody) with no household in, and in a decoy.
    var householdSafetyContext: HouseholdSafetyContext? {
        guard !duressSessionActive, household.model.standing.isIn, !household.isStaged else { return nil }
        let name = household.model.householdWord
        let owners = household.deviceOwners
        let others = Set(household.model.others.map(\.member))
        return HouseholdSafetyContext(
            householdName: { fingerprint in
                let lives = owners.contains { key, member in
                    others.contains(member) && IdentityService.fingerprintsMatch(IdentityService.fingerprint(of: key), fingerprint)
                }
                return lives ? name : nil
            },
            leave: { [weak self] in
                guard let self else { return }
                Task { _ = await self.household.actions.leave() }
            })
    }

    /// What Delete Everything's household card says (`del1`), or `nil` while this device is in no household.
    var householdDeleteStays: HouseholdDeleteStays? {
        guard !duressSessionActive else { return nil }
        return HouseholdDeleteStays(model: household.model)
    }
}
