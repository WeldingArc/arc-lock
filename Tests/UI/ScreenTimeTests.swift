// Settings › Screen time in widgets (ScreenTimeCard): on through the app picker, off again, and nothing chosen keeps it
// off. In Arc Lock QA in the simulator, the picker is the stand-in (FakePicker) and iOS is the fake one.
import XCTest

final class ScreenTimeTests: QATestCase {
    private var toggle: XCUIElement { app.switches["Screen time in widgets"].firstMatch }

    private func openSettings() {
        launch()
        tab("Settings")
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "the Screen time in widgets switch")
    }

    private func waitForValue(_ value: String, _ what: String) {
        let done = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: toggle)
        wait(for: [done], timeout: 6)
        XCTAssertEqual(toggle.value as? String, value, what)
    }

    func testOnThroughThePickerThenOff() {
        openSettings()
        XCTAssertEqual(toggle.value as? String, "0", "off at first")
        flip(toggle)
        let bar = app.navigationBars["Choose (QA)"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "the app picker opens")
        app.buttons["App 1"].firstMatch.tap()
        app.buttons["App 2"].firstMatch.tap()
        bar.buttons["Done"].tap()
        waitForValue("1", "on once apps are chosen")
        attach("screen time on")
        flip(toggle)
        waitForValue("0", "off again")
        XCTAssertTrue(app.tabBars.firstMatch.isHittable || app.buttons["Settings"].firstMatch.exists, "nothing stuck on screen")
    }

    func testNothingChosenStaysOff() {
        openSettings()
        flip(toggle)
        let bar = app.navigationBars["Choose (QA)"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "the app picker opens")
        bar.buttons["Done"].tap()
        waitForValue("0", "still off with nothing chosen")
        XCTAssertTrue(app.staticTexts["Nothing was chosen, so it stays off."].firstMatch.waitForExistence(timeout: 3),
                      "it says why")
    }
}
