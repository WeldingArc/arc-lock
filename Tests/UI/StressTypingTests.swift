// Stress for the iPad freeze (release check, 2026-12-05): in a schedule editor, type the end time then the start time,
// again and again in one launch, the flow that froze Arc Lock QA on the iPad simulator in 3 of 23 runs (a deadlock
// between SwiftUI's async renderer and the keyboard's shortcut bar). Skipped unless TEST_RUNNER_STRESS_ROUNDS is set:
//   TEST_RUNNER_STRESS_ROUNDS=200 xcodebuild test-without-building … -only-testing:ArcLockQAUITests/StressTypingTests
// On the iPad 13" simulator, without the fix (no press fade on AM/PM, TimeEntry) it froze within 2 rounds, twice, each
// time right after an AM or PM tap; with the fix, 200 rounds passed.
import XCTest

final class StressTypingTests: QATestCase {
    func testTypeEndThenStartManyTimes() throws {
        guard let rounds = ProcessInfo.processInfo.environment["STRESS_ROUNDS"].flatMap(Int.init), rounds > 0 else {
            throw XCTSkip("set TEST_RUNNER_STRESS_ROUNDS to run")
        }
        launch()
        newBlock("New schedule", name: "QA stress")
        pick(apps: [5])
        func type(_ chip: String, _ caption: String, hour: Int, minute: String, pm: Bool) {
            let box = app.staticTexts[caption]
            for _ in 0..<3 where !box.exists {
                tapWhenStill(app.buttons[chip].firstMatch)
                _ = box.waitForExistence(timeout: 2)
            }
            XCTAssertTrue(box.exists, "\(chip)'s box")
            replace(app.textFields["entry.hour"].firstMatch, with: "\(hour)")         // one digit: focus moves on
            replace(app.textFields["entry.minute"].firstMatch, with: minute)
            tapWhenStill(app.buttons[pm ? "PM" : "AM"].firstMatch)
            tapSet()
        }
        for i in 1...rounds {
            let k = i % 3
            type("To", "End time. Type it, then press Set.", hour: 5 + k, minute: "00", pm: true)        // 5–7 PM
            type("From", "Start time. Type it, then press Set.", hour: 7 + k, minute: "30", pm: false)  // 7:30–9:30 AM
            print("STRESS round \(i) done (\(status))")
        }
        cancelAndDiscard()
    }
}
