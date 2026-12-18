// FernletStore+HouseholdWalkOffers.swift
// Fernlet
//
// Walks together (household step 4c): the walks close by this person may join, joining one, and on the walker's phone who came too.
//
// - OFFERS show only under the person's own blue button: no card of its own, no notification, no sound for the finder. A
//   household's walk shows while the walker's iPhone finished a swap here and is still near (the radio's `iPhonesHere`); a hangout
//   friend's while they are linked directly. One row per walker's device, however it was found; never one's own devices', never
//   somebody blocked, never someone already walking with the person.
// - JOINING starts the joiner's own ordinary walk "With Mike" (or, already walking, adds Mike to it: nothing restarts), then says so
//   to the walker's devices only. Ending one walk ends no other.
// - CAME TOO, on the walker's phone: each person once, seven at most (then the walk is over for everyone else); today's soft sound
//   of a log landing (it follows Sounds), VoiceOver once, and "Rae came too!" on the bar for 30 seconds, then "With Rae". It changes
//   no distance, score or coins: only the names on the logged workout (``Workout/walkedWith``).

import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletSocial
import FernletUI
import Foundation

extension FernletStore {
    // MARK: - Reading what is close by

    /// Reads again what the household's radio offers and who joined this phone's walk over it, then draws the board. A reading
    /// asked for while one runs follows it.
    func refreshHouseholdWalks() {
        guard householdWalksMayRun, let desk = householdCatchUp?.walks else {
            publishHouseholdWalks()
            return
        }
        closeForgottenHouseholdWalks()
        guard household.walksReading == nil else {
            household.walksReadingOwed = true
            return
        }
        let own = household.walksLive.own?.item
        household.walksReading = Task { @MainActor [weak self] in
            let now = Date()
            let offers = await desk.walksToJoin(now: now)
            var joiners: [HouseholdMemberID] = []
            if let own { joiners = await desk.joiners(of: own, now: now) }
            guard let self, !Task.isCancelled else { return }
            self.household.walksReading = nil
            self.householdWalksRead(offers: offers, joiners: joiners, of: own)
            if self.household.walksReadingOwed {
                self.household.walksReadingOwed = false
                self.refreshHouseholdWalks()
            }
        }
    }

    /// What a reading found: the radio's walks, and who joined this phone's walk `item` over it, each counted once.
    private func householdWalksRead(offers: [HouseholdWalkOffer], joiners: [HouseholdMemberID], of item: HouseholdItemID?) {
        guard householdWalksMayRun else { return }
        household.walksLive.radioOffers = offers
        if let item, household.walksLive.own?.item == item {
            household.walksLive.radioJoiners = joiners
            // R2: bounded by Workout.maxWalkedWith joiners.
            for member in joiners.prefix(Workout.maxWalkedWith) {
                guard let person = household.model.people.first(where: { $0.member == member }), !person.isBlocked, !person.isMe,
                      let name = person.name else { continue }
                householdWalkCameToo(name: name, counted: member.hex)
            }
        }
        publishHouseholdWalks()
    }

    /// The tick while the card or a walk is up: the hangout's 15-minute offers go, the radio is read again, and the bar's "came
    /// too" gives way to "With Rae".
    func householdWalksTick() {
        guard householdWalksMayRun else { return }
        householdWalkHangout.sweep()
        keepHouseholdWalkOpen()
        refreshHouseholdWalks()
    }

    // MARK: - The board

    /// Draws walks together as it stands now: the switch, the walks to join, and who walks with the person.
    func publishHouseholdWalks(now: Date = Date()) {
        guard householdWalksMayRun else {
            household.showWalks(HouseholdWalksBoard())
            return
        }
        closeForgottenHouseholdWalks()
        let live = household.walksLive
        var board = HouseholdWalksBoard()
        board.letJoin = householdWalksSwitch
        board.ownWalk = householdOwnWalkSwitch(at: now)
        board.walkedWith = worldWalk.isRecording ? worldWalk.walkedWith : []
        board.offers = householdWalkJoinables(skipping: householdWalkingWith)
        board.joined = worldWalk.isRecording ? live.joined : nil
        board.cameToo = live.cameToo.flatMap { worldWalk.isRecording && $0.stands(at: now) ? $0 : nil }
        household.showWalks(board)
    }

    /// The walks to join, one row per walker's device, the earliest first: the radio's while the walker's iPhone is here, the
    /// hangout's while linked; none of somebody blocked, of one's own devices, or of someone already in `names`.
    func householdWalkJoinables(skipping walking: Set<String>) -> [HouseholdWalkJoinable] {
        var rows: [String: HouseholdWalkJoinable] = [:]
        let here = householdCatchUp?.radio.iPhonesHere ?? []
        // R2: bounded by the radio's offers (one per walker's device on the board).
        for offer in household.walksLive.radioOffers where here.contains(offer.device) {
            guard let person = household.model.people.first(where: { $0.member == offer.owner }), !person.isMe, !person.isBlocked,
                  let name = person.name, householdWalkMayTalk(offer.device) else { continue }
            let id = HouseholdHexText.string(offer.device)
            rows[id] = HouseholdWalkJoinable(id: id, name: name, look: person.look, started: offer.started, member: offer.owner, radio: offer)
        }
        // R2: bounded by HouseholdWalkExchange.maxOffers.
        for offer in householdWalkHangout.offers where householdWalkMayTalk(offer.signingKey) {
            let id = HouseholdHexText.string(offer.signingKey)
            if var row = rows[id] {
                row.hangout = offer
                rows[id] = row
                continue
            }
            let person = household.deviceOwners[offer.signingKey].flatMap { owner in household.model.people.first { $0.member == owner } }
            rows[id] = HouseholdWalkJoinable(id: id, name: person?.name ?? offer.name, look: person?.look, started: offer.startedAt,
                                             member: person?.member, hangout: offer)
        }
        return rows.values.filter { Self.identities(of: $0).isDisjoint(with: walking) }
            .sorted { ($0.started, $0.id) < ($1.started, $1.id) }
    }

    /// Who walks with the person on the walk recording now, by walker: the walkers this walk joined and those who joined it, by
    /// device key and person (hex); empty with no walk.
    var householdWalkingWith: Set<String> {
        guard worldWalk.isRecording else { return [] }
        return household.walksLive.joinedIDs.union(household.walksLive.own?.counted ?? [])
    }

    /// A walk's walker as walks together tells people apart: their device's key and, in the household, the person (hex). Never a name.
    nonisolated static func identities(of row: HouseholdWalkJoinable) -> Set<String> {
        Set([row.id] + (row.member.map { [$0.hex] } ?? []))
    }

    // MARK: - Joining

    /// Joins the walk `id` shows: the walker's devices are told, over each way it was found. Already walking, the walker is added to
    /// this walk (nothing restarts). Returns the walker's name to start one's own walk with, or `nil` when the walk is not close by
    /// any more (or walks together doesn't run here); the board then says so.
    func joinHouseholdWalk(_ id: String) async -> String? {
        guard householdWalksMayRun, let offer = household.walks.offers.first(where: { $0.id == id }) else { return nil }
        var sent = false
        if let hangout = offer.hangout { sent = householdWalkHangout.join(hangout) }
        if let radio = offer.radio, let desk = householdCatchUp?.walks {
            let written = await desk.joinWalk(of: radio.owner, item: radio.item, now: Date())
            sent = written || sent
        }
        guard sent, householdWalksMayRun else {
            refreshHouseholdWalks()
            return nil
        }
        if household.walksLive.joined == nil { household.walksLive.joined = offer.name }
        if household.walksLive.joinedIDs.count < 2 * Workout.maxWalkedWith { household.walksLive.joinedIDs.formUnion(Self.identities(of: offer)) }
        if worldWalk.isRecording { worldWalk.walked(with: offer.name) }
        publishHouseholdWalks()
        return offer.name
    }

    // MARK: - Came too

    /// Somebody in the hangout joined this phone's walk: a household member by their household name, else the hangout's.
    func householdWalkJoinedInHangout(name: String, key: Data) {
        guard householdWalksMayRun, householdWalkMayTalk(key) else { return }
        let owner = household.deviceOwners[key]
        let person = owner.flatMap { owner in household.model.people.first { $0.member == owner } }
        householdWalkCameToo(name: person?.name ?? name, counted: owner?.hex ?? HouseholdHexText.string(key))
        publishHouseholdWalks()
    }

    /// `name` joined this phone's open walk: once per person (`counted`), seven at most. Only when their name is put on the walk
    /// (the walk holds seven names, the walker this one joined among them): the soft sound of a log landing (it follows Sounds),
    /// VoiceOver once, and "Rae came too!" on the bar. Once seven joined, or the walk's names are full, it is over for everyone else.
    func householdWalkCameToo(name: String, counted key: String) {
        guard var own = household.walksLive.own, !own.isClosed, !own.counted.contains(key),
              own.counted.count < Workout.maxWalkedWith, worldWalk.isRecording else { return }
        own.counted.insert(key)
        if worldWalk.walked(with: name) {
            household.walksLive.cameToo = HouseholdWalkCameToo(name: name, at: Date())
            household.walksLive.told.append(name)
            FernletFeedback.system.play(.logLanded)
            FernletAnnouncer.system.announce(.status, resolved: AddressedCopy.plain(HouseholdWalksCopy.cameToo(name)))
        }
        if own.counted.count >= Workout.maxWalkedWith || worldWalk.walkedWith.count >= Workout.maxWalkedWith {
            closeHouseholdWalk(own)
            own.isClosed = true
        }
        household.walksLive.own = own
    }
}
