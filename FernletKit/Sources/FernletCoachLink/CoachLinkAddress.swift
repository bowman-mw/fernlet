import Foundation

/// The addresses a coach link can have, and the text each carries after its "#".
///
/// `https://fernlet.com/plan/#…` and `https://fernlet.com/recipe/#…`, or the app's own scheme,
/// `fernlet://plan/#…` and `fernlet://recipe/#…`. A browser never sends what follows the "#", so a web
/// server sees only `/plan/` or `/recipe/`. Fernlet itself never requests either address. ``CoachKeyLink`` has a
/// third one, `/coach-key/`, for something that is no ``CoachLink``.
nonisolated enum CoachLinkAddress {
    /// The website's host. A link's name for itself, not a place the app connects to.
    static let host = "fernlet.com"
    /// The app's own scheme.
    static let appScheme = "fernlet"
    /// What the packed text starts with in version 1.
    static let versionPrefix = "v1."

    /// The https address carrying `packed`, or nil if it is no URL.
    static func url(kind: CoachLinkKind, packed: String) -> URL? { url(path: kind.pathName, packed: packed) }

    /// As ``url(kind:packed:)``, for anything that has a path segment of its own.
    static func url(path: String, packed: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = "/\(path)/"
        parts.percentEncodedFragment = versionPrefix + packed
        return parts.url
    }

    /// What `url`'s scheme, host and path say it is, or nil when it is no coach link.
    static func kind(of url: URL) -> CoachLinkKind? { CoachLinkKind.allCases.first { has(url, path: $0.pathName) } }

    /// Whether `url`'s scheme, host and path are the ones for this path segment. Only an exact address
    /// counts: https or the app's scheme, no port, user or query, the final slash optional.
    static func has(_ url: URL, path wanted: String) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.percentEncodedQuery == nil, parts.port == nil,
              parts.percentEncodedUser == nil, parts.percentEncodedPassword == nil,
              let urlHost = parts.percentEncodedHost?.lowercased() else { return false }
        let path = parts.percentEncodedPath
        switch parts.scheme?.lowercased() {
        case "https": return urlHost == host && (path == "/\(wanted)/" || path == "/\(wanted)")
        case appScheme: return urlHost == wanted && (path.isEmpty || path == "/")
        default: return false
        }
    }

    /// The text after the "#", exactly as written; empty when there is none.
    static func fragment(of url: URL) -> String {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedFragment ?? ""
    }

    /// The packed text of a version 1 fragment. A higher version needs a newer Fernlet; anything else has
    /// lost its start.
    static func packedText(inFragment fragment: String) throws(CoachLinkReadFailure) -> String {
        guard fragment.first == "v", let dot = fragment.firstIndex(of: ".") else { throw .incomplete }
        let digits = fragment[fragment.index(after: fragment.startIndex)..<dot]
        guard (1...4).contains(digits.utf8.count), digits.utf8.allSatisfy({ (0x30...0x39).contains($0) }),
              let version = Int(digits), version > 0 else { throw .incomplete }
        guard version == 1 else { throw .needsUpdate }
        return String(fragment[fragment.index(after: dot)...])
    }
}

nonisolated extension CoachLinkKind {
    /// Its one path segment on the website, and its host under the app's own scheme. FROZEN.
    var pathName: String {
        switch self {
        case .plan: "plan"
        case .recipe: "recipe"
        }
    }

    /// Its byte in the frame, "P" or "R". FROZEN.
    var frameByte: UInt8 {
        switch self {
        case .plan: 0x50
        case .recipe: 0x52
        }
    }
}
