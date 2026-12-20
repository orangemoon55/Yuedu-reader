#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

extension PlaybackDecoderChoice {
    var localizedTitle: String {
        switch self {
        case .automatic: L10n.text("Automatic")
        case .hardware: L10n.text("Hardware Decoder")
        case .software: L10n.text("Software Decoder")
        }
    }
}

/// One real selection path, shared by the toolbar, overflow and failure view.
/// Never alias the quality/track selector to a decoder setting.
struct PlayerDecoderMenu: View {
    let session: PlaybackSession
    var used: () -> Void = {}

    var body: some View {
        WithPerceptionTracking {
            Menu {
                ForEach(PlaybackDecoderChoice.allCases, id: \.self) { choice in
                    Button {
                        session.chooseDecoder(choice)
                        used()
                    } label: {
                        if session.decoderChoice == choice {
                            Label(choice.localizedTitle, systemImage: "checkmark")
                        } else { Text(choice.localizedTitle) }
                    }
                    .disabled(choice != .automatic && !session.availableDecoders.contains(choice))
                    .accessibilityAddTraits(session.decoderChoice == choice ? [.isSelected] : [])
                    .accessibilityIdentifier("player.decoder." + choice.rawValue)
                }
            } label: {
                Label(L10n.text("Decoder"), systemImage: "cpu")
            }
            .accessibilityLabel(L10n.text("Decoder"))
            .accessibilityValue(session.decoderChoice.localizedTitle)
            .accessibilityIdentifier("player.decoder")
        }
    }
}
#endif
