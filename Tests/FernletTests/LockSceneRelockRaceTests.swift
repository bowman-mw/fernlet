// LockSceneRelockRaceTests.swift
// FernletTests
//
// State-map gaps 4 and 5 (2026-11-30).
//
// Gap 4: an unlock still checking its passcode when the app went to the background stayed unlocked.
// The scene's `lock(reason: .background)` found the state `.locked` (or `.notConfigured` during a
// first-time setup) and returned, and the awaited check then opened the lock with the app gone. The
// fake crypto provider's `duringNextDerivation` hook backgrounds the app inside the check, where real
// scrypt would leave the race to timing.
//
// Gap 5: the App lock page's credential sheets keep a verified passcode in `@State`; the rule they
// follow now lives in `AppLockSheetPolicy`.

import Foundation
import SwiftUI
import Testing
@testable import FernletLock
@testable import Fernlet

@MainActor
@Suite(.serialized)
struct LockSceneRelockRaceTests {

    /// The finding itself: a passcode unlock that lands after the background re-lock is re-locked on
    /// arrival — the entry was correct, so it still succeeds and clears the attempt state, but
    /// nothing is left open.
    @Test func anUnlockThatFinishesAfterBackgroundingIsRelocked() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)

        harness.crypto.duringNextDerivation = { service.lock(reason: .background) }
        _ = try await service.unlock(passcode: "123456", for: .privateHub)

        #expect(!service.isUnlocked(for: .privateHub), "an unlock that finished in the background stayed open")
        #expect(service.contentKey(for: .privateHub) == nil, "the content key stayed resident in the background")
        #expect(service.currentAttemptCount == 0)
    }

    /// The same race on first-time setup: the passcode is kept (the person chose it), but the surface
    /// it was set up from is not left open.
    @Test func aFirstSetupThatFinishesAfterBackgroundingIsRelocked() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()

        harness.crypto.duringNextDerivation = { service.lock(reason: .background) }
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)

        #expect(service.isLockConfigured, "the setup must still keep the new passcode")
        #expect(!service.isUnlocked(for: .privateHub), "a setup that finished in the background stayed open")
    }

    /// The device locking (protected data going away) leaves the screen just as backgrounding does.
    @Test func protectedDataLossDuringAnUnlockAlsoRelocks() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .appLockSettings)
        service.lock(reason: .manual)

        harness.crypto.duringNextDerivation = { service.lock(reason: .protectedDataUnavailable) }
        _ = try await service.unlock(passcode: "123456", for: .appLockSettings)

        #expect(!service.isUnlocked(for: .appLockSettings))
    }

    /// On-screen re-locks do not cancel an unlock in flight: the lock view's cooldown refresh calls
    /// `lock(reason: .manual)` while locked, and that must not throw away a correct entry.
    @Test func anOnScreenRelockDuringAnUnlockLeavesItOpen() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)

        harness.crypto.duringNextDerivation = { service.lock(reason: .manual) }
        _ = try await service.unlock(passcode: "123456", for: .privateHub)

        #expect(service.isUnlocked(for: .privateHub))
    }

    /// A background re-lock that came and went BEFORE the unlock started is history, not a race:
    /// the next unlock opens normally.
    @Test func anEarlierBackgroundingDoesNotSpoilTheNextUnlock() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .background)
        service.lock(reason: .background)

        _ = try await service.unlock(passcode: "123456", for: .privateHub)

        #expect(service.isUnlocked(for: .privateHub))
    }

    /// Only the reasons that mean the app left the screen count.
    @Test func onlySceneLeavingReasonsEndInFlightUnlocks() {
        #expect(FernletLockReason.background.endsInFlightUnlocks)
        #expect(FernletLockReason.protectedDataUnavailable.endsInFlightUnlocks)
        #expect(!FernletLockReason.manual.endsInFlightUnlocks)
        #expect(!FernletLockReason.viewDisappeared.endsInFlightUnlocks)
        #expect(!FernletLockReason.failedAttempts.endsInFlightUnlocks)
        #expect(!FernletLockReason.scopeChanged.endsInFlightUnlocks)
    }
}

/// Gap 5: what the Change passcode and duress-code sheets do when the App lock page re-locks.
struct AppLockSheetPolicyTests {
    /// The page closes its credential sheets on backgrounding — the re-lock that would otherwise
    /// leave a verified passcode behind — and not on the `.inactive` bounce Face ID causes.
    @Test func sheetsCloseOnBackgroundOnly() {
        #expect(AppLockSheetPolicy.closesSheets(on: .background))
        #expect(!AppLockSheetPolicy.closesSheets(on: .inactive))
        #expect(!AppLockSheetPolicy.closesSheets(on: .active))
    }

    /// A sheet past its passcode step commits only while the page is still unlocked.
    @Test func aCommitNeedsTheAppLockPageUnlocked() {
        #expect(AppLockSheetPolicy.mayCommit(pageUnlocked: true))
        #expect(!AppLockSheetPolicy.mayCommit(pageUnlocked: false))
    }

    /// The service half the sheets read: a mistyped passcode re-locks the App lock page, which is
    /// why the page cannot simply close its sheets on every re-lock.
    @MainActor
    @Test func aMistypeRelocksTheAppLockPage() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .appLockSettings)
        #expect(service.isUnlocked(for: .appLockSettings))

        _ = try? await service.unlock(passcode: "000000", for: .appLockSettings)

        #expect(!service.isUnlocked(for: .appLockSettings))
    }
}
