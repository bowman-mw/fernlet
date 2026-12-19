// FernletStore+HouseholdJoining.swift
// Fernlet
//
// Joining a household in person, the store's side (household step 2c): FernletSocial's
// `HouseholdJoiningExchange` (`meshFeatures.household`) wired to this store as the road trip's is
// (`wireRoadTripExchange`), and the household's beginnings on this device.
//
// - THE GATE. Joining runs only while nothing stops the household (not a decoy, not Delete Everything, not the
//   age pause) and households are switched on (`HouseholdBuild.isSwitchedOn`, `true` since 2026-12-17). With
//   the switch set back there is no way in, but for the test scene `join` and the tests' own hook in DEBUG.
// - FOUNDING. Start a household asks the people picked; nothing exists until the first yes, which founds it
//   (`HouseholdFoundingDraft(keys:access: nil, now:)`; the first refresh makes and shares the shelf and signs
//   the `link`). Two yeses at once get the same household. Before asking, the account is asked whether it
//   holds a shelf already (`e_has`).
// - JOINING. A yes sends this phone's first name and look; the hand-over's shelf is made through a carrier of
//   its own (`prepareShelf`), and once the signed statement puts this phone in, the household opens here over
//   that carrier, its own name row is written, and every line already in the hand-over counts as seen.
// - ONE ACCOUNT ONCE. `HouseholdCloudWayIn.isSameAccount` compares ways in. A yes carries no account mark of
//   its own: the asker compares the newcomer's real way in once the shelf is made, before the request.
// - A household that was here and is out (left, taken out) gives way to the new one: its store is emptied
//   first, so two households never share it.

import CloudKitSync
import FernletConnections
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletSocial
import Foundation
import ProximityKit

extension FernletStore {
    // MARK: - Wiring

    /// Wires `HouseholdJoiningExchange`'s gate, providers and sinks to this store (the mesh composition's
    /// builder calls it).
    func wireHouseholdExchange(_ exchange: HouseholdJoiningExchange) {
        exchange.isEnabledProvider = { [weak self] in self?.householdJoiningIsOn ?? false }
        exchange.sessionForYes = { [weak self] round, _, _ in await self?.householdSessionForYes(round: round) }
        exchange.untilOwnShelfIsLinked = { [weak self] in await self?.waitForHouseholdLink() }
        exchange.accountsMatch = { HouseholdCloudWayIn.isSameAccount($0, $1) }
        exchange.onStatus = { [weak self] round, fingerprint, status in
            if status == .joined { self?.household.noteJoined(fingerprint, in: round) }
        }
        exchange.onRefused = { [weak self] _, _, refusal in self?.household.noteRefusal(refusal) }
        exchange.isInAHouseholdProvider = { [weak self] in self?.householdTakesNoYes ?? true }
        exchange.onAsked = { [weak self] ask in self?.household.offer(ask) }
        exchange.onAskEnded = { [weak self] ask, _ in self?.household.endAsk(ask) }
        exchange.prepareShelf = { [weak self] replica in await self?.householdPrepareShelf(for: replica) }
        exchange.onJoined = { [weak self] ask, _, replica in self?.householdJoined(replica, ask: ask) }
    }

    /// Whether households may be begun, joined or added to on this device now: nothing stops the household,
    /// and households are switched on (in DEBUG, the `join` test scene).
    var householdJoiningIsOn: Bool {
        guard householdGateInputs.mayRun else { return false }
        #if DEBUG
        if HouseholdTestScenes.joiningIsOn || householdJoiningForTesting { return true }
        #endif
        return HouseholdBuild.isSwitchedOn
    }

    /// Whether this phone is in a household: one is open here and this device is not out, or it is in
    /// without its keys (`o_keys`), or one is here that could not be opened. Also while the person's leaving has not
    /// reached the others: beginning another household empties this one, and the word that they left with it, so the
    /// others would keep them for good. That wait ends by itself (`HouseholdReplica.finishLeavingIfNowhereToWrite`).
    var householdIsInAHousehold: Bool {
        if household.model.standing == .needsKeys || household.couldNotOpen { return true }
        guard householdRuntime != nil else { return false }
        if case .out = household.model.standing { return household.model.leavingIsUnsent }
        return true
    }

    /// Whether an ask that comes now answers Not yet by itself (`e_in`). Not on a device that only needs its household's
    /// keys: meeting someone who lives there is how it gets them.
    var householdAnswersNoAsk: Bool { householdIsInAHousehold && household.model.standing != .needsKeys }

    /// Whether a yes of this phone's may not go out or go on now: it is in a household, or one is beginning here (its
    /// first yes is founding it, or the one joined is opening). A household that began after an ask came would
    /// otherwise be emptied for the one the old ask names, and the others in it never told.
    var householdTakesNoYes: Bool { householdAnswersNoAsk || household.flows.isBeginning }

    /// This phone's person as an ask or a yes carries them: the first name it goes by, and its companion's
    /// look as friends see it.
    var householdMyself: HouseholdJoinPerson {
        let name = PeerNameDisplay.firstName(resolvedProximityDisplayName, fingerprint: meshNetworkManager.localFingerprint,
                                             placeholder: .met, in: .fernlet)
        let look = (try? JSONEncoder().encode(settings.companionAppearance.forFriends))
            .flatMap { $0.count <= HouseholdJoinPerson.maxLookBytes ? $0 : nil }
        return HouseholdJoinPerson(name: String(name.prefix(HouseholdRowReading.maxNameCharacters)), look: look)
    }

    // MARK: - Who can be asked

    /// Who in the hangout could be asked now: each phone linked directly, by name, whether they are a kept
    /// friend, and whom they are in the household open here.
    func householdPeopleHereNow() -> [HouseholdPersonHere] {
        guard householdJoiningIsOn else { return [] }
        let participants = meshNetworkManager.sessionParticipants.filter { !$0.isLocal }
        let owners = household.deviceOwners
        // R2: bounded by the people one round may ask (seven).
        return meshFeatures.household.reachablePeople().prefix(HouseholdBounds.maxMembers - 1).map { fingerprint in
            let shown = participants.first { IdentityService.fingerprintsMatch($0.fingerprint, fingerprint) }?.displayName
            let peer = proximityTrustVault.peer(fingerprint: fingerprint)
            let member = owners.first { IdentityService.fingerprintsMatch(IdentityService.fingerprint(of: $0.key), fingerprint) }?.value
            return HouseholdPersonHere(
                fingerprint: fingerprint,
                name: PeerNameDisplay.firstName(shown ?? "", fingerprint: fingerprint, placeholder: .met, in: .fernlet),
                isFriend: peer.map { $0.revokedAt == nil && $0.blockedAt == nil } ?? false, hasMetBefore: peer != nil,
                hasFinishedJoining: member.map { household.memberNames[$0] != nil } ?? true, member: member)
        }
    }

    // MARK: - Asking

    /// Start a household (`start`): `name`, `sharing`, and whom to ask. Nothing exists until the first yes.
    /// Unless `goOnAnyway`, the account is first asked whether it holds a household already (`e_has`).
    func startHousehold(name: String, sharing: HouseholdSharing, people: [String],
                        goOnAnyway: Bool) async -> HouseholdAskOutcome {
        guard householdJoiningIsOn, !householdIsInAHousehold, !household.flows.isBeginning,
              let title = HouseholdRowReading.body(name: name),
              let carrier = householdRuntimeMaker.carrier() else { return .notNow }
        if !goOnAnyway, await carrier.whileOpen({ await carrier.handle.accountHoldsAShelf() }) == true {
            return .mayAlreadyBeInOne
        }
        // The account took a while to answer, and a yes this phone gave somebody else's ask is taken back: the newer
        // choice holds. One signed already cannot be, and that household opens here in a moment.
        guard householdJoiningIsOn, !householdIsInAHousehold, !household.flows.isBeginning,
              meshFeatures.household.takeBackYes() else { return .notNow }
        let named = String(decoding: title, as: UTF8.self)
        let ask = householdAsk(name: named, sharing: sharing, residents: [householdMyself], asking: people, asMember: nil)
        guard let ask, let round = meshFeatures.household.ask(ask, to: people) else { return .nobodyToAsk }
        household.flows.plan = HouseholdFoundingPlan(name: named, sharing: sharing, round: round, carrier: carrier)
        household.startRound(round, people: householdAskedPeople(people))
        FernletAuditLog.log("household.start.asked", context: ["people": "\(people.count)"])
        return .asked
    }

    /// Ask more people into the household open here (`add1`), or, with `asMember`, a new device of someone who
    /// lives here (`new2`: their other devices leave).
    func askIntoHousehold(_ people: [String], asMember: HouseholdJoinMember? = nil) -> HouseholdAskOutcome {
        let model = household.model
        guard householdJoiningIsOn, householdRuntime != nil, model.standing == .active else { return .notNow }
        let named: String
        switch model.title {
        case .named(let name): named = name
        case .household: named = HouseholdJoinCopy.plain(HouseholdCopy.title)
        }
        let residents = model.people.compactMap { person in
            person.isMe ? householdMyself : person.name.map { HouseholdJoinPerson(name: $0, look: nil) }
        }
        guard let ask = householdAsk(name: named, sharing: model.sharing, residents: residents, asking: people,
                                     asMember: asMember),
              let round = meshFeatures.household.ask(ask, to: people) else { return .nobodyToAsk }
        household.startRound(round, people: householdAskedPeople(people))
        return .asked
    }

    /// The person asking stops: everyone not in yet sees the ask end, and a household not founded yet is
    /// not founded.
    func stopHouseholdAsking() {
        guard let round = household.askRound?.id else { return }
        meshFeatures.household.stopAsking(round)
        if household.flows.plan?.round == round { household.flows.plan = nil }
        household.endRound()
    }

    /// The ask, as the exchange carries it, or `nil` when it would not be well formed.
    private func householdAsk(name: String, sharing: HouseholdSharing, residents: [HouseholdJoinPerson],
                              asking people: [String], asMember: HouseholdJoinMember?) -> HouseholdJoinAsk? {
        let names = householdAskedPeople(people).map(\.name)
        let ask = HouseholdJoinAsk(householdName: String(name.prefix(HouseholdJoinAsk.maxNameLength)), host: householdMyself,
                                   residents: Array(residents.prefix(HouseholdBounds.maxMembers)),
                                   alsoAsked: Array(names.prefix(HouseholdBounds.maxMembers - 1)),
                                   sharing: sharing == .basics ? .basics : .mostMeals, asMember: asMember)
        return ask.isWellFormed ? ask : nil
    }

    /// The people `fingerprints` name, as the asker's screen lists them.
    private func householdAskedPeople(_ fingerprints: [String]) -> [HouseholdAskedPerson] {
        let here = householdPeopleHereNow()
        return fingerprints.prefix(HouseholdBounds.maxMembers - 1).map { fingerprint in
            let name = here.first { IdentityService.fingerprintsMatch($0.fingerprint, fingerprint) }?.name
            return HouseholdAskedPerson(fingerprint: fingerprint, name: name ?? fingerprint, hasJoined: false)
        }
    }

    // MARK: - Answering

    /// The person's answer to the ask shown (`ask`, `new3`). Join asks the account first, unless
    /// `goOnAnyway`, whether it holds a household already (`e_has`), and keeps that carrier for the shelf.
    /// For `e_in` (in another household) the exchange answered already: this only closes it. So does a Join on a phone
    /// that has come to be in a household since the ask came, before the account was asked or while it answered. A Join
    /// that goes out ends this phone's own asking to start a household: the newer choice holds.
    func answerHouseholdAsk(joins: Bool, goOnAnyway: Bool) async -> HouseholdAnswerOutcome {
        guard let incoming = household.incomingAsk else { return .notSent }
        guard householdJoiningIsOn, !incoming.isInAnotherHousehold else {
            household.endAsk(incoming.id)
            return .notSent
        }
        guard joins else {
            let sent = meshFeatures.household.answer(incoming.id, joins: false, as: nil, account: nil)
            household.endAsk(incoming.id)
            return sent ? .sent : .notSent
        }
        guard !householdTakesNoYes else {
            household.endAsk(incoming.id)
            return .notSent
        }
        guard let carrier = household.flows.answerCarrier ?? householdRuntimeMaker.carrier() else { return .notSent }
        household.flows.answerCarrier = carrier
        if !goOnAnyway, await carrier.whileOpen({ await carrier.handle.accountHoldsAShelf() }) == true {
            return .mayAlreadyBeInOne
        }
        guard !householdTakesNoYes else {
            household.flows.answerCarrier = nil
            household.endAsk(incoming.id)
            return .notSent
        }
        let myself = incoming.ask.asMember.map { HouseholdJoinPerson(name: $0.name, look: householdMyself.look) } ?? householdMyself
        guard meshFeatures.household.answer(incoming.id, joins: true, as: myself, account: nil) else { return .notSent }
        household.flows.noteAnswer(HouseholdJoinAnswerMemory(name: myself.name, householdName: incoming.ask.householdName,
                                                             isForANewDevice: incoming.ask.asMember != nil, at: Date()),
                                   for: incoming.id)
        if household.flows.plan != nil { stopHouseholdAsking() }
        return .sent
    }

    // MARK: - The first yes

    /// The household a yes in round `round` is added to: the one open here, or the one founded at this
    /// round's first yes. Every yes that comes while it is being founded waits for the same one.
    func householdSessionForYes(round: UUID) async -> HouseholdSession? {
        if let runtime = householdRuntime, await runtime.session.replica.status.isIn { return runtime.session }
        if let founding = household.flows.founding { return await founding.value }
        guard let plan = household.flows.plan, plan.round == round else { return nil }
        let founding = Task { [weak self] in await self?.foundHousehold(plan) }
        household.flows.founding = founding
        let session = await founding.value
        household.flows.founding = nil
        return session
    }

    /// Founds the household of `plan` on this device, opens it, and writes its first rows: this person's
    /// name, the household's name and how it shares food.
    private func foundHousehold(_ plan: HouseholdFoundingPlan) async -> HouseholdSession? {
        guard householdJoiningIsOn, let identity = householdIdentityFactory?() else { return nil }
        do {
            let draft = try HouseholdFoundingDraft(keys: identity.keys, access: nil, now: Date())
            let replica = try await identity.found(draft)
            let runtime = try await beginHouseholdHere(replica, identity: identity, carrier: plan.carrier)
            household.flows.plan = nil
            await writeHouseholdOwnRows(name: householdMyself.name, on: runtime.session)
            await writeHouseholdSettings(name: plan.name, sharing: plan.sharing, on: runtime.session)
            householdDidEdit()
            FernletAuditLog.log("household.founded")
            return runtime.session
        } catch {
            FernletAuditLog.log("household.found.failed", context: ["errorType": "\(type(of: error))"])
            return nil
        }
    }

    /// How many tenths of a second a newcomer's statement waits for this phone's own shelf to be made and linked.
    static let householdLinkTries = 100

    /// Waits until the roster says how this person's shelf is reached, so that the first to join is handed the way to
    /// it. Ends when the refresh that makes it is over (offline, with iCloud full) and after ten seconds at most.
    func waitForHouseholdLink() async {
        guard let runtime = householdRuntime else { return }
        let refresh = HouseholdRefreshWait()
        Task {
            await runtime.refresher.pulledDown()
            refresh.isOver = true
        }
        // R2: bounded by householdLinkTries, a tenth of a second apart.
        for _ in 0 ..< Self.householdLinkTries {
            let replica = await runtime.session.replica
            if replica.roster.view.access(for: replica.me) != nil || refresh.isOver { return }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
        FernletAuditLog.log("household.join.notLinkedYet")
    }

    /// Writes the household's name and how it shares food, as its founder chose them.
    private func writeHouseholdSettings(name: String, sharing: HouseholdSharing, on session: HouseholdSession) async {
        let title = HouseholdRowReading.body(name: name)
        let setting = HouseholdRowReading.body(for: sharing)
        do {
            try await session.edit { replica in
                if let title {
                    try replica.putJoint(.householdName, item: HouseholdRowReading.householdNameItem, body: title, now: Date())
                }
                try replica.putJoint(.sharingSetting, item: HouseholdRowReading.sharingItem, body: setting, now: Date())
            }
        } catch {
            FernletAuditLog.log("household.settings.failed", context: ["errorType": "\(type(of: error))"])
        }
    }

    /// Writes this person's own name row, unless they have one already (a further device of theirs).
    func writeHouseholdOwnRows(name: String, on session: HouseholdSession) async {
        let replica = await session.replica
        guard HouseholdRowReading.memberNames(in: replica)[replica.me] == nil,
              let body = HouseholdRowReading.body(name: name) else { return }
        do {
            try await session.put(.member, item: HouseholdRowReading.memberItem(replica.me), body: body, now: Date())
        } catch {
            FernletAuditLog.log("household.ownName.failed", context: ["errorType": "\(type(of: error))"])
        }
    }

    // MARK: - Joining

    /// Makes this person's empty shelf for the household just handed over, through a carrier of its own that
    /// the household then opens over, and returns its way in; `nil` joins without one.
    func householdPrepareShelf(for replica: HouseholdReplica) async -> Data? {
        guard householdJoiningIsOn, let carrier = household.flows.answerCarrier ?? householdRuntimeMaker.carrier() else {
            return nil
        }
        household.flows.answerCarrier = nil
        household.flows.joinCarrier = HouseholdJoinCarrier(household: replica.household, carrier: carrier)
        return await carrier.whileOpen { await carrier.handle.prepareShelf(replica.ownZoneNames) }
    }

    /// The signed statement put this phone in: the household opens here, its own name row is written (not
    /// for a new device of someone who lives there), every new-device line the hand-over brought counts as
    /// seen, and "You're in Maple Street" shows. Never over a household this phone is in by now: that one stays.
    func householdJoined(_ replica: HouseholdReplica, ask: UUID) {
        let answer = household.flows.takeAnswer(for: ask)
        household.endAsk(ask)
        let kept = household.flows.joinCarrier
        household.flows.joinCarrier = nil
        guard !householdTakesNoYes else {
            FernletAuditLog.log("household.join.alreadyInOne")
            return
        }
        guard householdJoiningIsOn, let identity = householdIdentityFactory?(), identity.keys == replica.device,
              let carrier = kept?.household == replica.household ? kept?.carrier : householdRuntimeMaker.carrier() else {
            FernletAuditLog.log("household.join.notOpened")
            return
        }
        stopHouseholdAsking()
        household.flows.isOpeningJoined = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.household.flows.isOpeningJoined = false }
            do {
                let runtime = try await self.beginHouseholdHere(replica, identity: identity, carrier: carrier)
                self.household.markLinesSeen(HouseholdScreenModel.newDeviceLineIDs(in: replica), at: runtime.place)
                if let answer, !answer.isForANewDevice {
                    await self.writeHouseholdOwnRows(name: answer.name, on: runtime.session)
                }
                self.householdDidEdit()
                self.household.noteJustJoined(answer?.householdName)
            } catch {
                FernletAuditLog.log("household.join.openFailed", context: ["errorType": "\(type(of: error))"])
            }
        }
    }

    // MARK: - Beginning here

    /// Opens a household that begins on this device (founded, joined, or handed over by code): a household
    /// that was here and is out gives way first, then `replica` is written to a new store and put to work over
    /// `carrier`, and it reads at once. One that is here and could not be opened goes first too: its old rows and keys
    /// would stay among the new ones, and one that is damaged would stop the new household from opening.
    func beginHouseholdHere(_ replica: HouseholdReplica, identity: any HouseholdDeviceIdentity,
                            carrier: HouseholdFreshCarrier) async throws -> HouseholdRuntime {
        if householdRuntime == nil {
            let isGone = householdRuntimeMaker.wipePlaces()
            if !isGone { FernletAuditLog.log("household.begin.oldPlacesStay") }
        }
        await retireHouseholdHere()
        let runtime = try HouseholdRuntime.starting(replica, identity: identity, carrier: carrier, maker: householdRuntimeMaker)
        installHouseholdRuntime(runtime)
        runtime.refresher.cameToFront()
        return runtime
    }

    /// Empties the household open here, if any, so another can begin: its refresher stops for good, and its
    /// store, the carrier's memory and the line marks are emptied. Nothing is signed or sent, and the flows in
    /// progress stay.
    func retireHouseholdHere() async {
        guard let runtime = householdRuntime else { return }
        endHouseholdGym(leftByChoice: false)
        householdRuntime = nil
        await closeHouseholdCatchUp(of: runtime)
        let emptied = await runtime.stopForWipe(accountSwitch: householdAccountSwitch)
        FernletAuditLog.log("household.retired", context: ["emptied": emptied ? "true" : "false"])
    }
}
