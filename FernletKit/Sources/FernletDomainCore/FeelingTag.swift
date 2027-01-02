// FeelingTag.swift
// FernletDomainCore
//
// The six moods' tokens. Their labels stay in FernletDomainModel (`WellbeingModels.swift`), beside its string catalog.

import Foundation

/// The six-step mood tag on a journal entry (bright … hard).
///
/// Also the memory category for `MemoryNote`'s journal capture; unknown tags from newer builds
/// freeze to `.neutral` and park.
public nonisolated enum FeelingTag: String, Codable, CaseIterable, Identifiable, Sendable {
    case bright, good, neutral, quiet, tired, hard

    public var id: String { rawValue }
}
