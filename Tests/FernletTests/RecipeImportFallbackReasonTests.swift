import Foundation
import Testing
import AIContext
import AIProviders
import FernletDomainModel

/// A capability provider that names a fixed on-device availability, so a router can report WHY the
/// model cannot run without a real `SystemLanguageModel`.
private struct NamedAvailabilityProvider: AIDeviceCapabilityProviding {
    let onDeviceAvailability: OnDeviceModelAvailability
    var capability: AIDeviceCapability {
        AIDeviceCapability(onDeviceFoundationModels: onDeviceAvailability == .available)
    }
}

/// A recipe link that needs the on-device model says why it cannot be read (state-machine map
/// 2026-11-30, `ai-route-decision#0`).
///
/// Every non-budget gate fallback used to become `.modelUnavailable`, "On-device recipe extraction is
/// not available on this device.", so an eligible iPhone with Apple Intelligence turned off, a model
/// still downloading, or an app language the model lacks was told its device could not do it. The
/// owner's pick (2026-11-30): one line per reason; the device line only for an iPhone that cannot run
/// Apple Intelligence at all.
@MainActor
struct RecipeImportFallbackReasonTests {
    @Test func budgetFallbacksStayTransient() {
        for availability in [OnDeviceModelAvailability.available, .appleIntelligenceNotEnabled] {
            #expect(RecipeWebImportError.forFallback(.resting, availability: availability) == .aiBudgetExhausted)
            #expect(RecipeWebImportError.forFallback(.sleepy, availability: availability) == .aiBudgetExhausted)
        }
    }

    @Test func deviceIncapableNamesTheReasonThePersonCanActOn() {
        #expect(RecipeWebImportError.forFallback(.deviceIncapable, availability: .appleIntelligenceNotEnabled) == .appleIntelligenceOff)
        #expect(RecipeWebImportError.forFallback(.deviceIncapable, availability: .modelNotReady) == .modelNotReady)
        #expect(RecipeWebImportError.forFallback(.deviceIncapable, availability: .languageNotSupported) == .languageNotSupported)
    }

    @Test func onlyAnIneligibleOrUnnamedDeviceHearsTheDeviceLine() {
        #expect(RecipeWebImportError.forFallback(.deviceIncapable, availability: .deviceNotEligible) == .modelUnavailable)
        #expect(RecipeWebImportError.forFallback(.deviceIncapable, availability: .unavailable) == .modelUnavailable)
        #expect(RecipeWebImportError.forFallback(.allRungsExhausted, availability: .deviceNotEligible) == .modelUnavailable)
        #expect(RecipeWebImportError.forFallback(.contentRefusal, availability: .available) == .modelUnavailable)
    }

    /// The person's own AI switch reads like the `aiEnabled: false` path, never like a device fault.
    @Test func aiSwitchedOffReadsAsNoRecipeFound() {
        #expect(RecipeWebImportError.forFallback(.aiOff, availability: .available) == .noRecipeFound)
    }

    /// The three new reasons each say something different from the device line, and none of them
    /// blames the device.
    @Test func eachReasonHasItsOwnSentence() throws {
        let device = try #require(RecipeWebImportError.modelUnavailable.errorDescription)
        let reasons: [RecipeWebImportError] = [.appleIntelligenceOff, .modelNotReady, .languageNotSupported]
        let lines = try reasons.map { try #require($0.errorDescription) }
        #expect(Set(lines).count == 3)
        for line in lines {
            #expect(line != device)
            #expect(!line.contains("this device"))
        }
    }

    /// The gate hands the router's reason through without charging a call: the importer reads it
    /// after a `deviceIncapable` fallback.
    @Test func gateReportsTheOnDeviceReason() {
        final class CountingQuota: AICallQuotaStore, @unchecked Sendable {
            var charges = 0
            func currentQuota() -> AICallQuota { AICallQuota(dayKey: AICallQuota.dayKey(for: Date()), count: 0) }
            @discardableResult func recordCall() -> AICallQuota { charges += 1; return currentQuota() }
            func reset() {}
        }
        let quota = CountingQuota()
        let router = FernletModelRouter(capabilityProvider: NamedAvailabilityProvider(onDeviceAvailability: .modelNotReady))
        let gate = FernletAIGate(router: router, quotaStore: quota, intent: .ready)
        #expect(gate.onDeviceAvailability == .modelNotReady)
        #expect(gate.resolveRoute(tier: .standard, userInvoked: true) == .deterministicFallback(.deviceIncapable))
        #expect(quota.charges == 0)
    }
}
