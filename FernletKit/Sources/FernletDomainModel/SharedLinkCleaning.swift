import Foundation

/// Takes out of a link what only says who shared it: before it is kept with a recipe, and before it goes to a household.
public nonisolated enum SharedLinkCleaning {
    /// Query parameters that only identify who shared a link.
    public static let trackingParameters: Set<String> = [
        "igsh", "igshid", "_r", "_t", "fbclid", "gclid", "is_from_webapp", "sender_device", "share_id"
    ]

    /// `url` without its share-tracking parameters (`igsh`, `_r`, `_t`, `utm_…`) and without a fragment.
    public static func cleaned(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.fragment = nil
        let kept = (parts.queryItems ?? []).filter {
            let name = $0.name.lowercased()
            return !trackingParameters.contains(name) && !name.hasPrefix("utm_")
        }
        parts.queryItems = kept.isEmpty ? nil : kept
        return parts.url ?? url
    }

    /// The same for a link kept as text; text that is no link stays as it is.
    public static func cleaned(_ link: String) -> String {
        guard link.contains("?") || link.contains("#"), let url = URL(string: link) else { return link }
        return cleaned(url).absoluteString
    }
}
