import Foundation

/// The words of downloaded maps. The question, its two lines and its two buttons are the owner's (2026-12-27), used
/// word for word in setup and Settings. They say the host "isn't told" which area it is, and must never claim that
/// nobody can know: the key is in every phone that has the maps (Docs/No-Tracking-Wall.md §6).
nonisolated enum MapsCopy {
    /// The question.
    static let question = LocalizedStringResource("maps.question", defaultValue: "Download better maps?",
                                                  comment: "Downloaded maps: the setup page's heading, and Settings' confirmation title (owner-approved wording)")
    /// What it is.
    static let what = LocalizedStringResource(
        "maps.what", defaultValue: "Fernlet can download detailed map regions, such as rivers and trails, as you need them.",
        comment: "Downloaded maps: what they are (owner-approved wording)")
    /// Who sees what.
    static let privacy = LocalizedStringResource(
        "maps.privacy",
        defaultValue: "Files are encrypted and have meaningless names. Our host, Cloudflare, sees your internet address but isn't told which area you downloaded.",
        comment: "Downloaded maps: what the host sees (owner-approved wording). Keep 'isn't told': never say that nobody can know. Keep 'Cloudflare' as written")
    /// Yes.
    static let download = LocalizedStringResource("maps.download", defaultValue: "Download maps",
                                                  comment: "Downloaded maps: the button that says yes, and the Settings switch's name (owner-approved wording)")
    /// No.
    static let standard = LocalizedStringResource("maps.standard", defaultValue: "Use standard maps",
                                                 comment: "Downloaded maps: the button that says no (owner-approved wording)")
    /// Settings, once the switch goes off with maps on the iPhone: the question.
    static let deleteQuestion = LocalizedStringResource("maps.delete.question", defaultValue: "Delete downloaded maps?",
                                                        comment: "Settings, after downloads are turned off: ask whether to delete the maps already here")
    /// What each answer means.
    static let deleteDetail = LocalizedStringResource(
        "maps.delete.detail", defaultValue: "Downloads are off. The maps already on this iPhone can stay, or you can delete them.",
        comment: "Settings, after downloads are turned off: the message under 'Delete downloaded maps?'")
    /// Delete them.
    static let delete = LocalizedStringResource("maps.delete.confirm", defaultValue: "Delete maps",
                                                comment: "Settings: the button that deletes the downloaded maps")
    /// Keep them.
    static let keep = LocalizedStringResource("maps.delete.keep", defaultValue: "Keep maps",
                                              comment: "Settings: the button that keeps the downloaded maps after downloads are turned off")
}
