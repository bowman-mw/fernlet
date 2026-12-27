import FernletFoundation
import FernletLook
import FernletUI
import SwiftUI

/// "Receive plans and recipes": the switch for one coach, on their page.
struct CoachLinkReceivingRow: View {
    let coachName: String
    let read: () throws -> Bool
    let write: (Bool) throws -> Void
    /// Nil until it could be read: then there is nothing to switch.
    @State private var isOn: Bool?

    var body: some View {
        Toggle(isOn: Binding(get: { isOn ?? true }, set: change)) {
            HStack(spacing: 14) {
                CoachMeetIcon(sprite: WorldSprites.flag)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: String(localized: "coachLink.receive.title", defaultValue: "Receive plans and recipes",
                                          comment: "A switch on a coach's page: whether their plans and recipes may arrive"))
                        .font(FernletFramedFont.rowTitle).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                    Text(verbatim: CoachLinkCopy.receiveDetail(CoachLinkCopy.called(coachName)))
                        .font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                }
            }
        }
        .toggleStyle(FernletFramedToggleStyle())
        .disabled(isOn == nil)
        .onAppear(perform: reread)
        .accessibilityIdentifier("coachLink.receive")
    }

    private func reread() {
        do {
            isOn = try read()
        } catch {
            FernletAuditLog.log("coachLink.receiving.unreadable")
        }
    }

    /// Moves the switch only once the choice is written.
    private func change(_ isOn: Bool) {
        do {
            try write(isOn)
            self.isOn = isOn
        } catch {
            FernletAuditLog.log("coachLink.receiving.notSaved")
        }
    }
}
