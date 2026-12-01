//
//  DecoyProgressPhotos.swift
//  Fernlet
//
//  The duress decoy's progress-photo strip: photos taken or picked while the decoy is open, held in
//  memory only and dropped when it ends (owner's pick 2026-11-30, "memory only"). Before this, both
//  `FernletStore.addProgressPhoto` paths sealed a decoy photo into the REAL timeline, though the
//  strip itself already read empty in a decoy.
//

import Foundation
import PrivateMediaStore
#if canImport(UIKit)
import UIKit
#endif

/// Progress photos taken during one duress decoy, in memory only.
///
/// A plain value with no reference to `ProgressPhotoStore`, its keys or its directory, so nothing it
/// holds can reach disk by construction. ``FernletStore`` keeps one in
/// ``FernletStore/decoyProgressPhotos`` and replaces it with an empty one on both edges of the decoy.
struct DecoyProgressPhotos: Equatable {
    /// The most photos one decoy keeps (R2/R3): the bytes are held as given, so the bound is what
    /// keeps a long decoy from holding the process's memory hostage.
    static let maxPhotos = 24

    private var recordsByID: [UUID: ProgressPhotoRecord] = [:]
    private var bytesByID: [UUID: Data] = [:]

    /// The decoy's timeline, newest first — the order `ProgressPhotoStore.records()` returns.
    var records: [ProgressPhotoRecord] {
        recordsByID.values.sorted { $0.capturedAt > $1.capturedAt }
    }

    /// The bytes of one decoy photo, or nil for an id the decoy did not take.
    func imageData(for id: UUID) -> Data? {
        bytesByID[id]
    }

    /// Keeps `data` as a decoy photo. Like the real store, refuses bytes that are not an image (and
    /// past ``maxPhotos``), returning nil.
    ///
    /// - Returns: The new record, or nil when nothing was kept.
    mutating func add(_ data: Data, caption: String? = nil, capturedAt: Date) -> ProgressPhotoRecord? {
        guard recordsByID.count < Self.maxPhotos, Self.isImage(data) else { return nil }
        let record = ProgressPhotoRecord(capturedAt: capturedAt, caption: caption)
        recordsByID[record.id] = record
        bytesByID[record.id] = data
        return record
    }

    /// Re-captions a decoy photo; a no-op for an id the decoy did not take.
    mutating func updateCaption(id: UUID, caption: String?) {
        guard let record = recordsByID[id] else { return }
        recordsByID[id] = ProgressPhotoRecord(id: id, capturedAt: record.capturedAt, caption: caption)
    }

    /// Re-dates a decoy photo; a no-op for an id the decoy did not take.
    mutating func updateCapturedAt(id: UUID, date: Date) {
        guard let record = recordsByID[id] else { return }
        recordsByID[id] = ProgressPhotoRecord(id: id, capturedAt: date, caption: record.caption)
    }

    /// Forgets a decoy photo; a no-op for an id the decoy did not take.
    mutating func delete(id: UUID) {
        recordsByID[id] = nil
        bytesByID[id] = nil
    }

    /// Whether `data` decodes as an image — the real store's first refusal, kept so a decoy capture
    /// fails exactly where a real one would.
    private static func isImage(_ data: Data) -> Bool {
        #if canImport(UIKit)
        return UIImage(data: data) != nil
        #else
        return !data.isEmpty
        #endif
    }
}
