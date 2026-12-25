import FernletFoundation
import FernletLook
import FernletUI
import SwiftUI

/// "Receive plans and recipes": the switch for one coach.
///
/// **Not in the app yet.** Its place is the coach's own page, in Settings under Your coach, and that page
/// comes with pairing. Until then only a test and its DEBUG scene draw this row.
struct CoachLinkReceivingRow: View {
    let coachID: UUID
    let coachName: String
    let choices: CoachLinkReceivingChoices
    @State private var isOn = true

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: change)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: String(localized: "coachLink.receive.title", defaultValue: "Receive plans and recipes",
                                                          comment: "A switch on a coach's page: whether their plans and recipes may arrive"))
                    .font(FernletFramedFont.rowTitle).fernletWrappingText()
                Text(verbatim: CoachLinkCopy.receiveDetail(CoachLinkCopy.called(coachName)))
                    .font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
            }
        }
        .toggleStyle(FernletFramedToggleStyle())
        .onAppear(perform: read)
        .accessibilityIdentifier("coachLink.receive")
    }

    private func read() {
        do {
            isOn = try choices.isReceiving(from: coachID)
        } catch {
            FernletAuditLog.log("coachLink.receiving.unreadable")
        }
    }

    /// Moves the switch only once the choice is written.
    private func change(_ isOn: Bool) {
        do {
            try choices.setReceiving(isOn, from: coachID)
            self.isOn = isOn
        } catch {
            FernletAuditLog.log("coachLink.receiving.notSaved")
        }
    }
}
