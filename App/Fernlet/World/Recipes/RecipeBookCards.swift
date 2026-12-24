import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// The recipe book's three equal secondaries (`b2-recipe-book`: "+ Create", the planner's book and the
/// list's box), small framed buttons with pixel icons, stacked at accessibility sizes.
struct RecipeBookToolButtonLabel: View {
    let title: Text
    let sprite: WorldSprite?
    var usesPlusIcon = false

    var body: some View {
        HStack(spacing: 7) {
            if usesPlusIcon {
                FernletIcon(.plus, scale: 2)
            } else if let sprite {
                WorldSpriteView(sprite: sprite, scale: 2)
            }
            title
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }
}
