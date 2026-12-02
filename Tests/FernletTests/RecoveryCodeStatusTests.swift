// RecoveryCodeStatusTests.swift
// FernletTests
//
// The Recovery code row's status on Privacy & data (state-map findings, 2026-11-30):
// - `recovery-code-status#0`: a failed status read stuck at "Couldn't check iCloud just now." for the
//   life of the screen, and the sheet then offered "Make a recovery code" with no warning that it
//   would stop an existing code from working, and no Check my code.
// - `recovery-code-status#1`: after Delete everything the row still said "Made on …".

import CloudKit
import CloudKitSync
import FernletCrypto
import FernletFoundation
import Foundation
import ProximityKit
import Testing
@testable import Fernlet

@MainActor
@Suite(.serialized)
struct RecoveryCodeStatusTests {

    /// A phone with an escrow key, as turning a backup on leaves it.
    private func provisionedIdentity() throws -> (identity: IdentityService, service: String) {
        let service = "com.fernlet.identity.recoveryStatus.test.\(UUID().uuidString)"
        let identity = IdentityService.fernletApp(keychainService: service)
        try identity.ensureProvisioned()
        #expect(!identity.provisionBackupEscrowKeyForSealing().isEmpty)
        return (identity, service)
    }

    private func presenter(identity: IdentityService, cloud: InMemoryRecoveryEscrowStore) -> RecoveryCodePresenter {
        RecoveryCodePresenter(service: RecoveryCodeService(
            cloud: cloud, identityFactory: { identity }, duressActive: { false }, anyBackupEnabled: { true }
        ))
    }

    /// A failed read is read again on the next appearance and then finds the code.
    @Test func aFailedReadIsReadAgain() async throws {
        let (identity, service) = try provisionedIdentity()
        defer { KeychainItem.deleteAll(service: service) }
        let cloud = InMemoryRecoveryEscrowStore()
        let presenter = presenter(identity: identity, cloud: cloud)
        let code = try await presenter.service.beginNewCode()
        try await presenter.service.confirmNewCode(code)

        cloud.failure = URLError(.notConnectedToInternet)
        await presenter.refresh()
        #expect(presenter.status == .unavailable)
        #expect(presenter.shouldReread, "a failed read was never read again")

        cloud.failure = nil
        await presenter.refresh()
        guard case .madeOn = presenter.status else {
            Issue.record("the code was not found once iCloud answered: \(presenter.status)")
            return
        }
        #expect(!presenter.shouldReread)
    }

    /// After the wipe deleted the code's records, the row reads "Not set up", not the old date.
    @Test func theRowReadsNotSetUpAfterTheWipe() async throws {
        let (identity, service) = try provisionedIdentity()
        defer { KeychainItem.deleteAll(service: service) }
        let cloud = InMemoryRecoveryEscrowStore()
        let presenter = presenter(identity: identity, cloud: cloud)
        let code = try await presenter.service.beginNewCode()
        try await presenter.service.confirmNewCode(code)
        await presenter.refresh()
        guard case .madeOn = presenter.status else {
            Issue.record("no code before the wipe: \(presenter.status)")
            return
        }

        _ = try await cloud.deleteRecoveryEscrowRecords(keeping: nil)
        await presenter.refreshAfterWipe()

        #expect(presenter.status == .notSetUp)
    }

    /// Not knowing is not "none": a status that failed (or has not been read) gets the hedged warning
    /// and Check my code, never the silent "Make a recovery code" (owner pick 2026-11-30).
    @Test func anUnreadStatusIsNotNoCode() {
        #expect(RecoveryCodePresenter.Status.unavailable.existingCode == .unknown)
        #expect(RecoveryCodePresenter.Status.unknown.existingCode == .unknown)
        #expect(RecoveryCodePresenter.Status.notSetUp.existingCode == ExistingCodeAlias.none)
        #expect(RecoveryCodePresenter.Status.madeOn(Date()).existingCode == .exists)
    }

    /// State-map note `recovery-code-sheet#4`: only iCloud's failures are worded as iCloud's.
    @Test func onlyICloudFailuresBlameICloud() {
        #expect(RecoveryCodeFailurePlace.of(CKError(.networkUnavailable)) == .iCloud)
        #expect(RecoveryCodeFailurePlace.of(URLError(.notConnectedToInternet)) == .iCloud)
        #expect(RecoveryCodeFailurePlace.of(CloudKitDataServiceError.notSignedIn) == .iCloud)
        #expect(RecoveryCodeFailurePlace.of(NSError(domain: NSOSStatusErrorDomain, code: -25_308)) == .thisPhone,
                "a keychain failure was worded as iCloud's")
        #expect(RecoveryCodeFailurePlace.of(RecoveryCodeError.checksumMismatch) == .thisPhone)
    }

    /// The call sites: the row and the sheet re-read on `shouldReread`, and Privacy & data's wipe
    /// completion refreshes the row.
    @Test func theScreensReadAgainWhereTheyShould() throws {
        let views = try Self.source("App/Fernlet/RecoveryCodeViews.swift")
        #expect(views.components(separatedBy: "if presenter.shouldReread { await presenter.refresh() }").count - 1 == 2,
                "the row and the sheet must both re-read a status that failed")
        let privacy = try Self.source("App/Fernlet/PrivacyDataSettingsView.swift")
        #expect(privacy.contains("await recoveryCode.refreshAfterWipe()"),
                "Privacy & data's wipe completion no longer refreshes the Recovery code row")
    }

    /// The repository root, derived from this file's path (`Tests/FernletTests/<this>`).
    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static func source(_ relativePath: String) throws -> String {
        try String(contentsOf: repositoryRoot.appendingPathComponent(relativePath), encoding: .utf8)
    }
}

/// `ExistingCode.none` spelled without the `Optional.none` ambiguity a bare `.none` invites.
private typealias ExistingCodeAlias = RecoveryCodePresenter.ExistingCode

/// State-map risk `recovery-code-sheet#0` (owner's pick 2026-12-01): while Done saves a confirmed
/// code, Cancel is greyed out and the sheet cannot be swiped away, because closing could not stop the
/// save or the revoke of the older code. The sheet is a private SwiftUI view, so this reads its source.
struct RecoveryCodeSaveCancelTests {
    private static func sheetSource() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("App/Fernlet/RecoveryCodeViews.swift"), encoding: .utf8)
    }

    @Test func cancelAndSwipeDownWaitForTheSave() throws {
        let source = try Self.sheetSource()
        #expect(source.contains("SheetHeader(title: title, onCancel: { close() }, cancelDisabled: isSaving)"),
                "Cancel must be greyed out while Done saves")
        #expect(source.contains(".interactiveDismissDisabled(isSaving)"), "swipe-down must wait for the save")
        let close = try #require(source.range(of: "private func close() {"))
        #expect(source[close.upperBound...].prefix(80).contains("guard !isSaving else { return }"),
                "close() (Escape included) must refuse while the save runs")
    }

    @Test func onlyTheConfirmSaveHoldsTheSheet() throws {
        let source = try Self.sheetSource()
        #expect(source.components(separatedBy: "isSaving = true").count == 2,
                "only Done's save may hold the sheet open")
        let confirm = try #require(source.range(of: "private func confirm(_ confirmed: RecoveryCode) {"))
        #expect(source[confirm.upperBound...].prefix(200).contains("isSaving = true"))
    }
}
