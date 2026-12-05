import Foundation
import Testing
@testable import CodaCore

@Suite("Embedded recommendation chrome regressions")
struct CodaEmbeddedUIRegressionTests {
    @Test func embeddedPhoneUsesCustomChromeEvenWhenNativeTabsAreAvailable() {
        for native in [false, true] {
            #expect(!CodaEmbeddedUIPolicy.usesNativePhoneTabs(embedded: true, nativeAvailable: native))
            #expect(CodaEmbeddedUIPolicy.usesNativePhoneTabs(embedded: false, nativeAvailable: native) == native)
        }
    }
    @Test func returnRequiresEmbeddedRecommendationAndDedicatedAction() {
        for embedded in [false, true] {
            for home in [false, true] {
                for action in [false, true] {
                    #expect(CodaEmbeddedUIPolicy.canReturnToBookshelf(embedded: embedded,
                        recommendation: home, hasAction: action) == (embedded && home && action))
                }
            }
        }
    }
    @Test func readingContextMenuRequiresEmbeddedRecommendationAndDedicatedAction() {
        for embedded in [false, true] {
            for home in [false, true] {
                for action in [false, true] {
                    #expect(CodaEmbeddedUIPolicy.showsReadingContextMenu(embedded: embedded,
                        recommendation: home, hasAction: action) == (embedded && home && action))
                }
            }
        }
    }
    @Test func preferenceHidesOnlyGuestLikedSection() {
        for login in [false, true] {
            for show in [false, true] {
                #expect(CodaEmbeddedUIPolicy.showsLikedRecommendations(
                    loggedIn: login, showLoginRequired: show) == (login || show))
            }
        }
    }
    @Test func defaultHostMetricsAddSixPointsToPreviousHostHeight() {
        let metrics = ReadccTabBarMetrics()
        #expect(metrics.iconSize == 24)
        #expect(metrics.contentHeight == 58)
        #expect(metrics.height == 66)
        #expect(metrics.height - 56 == 10)
        #expect(ReadccTabBarMetrics(showsLabels: false).height == 66)
    }
    @Test func metricsPreserveCustomIconsAndScaledTwoLineText() {
        for icon: CGFloat in [20, 24, 28, 36] {
            for line: CGFloat in [15, 22, 36] {
                for accessibility in [false, true] {
                    let metrics = ReadccTabBarMetrics(iconSize: icon, labelLineHeight: line,
                                                     accessibilityText: accessibility)
                    #expect(metrics.iconSize == icon)
                    #expect(metrics.height == max(52, icon + line * (accessibility ? 2 : 1) + 6) + 8 + 6)
                }
            }
        }
        #expect(ReadccTabBarMetrics(iconSize: .nan, labelLineHeight: .infinity).height == 66)
    }
    @Test func stationaryHoldReturnsOnceAndNeverBecomesTapOrDrag() {
        var touch = CodaTabBarInteraction()
        touch.begin(index: 0)
        let firstHold = touch.recognizeHold(allowed: true)
        #expect(firstHold)
        let repeatedHold = touch.recognizeHold(allowed: true)
        #expect(!repeatedHold)
        touch.move(horizontal: 150, vertical: 0)
        #expect(!touch.isDragging)
        let finish = touch.finish(index: 1, inside: true)
        #expect(finish == .none)
        #expect(touch.startIndex == nil)
    }
    @Test func slowNineToSeventeenPointDragCanNeverReturnOrTap() {
        for distance: CGFloat in [8, 9, 12, 17] {
            var touch = CodaTabBarInteraction()
            touch.begin(index: 0)
            touch.move(horizontal: distance, vertical: 0)
            let hold = touch.recognizeHold(allowed: true)
            #expect(!hold)
            let finish = touch.finish(index: 1, inside: true)
            #expect(finish == .drag(1))
        }
    }
    @Test func cancellationDoesNotSwallowTheNextTap() {
        var touch = CodaTabBarInteraction()
        touch.begin(index: 0)
        let hold = touch.recognizeHold(allowed: true)
        #expect(hold)
        touch.cancel()
        touch.begin(index: 2)
        let finish = touch.finish(index: 2, inside: true)
        #expect(finish == .tap(2))
    }
    @Test func outsideAndVerticalMovementDoNotTapOrReturn() {
        var touch = CodaTabBarInteraction()
        touch.begin(index: 0)
        let outside = touch.finish(index: 0, inside: false)
        #expect(outside == .none)
        touch.begin(index: 0)
        touch.move(horizontal: 0, vertical: 9)
        let verticalHold = touch.recognizeHold(allowed: true)
        #expect(!verticalHold)
        let verticalFinish = touch.finish(index: 0, inside: true)
        #expect(verticalFinish == .none)
        touch.begin(index: 1)
        let disallowedHold = touch.recognizeHold(allowed: false)
        #expect(!disallowedHold)
        let finish = touch.finish(index: 1, inside: true)
        #expect(finish == .tap(1))
    }
}
