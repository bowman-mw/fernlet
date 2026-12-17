// BookItemCodecTests.swift
// FernletTests
//
// Two devices, Steps 2 and 3 (two-device build design, Section D2b): the pure codec between the record's
// five book slices (recipes, foods, goals, friends, settings) and one JSON item per recipe, food, goal,
// friend (two items) and setting. Dates here are whole seconds: the row coders write ISO-8601 without
// fractions, so a date with a fraction would not come back equal.

import Testing
import Foundation
@testable import CloudKitSync
import LocalPersistence
import FernletDomainModel
import FernletFoundation

struct BookItemCodecTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - Settings

    /// The four one-time markers a decode always leaves `true`, so no JSON can hold them at anything else.
    private let alwaysTrueMarkers: Set<String> = [
        "didMigrateMilestonesFirstAidWidgets", "didMigrateMealPhotosWidget", "didMigrateSillyStatsWidget",
        "didMigrateCompanionNameToSprout"
    ]

    @Test func everySettingsKeySurvivesItemsThenApplying() throws {
        let fresh = try object(FernletSettings())
        var json = fresh
        json.merge(try everyKeyOverlay(fresh)) { _, new in new }
        let settings = try decodeSettings(json)
        let expected = try object(settings)
        // Every key the decoder knows holds a value other than a fresh install's: a key added later
        // fails here until this test sets it, and then rides the round trip below.
        for key in BookItemCodec.knownSettingKeys.subtracting(alwaysTrueMarkers).sorted() {
            #expect(expected[key] != nil, "\(key) is not set by this test")
            #expect(expected[key] != fresh[key], "\(key) is still at its default in this test")
        }
        var database = LocalFernletDatabase()
        database.settings = settings
        let items = try BookItemCodec.items(of: database)
        let applied = BookItemCodec.applying(items, to: LocalFernletDatabase())
        #expect(applied.unreadable.isEmpty)
        #expect(try object(applied.database.settings) == expected)
        #expect(try BookItemCodec.items(of: applied.database) == items, "the same settings give the same bytes")
    }

    @Test func theKeyProbeFindsEveryKeyTheEncoderWrites() throws {
        let fresh = try object(FernletSettings())
        var json = fresh
        json.merge(try everyKeyOverlay(fresh)) { _, new in new }
        let written = Set(try object(try decodeSettings(json)).keys)
        #expect(written.isSubset(of: BookItemCodec.knownSettingKeys))
        #expect(BookItemCodec.knownSettingKeys.isSubset(of: written), "a key no full encode writes")
        #expect(Set(fresh.keys).isSubset(of: BookItemCodec.knownSettingKeys))
        #expect(SettingsKeyProbe.probe().finished, "a strict read stops the decoder, and the keys after it are missed")
    }

    @Test func aSettingBackAtItsDefaultStillChangesItsItem() throws {
        var database = LocalFernletDatabase()
        database.settings.memoryExtractionEnabled = false
        database.settings.calorieTargetOverride = 2_000
        let before = try BookItemCodec.items(of: database)
        database.settings.memoryExtractionEnabled = true
        database.settings.calorieTargetOverride = nil
        let after = try BookItemCodec.items(of: database)
        for key in ["setting:memoryExtractionEnabled", "setting:calorieTargetOverride"] {
            #expect(before[key] != nil && before[key] != BookItemCodec.removedValue)
            #expect(after[key] == BookItemCodec.removedValue, "\(key) went back to absent: a null item, not a missing one")
        }
    }

    @Test func anAbsentSettingRoundTripsAsAbsent() throws {
        let items = try BookItemCodec.items(of: LocalFernletDatabase())
        #expect(items["setting:calorieTargetOverride"] == BookItemCodec.removedValue)
        #expect(items["setting:workoutInjuryAreas"] == BookItemCodec.removedValue)
        let applied = BookItemCodec.applying(items, to: LocalFernletDatabase())
        let json = try object(applied.database.settings)
        #expect(json["calorieTargetOverride"] == nil)
        #expect(json["workoutInjuryAreas"] == nil)
        #expect(json == (try object(FernletSettings())))
    }

    @Test func mapsWhoseDefaultIsEmptyAreOneItemPerEntry() throws {
        var phone = LocalFernletDatabase()
        phone.settings.sickDays = ["2026-11-01": true, "2026-11-02": true]
        let phoneItems = try BookItemCodec.items(of: phone)
        #expect(phoneItems["setting:sickDays"] == nil)
        #expect(phoneItems["setting:sickDays/2026-11-01"] != nil)
        #expect(Set(BookItemCodec.expandedSettingMaps) == Set(try object(FernletSettings()).filter {
            if case .object(let entries) = $0.value { return entries.isEmpty } else { return false }
        }.keys), "the expanded maps are exactly the settings whose default is {}")
        var ipad = LocalFernletDatabase()
        ipad.settings.sickDays = ["2026-11-03": true]
        var rows = phoneItems
        rows["setting:sickDays/2026-11-03"] = try BookItemCodec.items(of: ipad)["setting:sickDays/2026-11-03"]
        rows["setting:sickDays/2026-11-01"] = BookItemCodec.removedValue
        let applied = BookItemCodec.applying(rows, to: LocalFernletDatabase())
        #expect(applied.database.settings.sickDays == ["2026-11-02": true, "2026-11-03": true])
    }

    @Test func settingRowsOfAFutureBuildSurviveAndBreakNothing() throws {
        var rows = try BookItemCodec.items(of: LocalFernletDatabase())
        rows["setting:futureFlag"] = Data(#"{"f":1,"v":true}"#.utf8)
        rows["setting:futureMap/first"] = Data(#"{"f":1,"v":1}"#.utf8)
        rows["setting:showCalories"] = Data(#"{"f":1,"v":true}"#.utf8)
        let applied = BookItemCodec.applying(rows, to: LocalFernletDatabase())
        #expect(applied.unreadable.isEmpty)
        #expect(applied.database.settings.showCalories)
        #expect(applied.database.settings.parkedUnknownKeys["futureFlag"] == .bool(true))
        #expect(applied.database.settings.parkedUnknownKeys["futureMap"] == .object(["first": .integer(1)]))
        let again = try BookItemCodec.items(of: applied.database)
        #expect(again["setting:futureFlag"] == rows["setting:futureFlag"], "a parked key goes back out unchanged")
    }

    @Test func aSettingRowThatBreaksTheDecodeIsReportedAndTheRestKept() throws {
        var rows = try BookItemCodec.items(of: LocalFernletDatabase())
        rows["setting:bottleOz"] = Data(#"{"f":1,"v":"lots"}"#.utf8)
        rows["setting:showCalories"] = Data(#"{"f":1,"v":true}"#.utf8)
        let applied = BookItemCodec.applying(rows, to: LocalFernletDatabase())
        #expect(applied.unreadable == ["setting:bottleOz"])
        #expect(applied.database.settings.showCalories)
        #expect(applied.database.settings.bottleOz == FernletSettings().bottleOz)
    }

    @Test func settingsComeFromRowsNotFromTheRecordsCopy() throws {
        var record = LocalFernletDatabase()
        record.settings.showCalories = true
        let applied = BookItemCodec.applying([:], to: record)
        #expect(applied.database.settings.showCalories == false)
    }

    // MARK: - Lists

    @Test func recipesFoodsAndGoalsRoundTrip() throws {
        var database = LocalFernletDatabase()
        database.recipes = [recipe("Chili", created: 30), recipe("Soup", created: 10)]
        database.foodItems = [food("Oats"), food("Chili", source: .recipe, id: database.recipes[0].id)]
        database.goals = [FitnessGoal(type: .strength, goal: "Lift", timeframe: "12 weeks", metric: "kg")]
        let items = try BookItemCodec.items(of: database)
        #expect(items.keys.filter { BookItemCodec.kind(of: $0) != .setting }.count == 5)
        #expect(items["recipe:\(database.recipes[0].id.uuidString)"] != nil)
        let applied = BookItemCodec.applying(items, to: database)
        #expect(applied.unreadable.isEmpty)
        #expect(applied.database.recipes == database.recipes)
        #expect(applied.database.foodItems == database.foodItems)
        #expect(applied.database.goals == database.goals)
    }

    @Test func twoElementsWithOneIdGiveTheFirstsItem() throws {
        let id = UUID()
        var database = LocalFernletDatabase()
        database.recipes = [recipe("First", created: 0, id: id), recipe("Second", created: 0, id: id)]
        let applied = BookItemCodec.applying(try BookItemCodec.items(of: database), to: database)
        #expect(applied.database.recipes.map(\.name) == ["First"])
    }

    @Test func orderFollowsTheCopyWithNewRecipesFirstAndOthersLast() throws {
        let r1 = recipe("One", created: 50), r2 = recipe("Two", created: 40)
        let newer = recipe("Newer", created: 300), older = recipe("Older", created: 100)
        let gone = recipe("Gone", created: 60)
        let f1 = food("Oats"), fNew = food("Rice")
        let a = friend("Ana", key: 1), b = friend("Ben", key: 2, accepted: 20), c = friend("Cy", key: 3, accepted: 10)
        var copy = LocalFernletDatabase()
        copy.recipes = [r1, gone, r2]
        copy.foodItems = [f1]
        copy.trustedProximityPeers = [a]
        var now = LocalFernletDatabase()
        now.recipes = [older, r2, newer, r1]
        now.foodItems = [fNew, f1]
        now.trustedProximityPeers = [b, a, c]
        let applied = BookItemCodec.applying(try BookItemCodec.items(of: now), to: copy)
        #expect(applied.database.recipes.map(\.name) == ["Newer", "Older", "One", "Two"])
        #expect(applied.database.foodItems.map(\.name) == ["Oats", "Rice"])
        #expect(applied.database.trustedProximityPeers.map(\.displayName) == ["Ana", "Cy", "Ben"])
    }

    // MARK: - Friends

    @Test func aFriendIsTwoItemsAndTheBlockIsItsOwn() throws {
        let blocked = friend("Ana", key: 1, blockedAt: t0 + 500)
        var database = LocalFernletDatabase()
        database.trustedProximityPeers = [blocked]
        let items = try BookItemCodec.items(of: database)
        let id = BookItemCodec.friendID(blocked.signingPublicKey)
        let record = try #require(items["friend:\(id)"])
        let safety = try #require(items["friendSafety:\(id)"])
        #expect(!String(decoding: record, as: UTF8.self).contains("blockedAt"))
        #expect(String(decoding: safety, as: UTF8.self).contains("blockedAt"))
        // The other device saw Ana later, from a copy without the block: its friend row is newer.
        var seenLater = friend("Ana", key: 1)
        seenLater.lastSeenAt = t0 + 900
        var other = LocalFernletDatabase()
        other.trustedProximityPeers = [seenLater]
        var rows = items
        rows["friend:\(id)"] = try BookItemCodec.items(of: other)["friend:\(id)"]
        let applied = BookItemCodec.applying(rows, to: LocalFernletDatabase())
        let served = try #require(applied.database.trustedProximityPeers.first)
        #expect(served.lastSeenAt == t0 + 900)
        #expect(served.blockedAt == t0 + 500, "a last-seen from the other device never lifts a block")
    }

    @Test func aRemovedFriendIsANullRowAndMayComeBack() throws {
        let ana = friend("Ana", key: 1)
        var database = LocalFernletDatabase()
        database.trustedProximityPeers = [ana]
        let id = BookItemCodec.friendID(ana.signingPublicKey)
        var rows = try BookItemCodec.items(of: database)
        rows["friend:\(id)"] = BookItemCodec.removedValue
        rows["friendSafety:\(id)"] = BookItemCodec.removedValue
        let removed = BookItemCodec.applying(rows, to: database)
        #expect(removed.database.trustedProximityPeers.isEmpty)
        #expect(removed.unreadable.isEmpty)
        #expect(!BookItemCodec.hasPermanentTombstone(.friend) && !BookItemCodec.hasPermanentTombstone(.friendSafety))
        let metAgain = BookItemCodec.applying(try BookItemCodec.items(of: database), to: LocalFernletDatabase())
        #expect(metAgain.database.trustedProximityPeers == [ana])
    }

    @Test func aMissingOrUnreadableSafetyRowKeepsTheCopysBlock() throws {
        let blocked = friend("Ana", key: 1, blockedAt: t0 + 500)
        var copy = LocalFernletDatabase()
        copy.trustedProximityPeers = [blocked]
        let id = BookItemCodec.friendID(blocked.signingPublicKey)
        var rows = try BookItemCodec.items(of: copy)
        rows["friendSafety:\(id)"] = nil
        #expect(BookItemCodec.applying(rows, to: copy).database.trustedProximityPeers.first?.blockedAt == t0 + 500)
        rows["friendSafety:\(id)"] = Data("not json".utf8)
        let unreadable = BookItemCodec.applying(rows, to: copy)
        #expect(unreadable.database.trustedProximityPeers.first?.blockedAt == t0 + 500)
        #expect(unreadable.unreadable == ["friendSafety:\(id)"])
        rows["friendSafety:\(id)"] = BookItemCodec.removedValue
        #expect(BookItemCodec.applying(rows, to: copy).database.trustedProximityPeers.first?.blockedAt == nil,
                "an explicit removal of the safety item is an unblock")
    }

    // MARK: - Unreadable rows

    @Test func anUnreadableRowIsReportedAndSkipped() throws {
        let kept = recipe("Kept", created: 0), wrongID = recipe("Wrong", created: 0)
        let ana = friend("Ana", key: 1)
        var database = LocalFernletDatabase()
        database.recipes = [kept]
        database.trustedProximityPeers = [ana]
        let friendID = BookItemCodec.friendID(ana.signingPublicKey)
        var rows = try BookItemCodec.items(of: database)
        let garbage = "recipe:\(UUID().uuidString)", mismatched = "recipe:\(UUID().uuidString)"
        let nulled = "recipe:\(UUID().uuidString)"
        rows[garbage] = Data("{".utf8)
        rows[mismatched] = try BookItemCodec.payload(wrongID, encoder: RowPayloadCoders.makeEncoder())
        rows["recipe:not-a-uuid"] = rows[mismatched]
        rows[nulled] = BookItemCodec.removedValue
        rows["friend:\(friendID)"] = Data(#"{"f":1,"v":{"displayName":"Ana"}}"#.utf8)
        rows["future:thing"] = Data(#"{"f":1,"v":1}"#.utf8)
        let applied = BookItemCodec.applying(rows, to: database)
        #expect(applied.database.recipes == [kept])
        #expect(applied.database.trustedProximityPeers.isEmpty)
        #expect(applied.unreadable == [
            garbage, mismatched, "recipe:not-a-uuid", nulled,
            "friend:\(friendID)", "friendSafety:\(friendID)", "future:thing"
        ])
    }

    @Test func aNewerPayloadFormatIsUnreadableNeverDecoded() throws {
        let chili = recipe("Chili", created: 0)
        let payload = try BookItemCodec.payload(chili, encoder: RowPayloadCoders.makeEncoder())
        let text = String(decoding: payload, as: UTF8.self)
        #expect(text.hasPrefix(#"{"f":1,"v":"#))
        let newer = Data(text.replacingOccurrences(of: #"{"f":1,"#, with: #"{"f":2,"#).utf8)
        let key = "recipe:\(chili.id.uuidString)"
        let applied = BookItemCodec.applying([key: newer], to: LocalFernletDatabase())
        #expect(applied.database.recipes.isEmpty)
        #expect(applied.unreadable == [key])
        guard case .unreadable = BookItemCodec.decode(RecipeDefinition.self, from: newer) else {
            Issue.record("a format-2 payload decoded as format 1")
            return
        }
        guard case .unreadable = BookItemCodec.decode(JSONValue.self, from: Data(#"{"f":1}"#.utf8)) else {
            Issue.record("a payload without a value read as a removal")
            return
        }
        guard case .removed = BookItemCodec.decode(JSONValue.self, from: BookItemCodec.removedValue) else {
            Issue.record("the removed value is not a removal")
            return
        }
    }

    // MARK: - Adoption

    @Test func adoptionCandidatesCarryTheItemsOwnDates() throws {
        let stamp = t0 + 1_000
        var database = LocalFernletDatabase()
        database.recipes = [recipe("Chili", created: 10, updated: 50)]
        database.foodItems = [food("Oats")]
        database.goals = [FitnessGoal(type: .strength, goal: "Lift", timeframe: "", metric: "")]
        let ana = friend("Ana", key: 1)
        var ben = friend("Ben", key: 2, blockedAt: t0 + 500)
        ben.reportedAt = t0 + 400
        database.trustedProximityPeers = [ana, ben]
        database.settings.showCalories = true
        database.settings.sickDays = ["2026-11-02": true]
        let candidates = try BookItemCodec.adoptionCandidates(from: database, recordStamp: stamp)
        let items = try BookItemCodec.items(of: database)
        for (key, candidate) in candidates { #expect(candidate.payload == items[key], "\(key)'s payload") }
        func check(_ key: String, _ at: Date, _ replaceOlder: Bool) {
            #expect(candidates[key]?.at == at, "\(key)'s date")
            #expect(candidates[key]?.replaceOlder == replaceOlder, "\(key) replaces older")
        }
        check("recipe:\(database.recipes[0].id.uuidString)", t0 + 50, true)
        check("food:\(database.foodItems[0].id.uuidString)", stamp, false)
        check("goal:\(database.goals[0].id.uuidString)", stamp, false)
        check("friend:\(BookItemCodec.friendID(ana.signingPublicKey))", t0 + 60, true)
        check("friendSafety:\(BookItemCodec.friendID(ana.signingPublicKey))", stamp, false)
        check("friendSafety:\(BookItemCodec.friendID(ben.signingPublicKey))", t0 + 500, true)
        check("setting:showCalories", stamp, false)
        check("setting:sickDays/2026-11-02", stamp, false)
        #expect(candidates["setting:bottleOz"] == nil, "a default setting never beats another device's choice")
        #expect(candidates["setting:calorieTargetOverride"] == nil)
        #expect(candidates.keys.filter { BookItemCodec.kind(of: $0) == .setting }.count == 2)
    }

    // MARK: - Background changes

    @Test func onlyUnmovedRecipesAndRecipeFoodsAreBackgroundChanges() throws {
        let encoder = RowPayloadCoders.makeEncoder()
        let chili = recipe("Chili", created: 0, updated: 100)
        var rewritten = chili
        rewritten.notes = "Steps copied from a deleted recipe"
        var edited = rewritten
        edited.updatedAt = t0 + 200
        let key = "recipe:\(chili.id.uuidString)"
        let old = try BookItemCodec.payload(chili, encoder: encoder)
        #expect(BookItemCodec.isBackgroundChange(key: key, old: old, new: try BookItemCodec.payload(rewritten, encoder: encoder)))
        #expect(!BookItemCodec.isBackgroundChange(key: key, old: old, new: try BookItemCodec.payload(edited, encoder: encoder)))
        let recipeFood = food("Chili", source: .recipe, id: chili.id)
        var rebuilt = recipeFood
        rebuilt.servingSize = 4
        let foodKey = "food:\(chili.id.uuidString)"
        let oldFood = try BookItemCodec.payload(recipeFood, encoder: encoder)
        #expect(BookItemCodec.isBackgroundChange(key: foodKey, old: oldFood, new: try BookItemCodec.payload(rebuilt, encoder: encoder)))
        #expect(BookItemCodec.isBackgroundChange(
            key: foodKey, old: oldFood, new: try BookItemCodec.payload(RecipeFoodSync.frozen(recipeFood), encoder: encoder)))
        #expect(BookItemCodec.isBackgroundChange(key: foodKey, old: Data(), new: oldFood), "a new recipe food")
        var oats = food("Oats")
        let oldOats = try BookItemCodec.payload(oats, encoder: encoder)
        oats.servingSize = 50
        #expect(!BookItemCodec.isBackgroundChange(key: "food:\(oats.id.uuidString)", old: oldOats, new: try BookItemCodec.payload(oats, encoder: encoder)))
        #expect(!BookItemCodec.isBackgroundChange(key: "setting:showCalories", old: Data(), new: BookItemCodec.removedValue))
        #expect(!BookItemCodec.isBackgroundChange(key: key, old: Data("{".utf8), new: old))
    }

    // MARK: - Keys and the record marker

    @Test func keysKindsAndTheRemovedValue() throws {
        #expect(BookItemCodec.kind(of: "recipe:ABC") == .recipe)
        #expect(BookItemCodec.kind(of: "friendSafety:x") == .friendSafety)
        #expect(BookItemCodec.kind(of: "setting:sickDays/2026-11-01") == .setting)
        #expect(BookItemCodec.kind(of: "tombstone:recipe:ABC") == nil)
        #expect(BookItemCodec.kind(of: "nokey") == nil)
        #expect(BookItemCodec.hasPermanentTombstone(.recipe) && BookItemCodec.hasPermanentTombstone(.food)
                && BookItemCodec.hasPermanentTombstone(.goal) && !BookItemCodec.hasPermanentTombstone(.setting))
        #expect(BookItemCodec.friendID(Data([0xFB, 0xFF])) == "-_8", "base64url without padding")
        let encodedNull = try RowPayloadCoders.makeEncoder().encode(BookItemCodec.Envelope<JSONValue>(value: nil))
        #expect(BookItemCodec.removedValue == encodedNull)
        #expect(String(decoding: BookItemCodec.removedValue, as: UTF8.self) == #"{"f":1,"v":null}"#)
    }

    @Test func theRecordMarkerDecodesTolerantlyAndIsContent() throws {
        let decoder = RowPayloadCoders.makeDecoder(), encoder = RowPayloadCoders.makeEncoder()
        #expect(try decoder.decode(LocalFernletDatabase.self, from: Data("{}".utf8)).bookItemsInRows == 0)
        let plain = LocalFernletDatabase()
        var marked = plain
        marked.bookItemsInRows = 1
        let data = try encoder.encode(marked)
        #expect(String(decoding: data, as: UTF8.self).contains(#""bookItemsInRows":1"#))
        #expect(try decoder.decode(LocalFernletDatabase.self, from: data).bookItemsInRows == 1)
        #expect(plain.hasSameContent(as: plain))
        #expect(!marked.hasSameContent(as: plain), "the marker is part of the content")
        let merged = try BlobThreeWayMerge.merged(base: plain, mine: marked, theirs: plain)
        #expect(merged.bookItemsInRows == 0, "the merge leaves the marker as stored")
    }

    // MARK: - Helpers

    private func recipe(_ name: String, created: TimeInterval, updated: TimeInterval? = nil, id: UUID = UUID()) -> RecipeDefinition {
        RecipeDefinition(
            id: id, name: name, servings: 2, ingredients: [], source: "manual",
            createdAt: t0 + created, updatedAt: t0 + (updated ?? created))
    }

    private func food(_ name: String, source: FoodItemSource = .manual, id: UUID = UUID()) -> FoodItem {
        FoodItem(
            id: id, name: name, servingSize: 100, servingUnit: "g", macros: Macros(protein: 1, carbs: 2, fat: 3),
            micronutrients: Micronutrients(), category: "custom", source: source, tags: [])
    }

    private func friend(_ name: String, key: UInt8, accepted: TimeInterval = 0, blockedAt: Date? = nil) -> ProximityTrustedPeerRecord {
        ProximityTrustedPeerRecord(
            displayName: name, fingerprint: "fp-\(name)", signingPublicKey: Data([key, 0xFB, 0xFF]),
            keyAgreementPublicKey: Data([key, 1]), mode: .friend,
            firstAcceptedAt: t0 + accepted, lastSeenAt: t0 + 60, blockedAt: blockedAt)
    }

    private func object(_ settings: FernletSettings) throws -> [String: JSONValue] {
        try BookItemCodec.settingsObject(settings, encoder: RowPayloadCoders.makeEncoder())
    }

    private func decodeSettings(_ json: [String: JSONValue]) throws -> FernletSettings {
        try RowPayloadCoders.makeDecoder().decode(
            FernletSettings.self, from: try RowPayloadCoders.makeEncoder().encode(json))
    }

    private func json<Value: Encodable>(_ value: Value) throws -> JSONValue {
        try RowPayloadCoders.makeDecoder().decode(JSONValue.self, from: try RowPayloadCoders.makeEncoder().encode(value))
    }

    /// A case of `value`'s enum other than `value`, as its JSON token.
    private func other<Case: CaseIterable & RawRepresentable & Equatable>(_ value: Case) throws -> JSONValue
    where Case.RawValue == String {
        .string(try #require(Case.allCases.first { $0 != value }).rawValue)
    }

    /// `fresh`'s object at `key` with `field` set to `value`.
    private func changed(_ fresh: [String: JSONValue], _ key: String, _ field: String, _ value: JSONValue) throws -> JSONValue {
        guard case .object(var fields)? = fresh[key] else { throw CocoaError(.coderValueNotFound) }
        fields[field] = value
        return .object(fields)
    }

    /// A value other than a fresh install's for every settings key (but the four markers).
    private func everyKeyOverlay(_ fresh: [String: JSONValue]) throws -> [String: JSONValue] {
        let date = JSONValue.string("2027-01-15T08:00:00Z")
        guard case .array(let locations)? = fresh["workoutLocations"], case .object(var gym)? = locations.first,
              case .string(let gymID)? = gym["id"] else { throw CocoaError(.coderValueNotFound) }
        gym["name"] = .string("Home gym")
        var calendar = BodybuildingCalendarSettings()
        calendar.bathroomTileSeeded = true
        let muscle = try #require(MuscleGroup.allCases.first)
        var overlay: [String: JSONValue] = [
            "bottleOz": .integer(32), "hydrationTarget": .integer(6), "showDeveloperNotes": .bool(true),
            "connectionInspectorMode": try other(ConnectionInspectorMode.live),
            "unknownConnectionInspectorModeToken": .string("futureMode"),
            "companionAppearance": try changed(fresh, "companionAppearance", "bodyStyle", try other(CompanionBodyStyle.circle)),
            "equippedItemIDsBySlot": .object(["hat": .string(UUID().uuidString)]),
            "lastWornAtByItemID": .object(["starter.cap": date]),
            "localDesignerID": .string(UUID().uuidString), "ownedDesignerIDs": .array([.string(UUID().uuidString)]),
            "knownDesignerNames": .object([UUID().uuidString: .string("Ana")]),
            "selectedGoal": try other(GoalType.wellness), "unknownSelectedGoalToken": .string("futureGoal"),
            "sickDays": .object(["2026-11-02": .bool(true)]), "intentDismissedDays": .object(["2026-11-03": .bool(true)]),
            "nutrientBubbleDismissedUntil": .object(["iron": date]),
            "aiStatus": try other(AIStatus.off), "unknownAIStatusToken": .string("futureStatus"),
            "webNutritionLookupEnabled": .bool(true), "webNutritionLookupConsent": try other(WebNutritionLookupConsent.undecided),
            "unknownWebNutritionLookupConsentToken": .string("futureConsent"),
            "weatherPromptsEnabled": .bool(true), "showCalories": .bool(true), "hasCompletedOnboarding": .bool(true),
            "periodTrackingVisible": .bool(false), "didMigratePeriodVisibility": .bool(true),
            "intimacyTrackingVisible": .bool(false), "hidePredictions": .bool(true), "hideFertileWindow": .bool(true),
            "periodAwareScoringEnabled": .bool(true), "periodContextPrimerSeen": .bool(true),
            "stressAwarenessEnabled": .bool(true), "gentleRemindersEnabled": .bool(false),
            "userProfile": try changed(fresh, "userProfile", "age", .integer(41)),
            "nutritionPreferences": try changed(fresh, "nutritionPreferences", "dietaryPattern", try other(DietaryPattern.balanced)),
            "calorieTargetOverride": .integer(2_100), "proteinTargetOverride": .integer(140), "fatTargetOverride": .integer(70),
            "weightManagementDeficitPercent": .integer(15)
        ]
        overlay.merge(try everyKeyOverlayPartTwo(fresh, gym: .object(gym), gymID: gymID, calendar: calendar, muscle: muscle)) { _, new in new }
        return overlay
    }

    /// The second half of ``everyKeyOverlay(_:)``: home layout, nearby, workout and memory keys.
    private func everyKeyOverlayPartTwo(
        _ fresh: [String: JSONValue], gym: JSONValue, gymID: String, calendar: BodybuildingCalendarSettings, muscle: MuscleGroup
    ) throws -> [String: JSONValue] {
        guard case .array(let quickLog)? = fresh["quickLogItems"], case .array(let widgets)? = fresh["homeWidgets"] else {
            throw CocoaError(.coderValueNotFound)
        }
        return [
            "quickLogItems": .array(quickLog.reversed()), "unknownQuickLogTokens": .array([.string("futureShortcut")]),
            "homeWidgets": .array(widgets.reversed()), "unknownHomeWidgetTokens": .array([.string("futureWidget")]),
            "personalCareTasks": try json([PersonalCareTask(id: "stretch", label: "Stretch", systemImage: "figure.walk", group: "Evening")]),
            "proximityDisplayName": .string("Mika"), "showProximityDebugTools": .bool(true),
            "allowNearbyRecipeShares": .bool(false), "recipeShareIncludesNotes": .bool(false),
            "recipeShareIncludesPicture": .bool(false), "allowNearbyClothingShares": .bool(false),
            "allowConnectByTapping": .bool(false), "advertiseNameToEveryoneNearby": .bool(true),
            "allowNearbyHearts": .bool(true), "heartsAwayDelivery": .bool(true), "allowNearbyPresence": .bool(true),
            "allowNearbyFriendState": .bool(true), "hasPromptedForPresence": .bool(true),
            "shopLastPublishedDayKey": .string("2026-11-04"), "companionName": .string("Pip"),
            "workoutProfile": try changed(fresh, "workoutProfile", "sport", .string("climbing")),
            "workoutInjuryAreas": .object(["neck": .string("mild")]),
            "unknownWorkoutInjuryAreaTokens": .object(["futureArea": .string("mild")]),
            "workoutInjuryEasing": .object(["neck": .string("2026-11-20")]),
            "workoutLocations": .array([gym]),
            "workoutLocationWeights": .object([gymID: .object(["unit": .string("kg"), "dumbbells": .array([.integer(10)])])]),
            "activeWorkoutLocationID": .string(gymID), "workoutProgression": .object(["Squat": .integer(3)]),
            "customExercises": try json([ExerciseTarget(name: "Sled push", primaryMuscles: [muscle])]),
            "workoutHiddenExercises": .array([.string("Burpee")]),
            "workoutExerciseAlternates": .object(["Bench press": .string("Push-up")]),
            "workoutSessionLength": try other(WorkoutSessionLength.noLimit), "unknownWorkoutSessionLengthToken": .string("futureLength"),
            "workoutWarmUp": try other(WorkoutWarmUpMode.full), "unknownWorkoutWarmUpToken": .string("futureWarmUp"),
            "workoutCoolDown": try other(WorkoutCoolDownMode.full), "unknownWorkoutCoolDownToken": .string("futureCoolDown"),
            "workoutPoolLength": try other(PoolLength.defaultLength), "unknownWorkoutPoolLengthToken": .string("futurePool"),
            "coachExchangeEnabled": .bool(true), "trainerExportIncludesGoal": .bool(true),
            "trainerExportIncludesHydration": .bool(true), "trainerExportIncludesSleep": .bool(true),
            "trainerExportIncludesSickness": .bool(true), "trainerExportIncludesWellbeing": .bool(true),
            "workoutWarmUpSets": .bool(true), "workoutShareIncludesWeights": .bool(true), "workoutStrengthFocus": try other(WorkoutStrengthFocus.both),
            "unknownWorkoutStrengthFocusToken": .string("futureFocus"), "workoutFoodAware": .bool(false),
            "bodyProfileSaved": .bool(true), "bodybuildingCalendar": try json(calendar),
            "memoryExtractionEnabled": .bool(false), "tierTwoLearnFrom": .string("2026-10-01")
        ]
    }
}
