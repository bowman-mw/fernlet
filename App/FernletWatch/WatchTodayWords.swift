import Foundation

/// The words of the Today page and the pages it opens (watch plan step 11, picks C, G, H, I): the iPhone's own for the same
/// thing, with its Spanish, and the two the owner approved for the watch on 2026-12-21.
enum WatchTodayWords {
    /// "2 of 4", under Water on the Today page.
    static func count(_ bottles: Int, of target: Int) -> LocalizedStringResource {
        LocalizedStringResource("\(bottles) of \(target)", comment: "Apple Watch, Today page: today's bottles of water against the day's target, under 'Water'. VoiceOver says the bottles too.")
    }

    /// "2 of 4 bottles", spoken.
    static func progress(_ bottles: Int, of target: Int) -> LocalizedStringResource {
        LocalizedStringResource("widget.water.progress", defaultValue: "\(bottles) of \(target) bottles",
                                comment: "Today's water against the day's target, on Apple Watch. The noun follows the TARGET ('1 of 1 bottle', '2 of 4 bottles')")
    }

    /// "of 4 bottles", beside the big number.
    static func ofTarget(_ target: Int) -> LocalizedStringResource {
        LocalizedStringResource("widget.water.ofTarget", defaultValue: "of \(target) bottles",
                                comment: "Apple Watch, Water page: beside today's bottle count, the day's target. Plural on the target ('of 1 bottle')")
    }

    /// "9 / 12", beside one drop.
    static func fraction(_ bottles: Int, of target: Int) -> LocalizedStringResource {
        LocalizedStringResource("widget.water.fraction", defaultValue: "\(bottles) / \(target)",
                                comment: "Today's bottles of water over the day's target, beside one water drop on Apple Watch. Example: '9 / 12'")
    }

    static var addBottle: LocalizedStringResource {
        LocalizedStringResource("Add a bottle of water", comment: "Apple Watch, Water page: VoiceOver's name for the + button.")
    }

    static var removeBottle: LocalizedStringResource {
        LocalizedStringResource("Remove a bottle", comment: "Apple Watch, Water page: VoiceOver's name for the − button.")
    }

    static var waiting: LocalizedStringResource {
        LocalizedStringResource("Waiting for your iPhone", comment: "Apple Watch, Water page: a bottle tapped on the watch hasn't reached the iPhone yet. It counts already.")
    }

    static var feeling: LocalizedStringResource {
        LocalizedStringResource("Feeling", comment: "Apple Watch: the button and the title of the page that asks how today feels. A noun, the person's mood.")
    }

    static var logged: LocalizedStringResource {
        LocalizedStringResource("Logged", comment: "Apple Watch, after a tap on how today feels. It never says which feeling.")
    }

    static var onItsWay: LocalizedStringResource {
        LocalizedStringResource("On its way to your iPhone.", comment: "Apple Watch, under 'Logged': the feeling is sent to the iPhone, which keeps it.")
    }
}
