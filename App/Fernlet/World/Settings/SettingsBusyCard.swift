import FernletUI
import SwiftUI

/// The busy card over a dimmed page while Settings does something long and irreversible
/// (`b3-deleting`, approved 2026-10-24): "Deleting everything…" or "Updating storage settings…" on
/// paper in a 2-pt ink frame with the solid shadow, after the pixel ring (``FernletUI/FernletLoadingMark``). Without the framed look
/// it is today's cream card with the system spinner.
///
/// The ring is decorative (hidden from VoiceOver): the sentence is the label, and on the app's
/// most consequential busy state a doubled or empty utterance is least welcome.
struct SettingsBusyCard: View {
    let text: LocalizedStringKey
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if let look {
            let shape = RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius, style: .continuous)
            HStack(spacing: 14) {
                FernletLoadingMark(.ring, tint: look.text)
                Text(text)
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(look.text)
                    .fernletWrappingText()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .background(look.paper, in: shape)
            .overlay(shape.strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(look.shadow).offset(y: 3) }
            .padding(.horizontal, 32)
        } else {
            VStack(spacing: 12) {
                FernletLoadingMark(.ring, tint: Color.moss)
                Text(text)
                    .font(.fernlet(.body))
                    .foregroundStyle(Color.bark)
            }
            .padding(20)
            .background(Color.cream, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}
