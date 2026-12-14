import Foundation

/// The iPhone Duo screens' own words, from the approved drawings. Everything else they show is the iPhone's own copy.
nonisolated enum DuoCopy {
    /// Under cooking's ingredients.
    static let tickOff = LocalizedStringResource("duo.cooking.tickOff", defaultValue: "Tick things off as you use them.",
                                                 comment: "Cooking on an open iPhone Duo: under the ingredients, each of which has a checkbox")
    /// Spoken after the step being cooked.
    static let currentStep = LocalizedStringResource("duo.cooking.currentStep", defaultValue: "Current step",
                                                     comment: "Cooking on an open iPhone Duo, VoiceOver: spoken after the step being cooked in the list of all steps")

    /// The runner's half-speed chip under the moving figure.
    static let slow = LocalizedStringResource("duo.runner.slow", defaultValue: "Slow",
                                              comment: "Workout on an open iPhone Duo: a chip under the exercise's moving figure that plays it at half speed")

    /// The book's two pages, to VoiceOver.
    static let leftPage = LocalizedStringResource("duo.book.leftPage", defaultValue: "Left page",
                                                  comment: "Recipe book on an open iPhone Duo, VoiceOver: the page left of the fold")
    static let rightPage = LocalizedStringResource("duo.book.rightPage", defaultValue: "Right page",
                                                   comment: "Recipe book on an open iPhone Duo, VoiceOver: the page right of the fold")
    /// The contents page's heading, and where the first recipe's back arrow goes.
    static let contents = LocalizedStringResource("duo.book.contents", defaultValue: "Contents",
                                                  comment: "Recipe book on an open iPhone Duo: the heading of its first page, which lists the recipes")
    /// The shopping list's two pages.
    static let pickRecipes = LocalizedStringResource("duo.book.pickRecipes", defaultValue: "Pick recipes",
                                                     comment: "Shopping list on an open iPhone Duo: the heading of the left page, where recipes are ticked")
    static let yourList = LocalizedStringResource("duo.book.yourList", defaultValue: "Your list",
                                                  comment: "Shopping list on an open iPhone Duo: the heading of the right page, the combined list")

    /// "From 2 recipes", under Your list.
    static func fromRecipes(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("duo.book.fromRecipes", defaultValue: "From ^[\(count) recipe](inflect: true)",
                                comment: "Shopping list on an open iPhone Duo, under its heading. Argument: how many recipes it was made from")
    }

    /// A page arrow's spoken name.
    static func nextPage(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("duo.book.next", defaultValue: "Next page: \(name)",
                                comment: "Recipe book on an open iPhone Duo, VoiceOver: the arrow that turns the page. Argument: the recipe it turns to")
    }

    static func previousPage(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("duo.book.previous", defaultValue: "Previous page: \(name)",
                                comment: "Recipe book on an open iPhone Duo, VoiceOver: the arrow that turns back. Argument: the recipe it turns to, or Contents")
    }

    /// Under the recipe's name while cooking.
    static func servings(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("duo.cooking.servings", defaultValue: "For ^[\(count) serving](inflect: true)",
                                comment: "Cooking on an open iPhone Duo, under the recipe's name. Argument: how many servings are being cooked")
    }

    // MARK: The camera

    /// The button that makes the outer screen the viewfinder, and what VoiceOver calls it.
    static let selfie = LocalizedStringResource("duo.camera.selfie", defaultValue: "Selfie",
                                                comment: "Disposable camera on an open iPhone Duo: the button that shows the main camera's picture on the outer screen")
    static let selfieSpoken = LocalizedStringResource("duo.camera.selfie.spoken", defaultValue: "Selfie with the main camera, on the outer screen",
                                                      comment: "Disposable camera on an open iPhone Duo, VoiceOver: the Selfie button")
    /// Said when the outer screen comes on.
    static let selfieStarted = LocalizedStringResource("duo.camera.selfie.started", defaultValue: "Selfie with the main camera. Turn your iPhone round",
                                                       comment: "Disposable camera on an iPhone Duo, VoiceOver: said as the outer screen becomes the viewfinder")
    /// The outer screen's label, its way back, and the line under its shutter.
    static let selfieTitle = LocalizedStringResource("duo.camera.selfie.title", defaultValue: "Main camera · selfie",
                                                     comment: "On an iPhone Duo's outer screen while it is the camera's viewfinder: what the picture is")
    static let backInside = LocalizedStringResource("duo.camera.selfie.back", defaultValue: "Back to the inner screen",
                                                    comment: "On an iPhone Duo's outer screen while it is the camera's viewfinder, VoiceOver: the close button")
    static let selfieLine = LocalizedStringResource("duo.camera.selfie.line", defaultValue: "Tap the shutter or press the Camera Control.",
                                                    comment: "On an iPhone Duo's outer screen while it is the camera's viewfinder: how to take the photo. Camera Control is Apple's button")
}
