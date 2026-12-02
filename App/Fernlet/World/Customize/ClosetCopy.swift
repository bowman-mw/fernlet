import Foundation
import FernletDomainModel

/// The closet's words (game feel item 4, review page "Sprout's Closet", approved 2026-12-02), in one place
/// so the Spanish catalogs have one list to follow.
nonisolated enum ClosetCopy {
    /// "Passport": the Back on the Wardrobe's plate when the passport book opened it.
    static let passport = LocalizedStringResource("passport.title", defaultValue: "Passport",
                                                  comment: "Sprout's passport: its title, and the word on Back from a page it opened")

    /// "Back": the plate's Back when the closet was opened from a slot page.
    static let back = LocalizedStringResource("Back", comment: "Back button: returns to the previous page")

    /// A tab's name.
    static func tab(_ tab: ClosetTab) -> LocalizedStringResource {
        switch tab {
        case .all: LocalizedStringResource("closet.tab.all", defaultValue: "All", comment: "Wardrobe tab: every item in the closet")
        case .hats: LocalizedStringResource("closet.tab.hats", defaultValue: "Hats", comment: "Wardrobe tab and group sign: hats")
        case .face: LocalizedStringResource("closet.tab.face", defaultValue: "Face", comment: "Wardrobe tab and group sign: glasses, masks and other face items")
        case .outfits: LocalizedStringResource("closet.tab.outfits", defaultValue: "Outfits", comment: "Wardrobe tab and group sign: clothing")
        case .held: LocalizedStringResource("closet.tab.held", defaultValue: "Held", comment: "Wardrobe tab and group sign: things the companion carries. Keep it short")
        }
    }

    /// A sort's name, on the sort button and in its menu.
    static func sort(_ sort: ClosetSort) -> LocalizedStringResource {
        switch sort {
        case .byType: LocalizedStringResource("closet.sort.byType", defaultValue: "By type", comment: "Wardrobe sort: grouped under a sign per kind of item")
        case .newest: LocalizedStringResource("closet.sort.newest", defaultValue: "Newest", comment: "Wardrobe sort: most recently made first")
        case .name: LocalizedStringResource("closet.sort.name", defaultValue: "Name", comment: "Wardrobe sort: alphabetical by the item's name")
        case .wornLately: LocalizedStringResource("closet.sort.wornLately", defaultValue: "Worn lately", comment: "Wardrobe sort: what the companion wore most recently first")
        }
    }

    static let sortTitle = LocalizedStringResource("closet.sort.title", defaultValue: "Sort", comment: "Wardrobe: the sort menu's spoken name")

    /// The search field's prompt, naming what it searches.
    static func searchPrompt(_ tab: ClosetTab) -> LocalizedStringResource {
        switch tab {
        case .all: LocalizedStringResource("closet.search.all", defaultValue: "Search everything", comment: "Wardrobe search field on the All tab")
        case .hats: LocalizedStringResource("closet.search.hats", defaultValue: "Search hats", comment: "Wardrobe search field on the Hats tab")
        case .face: LocalizedStringResource("closet.search.face", defaultValue: "Search face items", comment: "Wardrobe search field on the Face tab")
        case .outfits: LocalizedStringResource("closet.search.outfits", defaultValue: "Search outfits", comment: "Wardrobe search field on the Outfits tab")
        case .held: LocalizedStringResource("closet.search.held", defaultValue: "Search held items", comment: "Wardrobe search field on the Held tab")
        }
    }

    static let search = LocalizedStringResource("closet.search", defaultValue: "Search", comment: "Wardrobe: the search button's spoken name")
    static let cancel = LocalizedStringResource("closet.search.cancel", defaultValue: "Cancel", comment: "Wardrobe: closes the search field")

    /// The plus tile that opens the Studio, for one type or (nil) any.
    static func designNew(_ slot: ItemSlot?) -> LocalizedStringResource {
        switch slot {
        case nil: LocalizedStringResource("Design a new item", comment: "Wardrobe: the plus tile that opens the Creation Studio")
        case .hat: LocalizedStringResource("closet.design.hat", defaultValue: "Design a new hat", comment: "Wardrobe: the plus tile that opens the Creation Studio on a hat")
        case .face: LocalizedStringResource("closet.design.face", defaultValue: "Design a new face item", comment: "Wardrobe: the plus tile that opens the Creation Studio on a face item")
        case .body: LocalizedStringResource("closet.design.body", defaultValue: "Design a new outfit", comment: "Wardrobe: the plus tile that opens the Creation Studio on an outfit")
        case .heldItem: LocalizedStringResource("closet.design.held", defaultValue: "Design a new held item", comment: "Wardrobe: the plus tile that opens the Creation Studio on a held item")
        }
    }

    static let emptyTabTitle = LocalizedStringResource("closet.emptyTab.title", defaultValue: "Nothing of your own here yet",
                                                       comment: "Wardrobe: a tab with no items the person made or got")
    static let emptyTabDetail = LocalizedStringResource("closet.emptyTab.detail", defaultValue: "Draw one in the Creation Studio and it lands here.",
                                                        comment: "Wardrobe: under the empty-tab title")
    static func noMatch(_ query: String) -> LocalizedStringResource {
        LocalizedStringResource("closet.search.none", defaultValue: "Nothing here called “\(query)”",
                                comment: "Wardrobe search with no results; the argument is what was typed")
    }
    static let searchEverything = LocalizedStringResource("closet.search.everything", defaultValue: "Search everything",
                                                          comment: "Wardrobe: after a search on one tab found nothing, searches every tab")

    // The long-press menu (and VoiceOver's actions).
    static let wear = LocalizedStringResource("closet.action.wear", defaultValue: "Wear", comment: "Wardrobe item action: put it on the companion")
    static let takeOff = LocalizedStringResource("closet.action.takeOff", defaultValue: "Take off", comment: "Wardrobe item action: take it off the companion")
    static let editDrawing = LocalizedStringResource("closet.action.edit", defaultValue: "Edit drawing", comment: "Wardrobe item action: open it in the Creation Studio")
    static let rename = LocalizedStringResource("closet.action.rename", defaultValue: "Rename", comment: "Wardrobe item action: give it a new name")
    static let list = LocalizedStringResource("closet.action.list", defaultValue: "List in your shop", comment: "Wardrobe item action: offer it to friends nearby")
    static let unlist = LocalizedStringResource("closet.action.unlist", defaultValue: "Take out of your shop", comment: "Wardrobe item action: stop offering it")
    static let changeColor = LocalizedStringResource("closet.action.color", defaultValue: "Change color", comment: "Wardrobe: a starter piece's action that opens its color choices")
    static let delete = LocalizedStringResource("closet.action.delete", defaultValue: "Delete", comment: "Wardrobe item action: delete it (asks first)")
    static func renameTitle(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("closet.rename.title", defaultValue: "Rename “\(name)”", comment: "Wardrobe: the rename prompt's title; the argument is the item's name")
    }
    static let renameField = LocalizedStringResource("closet.rename.field", defaultValue: "Name", comment: "Wardrobe: the rename prompt's text field")
    static let save = LocalizedStringResource("closet.rename.save", defaultValue: "Save", comment: "Wardrobe: saves the new name")

    // What a tile says to VoiceOver, and the short line after a change.
    static let worn = LocalizedStringResource("closet.state.worn", defaultValue: "Worn", comment: "Wardrobe tile, spoken: the companion wears it now")
    static let inShop = LocalizedStringResource("closet.state.inShop", defaultValue: "In your shop", comment: "Wardrobe tile, spoken: it is listed in the person's shop")
    static func cameWith(_ companion: String) -> LocalizedStringResource {
        LocalizedStringResource("closet.state.starter", defaultValue: "Came with \(companion)",
                                comment: "Wardrobe tile, spoken: a piece the companion had from the start; the argument is the companion's name")
    }
    static func nowWearing(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("closet.change.on", defaultValue: "Now wearing \(name)", comment: "Wardrobe: the short line after putting something on")
    }
    static func tookOff(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("closet.change.off", defaultValue: "Took off \(name)", comment: "Wardrobe: the short line after taking something off")
    }
    static let folded = LocalizedStringResource("closet.sign.folded", defaultValue: "Folded", comment: "Wardrobe group sign, spoken: its items are hidden")
    static let open = LocalizedStringResource("closet.sign.open", defaultValue: "Open", comment: "Wardrobe group sign, spoken: its items show")

    // Under Sprout.
    static let look = LocalizedStringResource("closet.look", defaultValue: "Look", comment: "Wardrobe: the button under the companion that opens body, hair, eyes, pattern and backdrop")
    static let shop = LocalizedStringResource("closet.shop", defaultValue: "Shop", comment: "Wardrobe: the button under the companion that opens Your shop")
    static func lookTitle(_ companion: String) -> LocalizedStringResource {
        LocalizedStringResource("closet.look.title", defaultValue: "\(companion)'s look", comment: "Wardrobe: the Look sheet's title; the argument is the companion's name")
    }
}
