import CloudKitSync
import FernletDomainModel
import Foundation
import Testing

/// The household's carrier against real iCloud, with one account, in the development environment
/// (household plan, sections 2, 13 and 18: what one account can show, and the zone that must not disturb
/// the app's own mirror). Off unless asked for, and never on a CI machine: it needs a device or simulator
/// signed in to iCloud, and it writes to that account. `Docs/Household-CloudKit-Transport.md`, "The
/// one-phone check", has the steps.
///
/// `TEST_RUNNER_FERNLET_HOUSEHOLD_LIVE=calls` makes zones under names nobody else uses, tries every call
/// one account can try, and deletes them. `=make` leaves one shelf with rows behind, so the app's own
/// sync can be watched beside it, and `=remove` deletes every zone this suite ever made.
@Suite(.serialized) struct HouseholdLiveCheckTests {
    private static var asked: String? { ProcessInfo.processInfo.environment["FERNLET_HOUSEHOLD_LIVE"] }
    /// Zones of this suite's: the prefix of a shelf, and digits that begin with these.
    private static let mark = "fe57"
    private static func zoneName(_ number: Int) -> String {
        let digits = String(number, radix: 16)
        return HouseholdCloudLimits.shelfPrefix + mark + String(repeating: "0", count: 28 - digits.count) + digits
    }
    private static func recordName(_ number: Int) -> String {
        let digits = String(number, radix: 16)
        return String(repeating: "0", count: 64 - digits.count) + digits
    }
    private let database = HouseholdCloudKitDatabase()

    private func signedIn() async throws -> String {
        guard case .available(let name) = await database.account() else {
            throw LiveCheckError.notSignedIn
        }
        return name
    }

    private enum LiveCheckError: Error { case notSignedIn }

    private func row(_ number: Int, _ bytes: Int = 1024, tag: String? = nil, photo: Data? = nil) -> HouseholdCloudSave {
        HouseholdCloudSave(name: Self.recordName(number), payload: Data(repeating: UInt8(number % 251), count: bytes),
                           photo: photo, expectedTag: tag)
    }

    @Test(.enabled(if: asked == "calls"), arguments: [HouseholdShelfShape.wholeZone, .rootRecord])
    func everyCallOneAccountCanTry(shape: HouseholdShelfShape) async throws {
        _ = try await signedIn()
        let name = Self.zoneName(shape == .wholeZone ? 1 : 2)
        let zone = HouseholdCloudZone(name: name)
        let parent = shape == .rootRecord ? HouseholdCloudLimits.birthName : nil
        try await database.deleteOwnZone(name)
        try await database.makeOwnZone(name)
        try await database.makeOwnZone(name)
        #expect(try await database.ownZoneNames().contains(name))

        let birth = try await database.save([HouseholdCloudSave(name: HouseholdCloudLimits.birthName, payload: Data())],
                                            removing: [], in: name, parent: nil)
        #expect(birth.saved.count == 1 && birth.failure == nil)
        let photo = Data(repeating: 7, count: 100_000)
        let first = try await database.save([row(1), row(2, 4096, photo: photo)], removing: [], in: name, parent: parent)
        #expect(first.saved.count == 2 && first.failure == nil)

        // Only if unchanged: the right tag is taken, a stale one and none at all are handed the stored copy.
        let tag = try #require(first.saved.first { $0.name == Self.recordName(1) }?.changeTag)
        let second = try await database.save([row(1, 2048, tag: tag)], removing: [], in: name, parent: parent)
        #expect(second.saved.count == 1)
        let stale = try await database.save([row(1, 1024, tag: tag), row(2)], removing: [], in: name, parent: parent)
        #expect(stale.saved.isEmpty && stale.conflicts.count == 2)
        #expect(stale.conflicts.first { $0.name == Self.recordName(2) }?.photo == photo)
        let gone = try await database.save([row(99, 1024, tag: "none")], removing: [Self.recordName(98)], in: name, parent: parent)
        #expect(gone.missing == [Self.recordName(99)] && gone.failure == nil)

        // Reading: the whole, then only what is new; names with no content.
        let whole = try await database.page(of: zone, since: nil, namesOnly: false)
        #expect(Set(whole.records.map(\.name)) == [HouseholdCloudLimits.birthName, Self.recordName(1), Self.recordName(2)])
        _ = try await database.save([row(3)], removing: [Self.recordName(1)], in: name, parent: parent)
        let news = try await database.page(of: zone, since: whole.position, namesOnly: true)
        #expect(news.records.map(\.name) == [Self.recordName(3)] && news.removed == [Self.recordName(1)])
        #expect(news.records.allSatisfy { $0.payload.isEmpty && $0.photo == nil })

        // Sharing: private, with nobody on it; an account nobody has is not found; the link stays when it
        // is opened and closed.
        #expect(try await database.share(on: name, shape: shape) == nil)
        let share = try await database.makeShare(on: name, shape: shape, openToLink: false)
        #expect(!share.isOpenToLink && share.readers.isEmpty)
        let nobody = try await database.changeShare(on: name, shape: shape, HouseholdCloudShareChange(adding: ["_00000000000000000000000000000000"]))
        #expect(nobody.notFound.count == 1 && nobody.share.readers.isEmpty)
        let opened = try await database.changeShare(on: name, shape: shape, HouseholdCloudShareChange(openToLink: true))
        let closed = try await database.changeShare(on: name, shape: shape, HouseholdCloudShareChange(openToLink: false))
        #expect(opened.share.isOpenToLink && !closed.share.isOpenToLink && opened.share.link == share.link && closed.share.link == share.link)

        // The zone made again under one name: what an old position gives, and iCloud's date on its birth.
        let oldBirth = try #require(try await database.marks(of: [HouseholdCloudLimits.birthName], in: zone).first)
        try await database.deleteOwnZone(name)
        try await database.makeOwnZone(name)
        _ = try await database.save([HouseholdCloudSave(name: HouseholdCloudLimits.birthName, payload: Data())], removing: [], in: name, parent: nil)
        let newBirth = try #require(try await database.marks(of: [HouseholdCloudLimits.birthName], in: zone).first)
        #expect(newBirth.changeTag != oldBirth.changeTag)
        #expect(newBirth.createdAt > oldBirth.createdAt)
        do {
            let after = try await database.page(of: zone, since: news.position, namesOnly: true)
            Issue.record("an old position read on: \(after.records.count) records, \(after.removed.count) removed")
        } catch {
            Issue.record("an old position was refused: \(error)")
        }
        try await database.deleteOwnZone(name)
        try await database.deleteOwnZone(name)
    }

    @Test(.enabled(if: asked == "calls")) func subscriptionsAreSilentAndAcceptedTwice() async throws {
        _ = try await signedIn()
        let name = Self.zoneName(3)
        try await database.makeOwnZone(name)
        let ids = HouseholdPush.ownSubscriptionID(forShelf: name)
        let wanted = [HouseholdCloudSubscription(id: HouseholdCloudLimits.sharedSubscription, scope: .sharedDatabase),
                      HouseholdCloudSubscription(id: ids, scope: .ownZone(name))]
        try await database.saveSubscriptions(wanted)
        try await database.saveSubscriptions(wanted)
        try await database.removeSubscriptions(shared: [HouseholdCloudLimits.sharedSubscription], own: [ids])
        try await database.removeSubscriptions(shared: [HouseholdCloudLimits.sharedSubscription], own: [ids])
        try await database.deleteOwnZone(name)
    }

    /// Leaves a shelf of 40 rows, shared with nobody, beside the mirror's zone.
    @Test(.enabled(if: asked == "make")) func makeAShelfBesideTheMirrorsZone() async throws {
        _ = try await signedIn()
        let name = Self.zoneName(4)
        try await database.makeOwnZone(name)
        _ = try await database.save([HouseholdCloudSave(name: HouseholdCloudLimits.birthName, payload: Data())], removing: [], in: name, parent: nil)
        let saved = try await database.save((1 ... 40).map { row($0, 4096) }, removing: [], in: name, parent: nil)
        #expect(saved.saved.count + saved.conflicts.count == 40 && saved.failure == nil)
        _ = try await database.makeShare(on: name, shape: .wholeZone, openToLink: false)
        try await database.saveSubscriptions([HouseholdCloudSubscription(id: HouseholdPush.ownSubscriptionID(forShelf: name), scope: .ownZone(name))])
    }

    @Test(.enabled(if: asked == "remove")) func removeEveryZoneThisSuiteMade() async throws {
        _ = try await signedIn()
        let mine = try await database.ownZoneNames().filter { $0.hasPrefix(HouseholdCloudLimits.shelfPrefix + Self.mark) }
        try await database.removeSubscriptions(shared: [], own: mine.map { HouseholdPush.ownSubscriptionID(forShelf: $0) })
        for name in mine { try await database.deleteOwnZone(name) }
        #expect(try await database.ownZoneNames().isDisjoint(with: mine))
    }
}
