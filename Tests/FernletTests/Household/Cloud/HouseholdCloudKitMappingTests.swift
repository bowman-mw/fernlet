// HouseholdCloudKitMappingTests.swift
// What the household's one CloudKit file tells Apple and reads back, on CloudKit's own objects and with
// no container and no network: what an error means, what a record, a share and a subscription hold, and
// how a save is sorted (plan sections 2, 3, 13 and 18).

import CloudKit
import Foundation
import Testing
@testable import CloudKitSync

// MARK: - CloudKit's objects, made offline

/// Makes the objects only a server makes: a record with a version mark, a share with a link, somebody on
/// a share, a reading position. Each is read back from an archive the test writes, with names CloudKit
/// itself archives under, so a suite that needs one is skipped where that no longer works.
private enum HouseholdCloudKitFixtures {
    static let shelf = "hh-" + String(repeating: "0a", count: 16)
    static let zone = CKRecordZone.ID(zoneName: shelf, ownerName: CKCurrentUserDefaultName)
    static let made = Date(timeIntervalSince1970: 1_800_000_000)
    static let changed = Date(timeIntervalSince1970: 1_800_000_600)

    static let canMakeStoredRecords = stored("a", tag: "t1")?.recordChangeTag == "t1"
    static let canMakePeople = person("_bob")?.userIdentity.userRecordID?.recordName == "_bob"
    static let canMakeSharesWithLinks = storedShare()?.url != nil
    static let canMakeTokens = token() != nil

    static func fresh(_ name: String, type: String = HouseholdCloudLimits.recordType) -> CKRecord {
        CKRecord(recordType: type, recordID: CKRecord.ID(recordName: name, zoneID: zone))
    }

    /// A record as it comes back from iCloud with no field asked for.
    static func stored(_ name: String, tag: String, type: String = HouseholdCloudLimits.recordType) -> CKRecord? {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        fresh(name, type: type).encodeSystemFields(with: archiver)
        archiver.encode(tag as NSString, forKey: "ETag")
        archiver.encode(made as NSDate, forKey: "RecordCtime")
        archiver.encode(changed as NSDate, forKey: "RecordMtime")
        archiver.finishEncoding()
        return (try? NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)).flatMap { CKRecord(coder: $0) }
    }

    static func storedShare() -> CKShare? {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        CKShare(recordZoneID: zone).encode(with: archiver)
        archiver.encode(URL(string: "https://www.icloud.com/share/0abc") as NSURL?, forKey: "URL")
        archiver.encode(made as NSDate, forKey: "RecordCtime")
        archiver.finishEncoding()
        return (try? NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)).map { CKShare(coder: $0) }
    }

    /// Somebody on no share yet, as a lookup returns them.
    static func person(_ name: String, permission: CKShare.ParticipantPermission = .readOnly,
                       role: CKShare.ParticipantRole = .privateUser) -> CKShare.Participant? {
        guard let data = try? NSKeyedArchiver.archivedData(withRootObject: CKShare(recordZoneID: zone).owner, requiringSecureCoding: true),
              var archive = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              var objects = archive["$objects"] as? [Any] else { return nil }
        for index in objects.indices {
            if objects[index] as? String == CKCurrentUserDefaultName { objects[index] = name }
            guard var fields = objects[index] as? [String: Any] else { continue }
            if fields["NS.string"] != nil { fields["NS.string"] = UUID().uuidString }
            if fields["ParticipantID"] != nil {
                fields["Type"] = role.rawValue
                fields["OriginalParticipantType"] = role.rawValue
                fields["Permission"] = permission.rawValue
                fields["IsCurrentUser"] = false
                fields["AcceptanceStatus"] = 1
                fields["ShareID"] = fields["InviterID"]
            }
            objects[index] = fields
        }
        archive["$objects"] = objects
        guard let edited = try? PropertyListSerialization.data(fromPropertyList: archive, format: .binary, options: 0) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKShare.Participant.self, from: edited)
    }

    static func token() -> CKServerChangeToken? {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        archiver.setClassName("CKServerChangeToken", for: HouseholdTokenStandIn.self)
        archiver.encode(HouseholdTokenStandIn(), forKey: NSKeyedArchiveRootObjectKey)
        archiver.finishEncoding()
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: archiver.encodedData)
    }

    static func error(_ code: CKError.Code, _ info: [String: Any] = [:]) -> NSError {
        NSError(domain: CKErrorDomain, code: code.rawValue, userInfo: info)
    }

    static func partial(_ nested: [NSError], _ info: [String: Any] = [:]) -> NSError {
        var byItem: [AnyHashable: any Error] = [:]
        for (index, item) in nested.enumerated() { byItem[CKRecord.ID(recordName: "r\(index)")] = item }
        return error(.partialFailure, info.merging([CKPartialErrorsByItemIDKey: byItem]) { first, _ in first })
    }
}

/// Archives as a reading position does.
@objc(HouseholdTokenStandIn) private final class HouseholdTokenStandIn: NSObject, NSSecureCoding {
    static var supportsSecureCoding: Bool { true }
    override init() { super.init() }
    required init?(coder: NSCoder) { super.init() }
    func encode(with coder: NSCoder) { coder.encode(Data([1, 2, 3]) as NSData, forKey: "ChangeTokenData") }
}

private typealias Made = HouseholdCloudKitFixtures

// MARK: - Errors

@Suite struct HouseholdCloudKitErrorTests {
    @Test(arguments: [
        (CKError.Code.networkUnavailable, HouseholdCloudError.unreachable), (.networkFailure, .unreachable),
        (.serviceUnavailable, .unreachable), (.zoneBusy, .unreachable), (.requestRateLimited, .unreachable),
        (.serverResponseLost, .unreachable), (.operationCancelled, .unreachable), (.accountTemporarilyUnavailable, .unreachable),
        (.internalError, .unreachable), (.batchRequestFailed, .unreachable),
        (.notAuthenticated, .noAccount), (.managedAccountRestricted, .restricted), (.quotaExceeded, .storageFull),
        (.zoneNotFound, .zoneLost(.missing)), (.userDeletedZone, .zoneLost(.purged)),
        (.changeTokenExpired, .positionExpired), (.limitExceeded, .tooLarge), (.unknownItem, .notFound),
        (.serverRecordChanged, .changedOnServer)
    ])
    func eachCodeTheCarrierActsOnHasItsOwnMeaning(code: CKError.Code, meaning: HouseholdCloudError) {
        #expect(HouseholdCloudErrors.map(Made.error(code)) == meaning)
        #expect(HouseholdCloudErrors.map(CKError(code)) == meaning)
    }

    @Test(arguments: [
        CKError.Code.permissionFailure, .badContainer, .missingEntitlement, .invalidArguments, .serverRejectedRequest,
        .incompatibleVersion, .constraintViolation, .badDatabase, .assetFileNotFound, .assetFileModified, .assetNotAvailable,
        .tooManyParticipants, .alreadyShared, .referenceViolation, .participantMayNeedVerification, .partialFailure
    ])
    func everythingElseIsARefusalThatKeepsItsCode(code: CKError.Code) {
        #expect(HouseholdCloudErrors.map(Made.error(code)) == .refused(code: code.rawValue))
    }

    @Test func aCodeThisBuildDoesNotKnowIsARefusal() {
        #expect(HouseholdCloudErrors.map(NSError(domain: CKErrorDomain, code: 9_999)) == .refused(code: 9_999))
    }

    @Test(arguments: [CKError.Code.requestRateLimited, .zoneBusy, .serviceUnavailable, .networkFailure, .serverRejectedRequest])
    func aPauseAskedForIsAPause(code: CKError.Code) {
        #expect(HouseholdCloudErrors.map(Made.error(code, [CKErrorRetryAfterKey: 12.5])) == .pause(seconds: 12.5))
    }

    @Test func aPauseIsHonouredOnlySoFar() {
        let long = Made.error(.requestRateLimited, [CKErrorRetryAfterKey: 1e9])
        let endless = Made.error(.requestRateLimited, [CKErrorRetryAfterKey: Double.infinity])
        #expect(HouseholdCloudErrors.map(long) == .pause(seconds: HouseholdCloudLimits.maxPause))
        #expect(HouseholdCloudErrors.map(endless) == .pause(seconds: HouseholdCloudLimits.maxPause))
    }

    @Test(arguments: [0, -5, Double.nan])
    func aPauseOfNothingIsNoPause(seconds: Double) {
        #expect(HouseholdCloudErrors.map(Made.error(.zoneBusy, [CKErrorRetryAfterKey: seconds])) == .unreachable)
    }

    @Test func aFullAccountOrALostZoneIsToldEvenWithAPause() {
        let info: [String: Any] = [CKErrorRetryAfterKey: 30.0]
        #expect(HouseholdCloudErrors.map(Made.error(.quotaExceeded, info)) == .storageFull)
        #expect(HouseholdCloudErrors.map(Made.error(.zoneNotFound, info)) == .zoneLost(.missing))
    }

    @Test func aResetOfEncryptedDataIsToldFromAZoneThatIsJustGone() {
        let info: [String: Any] = [CKErrorUserDidResetEncryptedDataKey: NSNumber(value: true)]
        #expect(HouseholdCloudErrors.map(Made.error(.zoneNotFound, info)) == .zoneLost(.encryptedReset))
        #expect(HouseholdCloudErrors.map(Made.error(.userDeletedZone, info)) == .zoneLost(.encryptedReset))
        let not: [String: Any] = [CKErrorUserDidResetEncryptedDataKey: NSNumber(value: false)]
        #expect(HouseholdCloudErrors.map(Made.error(.zoneNotFound, not)) == .zoneLost(.missing))
    }

    @Test func aPartialFailureIsItsMostTellingError() {
        let batch = Made.error(.batchRequestFailed)
        let cases: [([NSError], HouseholdCloudError)] = [
            ([batch, Made.error(.serverRecordChanged), batch], .changedOnServer),
            ([batch, Made.error(.quotaExceeded)], .storageFull),
            ([Made.error(.unknownItem), Made.error(.zoneNotFound)], .zoneLost(.missing)),
            ([Made.error(.zoneNotFound), Made.error(.userDeletedZone)], .zoneLost(.purged)),
            ([Made.error(.serverRecordChanged), Made.error(.changeTokenExpired)], .positionExpired),
            ([Made.error(.quotaExceeded), Made.error(.zoneBusy, [CKErrorRetryAfterKey: 4.0])], .pause(seconds: 4)),
            ([Made.error(.zoneBusy, [CKErrorRetryAfterKey: 4.0]), Made.error(.zoneBusy, [CKErrorRetryAfterKey: 9.0])], .pause(seconds: 9)),
            ([Made.error(.quotaExceeded), Made.error(.notAuthenticated)], .noAccount),
            ([Made.error(.invalidArguments), Made.error(.permissionFailure)], .refused(code: CKError.Code.permissionFailure.rawValue))
        ]
        for (nested, meaning) in cases {
            #expect(HouseholdCloudErrors.map(Made.partial(nested)) == meaning)
            #expect(HouseholdCloudErrors.map(Made.partial(nested.reversed())) == meaning)
        }
    }

    @Test func aPauseOnThePartialFailureItselfCounts() {
        let error = Made.partial([Made.error(.serverRecordChanged)], [CKErrorRetryAfterKey: 7.0])
        #expect(HouseholdCloudErrors.map(error) == .pause(seconds: 7))
    }

    @Test func aPartialFailureInsideAnotherIsNotOpened() {
        let inner = Made.partial([Made.error(.quotaExceeded)])
        #expect(HouseholdCloudErrors.map(Made.partial([inner])) == .refused(code: CKError.Code.partialFailure.rawValue))
        #expect(HouseholdCloudErrors.map(Made.partial([])) == .refused(code: CKError.Code.partialFailure.rawValue))
    }

    @Test func errorsThatAreNotCloudKitsAreOutOfReachUnlessTheyHoldOne() {
        #expect(HouseholdCloudErrors.map(CancellationError()) == .unreachable)
        #expect(HouseholdCloudErrors.map(URLError(.notConnectedToInternet)) == .unreachable)
        #expect(HouseholdCloudErrors.map(CocoaError(.fileWriteOutOfSpace)) == .unreachable)
        // The domain decides: 25 is "storage full" only in CloudKit's.
        #expect(HouseholdCloudErrors.map(NSError(domain: "Other", code: CKError.Code.quotaExceeded.rawValue)) == .unreachable)
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: 1, userInfo: [NSUnderlyingErrorKey: Made.error(.quotaExceeded)])
        #expect(HouseholdCloudErrors.map(wrapped) == .storageFull)
        #expect(HouseholdCloudErrors.map(HouseholdCloudError.positionExpired) == .positionExpired)
    }

    @Test func onlyNotThereCountsAsGone() {
        for gone in [HouseholdCloudError.notFound, .zoneLost(.missing), .zoneLost(.purged)] { #expect(HouseholdCloudErrors.saysGone(gone)) }
        let others: [HouseholdCloudError] = [.unreachable, .refused(code: 10), .noAccount, .changedOnServer, .pause(seconds: 1), .positionExpired]
        for other in others { #expect(!HouseholdCloudErrors.saysGone(other)) }
    }

    @Test func lookingSomebodyUpMissesForWhoTheyAreAndFailsForTheNetwork() {
        for miss in [CKError.Code.unknownItem, .participantMayNeedVerification, .permissionFailure, .invalidArguments] {
            #expect(HouseholdCloudErrors.isLookupMiss(Made.error(miss)))
        }
        #expect(HouseholdCloudErrors.isLookupMiss(Made.partial([Made.error(.unknownItem)])))
        for failure in [CKError.Code.networkFailure, .notAuthenticated, .requestRateLimited, .badContainer, .tooManyParticipants] {
            #expect(!HouseholdCloudErrors.isLookupMiss(Made.error(failure)))
        }
    }

    @Test func readingSomebodyElsesShelfTurnsARefusalIntoAnEndedShare() {
        let refused = HouseholdCloudError.refused(code: CKError.Code.permissionFailure.rawValue)
        #expect(HouseholdCloudKitDatabase.readingError(refused, isShared: true) == .zoneLost(.shareEnded))
        #expect(HouseholdCloudKitDatabase.readingError(.notFound, isShared: true) == .zoneLost(.shareEnded))
        #expect(HouseholdCloudKitDatabase.readingError(refused, isShared: false) == refused)
        #expect(HouseholdCloudKitDatabase.readingError(.unreachable, isShared: true) == .unreachable)
        #expect(HouseholdCloudKitDatabase.readingError(.positionExpired, isShared: true) == .positionExpired)
        #expect(HouseholdCloudKitDatabase.readingError(.refused(code: 15), isShared: true) == .refused(code: 15))
    }
}

// MARK: - Names, positions, the account

@Suite struct HouseholdCloudKitNameTests {
    @Test func onlyAHouseholdsZonesCanBeNamed() throws {
        for prefix in ["hh-", "ho-", "hb-"] {
            let name = prefix + String(repeating: "f", count: 32)
            #expect(try HouseholdCloudKitDatabase.ownZoneID(name).ownerName == CKCurrentUserDefaultName)
        }
        for name in ["com.apple.coredata.cloudkit.zone", "_defaultZone", "", "hh-", "hh-XYZ", Made.shelf + "0", Made.shelf.uppercased()] {
            #expect(throws: HouseholdCloudErrors.malformed) { try HouseholdCloudKitDatabase.ownZoneID(name) }
            #expect(throws: HouseholdCloudErrors.malformed) { try HouseholdCloudKitDatabase.zoneID(HouseholdCloudZone(name: name, owner: "_a")) }
        }
    }

    @Test func anOwnerCloudKitWouldRaiseAnExceptionForIsRefused() throws {
        #expect(try HouseholdCloudKitDatabase.zoneID(HouseholdCloudZone(name: Made.shelf, owner: "_anna")).ownerName == "_anna")
        for owner in ["", String(repeating: "a", count: 256), "_an na", "\u{e9}", "a\u{0}", CKCurrentUserDefaultName] {
            #expect(throws: HouseholdCloudErrors.malformed) {
                try HouseholdCloudKitDatabase.zoneID(HouseholdCloudZone(name: Made.shelf, owner: owner))
            }
        }
        #expect(HouseholdCloudKitDatabase.isName(String(repeating: "a", count: 255)))
    }

    @Test func aZoneGoesThereAndBack() throws {
        for zone in [HouseholdCloudZone(name: Made.shelf), HouseholdCloudZone(name: Made.shelf, owner: "_anna")] {
            #expect(HouseholdCloudKitDatabase.zone(try HouseholdCloudKitDatabase.zoneID(zone)) == zone)
        }
    }

    @Test func aPositionThatIsNoneHasExpired() throws {
        let other = try NSKeyedArchiver.archivedData(withRootObject: "hello" as NSString, requiringSecureCoding: true)
        for bytes in [Data(), Data([1, 2, 3]), other, Data(repeating: 7, count: 70_000)] {
            #expect(throws: HouseholdCloudError.positionExpired) { try HouseholdCloudKitDatabase.token(in: bytes) }
        }
    }

    @Test(.enabled(if: Made.canMakeTokens)) func aPositionComesBackAsItWas() throws {
        let token = try #require(Made.token())
        #expect(try HouseholdCloudKitDatabase.token(in: HouseholdCloudKitDatabase.position(of: token)) == token)
    }

    @Test func aLinkIsAnHTTPSAddressOfABoundedLength() {
        #expect(HouseholdCloudKitDatabase.url(of: "https://www.icloud.com/share/0abc")?.host() == "www.icloud.com")
        let long = "https://www.icloud.com/share/" + String(repeating: "a", count: HouseholdCloudLimits.maxWayInBytes)
        for link in ["", "http://www.icloud.com/share/0", "file:///etc/passwd", "fernlet://join", "https://", "hello", long] {
            #expect(HouseholdCloudKitDatabase.url(of: link) == nil)
        }
    }

    @Test func aLossKeepsApplesReason() {
        #expect(HouseholdCloudKitDatabase.loss(.deleted) == .deleted)
        #expect(HouseholdCloudKitDatabase.loss(.purged) == .purged)
        #expect(HouseholdCloudKitDatabase.loss(.encryptedDataReset) == .encryptedReset)
    }

    @Test func anAccountIsAvailableOnlyWithItsOwnRecordID() {
        #expect(HouseholdCloudKitDatabase.account(status: .available, recordName: "_anna") == .available(recordName: "_anna"))
        for name in [nil, "", CKCurrentUserDefaultName] {
            #expect(HouseholdCloudKitDatabase.account(status: .available, recordName: name) == .unknown)
        }
        #expect(HouseholdCloudKitDatabase.account(status: .noAccount, recordName: nil) == HouseholdCloudAccount.none)
        #expect(HouseholdCloudKitDatabase.account(status: .restricted, recordName: nil) == .restricted)
        #expect(HouseholdCloudKitDatabase.account(status: .couldNotDetermine, recordName: "_anna") == .unknown)
        #expect(HouseholdCloudKitDatabase.account(status: .temporarilyUnavailable, recordName: "_anna") == .unknown)
    }

    @Test func aRequestHasAnEnd() {
        let patience = HouseholdCloudKitDatabase.newPatience()
        #expect(patience.timeoutIntervalForRequest == HouseholdCloudKitDatabase.requestTimeout)
        #expect(patience.timeoutIntervalForResource == HouseholdCloudKitDatabase.resourceTimeout)
        #expect(patience.timeoutIntervalForResource < 600)
        #expect(!patience.isLongLived)
    }

    @Test func aLaterPageReplacesWhatAnEarlierOneSaid() {
        let one = HouseholdCloudZone(name: Made.shelf, owner: "_anna")
        let two = HouseholdCloudZone(name: Made.shelf, owner: "_bob")
        let foreign = HouseholdCloudZone(name: "Notes", owner: "_bob")
        var fold = HouseholdZoneFold()
        fold.add(changed: [one, two, one, foreign], lost: [(foreign, .purged)])
        #expect(fold.changed == [one, two])
        #expect(fold.lost.isEmpty)
        fold.add(changed: [], lost: [(one, .purged)])
        #expect(fold.changed == [two])
        #expect(fold.lost == [one: .purged])
        fold.add(changed: [one], lost: [(two, .deleted)])
        #expect(fold.changed == [one])
        #expect(fold.lost == [two: .deleted])
        // Both at once: reading it will tell.
        fold.add(changed: [two], lost: [(two, .encryptedReset)])
        #expect(fold.changed == [one, two])
        #expect(fold.lost.isEmpty)
    }
}

// MARK: - Records

@Suite struct HouseholdCloudKitRecordTests {
    @Test func aRowBecomesAValueAndNothingElseIsRead() throws {
        let record = Made.fresh("abc")
        record["payload"] = Data([1, 2]) as CKRecordValue
        record["title"] = "hello" as CKRecordValue
        let value = try #require(HouseholdCloudKitDatabase.value(of: record))
        #expect(value == HouseholdCloudRecord(name: "abc", payload: Data([1, 2]), changeTag: "", createdAt: .distantPast,
                                              modifiedAt: .distantPast))
    }

    @Test(.enabled(if: Made.canMakeStoredRecords)) func aStoredRowKeepsItsMarkAndApplesDates() throws {
        let stored = try #require(Made.stored("abc", tag: "t7"))
        let value = try #require(HouseholdCloudKitDatabase.value(of: stored))
        #expect(value.changeTag == "t7")
        #expect(value.createdAt == Made.made)
        #expect(value.modifiedAt == Made.changed)
        #expect(value.payload.isEmpty)
    }

    @Test func aRecordOfAnotherTypeOrAShareIsNoRow() {
        #expect(HouseholdCloudKitDatabase.value(of: Made.fresh("abc", type: "Other")) == nil)
        #expect(HouseholdCloudKitDatabase.value(of: CKShare(recordZoneID: Made.zone)) == nil)
        let root = Made.fresh(HouseholdCloudLimits.birthName)
        let share = CKShare(rootRecord: root, shareID: CKRecord.ID(recordName: HouseholdCloudKitDatabase.rootShareName, zoneID: Made.zone))
        #expect(HouseholdCloudKitDatabase.value(of: share) == nil)
        #expect(HouseholdCloudKitDatabase.value(of: root)?.payload == Data())
        #expect(!HouseholdCloudKitDatabase.isRow(type: HouseholdCloudLimits.recordType, name: CKRecordNameZoneWideShare))
        #expect(!HouseholdCloudKitDatabase.isRow(type: HouseholdCloudLimits.recordType, name: HouseholdCloudKitDatabase.rootShareName))
    }

    @Test func contentThatIsTooLargeIsLeftOutAndTheNameStays() throws {
        let record = Made.fresh("abc")
        record["payload"] = Data(count: HouseholdCloudLimits.maxPayloadBytes + 1) as CKRecordValue
        #expect(try #require(HouseholdCloudKitDatabase.value(of: record)).payload.isEmpty)
        record["payload"] = Data(count: HouseholdCloudLimits.maxPayloadBytes) as CKRecordValue
        #expect(try #require(HouseholdCloudKitDatabase.value(of: record)).payload.count == HouseholdCloudLimits.maxPayloadBytes)
    }

    @Test func aPhotoIsReadFromItsFileWhenItFits() throws {
        let folder = HouseholdPhotoFolder()
        defer { folder.remove() }
        let record = Made.fresh("abc")
        record["photo"] = CKAsset(fileURL: try folder.keep(Data([9, 9]), number: 0))
        #expect(HouseholdCloudKitDatabase.value(of: record)?.photo == Data([9, 9]))
        record["photo"] = CKAsset(fileURL: try folder.keep(Data(count: HouseholdCloudLimits.maxPhotoBytes + 1), number: 1))
        #expect(HouseholdCloudKitDatabase.value(of: record)?.photo == nil)
        record["photo"] = CKAsset(fileURL: try folder.keep(Data(), number: 2))
        #expect(HouseholdCloudKitDatabase.value(of: record)?.photo == nil)
        record["photo"] = CKAsset(fileURL: folder.url.appending(path: "gone"))
        #expect(HouseholdCloudKitDatabase.value(of: record)?.photo == nil)
        record["photo"] = Data([1]) as CKRecordValue
        #expect(HouseholdCloudKitDatabase.value(of: record)?.photo == nil)
    }

    @Test func namesOnlyCarriesNoContentEvenIfItCame() throws {
        let record = Made.fresh("abc")
        record["payload"] = Data([1]) as CKRecordValue
        #expect(try #require(HouseholdCloudKitDatabase.value(of: record, namesOnly: true)).payload.isEmpty)
    }

    @Test func aPageIsInNameOrderAndOneBrokenRecordKeepsItsName() throws {
        let id = { CKRecord.ID(recordName: $0, zoneID: Made.zone) }
        let page: [CKRecord.ID: Result<CKRecord, any Error>] = [
            id("c"): .success(Made.fresh("c")), id("a"): .success(Made.fresh("a")),
            id("b"): .failure(Made.error(.assetNotAvailable)), id("x"): .success(Made.fresh("x", type: "Other")),
            id(CKRecordNameZoneWideShare): .failure(Made.error(.permissionFailure))
        ]
        let records = try HouseholdCloudKitDatabase.records(page, namesOnly: false)
        #expect(records.map(\.name) == ["a", "b", "c"])
        #expect(records[1].payload.isEmpty && records[1].changeTag.isEmpty)
    }

    @Test(arguments: [CKError.Code.networkFailure, .zoneNotFound, .notAuthenticated])
    func aPageThatMayComeRightIsTriedAgainWhole(code: CKError.Code) {
        let page: [CKRecord.ID: Result<CKRecord, any Error>] = [
            CKRecord.ID(recordName: "a", zoneID: Made.zone): .success(Made.fresh("a")),
            CKRecord.ID(recordName: "b", zoneID: Made.zone): .failure(Made.error(code))
        ]
        #expect(throws: HouseholdCloudErrors.map(Made.error(code))) { try HouseholdCloudKitDatabase.records(page, namesOnly: false) }
    }

    @Test func marksLeaveOutWhatIsNotThereAndThrowTheRest() throws {
        let id = { CKRecord.ID(recordName: $0, zoneID: Made.zone) }
        var found: [CKRecord.ID: Result<CKRecord, any Error>] = [
            id("b"): .success(Made.fresh("b")), id("a"): .success(Made.fresh("a")), id("c"): .failure(Made.error(.unknownItem))
        ]
        #expect(try HouseholdCloudKitDatabase.marks(found).map(\.name) == ["a", "b"])
        found[id("d")] = .failure(Made.error(.zoneNotFound))
        #expect(throws: HouseholdCloudError.zoneLost(.missing)) { try HouseholdCloudKitDatabase.marks(found) }
    }

    @Test func aRecordHoldsThePayloadAndThePhotoAndNothingElse() throws {
        let photo = URL(fileURLWithPath: "/tmp/0")
        let record = HouseholdCloudKitDatabase.record(of: HouseholdCloudSave(name: "abc", payload: Data([1])), photo: photo, over: nil,
                                                      zone: Made.zone, parent: nil)
        #expect(record.recordType == "HouseholdRow")
        #expect(record.recordID == CKRecord.ID(recordName: "abc", zoneID: Made.zone))
        #expect(Set(record.allKeys()) == ["payload", "photo"])
        #expect(record["payload"] as? Data == Data([1]))
        #expect((record["photo"] as? CKAsset)?.fileURL?.lastPathComponent == "0")
        #expect(record.parent == nil && record.share == nil)
        #expect(record.encryptedValues.allKeys().isEmpty)
    }

    @Test func anEmptyPayloadIsAnAbsentFieldAndIsTakenOffAStoredCopy() throws {
        let birth = HouseholdCloudKitDatabase.record(of: HouseholdCloudSave(name: "birth", payload: Data()), photo: nil, over: nil,
                                                     zone: Made.zone, parent: "birth")
        #expect(birth.allKeys().isEmpty)
        #expect(birth.parent == nil, "the root has no parent")
        // A row that had a photo and has none now: the old one must not stay behind.
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        Made.fresh("abc").encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        let base = try #require(CKRecord(coder: try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)))
        let record = HouseholdCloudKitDatabase.record(of: HouseholdCloudSave(name: "abc", payload: Data([1]), expectedTag: "t"), photo: nil,
                                                      over: base, zone: Made.zone, parent: nil)
        #expect(record === base)
        #expect(Set(record.changedKeys()) == ["payload", "photo"])
        #expect(record["photo"] == nil)
    }

    @Test func inTheRootShapeEveryRowIsAChildOfTheRoot() {
        let record = HouseholdCloudKitDatabase.record(of: HouseholdCloudSave(name: "abc", payload: Data([1])), photo: nil, over: nil,
                                                      zone: Made.zone, parent: "birth")
        #expect(record.parent?.recordID == CKRecord.ID(recordName: "birth", zoneID: Made.zone))
        #expect(record.parent?.action == CKRecord.ReferenceAction.none)
    }
}

// MARK: - Saving

@Suite struct HouseholdCloudKitSavingTests {
    private let id = { CKRecord.ID(recordName: $0, zoneID: Made.zone) }

    @Test(.enabled(if: Made.canMakeStoredRecords)) func aSaveGoesOutOnlyOverTheCopyItNames() throws {
        let saves = [
            HouseholdCloudSave(name: "new", payload: Data([1])), HouseholdCloudSave(name: "same", payload: Data([2]), expectedTag: "t1"),
            HouseholdCloudSave(name: "other", payload: Data([3]), expectedTag: "t1"),
            HouseholdCloudSave(name: "gone", payload: Data([4]), expectedTag: "t1"),
            HouseholdCloudSave(name: "untold", payload: Data([5]), expectedTag: "t1"),
            HouseholdCloudSave(name: "unmarked", payload: Data([6]), expectedTag: "")
        ]
        let bases: [String: HouseholdSaveBase] = [
            "new": .found(try #require(Made.stored("new", tag: "t9"))), "same": .found(try #require(Made.stored("same", tag: "t1"))),
            "other": .found(try #require(Made.stored("other", tag: "t2"))), "gone": .absent,
            "unmarked": .found(try #require(Made.stored("unmarked", tag: "t3")))
        ]
        let sorted = HouseholdCloudKitDatabase.sort(saves, by: bases)
        #expect(sorted.ready.map(\.name) == ["new", "same"])
        #expect(sorted.conflicts == ["other", "unmarked"])
        #expect(sorted.missing == ["gone"])
        #expect(sorted.failures == [.unreachable])
    }

    @Test func aNewRecordIsNeverBuiltOverAStoredOne() throws {
        let stored = Made.fresh("abc")
        let saves = [HouseholdCloudSave(name: "abc", payload: Data([1]))]
        let built = try HouseholdCloudKitDatabase.build(saves, bases: ["abc": .found(stored)], zone: Made.zone, parent: nil,
                                                        folder: HouseholdPhotoFolder())
        #expect(built.count == 1 && built[0] !== stored)
    }

    @Test func whatIsStoredIsToldFromWhatIsNot() {
        let save = HouseholdCloudSave(name: "a", payload: Data([1]), expectedTag: "t")
        let sorted = { (result: Result<CKRecord, any Error>) in
            HouseholdCloudKitDatabase.sort([save], by: ["a": HouseholdCloudKitDatabase.base(result)])
        }
        #expect(sorted(.failure(Made.error(.unknownItem))).missing == ["a"])
        #expect(sorted(.failure(Made.error(.zoneNotFound))).failures == [.zoneLost(.missing)], "a lost zone is no absent record")
        #expect(sorted(.success(Made.fresh("a"))).conflicts == ["a"])
        #expect(sorted(.success(Made.fresh("a", type: "Other"))).failures == [HouseholdCloudErrors.malformed], "never written over")
    }

    @Test func eachRecordSentIsToldOfByItself() {
        let names = ["saved", "changed", "went", "parentless", "full", "untold"]
        let sent = names.map { HouseholdCloudSave(name: $0, payload: Data($0.utf8), expectedTag: $0 == "parentless" ? nil : "t") }
        let results: [CKRecord.ID: Result<CKRecord, any Error>] = [
            id("saved"): .success(Made.stored("saved", tag: "t2") ?? Made.fresh("saved")),
            id("changed"): .failure(Made.error(.serverRecordChanged)), id("went"): .failure(Made.error(.unknownItem)),
            id("parentless"): .failure(Made.error(.unknownItem)), id("full"): .failure(Made.error(.quotaExceeded))
        ]
        var result = HouseholdCloudSaveResult()
        var conflicts: [String] = []
        var failures: [HouseholdCloudError] = []
        HouseholdCloudKitDatabase.note(results, of: sent, in: &result, conflicts: &conflicts, failures: &failures)
        #expect(result.saved.map(\.name) == ["saved"])
        #expect(result.saved.first?.payload == Data("saved".utf8))
        #expect(conflicts == ["changed"])
        #expect(result.missing == ["went"], "a new record has nothing to be missing")
        #expect(failures == [.notFound, .storageFull, .unreachable])
        #expect(HouseholdCloudErrors.mostTelling(failures) == .storageFull)
    }

    @Test func takingOutWhatIsNotThereCountsAsTakenOut() {
        let results: [CKRecord.ID: Result<Void, any Error>] = [
            id("a"): .success(()), id("b"): .failure(Made.error(.unknownItem)), id("c"): .failure(Made.error(.zoneNotFound))
        ]
        var result = HouseholdCloudSaveResult()
        var failures: [HouseholdCloudError] = []
        HouseholdCloudKitDatabase.note(results, of: ["a", "b", "c", "d"], in: &result, failures: &failures)
        #expect(result.removed == ["a", "b"])
        #expect(failures == [.zoneLost(.missing), .unreachable])
    }

    @Test func aConflictHandsBackTheWholeStoredCopy() {
        let stored = Made.fresh("a")
        stored["payload"] = Data([8]) as CKRecordValue
        let found: [CKRecord.ID: Result<CKRecord, any Error>] = [
            id("a"): .success(stored), id("b"): .failure(Made.error(.unknownItem)), id("c"): .failure(Made.error(.networkFailure)),
            id("d"): .success(Made.fresh("d", type: "Other"))
        ]
        var result = HouseholdCloudSaveResult()
        var failures: [HouseholdCloudError] = []
        HouseholdCloudKitDatabase.note(conflicts: ["a", "b", "c", "d", "e"], found: found, in: &result, failures: &failures)
        #expect(result.conflicts.map(\.name) == ["a"])
        #expect(result.conflicts.first?.payload == Data([8]))
        #expect(result.missing == ["b"])
        #expect(failures == [.unreachable, HouseholdCloudErrors.malformed, .unreachable])
    }

    @Test func aRequestCloudKitWouldRaiseAnExceptionForIsRefused() {
        let good = HouseholdCloudSave(name: "a", payload: Data([1]))
        #expect(throws: Never.self) { try HouseholdCloudKitDatabase.check([good], removing: ["b"], parent: "birth") }
        for name in ["", String(repeating: "a", count: 256), "a b"] {
            let bad = HouseholdCloudSave(name: name, payload: Data([1]))
            #expect(throws: HouseholdCloudErrors.malformed) { try HouseholdCloudKitDatabase.check([bad], removing: [], parent: nil) }
            #expect(throws: HouseholdCloudErrors.malformed) { try HouseholdCloudKitDatabase.check([], removing: [name], parent: nil) }
            #expect(throws: HouseholdCloudErrors.malformed) { try HouseholdCloudKitDatabase.check([good], removing: [], parent: name) }
        }
        #expect(throws: HouseholdCloudErrors.malformed) { try HouseholdCloudKitDatabase.check([good, good], removing: [], parent: nil) }
        #expect(throws: HouseholdCloudErrors.malformed) { try HouseholdCloudKitDatabase.check([good], removing: ["a"], parent: nil) }
    }

    @Test func contentOverTheCapsIsNeverSent() {
        let payload = HouseholdCloudSave(name: "a", payload: Data(count: HouseholdCloudLimits.maxPayloadBytes + 1))
        let photo = HouseholdCloudSave(name: "a", payload: Data(), photo: Data(count: HouseholdCloudLimits.maxPhotoBytes + 1))
        for save in [payload, photo] {
            #expect(throws: HouseholdCloudError.tooLarge) { try HouseholdCloudKitDatabase.check([save], removing: [], parent: nil) }
        }
    }

    @Test func aPhotosFileIsInAFolderOfItsOwnNamedByANumberAndGoesWithIt() throws {
        let one = HouseholdPhotoFolder()
        let two = HouseholdPhotoFolder()
        defer { two.remove() }
        #expect(one.url != two.url)
        #expect(!FileManager.default.fileExists(atPath: one.url.path), "nothing is made before there is a photo")
        let saves = [HouseholdCloudSave(name: "abc", payload: Data([1]), photo: Data([2, 3]))]
        let built = try HouseholdCloudKitDatabase.build(saves, bases: [:], zone: Made.zone, parent: nil, folder: one)
        let file = try #require((built[0]["photo"] as? CKAsset)?.fileURL)
        #expect(file.lastPathComponent == "0")
        #expect(try Data(contentsOf: file) == Data([2, 3]))
        _ = try two.keep(Data([1]), number: 0)
        one.remove()
        #expect(!FileManager.default.fileExists(atPath: one.url.path))
        #expect(FileManager.default.fileExists(atPath: two.url.path), "another save's photos stay")
        one.remove()
    }
}

// MARK: - Shares

@Suite struct HouseholdCloudKitShareTests {
    private let me = HouseholdSharePerson(recordName: CKCurrentUserDefaultName, isOwner: true, permission: .readWrite)

    private func reader(_ name: String?, _ permission: CKShare.ParticipantPermission = .readOnly) -> HouseholdSharePerson {
        HouseholdSharePerson(recordName: name, isOwner: false, permission: permission)
    }

    @Test(arguments: HouseholdShelfShape.allCases, [false, true])
    func aNewShareHasNobodyOnItNoTitleAndNoWriters(shape: HouseholdShelfShape, open: Bool) throws {
        let root = Made.fresh(HouseholdCloudLimits.birthName)
        let share = try HouseholdCloudKitDatabase.newShare(on: Made.zone, shape: shape, root: root, openToLink: open)
        #expect(share.publicPermission == (open ? .readOnly : .none))
        #expect(share.allKeys().isEmpty && share.changedKeys().isEmpty)
        #expect(share[CKShare.SystemFieldKey.title] == nil)
        #expect(share[CKShare.SystemFieldKey.thumbnailImageData] == nil)
        #expect(share[CKShare.SystemFieldKey.shareType] == nil)
        #expect(share.participants.allSatisfy { $0.role == .owner })
        #expect(!share.allowsAccessRequests, "requests to be let in start off")
        #expect(share.recordID == CKRecord.ID(recordName: HouseholdCloudKitDatabase.shareName(shape), zoneID: Made.zone))
        #expect((root.share != nil) == (shape == .rootRecord))
    }

    @Test func theWholeZonesShareHasApplesNameAndTheRootShapeNeedsItsRoot() {
        #expect(HouseholdCloudKitDatabase.shareName(.wholeZone) == CKRecordNameZoneWideShare)
        #expect(HouseholdCloudKitDatabase.shareName(.rootRecord) == "household-share")
        for root in [nil, Made.fresh("birth", type: "Other")] {
            #expect(throws: HouseholdCloudError.notFound) {
                try HouseholdCloudKitDatabase.newShare(on: Made.zone, shape: .rootRecord, root: root, openToLink: false)
            }
        }
    }

    @Test func theOwnerIsNoReaderAndAWriterIsToldApart() {
        let found = HouseholdCloudKitDatabase.readers([me, reader("_anna"), reader("_bob", .readWrite), reader(nil), reader("_cy", .none)])
        #expect(found.all == ["_anna", "_bob", "_cy"])
        #expect(found.writers == ["_bob"])
    }

    /// Whether somebody who left stays listed is for the two-account test to show. Either way they read
    /// nothing, and have to be found and let in again after they shared again.
    @Test func somebodyWhoLeftAndIsStillListedIsNoReaderAndIsLookedUpAgain() throws {
        var left = reader("_anna", .readWrite)
        left.hasLeft = true
        let found = HouseholdCloudKitDatabase.readers([me, left, reader("_bob")])
        #expect(found.all == ["_bob"] && found.writers.isEmpty)
        let plan = try HouseholdSharePlan(HouseholdCloudShareChange(adding: ["_anna"]), people: [me, left, reader("_bob")], permission: .none)
        #expect(plan.lookUp == ["_anna"])
        #expect(plan.settingBack.isEmpty && plan.removing.isEmpty)
    }

    /// Sealed photos of a save whose process ended are taken away by Delete Everything.
    @Test func photosLeftBehindByASaveThatWasCutShortAreRemoved() throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "HouseholdPhotoTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { do { try FileManager.default.removeItem(at: place) } catch {} }
        _ = try HouseholdPhotoFolder(in: place).keep(Data([1, 2, 3]), number: 1)
        #expect(HouseholdPhotoFolder.removeAll(in: place))
        #expect(!FileManager.default.fileExists(atPath: place.appending(path: HouseholdCloudKitDatabase.photoFolderName).path))
        #expect(HouseholdPhotoFolder.removeAll(in: place), "nothing there is no failure")
    }

    @Test func aChangeLooksUpOnlyThoseWhoAreNotOnIt() throws {
        let change = HouseholdCloudShareChange(adding: ["_anna", "_new"], removing: ["_bob", "_stranger"])
        let plan = try HouseholdSharePlan(change, people: [me, reader("_anna"), reader("_bob")], permission: .none)
        #expect(plan.lookUp == ["_new"])
        #expect(plan.removing == ["_bob"])
        #expect(plan.settingBack.isEmpty && plan.malformed.isEmpty)
        #expect(plan.permission == CKShare.ParticipantPermission.none)
    }

    @Test func anybodyWhoMayWriteIsSetBackAskedForOrNot() throws {
        let people = [me, reader("_anna", .readWrite), reader("_bob", .readWrite), reader("_cy", .none), reader("_dee", .none)]
        let plan = try HouseholdSharePlan(HouseholdCloudShareChange(adding: ["_cy"], removing: ["_bob"]), people: people, permission: .none)
        #expect(plan.settingBack == ["_anna", "_cy"])
        #expect(plan.removing == ["_bob"])
    }

    @Test func theOwnerIsNeverTakenOffOrSetBack() throws {
        let owner = HouseholdSharePerson(recordName: "_me", isOwner: true, permission: .readWrite)
        let plan = try HouseholdSharePlan(HouseholdCloudShareChange(removing: ["_me"]), people: [owner], permission: .none)
        #expect(plan.removing.isEmpty && plan.settingBack.isEmpty)
    }

    @Test func aNameNoAccountCanHaveIsNotFoundAndOneNamedTwiceIsTakenOff() throws {
        let long = String(repeating: "a", count: 256)
        let plan = try HouseholdSharePlan(HouseholdCloudShareChange(adding: ["", long, "_anna", "_bob", "_cy"], removing: ["_bob", "_cy"]),
                                          people: [me, reader("_bob")], permission: .none)
        #expect(plan.malformed == ["", long])
        #expect(plan.lookUp == ["_anna"])
        #expect(plan.removing == ["_bob"])
    }

    @Test(arguments: [CKShare.ParticipantPermission.none, .unknown, .readOnly, .readWrite])
    func theLinkIsOpenedForReadingOnlyAndClosedWhenAsked(current: CKShare.ParticipantPermission) throws {
        let plan = { try HouseholdSharePlan(HouseholdCloudShareChange(openToLink: $0), people: [], permission: current).permission }
        #expect(try plan(true) == .readOnly)
        #expect(try plan(false) == CKShare.ParticipantPermission.none)
        #expect(try plan(nil) == (current == .readOnly || current == .readWrite ? .readOnly : CKShare.ParticipantPermission.none))
    }

    @Test func peopleAreNotChangedWhileTheLinkIsOpen() throws {
        for change in [HouseholdCloudShareChange(adding: ["_anna"]), HouseholdCloudShareChange(removing: ["_anna"])] {
            #expect(throws: HouseholdCloudErrors.malformed) { try HouseholdSharePlan(change, people: [], permission: .readOnly) }
        }
        #expect(throws: HouseholdCloudErrors.malformed) {
            try HouseholdSharePlan(HouseholdCloudShareChange(adding: ["_anna"], openToLink: true), people: [], permission: .none)
        }
        let closing = try HouseholdSharePlan(HouseholdCloudShareChange(adding: ["_anna"], openToLink: false), people: [], permission: .readOnly)
        #expect(closing.lookUp == ["_anna"])
    }

    @Test(.enabled(if: Made.canMakePeople)) func aPlanCarriedOutLeavesReadersOnly() throws {
        let share = CKShare(recordZoneID: Made.zone)
        share.addParticipant(try #require(Made.person("_bob", permission: .readWrite)))
        share.addParticipant(try #require(Made.person("_cy")))
        let plan = try HouseholdSharePlan(HouseholdCloudShareChange(adding: ["_anna"], removing: ["_cy"]),
                                          people: share.participants.map(HouseholdCloudKitDatabase.person), permission: share.publicPermission)
        #expect(plan.lookUp == ["_anna"])
        let newcomer = try #require(Made.person("_anna", permission: .readWrite))
        #expect(HouseholdCloudKitDatabase.apply(plan, joining: [newcomer], to: share))
        let found = HouseholdCloudKitDatabase.readers(share.participants.map(HouseholdCloudKitDatabase.person))
        #expect(found.all == ["_anna", "_bob"])
        #expect(found.writers.isEmpty)
        #expect(share.participants.filter { $0.role == .owner }.count == 1)
        // Asked for again, there is nothing to save.
        let again = try HouseholdSharePlan(HouseholdCloudShareChange(adding: ["_anna"], removing: ["_cy"]),
                                           people: share.participants.map(HouseholdCloudKitDatabase.person), permission: share.publicPermission)
        #expect(!HouseholdCloudKitDatabase.apply(again, joining: [], to: share))
    }

    @Test(.enabled(if: Made.canMakePeople)) func somebodyLookedUpAsAnOwnerIsNeverAdded() throws {
        let share = CKShare(recordZoneID: Made.zone)
        let plan = try HouseholdSharePlan(HouseholdCloudShareChange(adding: ["_me"]), people: [], permission: .none)
        let owner = try #require(Made.person("_me", permission: .readWrite, role: .owner))
        #expect(!HouseholdCloudKitDatabase.apply(plan, joining: [owner], to: share))
        #expect(share.participants.count == 1)
    }

    @Test func openingAndClosingIsAChangeAndLeavingItIsNot() throws {
        let share = CKShare(recordZoneID: Made.zone)
        let open = try HouseholdSharePlan(HouseholdCloudShareChange(openToLink: true), people: [], permission: share.publicPermission)
        #expect(HouseholdCloudKitDatabase.apply(open, joining: [], to: share))
        #expect(share.publicPermission == .readOnly)
        #expect(!HouseholdCloudKitDatabase.apply(open, joining: [], to: share))
    }

    @Test func aShareWithNoLinkYetCannotBeUsed() {
        #expect(throws: HouseholdCloudError.unreachable) { try HouseholdCloudKitDatabase.value(of: CKShare(recordZoneID: Made.zone)) }
    }

    @Test(.enabled(if: Made.canMakeSharesWithLinks)) func aStoredShareIsItsLinkItsReadersAndApplesDate() throws {
        let value = try HouseholdCloudKitDatabase.value(of: try #require(Made.storedShare()))
        #expect(value == HouseholdCloudShare(link: "https://www.icloud.com/share/0abc", isOpenToLink: false, createdAt: Made.made))
    }

    @Test func aLinkLeadsOnlyWhereItWasSaidToLead() {
        let expected = CKRecordZone.ID(zoneName: Made.shelf, ownerName: "_anna")
        let good = HouseholdShareTarget(container: "iCloud.MBO.Fernlet", zoneName: Made.shelf, owners: ["_anna", "_anna"], isMine: false)
        #expect(good.leads(to: expected, in: "iCloud.MBO.Fernlet"))
        var other = good
        other.owners = [CKCurrentUserDefaultName, "_anna"]
        #expect(other.leads(to: expected, in: "iCloud.MBO.Fernlet"), "a placeholder names nobody")
        other.owners = ["_anna", "_eve"]
        #expect(!other.leads(to: expected, in: "iCloud.MBO.Fernlet"))
        other.owners = []
        #expect(!other.leads(to: expected, in: "iCloud.MBO.Fernlet"))
        other = good
        other.zoneName = "hh-" + String(repeating: "1", count: 32)
        #expect(!other.leads(to: expected, in: "iCloud.MBO.Fernlet"))
        other = good
        other.isMine = true
        #expect(!other.leads(to: expected, in: "iCloud.MBO.Fernlet"))
        #expect(!good.leads(to: expected, in: "iCloud.Other"))
        #expect(!good.leads(to: expected, in: nil))
    }
}

// MARK: - Subscriptions

@Suite struct HouseholdCloudKitSubscriptionTests {
    /// Only the one flag may be set: anything else could show, or carry, something.
    private func isSilent(_ subscription: CKSubscription) throws -> Bool {
        let info = try #require(subscription.notificationInfo)
        let plain = CKSubscription.NotificationInfo()
        plain.shouldSendContentAvailable = true
        return info.shouldSendContentAvailable && info.isEqual(plain) && !info.shouldBadge && !info.shouldSendMutableContent
            && info.alertBody == nil && info.title == nil && info.subtitle == nil && info.soundName == nil
            && info.alertLocalizationKey == nil && info.category == nil && info.collapseIDKey == nil
            && (info.desiredKeys ?? []).isEmpty
    }

    @Test func theSharedDatabasesIsSilentAndNamesNoType() throws {
        let made = try HouseholdCloudKitDatabase.subscription(HouseholdCloudSubscription(id: "household-v1", scope: .sharedDatabase))
        let database = try #require(made as? CKDatabaseSubscription)
        #expect(database.subscriptionID == HouseholdCloudLimits.sharedSubscription)
        #expect(database.recordType == nil)
        #expect(try isSilent(database))
    }

    @Test func anOwnZonesIsSilentAndOnThatZoneAlone() throws {
        let id = HouseholdPush.ownSubscriptionID(forShelf: Made.shelf)
        let made = try HouseholdCloudKitDatabase.subscription(HouseholdCloudSubscription(id: id, scope: .ownZone(Made.shelf)))
        let zone = try #require(made as? CKRecordZoneSubscription)
        #expect(zone.subscriptionID == id)
        #expect(zone.zoneID == Made.zone)
        #expect(zone.recordType == nil)
        #expect(try isSilent(zone))
    }

    @Test func aSubscriptionOnTheMirrorsZoneOrWithNoNameIsRefused() {
        let wanted = [
            HouseholdCloudSubscription(id: "x", scope: .ownZone("com.apple.coredata.cloudkit.zone")),
            HouseholdCloudSubscription(id: "", scope: .sharedDatabase), HouseholdCloudSubscription(id: "", scope: .ownZone(Made.shelf))
        ]
        for each in wanted {
            #expect(throws: HouseholdCloudErrors.malformed) { try HouseholdCloudKitDatabase.subscription(each) }
        }
    }
}
