import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Clearing in a person's own drawer: the same meaning as on a shelf, and the drawer's rules for what is sent, merged and
/// forgotten hold for it.
@Suite struct HouseholdDrawerClearingTests {
    private typealias Fixed = HouseholdDrawerFixed

    private func seen(_ device: HouseholdDrawerDevice) async -> [HouseholdItemID: Data] {
        Dictionary(uniqueKeysWithValues: await device.session.visible(.justYou).map { ($0.item, $0.digest) })
    }

    @Test func aClearedRowCarriesTheStampThatWasSeen() async throws {
        let cloud = HouseholdDrawerFakeCloud(), phone = try HouseholdDrawerDevice(cloud), pad = try HouseholdDrawerDevice(cloud)
        try await phone.put(Fixed.item(1), "a", now: Fixed.day(0))
        try await phone.put(Fixed.item(2), "b", now: Fixed.day(0, 1))
        _ = await phone.session.refresh(now: Fixed.day(0, 2))
        _ = await pad.session.refresh(now: Fixed.day(0, 3))
        let live = await phone.session.drawer.rows, shown = await seen(phone)
        #expect(try await phone.session.clear(.justYou, seen: shown) == 2)
        #expect(try await phone.session.clear(.justYou, seen: shown) == 0)
        let rows = await phone.session.drawer.rows
        #expect(rows.allSatisfy { $0.value.state == .cleared && $0.value.stamp == live[$0.key]?.stamp && $0.value.body.isEmpty })
        // The other device clears the same things without hearing of it: the same rows.
        #expect(try await pad.session.clear(.justYou, seen: await seen(pad)) == 2)
        #expect(await pad.session.drawer.rows == rows)
        let sent = await phone.session.refresh(now: Fixed.day(0, 4))
        #expect(sent.recordsSaved == 2)
        let again = await pad.session.refresh(now: Fixed.day(0, 5))
        #expect(again.recordsSaved == 0)
        #expect(await pad.bodies().isEmpty)
        // After a restart it is still so.
        try phone.restart()
        #expect(await phone.session.drawer.rows == rows)
    }

    /// Only what was seen goes: a row changed since stays, here and when the change comes from the other device.
    @Test func whatWasWrittenSinceStays() async throws {
        let cloud = HouseholdDrawerFakeCloud(), phone = try HouseholdDrawerDevice(cloud), pad = try HouseholdDrawerDevice(cloud)
        try await phone.put(Fixed.item(1), "a", now: Fixed.day(0))
        try await phone.put(Fixed.item(2), "b", now: Fixed.day(0))
        _ = await phone.session.refresh(now: Fixed.day(0, 2))
        _ = await pad.session.refresh(now: Fixed.day(0, 3))
        let shown = await seen(phone)
        try await phone.put(Fixed.item(1), "a2", now: Fixed.day(0, 4))
        try await pad.put(Fixed.item(2), "b2", now: Fixed.day(0, 5))
        #expect(try await phone.session.clear(.justYou, seen: shown) == 1)
        #expect(await phone.bodies() == ["a2"])
        for (device, at) in [(phone, 6.0), (pad, 7), (phone, 8), (pad, 9)] { _ = await device.session.refresh(now: Fixed.day(0, at)) }
        #expect(await phone.bodies() == ["a2", "b2"])
        #expect(await pad.bodies() == ["a2", "b2"])
    }

    /// However old the thing was, its clearing stays in the zone for 60 days, and a device that was shut meanwhile doesn't bring
    /// it back.
    @Test func itIsKeptForSixtyDaysFromWhenItWasCleared() async throws {
        let cloud = HouseholdDrawerFakeCloud(), phone = try HouseholdDrawerDevice(cloud), pad = try HouseholdDrawerDevice(cloud)
        try await phone.put(Fixed.item(1), "saffron", now: Fixed.day(0))
        _ = await phone.session.refresh(now: Fixed.day(0, 2))
        for day in stride(from: 30.0, through: 90, by: 30) {
            _ = await phone.session.refresh(now: Fixed.day(day))
            _ = await pad.session.refresh(now: Fixed.day(day))
        }
        #expect(try await phone.session.clear(.justYou, seen: await seen(phone)) == 1)
        _ = await phone.session.refresh(now: Fixed.day(90, 5))
        _ = await phone.session.refresh(now: Fixed.day(120))
        #expect(await cloud.names(.drawer).count == 1)
        _ = await pad.session.refresh(now: Fixed.day(140))
        #expect(await pad.bodies().isEmpty)
        #expect(await pad.session.drawer.rows.values.map(\.state) == [.cleared])
        _ = await phone.session.refresh(now: Fixed.day(150, 6))
        #expect(await cloud.names(.drawer).isEmpty)
        #expect(await phone.session.drawer.rows.isEmpty)
    }

    @Test func itIsRefusedWhereItMayNotBe() async throws {
        let phone = try HouseholdDrawerDevice(HouseholdDrawerFakeCloud())
        try await phone.put(Fixed.item(1), "a", now: Fixed.day(0))
        let shown = await seen(phone)
        await #expect(throws: HouseholdDrawerError.wrongZone) { try await phone.session.clear(.block, seen: shown) }
        phone.gate.close()
        await #expect(throws: HouseholdDrawerError.notNow) { try await phone.session.clear(.justYou, seen: shown) }
        #expect(await phone.bodies() == ["a"])
    }
}
