import Foundation
import Testing
@testable import CodaCore

@Suite("Unified capsule-expanded player state and adaptive geometry")
struct ChangyishouExpandedPlayerTests {
    @Test func referencePageEncodingAndInitialState() {
        let state = ChangyishouExpandedPlayerState()
        #expect(ChangyishouPlayerPage.cover.rawValue == 0)
        #expect(ChangyishouPlayerPage.lyrics.rawValue == 1)
        #expect(state.page == .cover)
        #expect(state.panel == nil)
    }

    @Test func explicitPageSwitchClosesPanelAndIsIdempotent() {
        var state = ChangyishouExpandedPlayerState()
        state.togglePanel(.queue)
        state.setLyrics(true)
        #expect(state.page == .lyrics && state.panel == nil)
        state.setLyrics(true)
        #expect(state.page == .lyrics && state.panel == nil)
        state.togglePanel(.comments)
        state.setLyrics(false)
        #expect(state.page == .cover && state.panel == nil)
    }

    @Test func panelsNeverChangeUnderlyingPageAndReturnToIt() {
        for lyrics in [false, true] {
            for panel in [ChangyishouPlayerPanel.queue, .comments, .playlist] {
                var state = ChangyishouExpandedPlayerState()
                state.setLyrics(lyrics)
                let page = state.page
                state.togglePanel(panel)
                #expect(state.panel == panel && state.page == page)
                state.togglePanel(panel)
                #expect(state.panel == nil && state.page == page)
                state.togglePanel(.queue)
                state.togglePanel(.comments)
                #expect(state.panel == .comments && state.page == page)
                state.closePanel()
                #expect(state.panel == nil && state.page == page)
            }
        }
    }

    @Test func dismissalOrTrackChangeResetDoesNotRetainPanel() {
        var state = ChangyishouExpandedPlayerState()
        state.setLyrics(true)
        state.togglePanel(.playlist)
        state.reset()
        #expect(state.page == .cover && state.panel == nil)
        state.reset()
        #expect(state == ChangyishouExpandedPlayerState())
    }

    @Test func allDeviceSizesUseOneBoundedGeometryPolicy() {
        for (size, split, compact, width) in [
            (CGSize(width: 320, height: 568), false, false, CGFloat(288)),
            (CGSize(width: 390, height: 844), false, false, CGFloat(342)),
            (CGSize(width: 844, height: 390), true, true, CGFloat(600)),
            (CGSize(width: 1024, height: 768), true, false, CGFloat(600)),
            (CGSize(width: 768, height: 1024), false, false, CGFloat(600)),
            (CGSize(width: 280, height: 240), false, true, CGFloat(248))
        ] {
            let layout = ChangyishouExpandedPlayerLayout(size: size)
            #expect(layout.isSplit == split)
            #expect(layout.isCompact == compact)
            #expect(layout.footerWidth == width)
            #expect(layout.transportHeight >= 44)
            #expect(layout.footerWidth <= layout.contentWidth)
        }
    }

    @Test func nonfiniteAndNegativeGeometryNeverEscapesBounds() {
        for size in [CGSize.zero, CGSize(width: -1, height: -1),
                     CGSize(width: CGFloat.nan, height: CGFloat.infinity)] {
            let layout = ChangyishouExpandedPlayerLayout(size: size)
            #expect(layout.contentWidth == 0)
            #expect(layout.footerWidth == 0)
            #expect(!layout.isSplit)
        }
    }
}
