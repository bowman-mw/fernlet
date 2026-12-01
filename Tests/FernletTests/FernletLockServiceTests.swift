import CoreData
import Foundation
import FernletFoundation
import CryptoKit
import LocalAuthentication
import Security
import Testing
import FernletDomainModel
import PrivateStoreCore
@testable import FernletLock
@testable import Fernlet

// Cooldown tests use constructor-injected FernletDateProviding so restart behavior and exact deadlines
// can be verified without sleeping. Every test uses a UUID-scoped Keychain service and deletes that
// service in cleanup; these tests must never run against the production Keychain service.
@MainActor
@Suite(.serialized)
struct FernletLockServiceTests {
    @Test func keychainItemAccessAttributes() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()

        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        try await service.setBiometricEnabled(true, passcode: "123456")
        service.lock(reason: .manual)
        do {
            _ = try await service.unlock(passcode: "000000", for: .privateHub)
            Issue.record("Wrong passcode unexpectedly unlocked the service")
        } catch FernletLockError.invalidPasscode {
        }

        // The content-key row is whichever one this hardware's custody state keeps: the scrypt
        // item when legacy, the enclave wrap once configure() hard-bound the install (P4).
        let contentKeyRow: LockKeychainKey =
            keychainData(account: LockKeychainKey.wrappedContentKey.rawValue, service: harness.serviceID) != nil
            ? .wrappedContentKey
            : .seWrappedContentKey
        for key in [
            LockKeychainKey.salt,
            .verifier,
            .kind,
            contentKeyRow,
            .attemptCount
        ] {
            guard let attributes = keychainAttributes(account: key.rawValue, service: harness.serviceID) else {
                Issue.record("Missing Keychain item for \(key.rawValue)")
                continue
            }
            #expect(attributes[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
            #expect((attributes[kSecAttrSynchronizable as String] as? Bool) != true)
        }

        try await failPasscode(service, times: 3)
        for key in [
            LockKeychainKey.cooldownDeadline,
            .cooldownMonotonicAnchor,
            .cooldownDurationSeconds,
            .cooldownLevel
        ] {
            guard let attributes = keychainAttributes(account: key.rawValue, service: harness.serviceID) else {
                Issue.record("Missing Keychain item for \(key.rawValue)")
                continue
            }
            #expect(attributes[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
            #expect((attributes[kSecAttrSynchronizable as String] as? Bool) != true)
        }

        let bypass = try #require(keychainAttributes(account: LockKeychainKey.biometricBypass.rawValue, service: harness.serviceID))
        #expect(bypass[kSecAttrAccessControl as String] != nil)
        #expect((bypass[kSecAttrSynchronizable as String] as? Bool) != true)
    }

    @Test func lockKeychainWritesUseDataProtectionKeychain() throws {
        let source = try String(contentsOf: lockServiceSourceURL(), encoding: .utf8)
        #expect(source.contains("kSecUseDataProtectionKeychain as String: true"))
        #expect(source.contains("kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly"))
        #expect(source.contains("kSecAttrSynchronizable as String: false"))
    }

    @Test func autoBiometricPromptOpportunityIsConsumedOncePerLockSession() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()

        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)

        #expect(service.consumeAutoBiometricPromptOpportunity())
        #expect(!service.consumeAutoBiometricPromptOpportunity())
        service.lock(reason: .manual)
        #expect(!service.consumeAutoBiometricPromptOpportunity())

        _ = try await service.unlock(passcode: "123456", for: .privateHub)
        service.lock(reason: .manual)
        #expect(service.consumeAutoBiometricPromptOpportunity())
    }

    @Test func biometricBypassAbsentWhenBiometricOff() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)

        #expect(keychainAttributes(account: LockKeychainKey.biometricBypass.rawValue, service: harness.serviceID) == nil)
    }

    @Test func biometricBypassPresentWhenBiometricOn() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        try await service.setBiometricEnabled(true, passcode: "123456")

        let attributes = try #require(keychainAttributes(account: LockKeychainKey.biometricBypass.rawValue, service: harness.serviceID))
        #expect(attributes[kSecAttrAccessControl as String] != nil)
    }

    @Test func biometricBypassRemovedWhenBiometricOffAgain() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        try await service.setBiometricEnabled(true, passcode: "123456")
        try await service.setBiometricEnabled(false, passcode: "123456")

        #expect(keychainAttributes(account: LockKeychainKey.biometricBypass.rawValue, service: harness.serviceID) == nil)
    }

    @Test func biometricBypassSurvivesPasscodeChangeAndYieldsSameContentKey() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        var biometricKey = Data()
        let service = harness.makeService { _, _ in biometricKey }
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        biometricKey = try #require(service.contentKey(for: .privateHub)).withUnsafeBytes { Data($0) }
        try await service.setBiometricEnabled(true, passcode: "123456")
        try await service.changeCredential(current: "123456", new: .alphanumeric("newpass123"))

        #expect(keychainAttributes(account: LockKeychainKey.biometricBypass.rawValue, service: harness.serviceID) != nil)
        service.lock(reason: .manual)
        _ = try await service.unlock(passcode: "newpass123", for: .privateHub)
        let passcodeKey = try #require(service.contentKey(for: .privateHub)).withUnsafeBytes { Data($0) }
        service.lock(reason: .manual)
        _ = try await service.unlockWithBiometrics(for: .privateHub)
        let bypassKey = try #require(service.contentKey(for: .privateHub)).withUnsafeBytes { Data($0) }
        #expect(passcodeKey == biometricKey)
        #expect(bypassKey == passcodeKey)
    }

    @Test func configuredStatePersistsAcrossInstances() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let serviceA = harness.makeService()
        try await serviceA.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        serviceA.lock(reason: .manual)

        let serviceB = harness.makeService()
        #expect(serviceB.state == .locked(cooldownDeadline: nil))
        _ = try await serviceB.unlock(passcode: "123456", for: .privateHub)
        #expect(serviceB.state == .unlocked(scope: .privateHub))
    }

    @Test func attemptCounterPersistsAcrossInstances() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let serviceA = harness.makeService()
        try await serviceA.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        serviceA.lock(reason: .manual)
        try await failPasscode(serviceA, times: 3)

        let serviceB = harness.makeService()
        try await failPasscode(serviceB, times: 1)
        #expect(serviceB.currentAttemptCount == 0)
        #expect(cooldownDeadline(from: serviceB.state) != nil)
    }

    @Test func cooldownDeadlinePersistsAcrossInstances() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let serviceA = harness.makeService()
        try await serviceA.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        serviceA.lock(reason: .manual)
        try await failPasscode(serviceA, times: 4)

        let serviceB = harness.makeService()
        await #expect(throws: FernletLockError.self) {
            _ = try await serviceB.unlock(passcode: "123456", for: .privateHub)
        }
        #expect(cooldownDeadline(from: serviceB.state) != nil)
    }

    @Test func cooldownLevelPersistsAcrossMultipleCooldowns() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let serviceA = harness.makeService()
        try await serviceA.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        serviceA.lock(reason: .manual)
        try await failPasscode(serviceA, times: 4)
        harness.clock.advance(by: 61)
        harness.uptime.advance(by: 61)

        let serviceB = harness.makeService()
        try await failPasscode(serviceB, times: 4)
        #expect(cooldownRemaining(serviceB, clock: harness.clock) == 900)
    }

    @Test func cooldownDurationsAreExact() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)

        for expected in [60.0, 900.0, 3600.0, 14400.0] {
            try await failPasscode(service, times: 4)
            #expect(cooldownRemaining(service, clock: harness.clock) == expected)
            harness.clock.advance(by: expected + 1)
            harness.uptime.advance(by: expected + 1)
        }
    }

    @Test func resetRequiredAfterFourthCooldownCycleExpiresAndFourMoreFailures() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)

        for duration in [60.0, 900.0, 3600.0, 14400.0] {
            try await failPasscode(service, times: 4)
            harness.clock.advance(by: duration + 1)
            harness.uptime.advance(by: duration + 1)
        }
        try await failPasscode(service, times: 4)
        #expect(service.requiresReset)
        await #expect(throws: FernletLockError.self) {
            _ = try await service.unlock(passcode: "123456", for: .privateHub)
        }
    }

    @Test func successfulUnlockResetsCountersAndCooldown() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)
        try await failPasscode(service, times: 3)

        _ = try await service.unlock(passcode: "123456", for: .privateHub)
        #expect(service.currentAttemptCount == 0)
        #expect(loadByte(.cooldownLevel, service: harness.serviceID) == nil)
        #expect(keychainData(account: LockKeychainKey.cooldownDeadline.rawValue, service: harness.serviceID) == nil)
        #expect(keychainData(account: LockKeychainKey.cooldownMonotonicAnchor.rawValue, service: harness.serviceID) == nil)
        #expect(keychainData(account: LockKeychainKey.cooldownDurationSeconds.rawValue, service: harness.serviceID) == nil)
    }

    @Test func cooldownHeldWhenWallClockAdvancedPastDeadlineButMonotonicDisagrees() async throws {
        let audit = AuditCapture()
        audit.install()
        defer { audit.uninstall() }

        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)
        try await failPasscode(service, times: 4)
        #expect(cooldownDeadline(from: service.state) != nil)

        audit.removeAll()
        harness.clock.advance(by: 90)

        do {
            _ = try await service.unlock(passcode: "123456", for: .privateHub)
            Issue.record("Correct passcode should remain blocked while monotonic cooldown is active")
        } catch FernletLockError.cooldownActive {
        } catch {
            Issue.record("Expected cooldownActive, got \(error)")
        }

        #expect(audit.contains("lock.cooldownClockRegression"))
    }

    @Test func cooldownExpiresWhenBothClocksAdvancePastDeadline() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)
        try await failPasscode(service, times: 4)

        harness.clock.advance(by: 90)
        harness.uptime.advance(by: 90)

        _ = try await service.unlock(passcode: "123456", for: .privateHub)
        #expect(service.state == .unlocked(scope: .privateHub))
        #expect(service.currentAttemptCount == 0)
        #expect(loadByte(.cooldownLevel, service: harness.serviceID) == nil)
        #expect(keychainData(account: LockKeychainKey.cooldownDeadline.rawValue, service: harness.serviceID) == nil)
        #expect(keychainData(account: LockKeychainKey.cooldownMonotonicAnchor.rawValue, service: harness.serviceID) == nil)
        #expect(keychainData(account: LockKeychainKey.cooldownDurationSeconds.rawValue, service: harness.serviceID) == nil)
    }

    @Test func cooldownFallsBackToWallClockAfterSimulatedReboot() async throws {
        let audit = AuditCapture()
        audit.install()
        defer { audit.uninstall() }

        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)
        try await failPasscode(service, times: 4)

        audit.removeAll()
        harness.uptime.simulateReboot(uptimeAfterReboot: 5)
        harness.clock.advance(by: 90)

        _ = try await service.unlock(passcode: "123456", for: .privateHub)
        #expect(service.state == .unlocked(scope: .privateHub))
        #expect(audit.contains("lock.cooldownMonotonicResetByReboot"))
    }

    @Test func cooldownStartedAfterHardeningWritesMonotonicAnchor() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)
        try await failPasscode(service, times: 4)

        for key in [LockKeychainKey.cooldownMonotonicAnchor, .cooldownDurationSeconds] {
            let attributes = try #require(keychainAttributes(account: key.rawValue, service: harness.serviceID))
            #expect(attributes[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
            #expect((attributes[kSecAttrSynchronizable as String] as? Bool) != true)
        }

        #expect(keychainData(account: LockKeychainKey.cooldownMonotonicAnchor.rawValue, service: harness.serviceID) != nil)
        #expect(keychainData(account: LockKeychainKey.cooldownDurationSeconds.rawValue, service: harness.serviceID) != nil)
    }

    @Test func legacyCooldownWithoutMonotonicAnchorFallsBackToWallClock() async throws {
        let audit = AuditCapture()
        audit.install()
        defer { audit.uninstall() }

        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)
        try await failPasscode(service, times: 4)

        KeychainItem.delete(for: .cooldownMonotonicAnchor, service: harness.serviceID)
        KeychainItem.delete(for: .cooldownDurationSeconds, service: harness.serviceID)
        audit.removeAll()
        harness.clock.advance(by: 90)

        _ = try await service.unlock(passcode: "123456", for: .privateHub)
        #expect(service.state == .unlocked(scope: .privateHub))
        #expect(!audit.contains("lock.cooldownClockRegression"))
    }

    @Test func biometricFailuresDoNotCountAgainstPasscodeBudget() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService { _, _ in throw FernletLockError.biometricFailed }
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        try await service.setBiometricEnabled(true, passcode: "123456")
        service.lock(reason: .manual)

        for _ in 0..<10 {
            await #expect(throws: FernletLockError.self) {
                _ = try await service.unlockWithBiometrics(for: .privateHub)
            }
        }
        #expect(service.currentAttemptCount == 0)
    }

    @Test func resetDeletesEveryItemAndPendingBuffer() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        try await service.setBiometricEnabled(true, passcode: "123456")
        try service.bufferPendingNarrative(samplePayload())
        try await failPasscode(service, times: 4)

        try service.reset()
        #expect(service.state == .notConfigured)
        #expect(allKeychainAttributes(service: harness.serviceID).isEmpty)
        #expect(try service.drainPendingNarratives().isEmpty)
    }

    @Test func resetIsIdempotent() throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()

        try service.reset()
        try service.reset()
        #expect(service.state == .notConfigured)
    }

    @Test func resetThenReconfigureProducesFreshSaltAndVerifier() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        let firstSalt = try #require(keychainData(account: LockKeychainKey.salt.rawValue, service: harness.serviceID))
        let firstVerifier = try #require(keychainData(account: LockKeychainKey.verifier.rawValue, service: harness.serviceID))

        try service.reset()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        let secondSalt = try #require(keychainData(account: LockKeychainKey.salt.rawValue, service: harness.serviceID))
        let secondVerifier = try #require(keychainData(account: LockKeychainKey.verifier.rawValue, service: harness.serviceID))
        #expect(firstSalt != secondSalt)
        #expect(firstVerifier != secondVerifier)
    }

    /// `reset()` is documented — in `Docs/PrivacyWipeCoverage.md`, `PrivateStoreCore.md`, and its own
    /// doc comment — as Fernlet's one FULLY honest erase: "crypto-erased", every surviving byte of
    /// ciphertext instantly meaningless. That claim used to be false for half the sealed corpus.
    /// Journal and Worry Box rows are sealed under the DEVICE fallback keys whenever no content key
    /// exists (`JournalSealingCoordinator`, `WorryBoxService`), and those keys live under a different
    /// keychain service that the single `deleteAll(service: keychainService)` sweep never touched —
    /// so exactly the rows written while the lock was closed stayed openable against the file-system
    /// residue the docs concede survives `destroyPersistentStore` (APFS COW / wear-levelling).
    @Test func resetDestroysEverySealedContentKeyNotJustTheLockService() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)

        _ = KeychainItem.loadOrCreateSymmetricKey(for: .deviceJournalKey, service: harness.sealedContentKeyServiceID)
        _ = KeychainItem.loadOrCreateSymmetricKey(for: .deviceWorryKey, service: harness.sealedContentKeyServiceID)
        #expect(KeychainItem.load(for: .deviceJournalKey, service: harness.sealedContentKeyServiceID) != nil,
                "precondition: the journal device key was never minted")
        #expect(KeychainItem.load(for: .deviceWorryKey, service: harness.sealedContentKeyServiceID) != nil,
                "precondition: the Worry Box device key was never minted")

        try service.reset()

        #expect(KeychainItem.load(for: .deviceJournalKey, service: harness.sealedContentKeyServiceID) == nil,
                "reset() claims crypto-erasure, but the journal device key still opens the residue it left behind")
        #expect(KeychainItem.load(for: .deviceWorryKey, service: harness.sealedContentKeyServiceID) == nil,
                "reset() claims crypto-erasure, but the Worry Box device key still opens the residue it left behind")
        #expect(allKeychainAttributes(service: harness.serviceID).isEmpty, "the lock service sweep regressed")
    }

    /// The sweep is INJECTED, not hardcoded, and that is a safety property rather than a style
    /// choice: a `FernletLockService` built by any test (or a preview) calls the same `reset()`, and
    /// with a hardcoded `KeychainItem.journalService` that reset would destroy the real device keys
    /// of whatever simulator it runs in — silently making another test's sealed rows undecryptable.
    @Test func theSealedContentKeySweepIsScopedToTheInjectedServices() {
        let harness = LockTestHarness()
        defer { harness.cleanup() }

        #expect(harness.makeService().sealedContentKeyServices == [harness.sealedContentKeyServiceID])
        // …and production still points at the real one, so the injection cannot silently disable it.
        #expect(FernletLockService(keychainService: "com.fernlet.lock.test.default.\(UUID().uuidString)",
                                   narrativeBufferScope: uniqueNarrativeBufferScope())
            .sealedContentKeyServices == [KeychainItem.journalService])
    }

    @Test func pin4Setup() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin4("1234"), grantingScope: .privateHub)
        service.lock(reason: .manual)
        _ = try await service.unlock(passcode: "1234", for: .privateHub)
        service.lock(reason: .manual)
        await #expect(throws: FernletLockError.self) { _ = try await service.unlock(passcode: "12345", for: .privateHub) }
        await #expect(throws: FernletLockError.self) { _ = try await service.unlock(passcode: "0000", for: .privateHub) }
    }

    @Test func pin4RejectsNonNumericAndWrongLength() async throws {
        let service = LockTestHarness().makeService()
        await #expect(throws: FernletLockError.self) { try await service.configure(credential: .pin4("abcd"), grantingScope: .privateHub) }
        await #expect(throws: FernletLockError.self) { try await service.configure(credential: .pin4("123"), grantingScope: .privateHub) }
    }

    @Test func pin6Setup() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)
        _ = try await service.unlock(passcode: "123456", for: .privateHub)
        service.lock(reason: .manual)
        await #expect(throws: FernletLockError.self) { _ = try await service.unlock(passcode: "12345", for: .privateHub) }
        await #expect(throws: FernletLockError.self) { _ = try await service.unlock(passcode: "000000", for: .privateHub) }
    }

    @Test func pin6RejectsNonNumericAndWrongLength() async throws {
        let service = LockTestHarness().makeService()
        await #expect(throws: FernletLockError.self) { try await service.configure(credential: .pin6("abcdef"), grantingScope: .privateHub) }
        await #expect(throws: FernletLockError.self) { try await service.configure(credential: .pin6("12345"), grantingScope: .privateHub) }
    }

    @Test func alphanumericSetupIsExactAndCaseSensitive() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .alphanumeric("hunter2hunter2"), grantingScope: .privateHub)
        service.lock(reason: .manual)
        _ = try await service.unlock(passcode: "hunter2hunter2", for: .privateHub)
        service.lock(reason: .manual)
        await #expect(throws: FernletLockError.self) { _ = try await service.unlock(passcode: "hunter2hunter2 ", for: .privateHub) }
        await #expect(throws: FernletLockError.self) { _ = try await service.unlock(passcode: "Hunter2hunter2", for: .privateHub) }
    }

    @Test func alphanumericMinimumLength() async throws {
        let service = LockTestHarness().makeService()
        await #expect(throws: FernletLockError.self) { try await service.configure(credential: .alphanumeric("short"), grantingScope: .privateHub) }
    }

    @Test func alphanumericMaximumLength() async throws {
        let service = LockTestHarness().makeService()
        await #expect(throws: FernletLockError.self) {
            try await service.configure(credential: .alphanumeric(String(repeating: "x", count: 65)), grantingScope: .privateHub)
        }
    }

    @Test func changeCredentialKind() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin4("1234"), grantingScope: .privateHub)
        try await service.changeCredential(current: "1234", new: .alphanumeric("newpass123"))
        service.lock(reason: .manual)
        await #expect(throws: FernletLockError.self) { _ = try await service.unlock(passcode: "1234", for: .privateHub) }
        _ = try await service.unlock(passcode: "newpass123", for: .privateHub)
        #expect(service.currentAttemptCount == 0)
    }

    // MARK: - Verifier / wrapping-key split + legacy migration

    @Test func legacyRawKeyVerifierUnlocksAndMigratesToDigest() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        let expectedContentKey = try #require(service.contentKey(for: .privateHub)).withUnsafeBytes { Data($0) }
        service.lock(reason: .manual)

        // Simulate a pre-split install: overwrite the digest verifier with the RAW derived key (the old
        // format, where the verifier and the content-key wrapping key were the same bytes).
        let salt = try #require(keychainData(account: LockKeychainKey.salt.rawValue, service: harness.serviceID))
        let rawDerived = try await harness.crypto.deriveVerifier(passcode: "123456", salt: salt, n: FernletLockCrypto.scryptN)
        #expect(KeychainItem.store(rawDerived, for: .verifier, service: harness.serviceID) == errSecSuccess)
        #expect(keychainData(account: LockKeychainKey.verifier.rawValue, service: harness.serviceID) == rawDerived)

        // Unlock still succeeds via the legacy compare, and yields the same content key.
        let result = try await service.unlock(passcode: "123456", for: .privateHub)
        #expect(result.method == .passcode)
        #expect(try #require(service.contentKey(for: .privateHub)).withUnsafeBytes { Data($0) } == expectedContentKey)

        // The verifier is migrated in place to the digest form (no longer the raw wrapping key).
        let migrated = try #require(keychainData(account: LockKeychainKey.verifier.rawValue, service: harness.serviceID))
        #expect(migrated == FernletLockCrypto.verifierDigest(of: rawDerived))
        #expect(migrated != rawDerived)

        // A subsequent unlock now matches via the current (digest) path.
        service.lock(reason: .manual)
        _ = try await service.unlock(passcode: "123456", for: .privateHub)
        #expect(service.contentKey(for: .privateHub) != nil)
    }

    @Test func wrongPasscodeRejectedAgainstLegacyVerifier() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)

        let salt = try #require(keychainData(account: LockKeychainKey.salt.rawValue, service: harness.serviceID))
        let rawDerived = try await harness.crypto.deriveVerifier(passcode: "123456", salt: salt, n: FernletLockCrypto.scryptN)
        #expect(KeychainItem.store(rawDerived, for: .verifier, service: harness.serviceID) == errSecSuccess)

        do {
            _ = try await service.unlock(passcode: "000000", for: .privateHub)
            Issue.record("Wrong passcode unexpectedly unlocked against a legacy verifier")
        } catch FernletLockError.invalidPasscode {
        }
        // The legacy verifier is untouched by a failed attempt.
        #expect(keychainData(account: LockKeychainKey.verifier.rawValue, service: harness.serviceID) == rawDerived)
        #expect(service.contentKey(for: .privateHub) == nil)
    }

    // MARK: - PIN-before-biometrics (first passcode success per process)

    @Test func configureSetsPasscodeUnlockedThisProcess() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()

        #expect(!service.passcodeUnlockedThisProcess)
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        #expect(service.passcodeUnlockedThisProcess)
    }

    @Test func passcodeUnlockedThisProcessIsFalseAfterRelaunch() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let serviceA = harness.makeService()
        try await serviceA.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        serviceA.lock(reason: .manual)
        #expect(serviceA.passcodeUnlockedThisProcess)

        // Relaunch simulation: a fresh instance restored from the same keychain service.
        // The flag is in-memory only, so a new process starts passcode-first again.
        let serviceB = harness.makeService()
        #expect(serviceB.state == .locked(cooldownDeadline: nil))
        #expect(!serviceB.passcodeUnlockedThisProcess)
    }

    @Test func resetClearsPasscodeUnlockedThisProcess() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        #expect(service.passcodeUnlockedThisProcess)

        try service.reset()
        #expect(!service.passcodeUnlockedThisProcess)
    }

    @Test func biometricUnlockRefusedUntilFirstPasscodeSuccessInProcess() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        var biometricKey = Data()
        let serviceA = harness.makeService { _, _ in biometricKey }
        try await serviceA.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        biometricKey = try #require(serviceA.contentKey(for: .privateHub)).withUnsafeBytes { Data($0) }
        try await serviceA.setBiometricEnabled(true, passcode: "123456")
        serviceA.lock(reason: .manual)

        // Relaunch simulation: no passcode success has happened in serviceB's "process" yet,
        // so the fail-closed service guard refuses before the bypass loader is ever consulted.
        // The recording loader pins the guard's ORDERING, not just the thrown error: if a
        // refactor moved the keychain/loader consult above the guard, loaderConsulted flips.
        var loaderConsulted = false
        let serviceB = harness.makeService { _, _ in
            loaderConsulted = true
            return biometricKey
        }
        do {
            _ = try await serviceB.unlockWithBiometrics(for: .privateHub)
            Issue.record("Biometric unlock succeeded before the process's first passcode success")
        } catch FernletLockError.biometricNotAvailable {
        }
        #expect(serviceB.state == .locked(cooldownDeadline: nil))
        #expect(!loaderConsulted, "guard must refuse before any keychain/loader work")

        // One passcode success satisfies the requirement for the rest of the process...
        _ = try await serviceB.unlock(passcode: "123456", for: .privateHub)
        #expect(serviceB.passcodeUnlockedThisProcess)
        serviceB.lock(reason: .manual)

        // ...after which the biometric path works again (and proves the recorder fires).
        let result = try await serviceB.unlockWithBiometrics(for: .privateHub)
        #expect(result.method == .biometric)
        #expect(serviceB.state == .unlocked(scope: .privateHub))
        #expect(loaderConsulted)
    }

    @Test func isBiometricUnlockAvailableGatesOnFirstPasscodeSuccess() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let serviceA = harness.makeService()
        try await serviceA.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        try await serviceA.setBiometricEnabled(true, passcode: "123456")
        serviceA.lock(reason: .manual)

        // Relaunch simulation with the biometry seam pinned to .faceID, so the other two
        // conjuncts are both true and the passcodeUnlockedThisProcess flag ALONE decides the
        // policy — this is what makes the test meaningful on biometry-less CI hosts (a mutant
        // that drops the flag conjunct fails the pre-unlock assertion below).
        let serviceB = harness.makeService(biometricTypeOverride: { .faceID })
        #expect(serviceB.biometricEnabled)
        #expect(serviceB.biometricType == .faceID)
        #expect(!serviceB.passcodeUnlockedThisProcess)
        #expect(!serviceB.isBiometricUnlockAvailable)

        _ = try await serviceB.unlock(passcode: "123456", for: .privateHub)
        serviceB.lock(reason: .manual)
        // After the first passcode success the flag no longer suppresses the offer, and with
        // enabled + capability both pinned true the policy must flip to true.
        #expect(serviceB.passcodeUnlockedThisProcess)
        #expect(serviceB.isBiometricUnlockAvailable)
    }

    /// Before the process's first passcode success the offer is decided by the in-memory flags alone:
    /// the lock screen reads it on every render, and the first unlock is when a per-tap `LAContext`
    /// evaluation (and keychain read) helped bunch taps until the full-PIN change was lost (owner's
    /// report 2026-10-29).
    @Test func theBiometricOfferAsksNoBiometryBeforeTheFirstPasscodeSuccess() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let setup = harness.makeService()
        try await setup.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        try await setup.setBiometricEnabled(true, passcode: "123456")
        setup.lock(reason: .manual)

        var biometryQueries = 0
        let relaunched = harness.makeService(biometricTypeOverride: {
            biometryQueries += 1
            return .faceID
        })
        for _ in 0..<5 { #expect(!relaunched.isBiometricUnlockAvailable) }
        #expect(biometryQueries == 0, "no LAContext evaluation before a passcode success")

        _ = try await relaunched.unlock(passcode: "123456", for: .privateHub)
        relaunched.lock(reason: .manual)
        #expect(relaunched.isBiometricUnlockAvailable)
        #expect(biometryQueries == 1, "after it, the offer asks again as before")
    }
}

/// Configures a lock on a fresh harness and then replaces the live wrap with a registered
/// UNPREFIXED one, leaving the install in the custody state (`.legacyScryptWrapped`) whose reader
/// Phase 3 deleted — so the next unlock must refuse by name rather than open anything.
///
/// File-scope because two suites need the same install: ``RetiredLockWrapFormatTests``, which pins
/// the refusal at each of the four callers that unwrap, and ``RewrapStagingSweepTests``, which pins
/// what a refusing unlock must NOT delete on its way out. The legacy bytes are registered with the
/// fake provider deliberately — the wrap WOULD open if the format gate were absent, so a refusal is
/// proven to come from the gate and not from bytes nobody recognized.
@MainActor
private func makeRetiredWrapInstall() async throws -> (LockTestHarness, FernletLockService) {
    let harness = LockTestHarness()
    let service = harness.makeService()
    try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
    let derived = try await harness.crypto.deriveVerifier(
        passcode: "123456",
        salt: try #require(KeychainItem.load(for: .salt, service: harness.serviceID)),
        n: FernletLockCrypto.scryptN
    )
    let legacy = harness.crypto.makeLegacyWrap(contentKey: Data(repeating: 0x7E, count: 32),
                                               wrappingKey: derived)
    #expect(KeychainItem.store(legacy, for: .wrappedContentKey, service: harness.serviceID) == errSecSuccess)
    service.lock(reason: .manual)
    return (harness, service)
}

/// Phase 3's four-caller pin for the app lock's retired content-key wrap format.
///
/// The unprefixed wrap's reader was this module's last `legacy-read` escape hatch. Deleting it is
/// the one change in the round whose worst case is TOTAL LOCKOUT, so the property that matters is
/// not just "it refuses" but "it refuses **by name** and destroys nothing" — at every one of the
/// four call sites that unwrap, not only at the unlock path everyone thinks of first.
///
/// The fixture — ``makeRetiredWrapInstall()``, shared with ``RewrapStagingSweepTests`` — plants a
/// legacy wrap the fake crypto provider CAN open, so a passing test proves the refusal came from
/// the format gate rather than from bytes nobody recognized.
@MainActor
@Suite(.serialized)
struct RetiredLockWrapFormatTests {

    /// Every row that could ever be destroyed on a failure path, as it stands right now.
    private func keyRows(_ harness: LockTestHarness) -> [LockKeychainKey: Data?] {
        let keys: [LockKeychainKey] = [
            .salt, .verifier, .kind, .wrappedContentKey, .seWrappedContentKey,
            .biometricBypass, .biometricEnabledFlag, .wrappedContentKeyRewrapStaging
        ]
        return Dictionary(uniqueKeysWithValues: keys.map {
            ($0, KeychainItem.load(for: $0, service: harness.serviceID))
        })
    }

    // MARK: `unlock` refuses by name, stays locked, and leaves every key row byte-identical.
    @Test func unlockRefusesARetiredWrapWithoutTouchingAKey() async throws {
        let (harness, service) = try await makeRetiredWrapInstall()
        defer { harness.cleanup() }
        let before = keyRows(harness)
        await #expect(throws: FernletLockError.contentKeyWrapFormatRetired) {
            _ = try await service.unlock(passcode: "123456", for: .privateHub)
        }
        #expect(!service.isUnlocked(for: .privateHub), "a refused unlock must not open the hub")
        #expect(keyRows(harness) == before, "the refusal must not write or delete a single key row")
    }

    // MARK: `changeCredential` refuses BEFORE the atomic credential rewrite, so the old passcode
    // still governs — the failure mode this guards is a new verifier written over a wrap nothing
    // can open, which is a lock that takes the new passcode and opens nothing forever.
    @Test func changeCredentialRefusesARetiredWrapWithoutRewritingCredentials() async throws {
        let (harness, service) = try await makeRetiredWrapInstall()
        defer { harness.cleanup() }
        let before = keyRows(harness)
        await #expect(throws: FernletLockError.contentKeyWrapFormatRetired) {
            try await service.changeCredential(current: "123456", new: .pin6("654321"))
        }
        #expect(keyRows(harness) == before, "a refused re-key must leave salt, verifier, kind and wrap untouched")
    }

    // MARK: `setBiometricEnabled(true,…)` refuses before it can write the raw content key into the
    // `.biometryCurrentSet` bypass row — and, just as importantly, before it flips the enabled flag.
    @Test func enablingBiometricsRefusesARetiredWrapWithoutWritingABypass() async throws {
        let (harness, service) = try await makeRetiredWrapInstall()
        defer { harness.cleanup() }
        let before = keyRows(harness)
        await #expect(throws: FernletLockError.contentKeyWrapFormatRetired) {
            try await service.setBiometricEnabled(true, passcode: "123456")
        }
        #expect(keyRows(harness) == before, "a refused enable must not mint a bypass row or set the flag")
    }

    // MARK: `enrollRecoveryCustodian` refuses before it deletes the existing recovery blob — the
    // one caller whose failure path would otherwise destroy the material that gives the key back.
    @Test func enrollingACustodianRefusesARetiredWrapWithoutDeletingRecoveryMaterial() async throws {
        let (harness, service) = try await makeRetiredWrapInstall()
        defer { harness.cleanup() }
        let publicKey = Data(repeating: 0x2B, count: FernletLockService.recoveryCustodianPublicKeyByteCount)
        let before = keyRows(harness)
        var sealCalls = 0
        await #expect(throws: FernletLockError.contentKeyWrapFormatRetired) {
            try await service.enrollRecoveryCustodian(
                passcode: "123456",
                signingPublicKey: publicKey,
                keyAgreementPublicKey: publicKey,
                ownKeyAgreementPublicKey: publicKey
            ) { contentKey in
                sealCalls += 1
                return contentKey
            }
        }
        #expect(sealCalls == 0, "the content key must never reach the sealing closure")
        #expect(keyRows(harness) == before)
        #expect(KeychainItem.load(for: .recoveryBlob, service: harness.serviceID) == nil)
    }
}

/// The re-wrap staging orphan's one surviving lifetime rule — and the placement that enforces it.
///
/// `LockKeychainKey.wrappedContentKeyRewrapStaging` can hold a scrypt-openable copy of the content
/// key, left behind by a Phase 2.5 re-wrap that staged and never promoted. Nothing writes the row
/// any more (the migrator went with the legacy wrap reader), so the sweep at the tail of
/// `unlock(passcode:for:)` is the only code left that can ever delete it — and Phase 3 MOVED that
/// sweep, from before the custody switch to after a key has actually been recovered. The move is
/// the whole point: with the legacy reader gone, a live wrap this build refuses makes the staging
/// orphan the only openable copy of the key on the device, so a sweep running before the switch
/// would destroy key material on a path that then throws.
///
/// Both halves are pinned here, because both are broken by edits that look harmless — moving the
/// line back above the switch, or adding an early return between the switch and the sweep:
/// * an unlock that RECOVERS a key must leave no orphan behind, under every custody arm that gets
///   that far (legacy, hard-bound, and the tolerated keyless arm);
/// * an unlock that REFUSES (``FernletLockError/contentKeyWrapFormatRetired``) must leave the
///   orphan byte-identical.
///
/// This coverage lived in `LockWrapFormatMigrationTests` until that suite was deleted with the
/// migrator it tested; these tests are its surviving half, rewritten against the relocated sweep.
@MainActor
@Suite(.serialized)
struct RewrapStagingSweepTests {
    /// The planted orphan's bytes. Arbitrary by right: no reader anywhere consults this row, so
    /// its content is only ever compared against itself.
    private static let orphanBytes = Data([0xA5, 0x5A, 0x11])

    private func plantOrphan(_ harness: LockTestHarness) {
        #expect(KeychainItem.store(Self.orphanBytes, for: .wrappedContentKeyRewrapStaging,
                                   service: harness.serviceID) == errSecSuccess,
                "precondition: the orphan must actually be planted")
    }

    private func stagingRow(_ harness: LockTestHarness) -> Data? {
        KeychainItem.load(for: .wrappedContentKeyRewrapStaging, service: harness.serviceID)
    }

    // MARK: A refusing unlock destroys nothing — least of all the copy of the key it just refused
    // to read the other way. This is the half the relocation exists for.
    @Test func aRefusedUnlockLeavesTheStagingOrphanStanding() async throws {
        let (harness, service) = try await makeRetiredWrapInstall()
        defer { harness.cleanup() }
        plantOrphan(harness)

        await #expect(throws: FernletLockError.contentKeyWrapFormatRetired) {
            _ = try await service.unlock(passcode: "123456", for: .privateHub)
        }

        #expect(!service.isUnlocked(for: .privateHub), "a refused unlock must not open the hub")
        #expect(stagingRow(harness) == Self.orphanBytes,
                "a refused unlock must not sweep: this orphan can be the only openable copy left")
    }

    // MARK: The other half — a successful passcode unlock sweeps, under whichever custody arm this
    // hardware's `configure()` left behind (hard-bound where a Secure Enclave exists, legacy where
    // none does). Both arms RECOVER a key, which is exactly the condition the sweep now sits behind.
    @Test func aSuccessfulPasscodeUnlockSweepsTheStagingOrphan() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)
        plantOrphan(harness)
        #expect(stagingRow(harness) == Self.orphanBytes, "precondition: the orphan is there to sweep")

        let result = try await service.unlock(passcode: "123456", for: .privateHub)

        #expect(result.method == .passcode)
        #expect(service.state == .unlocked(scope: .privateHub))
        #expect(stagingRow(harness) == nil,
                "an unlock that recovered a key must bound the orphan's lifetime to itself")
    }

    // MARK: The LEGACY arm specifically, forced on every environment: a `FLW2` wrap the fake can
    // open is planted back over the live row, so custody is `.legacyScryptWrapped` even on hardware
    // whose `configure()` already hard-bound the install. Without it an SE-hardware run would only
    // ever exercise the enclave arm, and a sweep accidentally re-placed inside the hard-bound
    // branch would still look green.
    @Test func aLegacyCustodyUnlockSweepsTheStagingOrphan() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        let derived = try await harness.crypto.deriveVerifier(
            passcode: "123456",
            salt: try #require(KeychainItem.load(for: .salt, service: harness.serviceID)),
            n: FernletLockCrypto.scryptN
        )
        let replanted = try harness.crypto.wrapContentKey(Data(repeating: 0x3C, count: 32), using: derived)
        #expect(KeychainItem.store(replanted, for: .wrappedContentKey, service: harness.serviceID) == errSecSuccess)
        service.lock(reason: .manual)
        plantOrphan(harness)

        let result = try await service.unlock(passcode: "123456", for: .privateHub)

        #expect(result.method == .passcode)
        #expect(stagingRow(harness) == nil, "the legacy arm recovers a key too, so it must sweep too")
    }

    // MARK: The tolerated KEYLESS arm — the one successful unlock that installs no key at all. A
    // hard-bound install whose enclave wrap is gone throws `contentKeyUnrecoverable`, which
    // `unlock(passcode:for:)` tolerates for the two scopes that never receive the key: the unlock
    // succeeds holding nothing, and the sweep — after the switch, not inside a key-recovered
    // branch — must still run. Where no enclave is reported at all, the same fixture is
    // `.undeterminable` custody and the unlock honestly throws; the orphan must then SURVIVE. The
    // two environments assert opposite outcomes of one rule: swept if and only if the unlock got
    // past key recovery.
    @Test func aToleratedKeylessUnlockStillSweepsTheStagingOrphan() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        service.lock(reason: .manual)
        // Every route to the key destroyed: the scrypt row (already absent where configure()
        // hard-bound) and the enclave wrap alike.
        KeychainItem.delete(for: .wrappedContentKey, service: harness.serviceID)
        KeychainItem.delete(for: .seWrappedContentKey, service: harness.serviceID)
        plantOrphan(harness)

        guard SecureEnclaveContentKeyWrap.isAvailable else {
            await #expect(throws: FernletLockError.self,
                          "no enclave plus no scrypt row is undeterminable custody, which must throw") {
                _ = try await service.unlock(passcode: "123456", for: .progressPhotos)
            }
            #expect(stagingRow(harness) == Self.orphanBytes,
                    "an unlock that recovered nothing must sweep nothing")
            return
        }

        let result = try await service.unlock(passcode: "123456", for: .progressPhotos)

        #expect(result.method == .passcode)
        #expect(service.state == .unlocked(scope: .progressPhotos),
                "the terminal recovery failure is tolerated for the scopes that never hold the key")
        #expect(stagingRow(harness) == nil,
                "the tolerated keyless arm reaches the sweep like every other arm that gets past recovery")
    }
}

/// The update-only contract of `KeychainItem.updateReportingStatus`, hosted here for the same
/// reason its predecessor in `LockWrapFormatMigrationTests` was: there is no KeychainHelpers suite,
/// and the lock is where the property mattered.
///
/// Its consumer is gone — the Phase 2.5 wrap re-wrap's transactional PROMOTE went with the
/// migrator, and with it the `keychainUpdate` seam `FernletLockService` carried for it, so the
/// helper is public API with no caller left in the tree. The contract is kept pinned anyway,
/// because "update-only: `errSecItemNotFound` un-normalized, nothing ever created" is precisely the
/// property that makes it safe for the next caller to reach for over the delete-then-add `store`,
/// and an edit that quietly started minting rows would otherwise ship against key material with
/// nothing to catch it.
@MainActor
@Suite(.serialized)
struct KeychainUpdateOnlyContractTests {
    @Test func updateReportingStatusIsUpdateOnly() throws {
        let service = "com.fernlet.lock.test.updateseam.\(UUID().uuidString)"
        defer { KeychainItem.deleteAll(service: service) }
        let account = "com.fernlet.lock.test.updateseam.account"

        // Absent row: errSecItemNotFound comes back UN-normalized and nothing is created.
        #expect(KeychainItem.updateReportingStatus(Data([0x01]), account: account, service: service)
                == errSecItemNotFound)
        #expect(KeychainItem.loadAll(service: service).isEmpty,
                "an update against an absent row must never create one")

        // Present row: the value is replaced; accessibility and synchronizable are preserved. The
        // accessibility read is REQUIRED and compared against the concrete expected class — a
        // nil == nil comparison would pass vacuously with the row (or the reader) broken.
        #expect(KeychainItem.store(Data([0x01]), account: account, service: service,
                                   accessibility: kSecAttrAccessibleWhenUnlockedThisDeviceOnly) == errSecSuccess)
        let before = try #require(keychainAttributes(account: account, service: service),
                                  "the stored row's attributes must be readable")
        #expect(before[kSecAttrAccessible as String] as? String
                == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        #expect(KeychainItem.updateReportingStatus(Data([0x02]), account: account, service: service)
                == errSecSuccess)
        #expect(KeychainItem.load(account: account, service: service) == Data([0x02]))
        let after = try #require(keychainAttributes(account: account, service: service),
                                 "the updated row's attributes must be readable")
        #expect(after[kSecAttrAccessible as String] as? String
                == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String,
                "the update must not change the accessibility class")
        #expect((after[kSecAttrSynchronizable as String] as? Bool) != true,
                "the update must not make the row synchronizable")

        // R5: empty payload/account/service are caller bugs, refused with errSecParam.
        #expect(KeychainItem.updateReportingStatus(Data(), account: account, service: service) == errSecParam)
        #expect(KeychainItem.updateReportingStatus(Data([0x01]), account: "", service: service) == errSecParam)
        #expect(KeychainItem.updateReportingStatus(Data([0x01]), account: account, service: "") == errSecParam)
    }
}

/// DPA-76: every door a typed real passcode can reach is the ONE counted door, so a wrong passcode
/// costs an attempt on the ladder wherever it is typed.
///
/// Before the fix, `changeCredential`, `setBiometricEnabled(true)` and `enrollRecoveryCustodian`
/// compared on their own and threw `invalidPasscode` with nothing counted, and `configureDuress`
/// answered "is this the passcode?" with its "must be different" refusal. The Face ID re-enable
/// sheet on an unlocked App-lock page could therefore try every 4-digit PIN with no lockout. Each
/// case runs from a settings-page unlock — where those sheets live — and fails the door four times.
@MainActor
@Suite(.serialized)
struct CountedPasscodeDoorTests {
    /// The entry points that take a typed real passcode.
    enum Door: String, CaseIterable, CustomTestStringConvertible {
        case unlock, removePasscode, changePasscode, enableBiometrics, enrollCustodian, configureDuress

        var testDescription: String { rawValue }

        /// Calls this door with `passcode` the way its settings sheet does.
        @MainActor
        func attempt(_ service: FernletLockService, passcode: String) async throws {
            switch self {
            case .unlock:
                _ = try await service.unlock(passcode: passcode, for: .appLockSettings)
            case .removePasscode:
                try await service.removeCredential(current: passcode)
            case .changePasscode:
                try await service.changeCredential(current: passcode, new: .pin6("111111"))
            case .enableBiometrics:
                try await service.setBiometricEnabled(true, passcode: passcode)
            case .enrollCustodian:
                try await service.enrollRecoveryCustodian(
                    passcode: passcode,
                    signingPublicKey: Data(repeating: 1, count: 32),
                    keyAgreementPublicKey: Data(repeating: 2, count: 32),
                    ownKeyAgreementPublicKey: Data(repeating: 3, count: 32)
                ) { $0 }
            case .configureDuress:
                try await service.configureDuress(pin: "654321", mode: .decoy, current: passcode)
            }
        }
    }

    /// A wrong passcode is counted and re-locks the page; the fourth starts the 60 s cooldown,
    /// which then refuses the RIGHT passcode at this door and at the lock screen alike.
    @Test(arguments: Door.allCases)
    func aWrongPasscodeCountsAndTheFourthLocksOut(_ door: Door) async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .appLockSettings)

        for expectedCount in 1...3 {
            await #expect(throws: FernletLockError.invalidPasscode) {
                try await door.attempt(service, passcode: "000000")
            }
            #expect(service.currentAttemptCount == expectedCount, "the wrong passcode was not counted")
            #expect(service.state == .locked(cooldownDeadline: nil), "a counted mistype re-locks the page")
        }
        await #expect(throws: FernletLockError.invalidPasscode) {
            try await door.attempt(service, passcode: "000000")
        }
        let deadline = try #require(cooldownDeadline(from: service.state), "the fourth mistype starts no cooldown")
        #expect(deadline.timeIntervalSince(harness.clock.now) == 60)

        await expectCooldown { try await door.attempt(service, passcode: "123456") }
        await expectCooldown { _ = try await service.unlock(passcode: "123456", for: .privateHub) }
        #expect(service.credentialKind == .pin6, "nothing was re-keyed")
        #expect(!service.biometricEnabled, "nothing was enabled")
        #expect(!service.hasRecoveryCustodian, "nothing was enrolled")
        #expect(!service.hasDuressConfigured, "nothing was configured")
    }

    /// Once the ladder is exhausted only `reset()` goes on — at this door too.
    @Test(arguments: Door.allCases)
    func aRequiredResetRefusesTheRightPasscode(_ door: Door) async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .appLockSettings)
        #expect(KeychainItem.store(Data([1]), for: .requiresReset, service: harness.serviceID) == errSecSuccess)

        await #expect(throws: FernletLockError.resetRequired) {
            try await door.attempt(service, passcode: "123456")
        }
    }

    /// The scrub: a mistype on a screen that holds the Private hub's key leaves no key resident
    /// under the `.locked` state it moves to.
    @Test func aMistypeWhileTheHubIsOpenScrubsTheResidentKey() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .privateHub)
        #expect(service.hasResidentContentKey)

        await #expect(throws: FernletLockError.invalidPasscode) {
            try await service.setBiometricEnabled(true, passcode: "000000")
        }
        #expect(service.state == .locked(cooldownDeadline: nil))
        #expect(!service.hasResidentContentKey)
    }

    /// The duress-setup oracle, closed: a candidate equal to the passcode is refused as "must be
    /// different" ONLY to someone who typed the passcode; to anyone else it is a counted mistype.
    @Test func theDuressEqualityRefusalIsNoPasscodeOracle() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .appLockSettings)

        await #expect(throws: FernletLockError.invalidPasscode) {
            try await service.configureDuress(pin: "123456", mode: .decoy, current: "000000")
        }
        #expect(service.currentAttemptCount == 1)
        await #expect(throws: FernletLockError.invalidCredential(FernletLockService.duressPINMatchesPasscodeMessage)) {
            try await service.configureDuress(pin: "123456", mode: .decoy, current: "123456")
        }
        #expect(!service.hasDuressConfigured)
    }

    /// A duress code typed as the passcode at duress setup runs its response and reads as a
    /// mistype, uncounted — the `removeCredential` shape — and sets nothing.
    @Test func aDuressCodeTypedAsThePasscodeAtDuressSetupIsTheDuressPath() async throws {
        let harness = LockTestHarness()
        defer { harness.cleanup() }
        let service = harness.makeService()
        try await service.configure(credential: .pin6("123456"), grantingScope: .appLockSettings)
        try await service.configureDuress(pin: "654321", mode: .decoy, current: "123456")

        await #expect(throws: FernletLockError.invalidPasscode) {
            try await service.configureDuress(pin: "222222", mode: .silentWipe, current: "654321")
        }
        #expect(service.isDuressSessionActive)
        #expect(service.currentAttemptCount == 0, "a duress entry never reaches the counter")
        _ = try await service.unlock(passcode: "123456", for: .appLockSettings)
        #expect(service.configuredDuressMode == .decoy, "the armed response was not replaced")
    }

    private func expectCooldown(_ body: () async throws -> Void) async {
        do {
            try await body()
            Issue.record("the right passcode was accepted during a cooldown")
        } catch FernletLockError.cooldownActive {
        } catch {
            Issue.record("expected cooldownActive, got \(error)")
        }
    }
}

@MainActor
final class LockTestHarness {
    let serviceID = "com.fernlet.lock.test.\(UUID().uuidString)"
    /// The scoped stand-in for `KeychainItem.journalService`, which `reset()` now sweeps. Injected
    /// for the same reason `serviceID` is: an unscoped harness would have every reset() in this
    /// suite destroy the simulator's REAL journal/Worry Box device keys, taking any sealed rows
    /// another test just wrote with them.
    let sealedContentKeyServiceID = "com.fernlet.journal.test.\(UUID().uuidString)"
    /// The scoped stand-in for `PrivateMediaKeyStore.service`, which the duress WIPE now sweeps.
    /// Injected for exactly the reason the two above are: an unscoped harness would have every
    /// duress-wipe test destroy the simulator's REAL progress-photo / friend-wall media keys.
    let mediaKeychainServiceID = "com.fernlet.private-media.test.\(UUID().uuidString)"
    /// The scoped stand-in for the pending-narrative buffer's file + key identity, which `reset()`
    /// purges (file) and this harness's `cleanup()` sweeps (key). Injected for the same reason the
    /// three above are: an unscoped harness would have every reset() and cleanup() in this suite
    /// destroy the process-wide buffer that every concurrently-running suite shares.
    let narrativeBufferScope = uniqueNarrativeBufferScope()
    let clock = FakeDateProvider(now: Date(timeIntervalSinceReferenceDate: 1_000_000))
    let uptime = MockUptimeProvider(systemUptime: 100_000)
    let crypto = FakeLockCryptoProvider()

    func makeService(
        biometricBypassLoader: ((String, String) throws -> Data)? = nil,
        biometricTypeOverride: (() -> LABiometryType)? = nil
    ) -> FernletLockService {
        FernletLockService(
            keychainService: serviceID,
            sealedContentKeyServices: [sealedContentKeyServiceID],
            mediaKeychainServices: [mediaKeychainServiceID],
            narrativeBufferScope: narrativeBufferScope,
            dateProvider: clock,
            uptimeProvider: uptime,
            cryptoProvider: crypto,
            biometricBypassLoader: biometricBypassLoader,
            biometricTypeOverride: biometricTypeOverride
        )
    }

    func cleanup() {
        KeychainItem.deleteAll(service: serviceID)
        KeychainItem.deleteAll(service: sealedContentKeyServiceID)
        KeychainItem.deleteAll(service: mediaKeychainServiceID)
        // The harness's OWN scope — purging the process-wide buffer here is exactly the
        // cross-suite wipe the scope exists to end.
        try? PendingNarrativeBuffer(scope: narrativeBufferScope).purge()
        KeychainItem.deleteAll(service: narrativeBufferScope.keychainService)
    }
}

final class FakeDateProvider: FernletDateProviding {
    private(set) var now: Date

    init(now: Date) {
        self.now = now
    }

    func advance(by interval: TimeInterval) {
        now = now.addingTimeInterval(interval)
    }
}

final class MockUptimeProvider: FernletUptimeProviding {
    private(set) var systemUptime: TimeInterval

    init(systemUptime: TimeInterval = 100_000) {
        self.systemUptime = systemUptime
    }

    func advance(by seconds: TimeInterval) {
        systemUptime += seconds
    }

    func simulateReboot(uptimeAfterReboot: TimeInterval = 5) {
        systemUptime = uptimeAfterReboot
    }
}

final class FakeLockCryptoProvider: FernletLockCryptoProviding {
    private var saltCounter: UInt8 = 0
    private var contentKeyCounter: UInt8 = 0
    private var wrappedKeys: [Data: (wrappingKey: Data, contentKey: Data)] = [:]

    func generateSalt() throws -> Data {
        saltCounter &+= 1
        return Data(repeating: saltCounter, count: FernletLockCrypto.saltLength)
    }

    /// How many derivations have been asked for. Real scrypt is the whole cost of an unlock, so this
    /// is the stand-in for its latency: `DuressUnlockLatencyTests` asserts a duress entry costs the
    /// same number as a benign one, which is the timing side-channel the balancing derivation closes.
    private(set) var deriveVerifierCallCount = 0

    /// Runs once, inside the next derivation, then clears itself: the seam that lets a test do
    /// something WHILE a passcode check is in flight (`LockSceneRelockRaceTests` backgrounds the app
    /// there), deterministically, where a real scrypt would leave it to timing.
    var duringNextDerivation: (@MainActor () -> Void)?

    /// How many of the coming derivations throw, as a KDF fault would. Checked before
    /// ``duringNextDerivation`` runs, so a hook can arm it for the derivations AFTER its own.
    var derivationsToFail = 0

    /// The error a ``derivationsToFail`` derivation throws.
    struct DerivationFault: Error {}

    func deriveVerifier(passcode: String, salt: Data, n: Int) async throws -> Data {
        deriveVerifierCallCount += 1
        if derivationsToFail > 0 {
            derivationsToFail -= 1
            throw DerivationFault()
        }
        if let hook = duringNextDerivation {
            duringNextDerivation = nil
            hook()
        }
        let material = Data("verifier:\(passcode):".utf8) + salt
        return SHA256.hash(data: material).withUnsafeBytes { Data($0) }
    }

    func generateContentKey() -> Data {
        contentKeyCounter &+= 1
        return Data(repeating: contentKeyCounter, count: FernletLockCrypto.keyLength)
    }

    /// FORMAT-FAITHFUL (crypto-standardization Phase 2.5): the fake stamps the real `FLW2`
    /// marker exactly as the production writer does, so the service-level wrap-format migrator —
    /// which classifies by marker through the shared census classifier — sees a fake wrap exactly
    /// as it sees a production one (a fresh configure is `v2Marked`, never a convert candidate).
    /// The payload after the marker stays an opaque UUID: the fake's identity is its map, not its
    /// bytes.
    func wrapContentKey(_ contentKey: Data, using wrappingKeyData: Data) throws -> Data {
        let wrapped = FernletLockCrypto.wrappedContentKeyFormatV2 + Data(UUID().uuidString.utf8)
        wrappedKeys[wrapped] = (wrappingKeyData, contentKey)
        return wrapped
    }

    /// Registers and returns an UNPREFIXED wrap — the legacy-writer stand-in for service-level
    /// tests of the retired format (no shipping build can produce one; the fixture IS the format).
    /// A UUID string is hex digits plus dashes, so it can never accidentally start with `FLW2`.
    ///
    /// It is registered in the map like any other wrap, deliberately: the point of the pin it
    /// feeds is that the row WOULD open if the format check were absent, so the refusal is proven
    /// to come from the format and not from the fake not knowing the bytes.
    func makeLegacyWrap(contentKey: Data, wrappingKey: Data) -> Data {
        let wrapped = Data(UUID().uuidString.utf8)
        wrappedKeys[wrapped] = (wrappingKey, contentKey)
        return wrapped
    }

    /// Mirrors production's format gate before the map lookup. A fake that opened a retired wrap
    /// the shipping code refuses would make every service-level test agree with a reality that
    /// does not exist — the fake's job is to stand in for the crypto, not to be more permissive
    /// than it.
    func unwrapContentKey(_ wrappedContentKey: Data, using wrappingKeyData: Data) throws -> Data {
        guard wrappedContentKey.starts(with: FernletLockCrypto.wrappedContentKeyFormatV2) else {
            throw FernletLockError.contentKeyWrapFormatRetired
        }
        guard let stored = wrappedKeys[wrappedContentKey],
              stored.wrappingKey == wrappingKeyData else {
            throw FernletLockError.invalidPasscode
        }
        return stored.contentKey
    }
}

private final class AuditCapture {
    private let lock = NSLock()
    private var storedEvents: [(event: String, context: [String: String])] = []
    private var token: UUID?

    var events: [(event: String, context: [String: String])] {
        lock.lock(); defer { lock.unlock() }
        return storedEvents
    }

    func install() {
        token = FernletAuditLog.addCaptureHandler { [weak self] event, context in
            guard let self else { return }
            self.lock.lock()
            self.storedEvents.append((event, context))
            self.lock.unlock()
        }
    }

    func uninstall() {
        if let token {
            FernletAuditLog.removeCaptureHandler(token)
            self.token = nil
        }
    }

    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        storedEvents.removeAll()
    }

    func contains(_ event: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return storedEvents.contains { $0.event == event }
    }
}

@MainActor
private func failPasscode(_ service: FernletLockService, times: Int) async throws {
    for _ in 0..<times {
        do {
            _ = try await service.unlock(passcode: "000000", for: .privateHub)
        } catch FernletLockError.invalidPasscode {
        } catch FernletLockError.cooldownActive {
        } catch FernletLockError.resetRequired {
        }
    }
}

private func cooldownDeadline(from state: FernletLockState) -> Date? {
    if case .locked(let deadline) = state { return deadline }
    return nil
}

@MainActor
private func cooldownRemaining(_ service: FernletLockService, clock: FakeDateProvider) -> TimeInterval? {
    cooldownDeadline(from: service.state)?.timeIntervalSince(clock.now)
}

private func samplePayload() -> PendingNarrativePayload {
    PendingNarrativePayload(
        hkExternalUUID: UUID().uuidString,
        dateKey: "2026-05-20",
        noteBytes: Data("buffered".utf8),
        symptomFlagsBytes: Data([1]),
        customSymptomScalesBytes: nil
    )
}

private func keychainData(account: String, service: String) -> Data? {
    var result: AnyObject?
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account,
        kSecMatchLimit as String: kSecMatchLimitOne,
        kSecReturnData as String: true,
        kSecUseDataProtectionKeychain as String: true
    ]
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
    return result as? Data
}

private func keychainAttributes(account: String, service: String) -> [String: Any]? {
    var result: AnyObject?
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: account,
        kSecMatchLimit as String: kSecMatchLimitOne,
        kSecReturnAttributes as String: true,
        kSecUseDataProtectionKeychain as String: true
    ]
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
    return result as? [String: Any]
}

private func allKeychainAttributes(service: String) -> [[String: Any]] {
    var result: AnyObject?
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecMatchLimit as String: kSecMatchLimitAll,
        kSecReturnAttributes as String: true,
        kSecUseDataProtectionKeychain as String: true
    ]
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return [] }
    return result as? [[String: Any]] ?? []
}

private func loadByte(_ key: LockKeychainKey, service: String) -> UInt8? {
    keychainData(account: key.rawValue, service: service)?.first
}

private func lockServiceSourceURL() -> URL {
    RepoRoot.url
        .appendingPathComponent("FernletKit/Sources/FernletLock/FernletLockService.swift")
}
