// RecipePostPage.swift
// AIProviders
//
// Instagram / TikTok post reading (owner picks 2026-11-30): what Fernlet takes from the pages those
// two sites answer with. Pure reading of text already fetched; no request is made here, and nothing
// here runs a page's script.
//
// - Instagram post page: the caption, from the page's `og:title` (`<name> on Instagram: "<caption>"`).
// - Instagram embed page (`/p/<code>/embed/captioned/`): a carousel's slide pictures, from the JSON the
//   page carries as `contextJSON` (`gql_data.shortcode_media.edge_sidecar_to_children`). Each slide's
//   1080-wide rendition is taken: text on a slide is sharp at that size, so the original is not needed.
// - TikTok post page: the JSON in `<script id="__UNIVERSAL_DATA_FOR_REHYDRATION__">`. TikTok chooses
//   which page to serve: its phone layout puts the post under `webapp.reflow.video.detail` (the
//   caption whole in `desc`, on ONE line), its desktop layout under `webapp.video-detail` (`contents[]`
//   keeps the caption's lines). Both are read. Also read: a photo post's picture addresses
//   (`imagePost`) and the address of the spoken-words file (`video.subtitleInfos`, WEBVTT).
//
// Never read: comments (neither page carries any), the video, likes, counts, or anything about the
// person who posted beyond what the caption itself says.

import Foundation

/// What one post's page holds, as far as Fernlet reads it.
public nonisolated struct RecipePostContent: Equatable, Sendable {
    /// The post's caption, with the line breaks the page kept. Empty for a post with no caption.
    public var caption: String
    /// The post's picture addresses in slide order (an Instagram carousel, a TikTok photo post), at
    /// most ``RecipePostPage/maxPictures``. Signed addresses that expire: fetched at once, never kept.
    public var pictureURLs: [URL]
    /// The address of TikTok's spoken-words file for the video (WEBVTT text), or nil.
    public var spokenWordsURL: URL?

    public init(caption: String, pictureURLs: [URL] = [], spokenWordsURL: URL? = nil) {
        self.caption = caption
        self.pictureURLs = pictureURLs
        self.spokenWordsURL = spokenWordsURL
    }
}

/// Reads the pages Instagram and TikTok answer with. See the file header.
public nonisolated enum RecipePostPage {
    /// Most pictures taken from one post (owner pick `f6-privacy`): Instagram's own carousel limit.
    public static let maxPictures = 20
    /// The picture width asked for: wide enough for a slide's text, far smaller than the original.
    public static let pictureWidth = 1_080
    /// Most characters of embedded JSON parsed from one page (R3).
    static let maxJSONCharacters = 2 * 1024 * 1024
    /// Most JSON nodes visited while looking for a post in an unfamiliar layout (R2).
    static let maxNodeVisits = 400

    // MARK: - Instagram: the post page

    /// The caption in an Instagram post page, from its `og:title` (else its `og:description`).
    ///
    /// Nil when the page is not a post's: it carries neither tag, or its `og:url` is not a post's
    /// address (a login wall or a challenge names itself, or nothing, there). That is a page without the
    /// post's data, which the caller counts as a refusal. An empty string when the page is a post's and
    /// the post simply has no caption.
    public static func instagramCaption(inPostHTML html: String) -> String? {
        let title = metaContent(property: "og:title", in: html)
        let description = metaContent(property: "og:description", in: html)
        guard title != nil || description != nil,
              let address = metaContent(property: "og:url", in: html).map(RecipeWebImporter.htmlDecoded),
              let page = URL(string: address).flatMap(RecipePostLink.init), page.instagramCode != nil else { return nil }
        // R2: two tags.
        for content in [title, description].compactMap({ $0 }) {
            if let caption = quotedCaption(in: RecipeWebImporter.htmlDecoded(content)) { return caption }
        }
        return ""
    }

    /// The caption out of `<name> on Instagram: "<caption>"`: what stands between the first `: "` and
    /// the last quotation mark. Nil when the text has no such quoted part.
    static func quotedCaption(in text: String) -> String? {
        guard let open = text.range(of: #":\s*["“]"#, options: .regularExpression) else { return nil }
        var caption = text[open.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        // The description closes `".`: that full stop is the page's, not the caption's.
        if caption.hasSuffix("\".") || caption.hasSuffix("”.") { caption = String(caption.dropLast()) }
        if let last = caption.last, last == "\"" || last == "”" { caption = String(caption.dropLast()) }
        return String(caption.prefix(RecipePostCaption.maxCaptionCharacters))
    }

    /// A `<meta property="…" content="…">` tag's content, read to the SAME quotation mark that opened
    /// it (a caption holds apostrophes), in either attribute order. Not entity-decoded.
    static func metaContent(property: String, in html: String) -> String? {
        let name = NSRegularExpression.escapedPattern(for: property)
        let value = #"(?:"([^"]*)"|'([^']*)')"#
        let patterns = [
            #"(?is)<meta\b[^>]*?\bproperty\s*=\s*["']\#(name)["'][^>]*?\bcontent\s*=\s*\#(value)"#,
            #"(?is)<meta\b[^>]*?\bcontent\s*=\s*\#(value)[^>]*?\bproperty\s*=\s*["']\#(name)["']"#
        ]
        let whole = NSRange(html.startIndex..<html.endIndex, in: html)
        // R2: two attribute orders.
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: html, range: whole) else { continue }
            // R2: two capture groups, one per quotation mark.
            for group in 1...2 {
                if let range = Range(match.range(at: group), in: html) { return String(html[range]) }
            }
        }
        return nil
    }

    // MARK: - Instagram: the embed page

    /// The caption and slide pictures in an Instagram embed page, or nil when the page carries no post
    /// data (the caller shows the fallback).
    public static func instagramEmbed(inHTML html: String) -> RecipePostContent? {
        guard let literal = jsonStringLiteral(after: "\"contextJSON\":", in: html),
              let outer = literal.data(using: .utf8),
              let inner = try? JSONSerialization.jsonObject(with: outer, options: .fragmentsAllowed) as? String,
              let data = inner.data(using: .utf8),
              let context = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let nested = context["context"] as? [String: Any]
        let graph = (context["gql_data"] as? [String: Any]) ?? (nested?["gql_data"] as? [String: Any])
        guard let media = graph?["shortcode_media"] as? [String: Any] else { return nil }
        let captionEdges = edges(media["edge_media_to_caption"])
        let caption = (captionEdges.first?["text"] as? String) ?? ""
        let slides = Array(edges(media["edge_sidecar_to_children"]).prefix(maxPictures))
        var pictures = slides.compactMap { picture(ofSlide: $0) }
        // All of a carousel or none: a slide with no address Fernlet may fetch must not go missing unseen.
        if pictures.count != slides.count { pictures = [] }
        // A single photo is its own one slide. A video has no picture worth reading (its cover is one frame).
        if slides.isEmpty, (media["is_video"] as? Bool) != true, let only = picture(ofSlide: media) { pictures = [only] }
        return RecipePostContent(
            caption: String(caption.prefix(RecipePostCaption.maxCaptionCharacters)), pictureURLs: pictures)
    }

    /// The `node` of each edge in an Instagram `{ "edges": [ { "node": {…} } ] }` list.
    static func edges(_ value: Any?) -> [[String: Any]] {
        guard let list = (value as? [String: Any])?["edges"] as? [[String: Any]] else { return [] }
        return list.prefix(64).compactMap { $0["node"] as? [String: Any] }
    }

    /// One slide's picture at ``pictureWidth`` (else the widest below it, else the narrowest above it,
    /// else its `display_url`), when the address is one of Instagram's picture hosts.
    static func picture(ofSlide slide: [String: Any]) -> URL? {
        let renditions = ((slide["display_resources"] as? [[String: Any]]) ?? []).prefix(16).compactMap {
            rendition -> (width: Int, source: String)? in
            guard let width = rendition["config_width"] as? Int, let source = rendition["src"] as? String else { return nil }
            return (width, source)
        }
        let below = renditions.filter { $0.width <= pictureWidth }.max { $0.width < $1.width }
        let above = renditions.filter { $0.width > pictureWidth }.min { $0.width < $1.width }
        let source = below?.source ?? above?.source ?? (slide["display_url"] as? String)
        return source.flatMap(instagramFileAddress)
    }

    /// The JSON string literal (with its quotation marks) that follows `marker` in `text`, read with
    /// its escapes intact. Nil when the marker is missing, the literal never closes, or it is longer
    /// than ``maxJSONCharacters``.
    static func jsonStringLiteral(after marker: String, in text: String) -> String? {
        guard let found = text.range(of: marker),
              let open = text[found.upperBound...].firstIndex(where: { !$0.isWhitespace }),
              text[open] == "\"" else { return nil }
        var escaped = false
        var end: String.Index?
        // R2: bounded by the prefix.
        for index in text[text.index(after: open)...].indices.prefix(maxJSONCharacters) {
            let character = text[index]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                end = index
                break
            }
        }
        guard let end else { return nil }
        return String(text[open...end])
    }

    // MARK: - TikTok

    /// The scopes of TikTok's page data a post can sit under, phone layout first.
    static let tiktokScopes = ["webapp.reflow.video.detail", "webapp.video-detail"]

    /// The caption, photo-post pictures and spoken-words address in a TikTok post page, or nil when the
    /// page carries no post data or reports an error for the post (the caller counts a refusal).
    public static func tiktokPost(inHTML html: String) -> RecipePostContent? {
        guard let json = scriptContent(id: "__UNIVERSAL_DATA_FOR_REHYDRATION__", in: html),
              json.utf8.count <= maxJSONCharacters, let data = json.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let scope = root["__DEFAULT_SCOPE__"] as? [String: Any] else { return nil }
        // R2: two scopes.
        for name in tiktokScopes {
            guard let detail = scope[name] as? [String: Any] else { continue }
            if let status = detail["statusCode"] as? Int, status != 0 { continue }
            guard let item = postItem(in: detail) else { continue }
            return content(ofTikTokItem: item)
        }
        return nil
    }

    /// The post inside one scope: `itemInfo.itemStruct`, else (an unfamiliar layout) the first object
    /// within a few levels that has a caption (`desc`) beside a `video` or an `imagePost`. A bounded
    /// worklist, not recursion (R1).
    static func postItem(in detail: [String: Any]) -> [String: Any]? {
        if let item = (detail["itemInfo"] as? [String: Any])?["itemStruct"] as? [String: Any] { return item }
        var work: [(node: [String: Any], depth: Int)] = [(detail, 0)]
        var budget = maxNodeVisits
        while let (node, depth) = work.popLast(), budget > 0 {
            budget -= 1
            if node["desc"] is String, node["video"] != nil || node["imagePost"] != nil { return node }
            guard depth < 4 else { continue }
            for value in node.values {
                if let child = value as? [String: Any] { work.append((child, depth + 1)) }
            }
        }
        return nil
    }

    /// What Fernlet reads from one TikTok post object.
    static func content(ofTikTokItem item: [String: Any]) -> RecipePostContent {
        let pieces = ((item["contents"] as? [[String: Any]]) ?? []).prefix(400).map { ($0["desc"] as? String) ?? "" }
        let lined = pieces.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let caption = lined.isEmpty ? ((item["desc"] as? String) ?? "") : lined
        let images = ((item["imagePost"] as? [String: Any])?["images"] as? [[String: Any]]) ?? []
        let wanted = images.prefix(maxPictures)
        var pictures = wanted.compactMap { image -> URL? in
            let list = (image["imageURL"] as? [String: Any])?["urlList"] as? [String]
            return list?.first.flatMap(tiktokFileAddress)
        }
        // All of a photo post or none, as for an Instagram carousel.
        if pictures.count != wanted.count { pictures = [] }
        let video = item["video"] as? [String: Any]
        return RecipePostContent(
            caption: String(caption.prefix(RecipePostCaption.maxCaptionCharacters)),
            pictureURLs: pictures, spokenWordsURL: spokenWordsAddress(in: video))
    }

    /// The WEBVTT spoken-words file to read: the one TikTok made from the creator's own speech
    /// (`Source` "ASR") before a machine translation of it. Nil when the video has none.
    static func spokenWordsAddress(in video: [String: Any]?) -> URL? {
        let files = ((video?["subtitleInfos"] as? [[String: Any]]) ?? []).prefix(32).filter {
            (($0["Format"] as? String) ?? "").lowercased() == "webvtt" && $0["Url"] is String
        }
        let pick = files.first { (($0["Source"] as? String) ?? "") == "ASR" } ?? files.first
        return (pick?["Url"] as? String).flatMap(tiktokFileAddress)
    }

    /// The text of the `<script id="…">` element with `id`, or nil.
    static func scriptContent(id: String, in html: String) -> String? {
        guard let mark = html.range(of: "id=\"\(id)\""),
              let open = html.range(of: ">", range: mark.upperBound..<html.endIndex),
              let close = html.range(of: "</script>", range: open.upperBound..<html.endIndex) else { return nil }
        return String(html[open.upperBound..<close.lowerBound])
    }

    // MARK: - The sites' own file hosts

    /// How Instagram's picture hosts end (`scontent-<place>-<n>.cdninstagram.com`; the place follows
    /// where the request came from, so the full names cannot be listed). Matching inputs with no
    /// scheme, never an address Fernlet builds.
    static let instagramPictureHostEndings = [".cdninstagram.com", ".fbcdn.net"]
    /// What the name before the last dot of a TikTok file host must match in full
    /// (`p16-common-sign.tiktokcdn-us.com`, `v16m-webapp.tiktokcdn-us.com`): `tiktokcdn` or `tiktokv`,
    /// alone or with a short region ending (`-us`, `-eu`).
    static let tiktokFileHostPattern = #"^(?:tiktokcdn|tiktokv)(?:-[a-z]{2,3})?$"#

    /// `text` as an address Fernlet may fetch an Instagram post's picture from: public https, on one of
    /// Instagram's own picture hosts. A page-named address anywhere else is dropped, so a post's page
    /// can never send Fernlet to a third host.
    static func instagramFileAddress(_ text: String) -> URL? {
        guard let url = URL(string: text), RecipeWebImporter.isSafePublicHTTPSURL(url),
              let host = url.host()?.lowercased() else { return nil }
        return instagramPictureHostEndings.contains { host.hasSuffix($0) } ? url : nil
    }

    /// `text` as an address Fernlet may fetch a TikTok post's picture or spoken-words file from: public
    /// https, on a host whose name before the last dot matches ``tiktokFileHostPattern``.
    static func tiktokFileAddress(_ text: String) -> URL? {
        guard let url = URL(string: text), RecipeWebImporter.isSafePublicHTTPSURL(url),
              let host = url.host()?.lowercased() else { return nil }
        let labels = host.split(separator: ".")
        guard labels.count >= 3, labels.last == "com" else { return nil }
        let name = String(labels[labels.count - 2])
        return name.range(of: tiktokFileHostPattern, options: .regularExpression) != nil ? url : nil
    }
}
