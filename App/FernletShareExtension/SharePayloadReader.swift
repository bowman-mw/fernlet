import Foundation
import UniformTypeIdentifiers

/// Everything usable found in one share, already cut to the inbox's limits: the web page Safari read,
/// a link, text that is more than a link, and the shared pictures, reduced.
///
/// A plain value of strings and bytes, so it can leave an item provider's callback thread safely.
struct SharedPayload: Equatable, Sendable {
    /// The shared address (http or https): the page's own, else a shared link, else the first link
    /// in the shared text.
    var urlString: String?
    /// The page's title, from Safari.
    var title: String?
    /// The page's JSON-LD blocks, from Safari.
    var jsonLD: [String]?
    /// The page's visible text, from Safari.
    var pageText: String?
    /// The page's main picture address, from Safari; never fetched here.
    var pageImageURLString: String?
    /// Shared plain text that is more than a link.
    var text: String?
    /// The shared pictures as reduced JPEGs, in share order, at most ``SharePayloadReader/maxPhotos``.
    var photos: [Data] = []

    /// Whether the share carried nothing a recipe could be read from: no address, no text, no page
    /// content and no picture.
    var isEmpty: Bool {
        urlString == nil && text == nil && pageText == nil && jsonLD == nil && photos.isEmpty
    }

    /// The inbox record for this share under `id`. The writer names the picture files.
    func record(id: UUID) -> SharedRecipeInboxRecord {
        SharedRecipeInboxRecord(
            id: id, urlString: urlString, title: title, jsonLD: jsonLD, pageText: pageText,
            pageImageURLString: pageImageURLString, text: text
        )
    }
}

/// What one plain-text attachment read as: text worth keeping, and the web address found in it.
struct SharedText: Equatable, Sendable {
    /// The text, when it is more than a single link.
    var text: String?
    /// The text itself when it is nothing but one http(s) address, else the first such link in it.
    var link: String?
}

/// Reads a share's attachments into one ``SharedPayload``.
///
/// Looks at every attachment of every input item, at most ``maxProviders`` of them (R2), and takes
/// the first page, link and text, and every picture up to ``maxPhotos``:
///
/// - **A Safari page**: a property-list attachment holding what `SharedRecipePage.js` returned from
///   the page Safari already had open (address, title, JSON-LD blocks, visible text, `og:image`).
/// - **A link**: a URL attachment; only http and https count.
/// - **Plain text**: a lone http(s) address is a link; anything else is kept as text, and its first
///   http(s) link (found with `NSDataDetector`) stands in when nothing else gave an address.
/// - **Pictures**: up to ``maxPhotos`` images in share order (a recipe spread over several
///   screenshots), each reduced by ``SharedPhotoEncoder`` inside its provider's callback.
///
/// The pictures are loaded strictly one after another, after everything else: the next original is
/// not asked for until the one before has been reduced and its original released, so the extension
/// never holds more than one original, whatever the share's size. The reduced copies together stay
/// within ``SharedRecipeInboxWriter/maxPhotoBytesPerShare``.
///
/// Nothing here touches the network or the pasteboard. Each item provider's callback turns what it
/// was handed into `Sendable` strings and bytes, cut to the inbox's limits, before leaving its
/// thread (R3), and each load is answered once and within a time limit (``SingleAnswer``), so a
/// provider that never calls back cannot hold the share open; past ``readTimeoutSeconds`` in all, no
/// further attachment is started and the share goes on with what was read. A provider that fails
/// reads as nothing of that kind; the share fails only when nothing usable is found at all.
enum SharePayloadReader {
    /// Most attachments read from one share (R2): ``maxPhotos`` pictures with room for a page, a
    /// link and text beside them.
    static let maxProviders = 32
    /// Most input items looked through for attachments (R2). Some apps give each picture its own item.
    static let maxInputItems = 32
    /// Most pictures taken from one share; later ones are left out.
    static let maxPhotos = SharedRecipeInboxWriter.maxPhotos
    /// Most links looked at in shared text when finding its first web address (R2).
    static let maxLinksChecked = 8
    /// Longest wait for a page, a link or text, in seconds.
    static let itemTimeoutSeconds: Double = 10
    /// Longest wait for a photo, which may have to be fetched from the photo library, in seconds.
    static let photoTimeoutSeconds: Double = 30
    /// Longest the whole read may go on starting new loads, in seconds: twenty pictures that each
    /// ran to their own limit would otherwise hold the share card for ten minutes.
    static let readTimeoutSeconds: Double = 120
    /// Longest JSON-LD block taken from a page, in characters (the script's own limit).
    static let maxJSONLDBlockCharacters = 256 * 1024

    /// Gathers the share's payload from `context`'s input items.
    @MainActor
    static func read(from context: NSExtensionContext?) async -> SharedPayload {
        let deadline = ContinuousClock.now.advanced(by: .seconds(readTimeoutSeconds))
        var page: SharedPayload?
        var link: String?
        var text: SharedText?
        var pictures: [NSItemProvider] = []
        for provider in providers(in: context) where ContinuousClock.now < deadline {
            if page == nil, provider.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier) {
                page = await loadPage(from: provider)
            }
            if link == nil, provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                link = await loadLink(from: provider)
            }
            if text == nil, provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                text = await loadText(from: provider)
            }
            if pictures.count < maxPhotos, provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                pictures.append(provider)
            }
        }
        // Some apps put a post's caption on the item itself, not in an attachment. Beside a Safari page
        // that text is only the page's title, so it is read only when there is no page.
        if text == nil, page == nil {
            text = itemText(in: context)
        }
        var payload = page ?? SharedPayload()
        payload.urlString = payload.urlString ?? link ?? text?.link
        payload.text = text?.text
        payload.photos = await loadPhotos(from: pictures, until: deadline)
        return payload
    }

    /// The pictures in `providers` as reduced JPEGs, in order, loaded strictly one at a time.
    ///
    /// Each `await` ends only when that picture's original has been reduced (or has failed, or timed
    /// out), so the next original is not asked for while one is in hand. A picture that cannot be
    /// read, or whose reduced copy would take the total past
    /// ``SharedRecipeInboxWriter/maxPhotoBytesPerShare``, is left out; the others keep their order.
    /// No new picture is started after `deadline`.
    @MainActor
    private static func loadPhotos(
        from providers: [NSItemProvider], until deadline: ContinuousClock.Instant
    ) async -> [Data] {
        var photos: [Data] = []
        var totalBytes = 0
        for provider in providers.prefix(maxPhotos) where ContinuousClock.now < deadline {
            guard let photo = await loadPhoto(from: provider),
                  totalBytes + photo.count <= SharedRecipeInboxWriter.maxPhotoBytesPerShare else { continue }
            photos.append(photo)
            totalBytes += photo.count
        }
        return photos
    }

    /// The first input item's own text (`attributedContentText`) that reads as shared text, or nil.
    @MainActor
    private static func itemText(in context: NSExtensionContext?) -> SharedText? {
        guard let items = context?.inputItems else { return nil }
        for item in items.prefix(maxInputItems) {
            if let found = sharedText(from: (item as? NSExtensionItem)?.attributedContentText?.string) {
                return found
            }
        }
        return nil
    }

    /// Every attachment of every input item, in order, at most ``maxProviders``.
    @MainActor
    private static func providers(in context: NSExtensionContext?) -> [NSItemProvider] {
        guard let items = context?.inputItems else { return [] }
        var providers: [NSItemProvider] = []
        for item in items.prefix(maxInputItems) {
            guard let attachments = (item as? NSExtensionItem)?.attachments else { continue }
            providers.append(contentsOf: attachments.prefix(maxProviders - providers.count))
        }
        return providers
    }

    // MARK: - Loading (one bounded wait each)

    /// The Safari page result in `provider`, or nil when it holds none.
    @MainActor
    private static func loadPage(from provider: NSItemProvider) async -> SharedPayload? {
        await SingleAnswer<SharedPayload?>.first(within: itemTimeoutSeconds, fallback: nil) { answer in
            provider.loadDataRepresentation(forTypeIdentifier: UTType.propertyList.identifier) { data, _ in
                answer.resolveFromAnyThread(page(from: item(in: data) as? NSDictionary))
            }
        }
    }

    /// The web address in `provider`'s URL item, or nil when it is not an http(s) address.
    @MainActor
    private static func loadLink(from provider: NSItemProvider) async -> String? {
        let link = await SingleAnswer<String?>.first(within: itemTimeoutSeconds, fallback: nil) { answer in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                answer.resolveFromAnyThread(SharedRecipeInboxWriter.webAddress(url?.absoluteString))
            }
        }
        if let link { return link }
        return SharedRecipeInboxWriter.webAddress(await loadWrappedString(from: provider, type: .url))
    }

    /// The plain text in `provider`, read as text and link, or nil when it holds neither.
    @MainActor
    private static func loadText(from provider: NSItemProvider) async -> SharedText? {
        let text = await SingleAnswer<SharedText?>.first(within: itemTimeoutSeconds, fallback: nil) { answer in
            _ = provider.loadObject(ofClass: String.self) { string, _ in
                answer.resolveFromAnyThread(sharedText(from: string))
            }
        }
        if let text { return text }
        return sharedText(from: await loadWrappedString(from: provider, type: .plainText))
    }

    /// The string in `provider`'s item of `type` when the app handed it over wrapped in an archive
    /// (``item(in:)``), which loading it as text or as a link reads as nothing.
    @MainActor
    private static func loadWrappedString(from provider: NSItemProvider, type: UTType) async -> String? {
        await SingleAnswer<String?>.first(within: itemTimeoutSeconds, fallback: nil) { answer in
            provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                answer.resolveFromAnyThread(item(in: data) as? String)
            }
        }
    }

    /// The image in `provider` as a reduced JPEG, or nil when it cannot be read as one.
    ///
    /// The reducing runs in its own autorelease pool, so the original's bytes and ImageIO's working
    /// copies are released before the callback returns and the next picture is asked for.
    @MainActor
    private static func loadPhoto(from provider: NSItemProvider) async -> Data? {
        await SingleAnswer<Data?>.first(within: photoTimeoutSeconds, fallback: nil) { answer in
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                let reduced = autoreleasepool { data.flatMap(SharedPhotoEncoder.jpeg(from:)) }
                answer.resolveFromAnyThread(reduced)
            }
        }
    }

    // MARK: - Reading what a callback was handed (pure, any thread)

    /// The dictionary or string in an attachment's bytes, or nil when they hold neither.
    ///
    /// An item registered whole, as Safari registers its page and many apps their text, arrives as a
    /// keyed archive of it; one registered as bytes is a plain property list. Only plain value types are
    /// read out of an archive.
    static func item(in data: Data?) -> Any? {
        guard let data else { return nil }
        let values: [AnyClass] = [
            NSDictionary.self, NSArray.self, NSString.self, NSNumber.self, NSNull.self,
            NSURL.self, NSDate.self, NSData.self
        ]
        if let item = try? NSKeyedUnarchiver.unarchivedObject(ofClasses: values, from: data) { return item }
        return try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
    }

    /// The page fields in Safari's preprocessing result, each cut to its limit, or nil when `item` is
    /// not that result or holds nothing usable.
    static func page(from item: NSDictionary?) -> SharedPayload? {
        guard let results = item?[NSExtensionJavaScriptPreprocessingResultsKey] as? NSDictionary else { return nil }
        var found = SharedPayload()
        found.urlString = SharedRecipeInboxWriter.webAddress(results["url"] as? String)
        found.title = SharedRecipeInboxWriter.trimmed(
            results["title"] as? String, limit: SharedRecipeInboxWriter.maxTitleCharacters)
        found.pageText = SharedRecipeInboxWriter.trimmed(
            results["pageText"] as? String, limit: SharedRecipeInboxWriter.maxPageTextCharacters)
        found.pageImageURLString = SharedRecipeInboxWriter.webAddress(results["pageImage"] as? String)
        found.jsonLD = SharedRecipeInboxWriter.boundedBlocks(blocks(in: results["jsonLD"] as? [Any]))
        return found.isEmpty ? nil : found
    }

    /// The string blocks in `list`, at most the inbox's block count, dropping any over-long one.
    private static func blocks(in list: [Any]?) -> [String]? {
        guard let list else { return nil }
        var blocks: [String] = []
        for entry in list.prefix(SharedRecipeInboxWriter.maxJSONLDBlocks) {
            guard let block = entry as? String, block.utf16.count <= maxJSONLDBlockCharacters else { continue }
            blocks.append(block)
        }
        return blocks
    }

    /// Shared plain text read as text and link: a lone http(s) address is only a link; anything else
    /// is text (its first ``SharedRecipeInboxWriter/maxTextCharacters``) plus the first link in it.
    static func sharedText(from string: String?) -> SharedText? {
        guard let string else { return nil }
        let limit = SharedRecipeInboxWriter.maxTextCharacters
        guard let text = SharedRecipeInboxWriter.trimmed(string, limit: limit) else { return nil }
        let isOneWord = text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
        if isOneWord, let address = SharedRecipeInboxWriter.webAddress(text) {
            return SharedText(text: nil, link: address)
        }
        return SharedText(text: text, link: firstWebLink(in: text))
    }

    /// The first http(s) link `NSDataDetector` finds in `text`, or nil. No lookup leaves the device.
    static func firstWebLink(in text: String) -> String? {
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let matches = detector.matches(in: text, options: [], range: NSRange(text.startIndex..., in: text))
        for match in matches.prefix(maxLinksChecked) {
            if let address = SharedRecipeInboxWriter.webAddress(match.url?.absoluteString) {
                return address
            }
        }
        return nil
    }
}
