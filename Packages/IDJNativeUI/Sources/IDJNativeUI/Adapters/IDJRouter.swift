import SwiftUI
// Shared exact upstream navigation dispatcher from STV/Telegram/Views/ChannelFeedView.swift
@MainActor enum Router {
    static var handler: ((Route) -> Void)?
    static func push(_ r: Route) { handler?(r) }
}
