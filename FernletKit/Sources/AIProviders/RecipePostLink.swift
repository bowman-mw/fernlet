// RecipePostLink.swift
// AIProviders
//
// Instagram / TikTok post reading (owner picks 2026-11-30, pages H5hd16Wct1xZtSmV9fzr2M and
// CGH3adr14votMrAKAhwjXe). When the person shares a post from one of these two sites into Fernlet,
// Fernlet asks the site for that post once and reads its caption (Docs/No-Tracking-Wall.md §4b).
//
// This file is the link half and makes no request: which site a shared link belongs to, the address
// that is asked for (never with a share parameter), an Instagram post's code, and which addresses
// mean "the site turned the request away". The pages are read by `RecipePostPage.swift`; the request
// is made by the app (`App/Fernlet/RecipePostClient.swift`).

import Foundation

/// The two sites whose posts Fernlet reads on the person's own share.
///
/// The raw values are FROZEN tokens (they key the daily tally of posts read), never display copy.
public nonisolated enum RecipePostSite: String, Equatable, Sendable, CaseIterable {
    /// Instagram: a post, a Reel or a carousel.
    case instagram
    /// TikTok: a video or a photo post.
    case tiktok

    /// The site's domain, compared against a link's host and its parent domains. A matching input
    /// with no scheme, never a destination.
    public var domain: String {
        switch self {
        case .instagram: "instagram.com"
        case .tiktok: "tiktok.com"
        }
    }

    /// The site's own name, which is the same in every language.
    public var displayName: String {
        switch self {
        case .instagram: "Instagram"
        case .tiktok: "TikTok"
        }
    }

    /// The site `host` belongs to (the domain itself or any name under it), or nil.
    public static func site(forHost host: String?) -> RecipePostSite? {
        guard let host = host?.lowercased(), !host.isEmpty else { return nil }
        return allCases.first { host == $0.domain || host.hasSuffix("." + $0.domain) }
    }
}

/// A shared link to a post on Instagram or TikTok, ready to be asked for: https, on the site's own
/// host, and with nothing in it that says who shared it.
public nonisolated struct RecipePostLink: Equatable, Sendable {
    /// The site the post is on.
    public let site: RecipePostSite
    /// The address asked for: the shared one with its query and fragment removed, over https.
    public let url: URL

    /// Longest post code or post number read from a path (R3: the path is someone else's text).
    static let maxCodeCharacters = 40
    /// Most path components looked at (R2).
    static let maxPathComponents = 12

    /// The link for `url`, or nil when it is not a web address on one of the two sites.
    public init?(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let site = RecipePostSite.site(forHost: url.host()) else { return nil }
        self.site = site
        self.url = Self.withoutShareParameters(url)
    }

    /// `url` over https with no query and no fragment.
    ///
    /// Everything after the `?` in a shared link to these sites is about the share, not the post:
    /// Instagram's `igsh` and TikTok's `_r` / `_t` are tied to the account that shared (Instagram
    /// writes `igsh` back into the page it returns), and `utm_…` names a campaign. A post's address
    /// needs none of it, so all of it is cut before any request, and again on every redirect.
    public static func withoutShareParameters(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.scheme = "https"
        parts.query = nil
        parts.fragment = nil
        return parts.url ?? url
    }

    /// The path's parts, without the slashes.
    private var pathParts: [String] {
        url.pathComponents.prefix(Self.maxPathComponents).filter { $0 != "/" }
    }

    /// Whether this is a short share link (`vm.tiktok.com/…`, `tiktok.com/t/…`, `instagram.com/share/…`)
    /// that the site answers with a redirect to the post's long address.
    public var isShortLink: Bool {
        let host = url.host()?.lowercased() ?? ""
        let first = pathParts.first?.lowercased()
        switch site {
        case .tiktok:
            return host.hasPrefix("vm.") || host.hasPrefix("vt.") || first == "t"
        case .instagram:
            return first == "share"
        }
    }

    /// Whether this address is a post's (or a short link to one): an Instagram address with a post
    /// code, a TikTok address with `video`, `photo` or the older `v` in its path. A profile, a sound
    /// or a search page on either site is not, and Fernlet asks for none of those.
    public var isPostAddress: Bool {
        if isShortLink { return true }
        switch site {
        case .instagram: return instagramCode != nil
        case .tiktok: return pathParts.contains { ["video", "photo", "v"].contains($0.lowercased()) }
        }
    }

    /// An Instagram post's code: the part after `p`, `reel`, `reels` or `tv` in its path
    /// (`/p/<code>/`, `/reels/<code>/`, `/<name>/reel/<code>/`). Nil for TikTok, for a short link and
    /// for any other Instagram address.
    public var instagramCode: String? { instagramCodeAndKind?.code }

    /// Whether this is a TikTok photo post's address (`/@name/photo/<id>`), which TikTok's desktop page
    /// does not carry.
    public var isTikTokPhotoPost: Bool { site == .tiktok && pathParts.contains { $0.lowercased() == "photo" } }

    /// Whether this is an Instagram post that can hold pictures to read: a `/p/<code>/` address (a
    /// photo or a carousel). A Reel (`/reel/`, `/reels/`, `/tv/`) is a video and has none.
    public var isInstagramPicturePost: Bool { instagramCodeAndKind?.kind == "p" }

    /// The code and the path word in front of it (`p`, `reel`, `reels`, `tv`).
    private var instagramCodeAndKind: (code: String, kind: String)? {
        guard site == .instagram, !isShortLink else { return nil }
        let parts = pathParts
        guard let marker = parts.firstIndex(where: { ["p", "reel", "reels", "tv"].contains($0.lowercased()) }),
              parts.indices.contains(marker + 1) else { return nil }
        let code = parts[marker + 1]
        guard Self.isCode(code) else { return nil }
        return (code, parts[marker].lowercased())
    }

    /// Whether `text` is a plausible post code: letters, digits, `-` and `_` only, of a sane length.
    /// Guards the one address Fernlet builds itself (the Instagram embed page) against path tricks.
    public static func isCode(_ text: String) -> Bool {
        guard (5...maxCodeCharacters).contains(text.utf8.count) else { return false }
        return text.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "_"
        }
    }

    /// Whether `url` is where these sites send a visitor they will not serve: a login page, a
    /// challenge or a consent wall. A redirect to one, or a final address on one, is a refusal.
    public static func isTurnedAway(_ url: URL) -> Bool {
        let path = url.path().lowercased()
        let walls = ["/accounts/login", "/accounts/signup", "/challenge", "/login", "/signup", "/consent"]
        return walls.contains { path == $0 || path.hasPrefix($0 + "/") }
    }
}
