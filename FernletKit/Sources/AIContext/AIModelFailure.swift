import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

/// Why a Foundation Models call failed, reduced to the reasons Fernlet acts on.
///
/// The system throws `LanguageModelError` (iOS 27, Fernlet's minimum). This is the one place that names
/// it: ``AIAuditOutcome/fromModelError(_:)`` and the importers' error mapping
/// (`RecipeWebImportError.forModelError(_:)`) both read it, so an overflow never reaches the person as the
/// system's own technical text and a refusal is never filed as a schema failure. iOS 26's
/// `LanguageModelSession.GenerationError` is deprecated and no longer read.
public enum AIModelFailure: Sendable, Equatable, CaseIterable {
    /// The prompt and its answer did not fit the model's context window.
    case contextOverflow
    /// The model declined: its safety guardrails were triggered, or it refused to answer.
    case refused
    /// The system gave up waiting for the model. Fernlet's own limit is ``AIModelTimedOut``.
    case timedOut

    #if canImport(FoundationModels)
    /// The reason `error` stands for, or `nil` when it is not a model error Fernlet tells apart.
    public static func reason(for error: Error) -> AIModelFailure? {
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
    /// Without Foundation Models there is no model error to recognize.
    public static func reason(for error: Error) -> AIModelFailure? { nil }
    #endif
}
