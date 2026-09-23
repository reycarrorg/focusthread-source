import XCTest
@testable import FocusCore

final class CommandTests: XCTestCase {
    func testPlainTextSetsFocus() throws {
        XCTAssertEqual(try LocalCommandParser.parse("  Write tests "), .setFocus(text: "Write tests"))
    }

    func testDurationTokenQuickInputStartsTimedFocus() throws {
        XCTAssertEqual(
            try LocalCommandParser.parse("25m Write introduction"),
            .startTimedFocus(text: "Write introduction", duration: 1_500)
        )
        XCTAssertEqual(
            try LocalCommandParser.parse("1.5h Deep work | Stay offline"),
            .startTimedFocus(text: "Deep work", detail: "Stay offline", duration: 5_400)
        )
    }

    func testBangMinutesQuickInputStartsTimedFocus() throws {
        XCTAssertEqual(
            try LocalCommandParser.parse("!45 Review pull request"),
            .startTimedFocus(text: "Review pull request", duration: 2_700)
        )
    }

    func testTimedFocusEmitsOrderedActionsAndDrivesReducer() throws {
        let date = Date(timeIntervalSince1970: 40)
        let command = try LocalCommandParser.parse("25m Write introduction")
        XCTAssertEqual(
            command.actions(at: date),
            [.setFocus(text: "Write introduction"), .startCountdown(duration: 1_500)]
        )

        var state = FocusState(updatedAt: date)
        for action in command.actions(at: date) {
            _ = FocusReducer.reduce(&state, action: action, at: date)
        }
        XCTAssertEqual(state.focusText, "Write introduction")
        XCTAssertEqual(state.displayMode, .countdown)
        XCTAssertEqual(state.timer.duration, 1_500)
        XCTAssertEqual(state.timer.phase, .running)
    }

    func testAmbiguousQuickInputCandidatesRemainPlainText() throws {
        let examples = ["25 Write", "25m", "!important now", "!45", "1h30m Plan"]
        for example in examples {
            XCTAssertEqual(try LocalCommandParser.parse(example), .setFocus(text: example))
        }
    }

    func testRecognizedQuickInputStillValidatesDurationBounds() {
        XCTAssertThrowsError(try LocalCommandParser.parse("0m Impossible timer")) { error in
            XCTAssertEqual(error as? LocalCommandError, .durationOutOfRange)
        }
        XCTAssertThrowsError(try LocalCommandParser.parse("!999999 Too long")) { error in
            XCTAssertEqual(error as? LocalCommandError, .durationOutOfRange)
        }
    }

    func testFocusAndQueueSupportOptionalDetail() throws {
        XCTAssertEqual(
            try LocalCommandParser.parse("/focus Ship | Before lunch"),
            .setFocus(text: "Ship", detail: "Before lunch")
        )
        XCTAssertEqual(
            try LocalCommandParser.parse("/queue Review | PR 123"),
            .enqueueFocus(text: "Review", detail: "PR 123")
        )
    }

    func testDurationParsesHumanUnitsClockAndBareMinutes() throws {
        XCTAssertEqual(try LocalCommandParser.parseDuration("1h 30m"), 5_400)
        XCTAssertEqual(try LocalCommandParser.parseDuration("2.5m"), 150)
        XCTAssertEqual(try LocalCommandParser.parseDuration("01:30"), 90)
        XCTAssertEqual(try LocalCommandParser.parseDuration("1:01:01"), 3_661)
        XCTAssertEqual(try LocalCommandParser.parseDuration("25"), 1_500)
    }

    func testInvalidDurationIsRejected() {
        XCTAssertThrowsError(try LocalCommandParser.parseDuration("forever"))
        XCTAssertThrowsError(try LocalCommandParser.parseDuration("0s"))
        XCTAssertThrowsError(try LocalCommandParser.parseDuration("00:70"))
        XCTAssertThrowsError(try LocalCommandParser.parseDuration("8d"))
    }

    func testTimerAndModeCommands() throws {
        XCTAssertEqual(try LocalCommandParser.parse("/timer 25m"), .startCountdown(1_500))
        XCTAssertEqual(try LocalCommandParser.parse("/stopwatch"), .startStopwatch)
        XCTAssertEqual(try LocalCommandParser.parse("/mode stock"), .setMode(.ticker))
        XCTAssertEqual(try LocalCommandParser.parse("/ticker"), .setMode(.ticker))
    }

    func testStockCommandCreatesTickerDraft() throws {
        let command = try LocalCommandParser.parse("/ticker aapl 214.35 +1.2%")
        guard case .addPulse(let draft, let showAsTicker) = command else {
            return XCTFail("Expected a Pulse command")
        }
        XCTAssertTrue(showAsTicker)
        XCTAssertEqual(draft.kind, .stock)
        XCTAssertEqual(draft.symbol, "AAPL")
        XCTAssertEqual(draft.value, "214.35")
        XCTAssertEqual(draft.change, "+1.2%")
    }

    func testPipePulseCreatesMetric() throws {
        let command = try LocalCommandParser.parse("/pulse Water | 6 | glasses | +1")
        guard case .addPulse(let draft, let showAsTicker) = command else {
            return XCTFail("Expected a Pulse command")
        }
        XCTAssertFalse(showAsTicker)
        XCTAssertEqual(draft.kind, .metric)
        XCTAssertEqual(draft.title, "Water")
        XCTAssertNil(draft.symbol)
        XCTAssertEqual(draft.unit, "glasses")
    }

    func testUnknownAndMissingCommandsGiveSpecificErrors() {
        XCTAssertThrowsError(try LocalCommandParser.parse("/wat")) { error in
            XCTAssertEqual(error as? LocalCommandError, .unknownCommand("/wat"))
        }
        XCTAssertThrowsError(try LocalCommandParser.parse("/focus")) { error in
            XCTAssertEqual(error as? LocalCommandError, .missingArgument("/focus"))
        }
    }

    func testCommandActionsCanDriveReducer() throws {
        let date = Date(timeIntervalSince1970: 42)
        let command = try LocalCommandParser.parse("/ticker AAPL 100 +2")
        var state = FocusState(updatedAt: date)
        for action in command.actions(at: date) {
            _ = FocusReducer.reduce(&state, action: action, at: date)
        }
        XCTAssertEqual(state.displayMode, .ticker)
        XCTAssertEqual(state.pulse.items.first?.symbol, "AAPL")
        XCTAssertEqual(state.pulse.items.first?.trend, .up)
    }
}
