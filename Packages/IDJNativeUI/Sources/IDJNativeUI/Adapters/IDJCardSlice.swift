import SwiftUI

/// A list-row background that draws one slice of a rounded card (first / middle / last row).
struct CardSlice: View {
    var first: Bool
    var last: Bool
    var radius: CGFloat = 18
    var body: some View {
        CompatUnevenRoundedRectangle(topLeadingRadius: first ? radius : 0, bottomLeadingRadius: last ? radius : 0,
                               bottomTrailingRadius: last ? radius : 0, topTrailingRadius: first ? radius : 0, style: .continuous)
            .fill(STVTheme.card)
    }
}
