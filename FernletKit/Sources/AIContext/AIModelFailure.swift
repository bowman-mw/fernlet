import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

/// Why a Foundation Models call failed, reduced to the reasons Fernlet acts on, whichever error type
/// the system threw.
///
/// iOS 27 throws `LanguageModelError` where iOS 26 threw `LanguageModelSession.GenerationError`, which
/// is deprecated there. Code that matched only the old type let an iOS 27 context overflow reach the
/// person as the system's own technical text, and filed a refusal as a schema failure. This is the one
/// place that names either type: ``AIAuditOutcome/fromModelError(_:)`` and the importers' error mapping
/// (`RecipeWebImportError.forModelError(_:)`) both read it.
///
/// `LanguageModelError` exists only from the iOS 27 SDK (Swift 6.4) on, so its half is compiled only
/// there; a build with an older SDK recognizes the iOS 26 type alone.
public enum AIModelFailure: Sendable, Equatable, CaseIterable {
    /// The prompt and its answer did not fit the model's context window.
    case contextOverflow
    /// The model declined: its safety guardrails were triggered, or it refused to answer.
    case refused
    /// The system gave up waiting for the model. New in iOS 27; Fernlet's own limit is
    /// ``AIModelTimedOut``.
    case timedOut

    /// The reason `error` stands for, or `nil` when it is not a model error Fernlet tells apart.
    public static func reason(for error: Error) -> AIModelFailure? {
        currentReason(for: error) ?? legacyReason(for: error)
    }

    #if canImport(FoundationModels) && compiler(>=6.4)
    /// The reason an iOS 27 `LanguageModelError` stands for.
    private static func currentReason(for error: Error) -> AIModelFailure? {
        guard #available(iOS 27.0, macOS 27.0, visionOS 27.0, *),
              let failure = error as? LanguageModelError else { return nil }
        switch failure {
        case .contextSizeExceeded: return .contextOverflow
        case .guardrailViolation, .refusal: return .refused
        case .timeout: return .timedOut
        default: return nil
        }
    }
    #else
    /// The iOS 27 error type does not exist in this SDK, so nothing can be recognized as one.
    private static func currentReason(for error: Error) -> AIModelFailure? { nil }
    #endif

    #if canImport(FoundationModels)
    /// The reason an iOS 26 `LanguageModelSession.GenerationError` stands for.
    private static func legacyReason(for error: Error) -> AIModelFailure? {
        guard #available(iOS 26.0, macOS 26.0, visionOS 26.0, *),
              let failure = error as? LanguageModelSession.GenerationError else { return nil }
        switch failure {
        case .exceededContextWindowSize: return .contextOverflow
        case .guardrailViolation, .refusal: return .refused
        default: return nil
        }
    }
    #else
    /// Without Foundation Models there is no model error to recognize.
    private static func legacyReason(for error: Error) -> AIModelFailure? { nil }
    #endif
}
