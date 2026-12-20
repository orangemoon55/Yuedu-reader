#if os(iOS)
import SwiftUI

/// SF Symbols at one font size do NOT share an ink box (the bubble/AirPlay
/// symbols are wider than the circle variants). Resize the symbol artwork, not
/// just its button frame. Keep the glyph's natural aspect ratio within 24pt;
/// every control then owns the same 44pt target and the row supplies one gap.
struct PlayerToolbarGlyph: View {
    let symbol: String
    static let artworkSize: CGFloat = 24
    static let targetSize: CGFloat = 44

    var body: some View {
        Image(systemName: symbol)
            .resizable()
            .scaledToFit()
            .font(.system(size: Self.artworkSize, weight: .regular))
            .symbolRenderingMode(.monochrome)
            .frame(width: Self.artworkSize, height: Self.artworkSize)
            .frame(width: Self.targetSize, height: Self.targetSize)
            .contentShape(Rectangle())
            .accessibilityHidden(true)
    }
}

#Preview("Player toolbar optical sizes") {
    HStack(spacing: 8) {
        ForEach(["airplayvideo", "text.bubble", "arrow.up.left.and.arrow.down.right.circle", "waveform.circle", "ellipsis.circle"], id: \.self) {
            PlayerToolbarGlyph(symbol: $0)
        }
    }.foregroundStyle(.white).padding().background(.black)
}
#endif
