import Foundation

/// The addresses a coach link can have, and the text each carries after its "#".
///
/// `https://fernlet.com/plan/#…` and `https://fernlet.com/recipe/#…`, or the app's own scheme,
/// `fernlet://plan/#…` and `fernlet://recipe/#…`. A browser never sends what follows the "#", so a web
/// server sees only `/plan/` or `/recipe/`. Fernlet itself never requests either address.
nonisolated enum CoachLinkAddress {
    /// The website's host. A link's name for itself, not a place the app connects to.
    static let host = "fernlet.com"
    /// The app's own scheme.
    static let appScheme = "fernlet"
    /// What the packed text starts with in version 1.
    static let versionPrefix = "v1."

    /// The https address carrying `packed`, or nil if it is no URL.
    static func url(kind: CoachLinkKind, packed: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = "/\(kind.pathName)/"
        parts.percentEncodedFragment = versionPrefix + packed
        return parts.url
    }

    /// What `url`'s scheme, host and path say it is, or nil when it is no coach link. Only an exact address
    /// counts: https or the app's scheme, no port, user or query, the final slash optional.
    static func kind(of url: URL) -> CoachLinkKind? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.percentEncodedQuery == nil, parts.port == nil,
              parts.percentEncodedUser == nil, parts.percentEncodedPassword == nil,
              let urlHost = parts.percentEncodedHost?.lowercased() else { return nil }
        let path = parts.percentEncodedPath
        switch parts.scheme?.lowercased() {
        case "https":
            guard urlHost == host else { return nil }
            return CoachLinkKind.allCases.first { path == "/\($0.pathName)/" || path == "/\($0.pathName)" }
        case appScheme:
            guard path.isEmpty || path == "/" else { return nil }
            return CoachLinkKind.allCases.first { urlHost == $0.pathName }
        default:
            return nil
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
