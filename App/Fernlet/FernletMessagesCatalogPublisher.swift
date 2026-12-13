import FernletDomainModel
import FernletExchange
import FernletFoundation
import FoodCatalog
import Foundation

/// App-owned publisher for the extension's bounded picker catalog. It receives already-canonical
/// store values after a durable snapshot save; the extension never reaches back into a repository.
@MainActor
struct FernletMessagesCatalogPublisher {
    private let catalogStore: FernletMessagesCatalogFileStore?
    /// The finished workouts as last read. Every save publishes, and reading a workout's lines is the slow
    /// part, so one that hasn't changed isn't read again.
    private let finishedCache = FinishedCache()

    /// Each workout listed by the last publish, with the entry made from it (nil when it has no share).
    private final class FinishedCache {
        var entries: [UUID: (workout: Workout, dayKey: String, entry: FernletMessagesWorkoutCatalogEntry?)] = [:]
    }

    init(directory: URL? = nil) {
        if let directory {
            catalogStore = FernletMessagesCatalogFileStore(directory: directory)
        } else if let directory = FernletMessagesCatalogFileStore.productionDirectory() {
            catalogStore = FernletMessagesCatalogFileStore(directory: directory)
        } else {
            catalogStore = nil
        }
    }

    /// Publishes every recipe and plan the exchange rules accept, and leaves out — rather than
    /// failing on — any single one they refuse.
    ///
    /// Only a successful publish rewrites the catalog, and the catalog is the extension's whole view
    /// of the library. Until 2026-09-23 one refused item (a web-imported recipe with more than 24
    /// servings — the importers accept up to 100 — or a plan named past the 120-character card
    /// bound) threw out of the whole publish, so the extension kept a stale catalog, recipes since
    /// deleted included, or had none at all. The skips are counted into the audit log; they carry
    /// no content.
    func publish(from store: FernletStore) -> Bool {
        guard let catalogStore else { return false }
        do {
            let recipes = Self.recipeEntries(from: store)
            let workouts = workoutEntries(from: store)
            let skipped = recipes.skipped + workouts.skipped
            if skipped > 0 {
                FernletAuditLog.log("messagesCatalog.publish.skippedUnshareable", context: ["count": "\(skipped)"])
            }
            try catalogStore.write(Self.boundedCatalog(recipes: recipes.entries, workouts: workouts.entries))
            return true
        } catch {
            FernletAuditLog.log("messagesCatalog.publish.failed", context: ["errorType": "\(type(of: error))"])
            return false
        }
    }

    func clear() -> Bool {
        finishedCache.entries = [:]
        guard let catalogStore else { return false }
        return catalogStore.clear()
    }

    private static func recipeEntries(from store: FernletStore) -> (entries: [FernletMessagesRecipeCatalogEntry], skipped: Int) {
        var entries: [FernletMessagesRecipeCatalogEntry] = []
        var recipeIDs = Set<UUID>()
        var skipped = 0
        skipped += appendRecipes(store.recipes, from: store, into: &entries, recipeIDs: &recipeIDs)
        skipped += appendRecipes(store.savedRecipes, from: store, into: &entries, recipeIDs: &recipeIDs)
        return (entries, skipped)
    }

    /// Appends each shareable recipe until the catalog's recipe cap, and returns how many it had to
    /// leave out. Bounded by `recipes.count`, and stops at the cap.
    private static func appendRecipes(
        _ recipes: [RecipeDefinition],
        from store: FernletStore,
        into entries: inout [FernletMessagesRecipeCatalogEntry],
        recipeIDs: inout Set<UUID>
    ) -> Int {
        var skipped = 0
        for recipe in recipes {
            guard entries.count < FernletMessagesCatalogLimits.maxRecipes else { break }
            guard recipeIDs.insert(recipe.id).inserted else { continue }
            do {
                let packet = try store.recipeExchangePacket(for: recipe, includesNotes: true)
                entries.append(try FernletMessagesRecipeCatalogEntry(packet: packet))
            } catch {
                skipped += 1
            }
        }
        return skipped
    }

    /// The composer's workouts: the finished ones of the last two weeks, then the planned ones. A catalog
    /// over its byte limit loses the furthest planned ones first (``boundedCatalog(recipes:workouts:)``).
    private func workoutEntries(from store: FernletStore) -> (entries: [FernletMessagesWorkoutCatalogEntry], skipped: Int) {
        let todayKey = FernletDate.dayKey(for: Date())
        let finished = finishedEntries(from: store, todayKey: todayKey)
        let planned = Self.plannedEntries(from: store, startDayKey: todayKey,
                                          limit: FernletMessagesCatalogLimits.maxWorkouts - finished.entries.count)
        return (finished.entries + planned.entries, finished.skipped + planned.skipped)
    }

    /// Finished workouts from today and the 13 days before, newest first, as ``FinishedWorkoutShare``
    /// reads them: the lines with no words of the person's own, never a weight (those go from Move, where the
    /// person sees them). A run, a swim or an Apple Health import has no share and is not counted as skipped.
    private func finishedEntries(
        from store: FernletStore, todayKey: String
    ) -> (entries: [FernletMessagesWorkoutCatalogEntry], skipped: Int) {
        var entries: [FernletMessagesWorkoutCatalogEntry] = []
        var seen: [UUID: (workout: Workout, dayKey: String, entry: FernletMessagesWorkoutCatalogEntry?)] = [:]
        var skipped = 0
        for offset in 0..<FernletMessagesCatalogLimits.finishedWorkoutDays {
            guard entries.count < FernletMessagesCatalogLimits.maxFinishedWorkouts,
                  let dayKey = FernletStore.dayKey(startingOn: todayKey, offsetBy: -offset) else { break }
            for workout in store.loadDay(for: dayKey).workouts.sorted(by: { $0.completedAt > $1.completedAt }) {
                guard entries.count < FernletMessagesCatalogLimits.maxFinishedWorkouts else { break }
                do {
                    let entry = try finishedEntry(for: workout, on: dayKey)
                    seen[workout.id] = (workout, dayKey, entry)
                    if let entry { entries.append(entry) }
                } catch {
                    skipped += 1
                }
            }
        }
        finishedCache.entries = seen
        return (entries, skipped)
    }

    /// The entry for one finished workout, or nil when it has no share; the last publish's when the
    /// workout is the same.
    private func finishedEntry(for workout: Workout, on dayKey: String) throws -> FernletMessagesWorkoutCatalogEntry? {
        if let kept = finishedCache.entries[workout.id], kept.workout == workout, kept.dayKey == dayKey { return kept.entry }
        guard let share = FinishedWorkoutShare(workout), !share.knownIDs.isEmpty else { return nil }
        let packet = try share.packet(including: share.knownIDs, includesWeights: false)
        return try FernletMessagesWorkoutCatalogEntry(dayKey: dayKey, packet: packet, isFinished: true,
                                                      leavesLinesOut: share.knownIDs.count < share.lines.count)
    }

    /// Planned workouts from `startDayKey` on, `limit` at most, their notes included and no weights.
    private static func plannedEntries(
        from store: FernletStore, startDayKey: String, limit: Int
    ) -> (entries: [FernletMessagesWorkoutCatalogEntry], skipped: Int) {
        var entries: [FernletMessagesWorkoutCatalogEntry] = []
        var skipped = 0
        for offset in 0..<FernletMessagesCatalogLimits.maxWorkoutDays {
            guard entries.count < limit,
                  let dayKey = FernletStore.dayKey(startingOn: startDayKey, offsetBy: offset) else { break }
            for workout in store.loadDay(for: dayKey).plannedWorkouts {
                guard entries.count < limit else { break }
                do {
                    let plan = ExchangeWorkoutPlanBuilder.oneDayPlan(from: workout, dayKey: dayKey)
                    let packet = try WorkoutPlanExchangePacket(plan: plan)
                    entries.append(try FernletMessagesWorkoutCatalogEntry(dayKey: dayKey, packet: packet))
                } catch {
                    skipped += 1
                }
            }
        }
        return (entries, skipped)
    }

    /// The catalog that fits its byte limit. The recipes other recipes use go first (each recipe still
    /// sends whole), then the furthest workouts, then the last recipes.
    private static func boundedCatalog(
        recipes: [FernletMessagesRecipeCatalogEntry],
        workouts: [FernletMessagesWorkoutCatalogEntry]
    ) throws -> FernletMessagesCatalog {
        var remainingRecipes = recipes
        var remainingWorkouts = workouts
        for _ in 0...(FernletMessagesCatalogLimits.maxRecipes + FernletMessagesCatalogLimits.maxWorkouts) {
            let catalog = try FernletMessagesCatalog(recipes: remainingRecipes, workouts: remainingWorkouts)
            do {
                _ = try catalog.encodedData()
                return catalog
            } catch ExchangePacketError.tooLarge {
                if remainingRecipes.contains(where: { $0.packet.usedRecipes != nil }) {
                    remainingRecipes = try remainingRecipes.map {
                        try FernletMessagesRecipeCatalogEntry(packet: $0.packet.withoutUsedRecipes())
                    }
                } else if !remainingWorkouts.isEmpty {
                    remainingWorkouts.removeLast()
                } else if !remainingRecipes.isEmpty {
                    remainingRecipes.removeLast()
                } else {
                    throw ExchangePacketError.tooLarge
                }
            }
        }
        throw ExchangePacketError.tooLarge
    }
}
