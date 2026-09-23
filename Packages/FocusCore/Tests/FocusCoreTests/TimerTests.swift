import XCTest
@testable import FocusCore

final class TimerTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 10_000)

    func testCountdownUsesWallClockTime() {
        var timer = FocusTimer()
        timer.startCountdown(duration: 90, at: start)

        XCTAssertEqual(timer.elapsed(at: start.addingTimeInterval(12)), 12)
        XCTAssertEqual(timer.remaining(at: start.addingTimeInterval(12)), 78)
        XCTAssertEqual(timer.effectivePhase(at: start.addingTimeInterval(12)), .running)
    }

    func testCountdownClampsAtCompletion() {
        var timer = FocusTimer()
        timer.startCountdown(duration: 10, at: start)

        XCTAssertEqual(timer.elapsed(at: start.addingTimeInterval(100)), 10)
        XCTAssertEqual(timer.remaining(at: start.addingTimeInterval(100)), 0)
        XCTAssertEqual(timer.effectivePhase(at: start.addingTimeInterval(100)), .completed)
        XCTAssertTrue(timer.reconcile(at: start.addingTimeInterval(100)))
        XCTAssertEqual(timer.phase, .completed)
        XCTAssertEqual(timer.completedAt, start.addingTimeInterval(100))
    }

    func testPauseAndResumeDoesNotCountPausedTime() {
        var timer = FocusTimer()
        timer.startCountdown(duration: 100, at: start)
        timer.pause(at: start.addingTimeInterval(10))

        XCTAssertEqual(timer.elapsed(at: start.addingTimeInterval(50)), 10)
        XCTAssertEqual(timer.phase, .paused)

        timer.resume(at: start.addingTimeInterval(50))
        XCTAssertEqual(timer.elapsed(at: start.addingTimeInterval(57)), 17)
    }

    func testStopwatchHasNoRemainingAndKeepsGrowing() {
        var timer = FocusTimer()
        timer.startStopwatch(at: start)

        XCTAssertNil(timer.remaining(at: start.addingTimeInterval(20)))
        XCTAssertEqual(timer.elapsed(at: start.addingTimeInterval(20)), 20)
        XCTAssertEqual(timer.effectivePhase(at: start.addingTimeInterval(1_000)), .running)
    }

    func testClockMovingBackwardsCannotProduceNegativeElapsed() {
        var timer = FocusTimer()
        timer.startStopwatch(at: start)
        XCTAssertEqual(timer.elapsed(at: start.addingTimeInterval(-10)), 0)
    }

    func testAddingTimeKeepsRunningCountdownRunning() {
        var timer = FocusTimer()
        timer.startCountdown(duration: 60, at: start)
        timer.addTime(300, at: start.addingTimeInterval(30))

        XCTAssertEqual(timer.duration, 360)
        XCTAssertEqual(timer.elapsed(at: start.addingTimeInterval(40)), 40)
        XCTAssertEqual(timer.phase, .running)
    }

    func testAddingTimeToCompletedCountdownMakesItPaused() {
        var timer = FocusTimer(kind: .countdown, phase: .completed, duration: 60, accumulatedElapsed: 60, completedAt: start)
        timer.addTime(300, at: start)

        XCTAssertEqual(timer.duration, 360)
        XCTAssertEqual(timer.remaining(at: start), 300)
        XCTAssertEqual(timer.phase, .paused)
    }

    func testClockFormatting() {
        XCTAssertEqual(FocusTimerMath.clockString(for: 0), "00:00")
        XCTAssertEqual(FocusTimerMath.clockString(for: 65.9), "01:05")
        XCTAssertEqual(FocusTimerMath.clockString(for: 3_661), "1:01:01")
        XCTAssertEqual(FocusTimerMath.clockString(for: 65, alwaysShowHours: true), "0:01:05")
    }
}
