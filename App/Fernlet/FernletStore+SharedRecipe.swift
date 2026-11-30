// FernletStore+SharedRecipe.swift
// Fernlet
//
// Share a recipe into Fernlet (owner picks 2026-11-30, page 3kerpkvoRf3afc3JduyaU8). The share
// extension leaves one record per share in the App-Group inbox (``AppServices/SharedRecipeInbox``);
// this file turns a record into the recipe editor's pre-filled seed, the same one pasted recipe text
// opens (``PastedRecipeSeed``), so every ingredient is matched to a Fernlet food and nothing is saved
// until the person taps Save.
//
// What is read, in order: the page Safari already loaded (its recipe data, else its text); shared
// text that holds a recipe (a video's caption); a shared photo or screenshot, read on the phone; and
// last a bare link, which Fernlet fetches itself unless it is a TikTok or Instagram link. Those two
// are never fetched (their terms forbid automated collection): the review asks for the caption.

import Foundation
import AIContext
import AIProviders
import AppServices
import FernletDomainModel
import FernletFoundation
import FoodCatalog
import ImageIO
import Vision

/// Where a shared recipe came from: its page or video link, what that page or caption says its
/// nutrition is, and the page's main picture. Carried by the editor's seed so the saved recipe keeps
/// the link in its notes and, once saved, the picture.
struct SharedRecipeSource: Equatable {
    /// The shared address, without tracking parameters; nil for bare text or a photo.
    var url: URL?
    /// The page's or caption's own nutrition, shown beside Fernlet's totals (owner pick 3).
    var label: SharedPageLabel?
    /// The page's main picture; downloaded only after the person saves the recipe.
    var imageURL: URL?

    /// The host as a person names it ("seriouseats.com"), or nil.
    var displayHost: String? {
        guard let host = url?.host()?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Query parameters that only identify who shared a link, dropped before the link is kept.
    static let trackingParameters: Set<String> = [
        "igsh", "igshid", "_r", "_t", "fbclid", "gclid", "is_from_webapp", "sender_device", "share_id"
    ]

    /// `url` without its share-tracking parameters (`igsh`, `_r`, `_t`, `utm_…`) and without a fragment.
    static func cleaned(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.fragment = nil
        let kept = (parts.queryItems ?? []).filter {
            let name = $0.name.lowercased()
            return !trackingParameters.contains(name) && !name.hasPrefix("utm_")
        }
        parts.queryItems = kept.isEmpty ? nil : kept
        return parts.url ?? url
    }

    /// Sites whose terms forbid fetching their pages by program. A link to one is never fetched; the
    /// review asks for the caption instead. Compared against the host and its parent domains.
    static let neverFetchedSites: Set<String> = ["tiktok.com", "instagram.com"]

    /// Whether `url` points at one of ``neverFetchedSites``.
    static func isNeverFetched(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        return neverFetchedSites.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

/// Why a share could not be read into a recipe, which decides what the review says before it offers
/// "paste the text" and "pick a screenshot".
enum SharedRecipeGap: Equatable {
    /// A TikTok or Instagram link with no caption text: Fernlet does not fetch those.
    case videoLink
    /// The page could not be fetched (offline, blocked, not a web page).
    case pageUnreadable
    /// The page was read but held no ingredient list.
    case noRecipeOnPage
    /// No text could be read in the photo.
    case noTextInPhoto
    /// Text was read (shared, pasted or from a photo) but held no ingredient line.
    case noIngredients
}

/// What reading a share came to.
enum SharedRecipeReading {
    /// The editor's seed.
    case recipe(PastedRecipeSeed)
    /// Nothing to open the editor with; the source is kept so a pasted caption still carries the link.
    case gap(SharedRecipeGap, SharedRecipeSource)
}

/// Reads a share into the recipe editor's seed. See the file header for the order.
///
/// A value built per review from the store's catalog, AI setting and gate; the page fetch and the
/// photo reading are injected so tests run without a network or Vision.
@MainActor
struct SharedRecipeReader {
    let catalog: FoodCatalog
    let aiEnabled: Bool
    let gate: FernletAIGate
    var promptLanguage: AIPromptLanguage = .english
    /// Fetches a shared link's page (``SharedRecipePageReader/fetchPage(_:)`` in the app).
    var fetchPage: (URL) async throws -> String = { try await SharedRecipePageReader.fetchPage($0) }
    /// Reads the text in a photo (``SharedRecipeTextRecognizer`` in the app).
    var recognizeText: (Data) async -> String = { await SharedRecipeTextRecognizer.text(in: $0) }

    /// Reads one inbox record (and its photo, when it has one).
    func read(_ record: SharedRecipeInboxRecord, photo: Data?) async -> SharedRecipeReading {
        let url = record.url.map(SharedRecipeSource.cleaned)
        var source = SharedRecipeSource(
            url: url, label: nil, imageURL: record.pageImageURLString.flatMap { URL(string: $0) })
        if record.jsonLD != nil || record.pageText != nil {
            return await readSafariPage(record, source: source)
        }
        if let text = record.text {
            let reading = await read(text: text, source: source)
            // Text that is only a comment around a link ("look at this https://…") falls through to the link.
            if case .recipe = reading { return reading }
            if url == nil { return reading }
        }
        if let photo { return await read(photo: photo, source: source) }
        guard let url else { return .gap(.noIngredients, source) }
        guard !SharedRecipeSource.isNeverFetched(url) else { return .gap(.videoLink, source) }
        do {
            let html = try await fetchPage(url)
            guard let page = await SharedRecipePageReader.read(
                fetchedHTML: html, sourceURL: url, aiEnabled: aiEnabled, gate: gate, promptLanguage: promptLanguage)
            else { return .gap(.noRecipeOnPage, source) }
            source.label = page.label
            source.imageURL = page.imageURL ?? source.imageURL
            return .recipe(seed(page.draft, source: source))
        } catch {
            return .gap(.pageUnreadable, source)
        }
    }

    /// The page Safari already loaded: its recipe data, else its text. No request is made.
    private func readSafariPage(_ record: SharedRecipeInboxRecord, source: SharedRecipeSource) async -> SharedRecipeReading {
        guard let page = await SharedRecipePageReader.read(
            jsonLD: record.jsonLD ?? [], pageText: record.pageText ?? "", sourceURL: source.url,
            aiEnabled: aiEnabled, gate: gate, promptLanguage: promptLanguage)
        else { return .gap(.noRecipeOnPage, source) }
        var kept = source
        kept.label = page.label
        kept.imageURL = page.imageURL ?? source.imageURL
        return .recipe(seed(page.draft, source: kept))
    }

    /// Reads shared or pasted text (a caption): the pasted-recipe reader, plus the text's own stated
    /// calories and protein for the line beside Fernlet's totals.
    func read(text: String, source: SharedRecipeSource) async -> SharedRecipeReading {
        guard let draft = await PastedRecipeReader.read(
            text, aiEnabled: aiEnabled, gate: gate, promptLanguage: promptLanguage)
        else { return .gap(.noIngredients, source) }
        var kept = source
        kept.label = SharedRecipePageReader.statedLabel(in: text) ?? source.label
        return .recipe(seed(draft, source: kept))
    }

    /// Reads a photo or screenshot: its text, recognised on the phone, then as ``read(text:source:)``.
    func read(photo: Data, source: SharedRecipeSource) async -> SharedRecipeReading {
        let text = await recognizeText(photo)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .gap(.noTextInPhoto, source)
        }
        return await read(text: text, source: source)
    }

    private func seed(_ draft: PastedRecipeDraft, source: SharedRecipeSource) -> PastedRecipeSeed {
        PastedRecipeSeed(draft: draft, rows: PastedRecipeReader.rows(for: draft, catalog: catalog), shared: source)
    }
}

/// Reads the text in a shared photo or screenshot on the phone (Vision). Nothing leaves the device.
enum SharedRecipeTextRecognizer {
    /// The longest side the photo is read at: enough for a phone screenshot's text.
    nonisolated static let maxPixelSize = 2_048
    /// Most text lines kept (R3: a photo can hold any amount of text).
    nonisolated static let maxLines = 400

    /// The photo's text, one recognised line per line, in Vision's reading order; empty when the bytes
    /// are not an image or hold no text. Runs off the main actor.
    nonisolated static func text(in data: Data) async -> String {
        await Task.detached(priority: .userInitiated) { recognize(data) }.value
    }

    /// The synchronous half of ``text(in:)``: a bounded ImageIO decode, then one accurate text request.
    nonisolated static func recognize(_ data: Data) -> String {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            return ""
        }
        let lines = (request.results ?? []).prefix(maxLines).compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }
}

extension FernletStore {
    /// The inbox the share extension leaves shares in, beside the import queue's file.
    var sharedRecipeInbox: SharedRecipeInbox { sharedRecipeImportQueue.sharedInbox }

    /// The reader for one share review, on this store's catalog, AI setting and gate.
    func sharedRecipeReader() -> SharedRecipeReader {
        SharedRecipeReader(
            catalog: foodCatalog, aiEnabled: settings.aiStatus != .off, gate: aiGate,
            promptLanguage: AIPromptLanguage.forApp())
    }

    /// After a shared recipe is saved: downloads its page's main picture as the recipe's photo.
    ///
    /// A user-present fetch of a host the person chose by sharing its page (Docs/No-Tracking-Wall.md
    /// §4b), under the web importer's image guards. Never replaces a photo the person already picked,
    /// and a recipe deleted while the download ran gets none. A failed download leaves no photo.
    func keepSharedRecipePicture(from url: URL?, for recipeID: UUID) async {
        guard let url, recipePhotoData(for: recipeID) == nil else { return }
        guard let downloaded = try? await RecipeWebImporter.downloadImage(from: url) else { return }
        guard recipes.contains(where: { $0.id == recipeID }), recipePhotoData(for: recipeID) == nil else { return }
        if !saveRecipePhoto(data: downloaded, for: recipeID) {
            FernletAuditLog.log("recipe.sharedReview.pictureNotSaved", context: ["host": url.host() ?? "unknown"])
        }
    }
}
