import XCTest
@testable import FocusCore

final class ReducerAndStatusTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 20_000)

    func testSetFocusNormalizesInputAndAdvancesRevision() {
        var state = FocusState(updatedAt: now.addingTimeInterval(-1))
        let result = FocusReducer.reduce(
            &state,
            action: .setFocus(text: "  Ship build  ", detail: "  Then rest "),
            at: now
        )

        XCTAssertTrue(result.didChange)
        XCTAssertEqual(state.focusText, "Ship build")
        XCTAssertEqual(state.detailText, "Then rest")
        XCTAssertEqual(state.focusStartedAt, now)
        XCTAssertEqual(state.revision, 1)
        XCTAssertEqual(state.updatedAt, now)
    }

    func testNoOpDoesNotAdvanceRevision() {
        var state = FocusState(focusText: "Write", focusStartedAt: now, revision: 4, updatedAt: now)
        let result = FocusReducer.reduce(&state, action: .setFocus(text: "Write"), at: now)
        XCTAssertFalse(result.didChange)
        XCTAssertEqual(state.revision, 4)
    }

    func testCompleteArchivesExactlyOnce() {
        var state = FocusState(focusText: "Write", focusStartedAt: now)
        let first = FocusReducer.reduce(&state, action: .completeFocus, at: now.addingTimeInterval(30))
        let second = FocusReducer.reduce(&state, action: .completeFocus, at: now.addingTimeInterval(31))

        XCTAssertTrue(state.isFocusCompleted)
        XCTAssertEqual(state.history.count, 1)
        XCTAssertEqual(first.events.count, 1)
        XCTAssertFalse(second.didChange)
    }

    func testReplacingOrClearingArchivesPriorFocusWhenHistoryEnabled() {
        var state = FocusState(focusText: "First", focusStartedAt: now)
        _ = FocusReducer.reduce(&state, action: .setFocus(text: "Second"), at: now.addingTimeInterval(10))
        _ = FocusReducer.reduce(&state, action: .clearFocus, at: now.addingTimeInterval(20))

        XCTAssertEqual(state.history.map(\.text), ["Second", "First"])
        XCTAssertEqual(state.history.map(\.outcome), [.cleared, .replaced])
    }

    func testCompleteAndAdvancePromotesQueue() {
        let queued = FocusQueueItem(text: "Second", detail: "details", createdAt: now)
        var state = FocusState(focusText: "First", focusStartedAt: now, upNext: [queued])

        _ = FocusReducer.reduce(&state, action: .completeCurrentAndAdvance, at: now.addingTimeInterval(10))

        XCTAssertEqual(state.history.first?.text, "First")
        XCTAssertEqual(state.focusText, "Second")
        XCTAssertEqual(state.detailText, "details")
        XCTAssertFalse(state.isFocusCompleted)
        XCTAssertTrue(state.upNext.isEmpty)
    }

    func testQueueIsBoundedAndCanPromoteByID() {
        var preferences = FocusPreferences(queueLimit: 2)
        preferences.normalize()
        var state = FocusState(preferences: preferences, updatedAt: now)
        _ = FocusReducer.reduce(&state, action: .enqueueFocus(text: "A"), at: now)
        _ = FocusReducer.reduce(&state, action: .enqueueFocus(text: "B"), at: now)
        _ = FocusReducer.reduce(&state, action: .enqueueFocus(text: "C"), at: now)
        XCTAssertEqual(state.upNext.map(\.text), ["A", "B"])

        let id = state.upNext[1].id
        _ = FocusReducer.reduce(&state, action: .promoteQueuedFocus(id), at: now)
        XCTAssertEqual(state.focusText, "B")
        XCTAssertEqual(state.upNext.map(\.text), ["A"])
    }

    func testReconcileEmitsTimerEventOnlyOnce() {
        var state = FocusState(updatedAt: now)
        _ = FocusReducer.reduce(&state, action: .startCountdown(duration: 10), at: now)
        let first = FocusReducer.reduce(&state, action: .reconcileClock, at: now.addingTimeInterval(11))
        let second = FocusReducer.reduce(&state, action: .reconcileClock, at: now.addingTimeInterval(12))

        XCTAssertEqual(first.events, [.timerCompleted])
        XCTAssertTrue(second.events.isEmpty)
    }

    func testAutomaticPulseRotationCatchesUpWithoutLooping() {
        let items = [
            PulseItem(title: "A", value: "1", updatedAt: now),
            PulseItem(title: "B", value: "2", updatedAt: now),
            PulseItem(title: "C", value: "3", updatedAt: now)
        ]
        var pulse = PulseState(
            items: items,
            automaticallyRotates: true,
            rotationInterval: 10,
            lastAdvancedAt: now
        )
        XCTAssertTrue(pulse.reconcileRotation(at: now.addingTimeInterval(25)))
        XCTAssertEqual(pulse.selectedIndex, 2)
        XCTAssertEqual(pulse.lastAdvancedAt, now.addingTimeInterval(20))
    }

    func testFocusStatusPrivacyPrefixSuffixAndTruncation() {
        var preferences = FocusPreferences(
            prefix: "[",
            suffix: "]",
            maximumStatusLength: 8,
            privacyCurtain: true
        )
        preferences.normalize()
        let state = FocusState(focusText: "Secret plan", preferences: preferences, updatedAt: now)
        let status = FocusStatusFormatter.status(for: state, at: now)

        XCTAssertEqual(status.text, "[Focus]")
        XCTAssertEqual(status.accessibilityLabel, "Focus text hidden for privacy")
    }

    func testPresentationPrivacyMasksPulseAndTickerValues() {
        let secret = PulseItem(kind: .stock, title: "Secret holding", symbol: "HIDE", value: "$999")
        let pulse = PulseState(items: [secret])
        let preferences = FocusPreferences(privacyCurtain: true)

        let pulseState = FocusState(displayMode: .pulse, pulse: pulse, preferences: preferences)
        XCTAssertEqual(FocusStatusFormatter.status(for: pulseState).text, "Pulse hidden")
        XCTAssertFalse(FocusStatusFormatter.status(for: pulseState).text.contains("999"))

        let tickerState = FocusState(displayMode: .ticker, pulse: pulse, preferences: preferences)
        XCTAssertEqual(FocusStatusFormatter.status(for: tickerState).text, "Ticker hidden")
        XCTAssertFalse(FocusStatusFormatter.status(for: tickerState).text.contains("HIDE"))
    }

    func testStatusCollapsesEmbeddedWhitespaceToOneLine() {
        let state = FocusState(focusText: "First\nSecond\tThird", updatedAt: now)
        XCTAssertEqual(FocusStatusFormatter.status(for: state, at: now).text, "First Second Third")
    }

    func testStatusTruncatesByGraphemeCluster() {
        XCTAssertEqual(FocusStatusFormatter.truncate("abcdef", maximumLength: 4), "abc…")
        XCTAssertEqual(FocusStatusFormatter.truncate("👨‍👩‍👧‍👦abc", maximumLength: 3), "👨‍👩‍👧‍👦a…")
    }

    func testTickerSelectsAStockWhenCurrentPulseIsNotAStock() {
        let metric = PulseItem(kind: .metric, title: "Water", value: "6", updatedAt: now)
        let stock = PulseItem(kind: .stock, title: "Apple", symbol: "AAPL", value: "200", change: "+1%", updatedAt: now)
        let state = FocusState(displayMode: .ticker, pulse: PulseState(items: [metric, stock]), updatedAt: now)
        XCTAssertEqual(FocusStatusFormatter.status(for: state, at: now).text, "AAPL 200 +1%")
    }

    func testPreferenceNormalizationClampsAndValidatesCosmetics() {
        var preferences = FocusPreferences(
            prefix: String(repeating: "x", count: 40),
            maximumStatusLength: 2,
            maximumStatusWidth: .infinity,
            lightTextHex: "bad",
            darkTextHex: "ffffff",
            verticalOffset: 100,
            historyLimit: -3,
            queueLimit: 999
        )
        preferences.normalize()
        XCTAssertEqual(preferences.prefix.count, 24)
        XCTAssertEqual(preferences.maximumStatusLength, 8)
        XCTAssertEqual(preferences.maximumStatusWidth, 280)
        XCTAssertEqual(preferences.lightTextHex, "#1C1C1E")
        XCTAssertEqual(preferences.darkTextHex, "#FFFFFF")
        XCTAssertEqual(preferences.verticalOffset, 20)
        XCTAssertEqual(preferences.historyLimit, 0)
        XCTAssertEqual(preferences.queueLimit, 200)
    }
}
