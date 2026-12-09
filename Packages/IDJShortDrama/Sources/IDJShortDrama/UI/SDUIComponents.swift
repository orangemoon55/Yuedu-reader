// SPDX-License-Identifier: GPL-3.0-only
// Readcc isolated video UI. Original implementation; no upstream code copied.
import SwiftUI

@MainActor
struct SDStatusView: View {
    let title: String
    let message: String
    var symbol = "exclamationmark.triangle"
    var actionTitle = "重试"
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: symbol).font(.largeTitle).accessibilityHidden(true)
            Text(title).font(.headline)
            Text(message).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let action {
                Button(actionTitle, action: action)
                    .frame(minWidth: 44, minHeight: 44).buttonStyle(.bordered)
            }
        }
        .padding(24).frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}

@MainActor
struct SDItemRow: View {
    @ObservedObject var store: SDStore
    let item: SDItem
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            SDCoverView(store: store, item: item, maxPixel: 256)
                .frame(width: 56, height: 72).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(minHeight: 72).padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

// Do not display untrusted provider URLs, credentials or scripts in generic errors.
// Technical details remain in the core; UI recovery does not expose NSError.userInfo.
func sdErrorMessage(_ error: Error) -> String {
    if error is CancellationError { return "操作已取消。" }
    return "操作未完成。请检查片源是否已启用、网络是否可用，或更换片源后重试。"
}
