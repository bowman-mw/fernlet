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

/// Takes out of a link everything that could say more than which page it is, before it goes to a household, and from one that
/// came out of one (household step 2e). What a person searched for is never sent, and a shop puts it in the address of the
/// product they then opened ("?keywords=low+sodium"). So of everything after the "?" only what names the item itself stays, by
/// a short list of names, and only where its value looks like a number or a code. Stricter than ``SharedLinkCleaning``, which
/// the rest of the app keeps its links with.
public nonisolated enum HouseholdLinkCleaning {
    /// The query parameters that name the item a page is about, in lower case. Everything else goes.
    static let itemParameters: Set<String> = [
        "id", "p", "pid", "sku", "product", "productid", "product_id", "item", "itemid", "variant", "v"
    ]
    /// The longest value one of them is kept with: a UUID with its dashes is 36.
    static let maxValueCharacters = 40

    /// `url` with, of its query, only what names the item (each parameter once), and without a fragment, a user name and a
    /// password. A link with none of those comes back unchanged, so cleaning twice is cleaning once.
    public static func cleaned(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.query != nil || parts.fragment != nil || parts.user != nil || parts.password != nil else { return url }
        (parts.fragment, parts.user, parts.password) = (nil, nil, nil)
        var seen: Set<String> = []
        let kept = (parts.queryItems ?? []).filter { namesTheItem($0) && seen.insert($0.name.lowercased()).inserted }
        parts.queryItems = kept.isEmpty ? nil : kept
        return parts.url ?? url
    }

    /// The same for a link kept as text. Text that is no link loses what stands after a "?" or "#", and is else left as it is.
    public static func cleaned(_ link: String) -> String {
        guard link.contains(where: { "?#@".contains($0) }) else { return link }
        guard let url = URL(string: link) else { return String(link.prefix { $0 != "?" && $0 != "#" }) }
        return cleaned(url).absoluteString
    }

    /// Whether a parameter only says which item it is: a known name, and a short value of letters, digits, "-" and "_".
    private static func namesTheItem(_ parameter: URLQueryItem) -> Bool {
        guard itemParameters.contains(parameter.name.lowercased()), let value = parameter.value,
              !value.isEmpty, value.utf8.count <= maxValueCharacters else { return false }
        return value.utf8.allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "a") ... UInt8(ascii: "z"), UInt8(ascii: "A") ... UInt8(ascii: "Z"),
                 UInt8(ascii: "0") ... UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "_"): true
            default: false
            }
        }
    }
}
