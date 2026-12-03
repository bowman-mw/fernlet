// RecipeSiteLines.swift
// AIProviders
//
// A page's text as Safari hands it over holds the site's own buttons and counts around a post's caption
// ("Log in", "For You", "12.4K", "You may like"; 2026-12-03). They are no recipe: "Log in" was its name and
// "You may like" an ingredient. Taken off only where several stand together, so a recipe's own short line
// is safe.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeLineNoise` pins them.

import Foundation
import FernletDomainModel

/// Tells a site's own lines from a post's. See the file header.
nonisolated enum RecipeSiteLines {
    /// What the sites' buttons and labels say, folded.
    static let buttons: Set<String> = [
        "log in", "login", "sign up", "for you", "explore", "following", "follow", "followers", "likes", "like", "comments", "comment", "reply", "replies", "view replies", "view more", "view all comments", "see more",
        "show more", "search", "upload", "live", "messages", "profile", "home", "reels", "friends", "activity", "you may like", "more videos", "log in to comment", "log in to see posts", "log in to follow creators", "add comment", "add a comment",
        "original audio", "copy link", "send", "share", "save", "report", "keyboard shortcuts", "get app", "open app", "watch in app", "use app", "download", "company", "program", "terms & policies", "terms", "privacy", "help", "about",
        "newsroom", "careers", "sponsored", "shop", "tiktok", "instagram", "iniciar sesion", "registrarse", "para ti", "explorar", "seguir", "siguiendo", "compartir", "comentarios", "me gusta"
    ]
    /// Fewest of them for a text to be a page of one of the sites.
    static let fewestButtons = 3
    /// A count under a button, a handle alone, the sound a video plays. FROZEN.
    static let counts = #"^\d[\d.,]*\s*[KMkm]?$"#
    static let handle = #"^@?[A-Za-z0-9]+(?:[._][A-Za-z0-9]+)+$"#
    static let sound = #"^(?:original\s+(?:sound|audio)|sonido\s+original)\b.*$"#

    /// `raw` without the site's lines, when several stand in it; unchanged otherwise.
    static func removed(from raw: [String]) -> [String] {
        let isButton = { (line: String) -> Bool in
            let folded = RecipeLineNoise.bare(line)
            return buttons.contains(folded) || RecipeLineText.has(sound, in: folded)
        }
        guard raw.filter(isButton).count >= fewestButtons else { return raw }
        return raw.filter { line in
            let text = line.trimmingCharacters(in: .whitespaces)
            return text.isEmpty || !(isButton(text) || RecipeLineText.has(counts, in: text) || RecipeLineText.has(handle, in: text))
        }
    }
}
