// First launch through setup (Screen Time approved by the fake iOS), the Settings switches, and Lock in.
import XCTest

final class SetupAndSettingsTests: QATestCase {
    func testSetupReachesTheMainTabs() {
        launch("fresh")
        for step in 0..<4 {
            let next = app.buttons["Continue"].firstMatch
            XCTAssertTrue(next.waitForExistence(timeout: 10), "setup step \(step + 1)")
            next.tap()
            if step == 3 {
                let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
                if allow.waitForExistence(timeout: 4) { allow.tap() }
            }
        }
        XCTAssertTrue(mainTabs().waitForExistence(timeout: 10), "setup ends on the main tabs")
        attach("after setup")
    }

    func testStrictLockAndDeletionProtectionSwitch() {
        launch()
        tab("Settings")
        let strict = app.switches["Strict lock"].firstMatch
        XCTAssertTrue(strict.waitForExistence(timeout: 5))
        let wasOn = (strict.value as? String) == "1"
        flip(strict)
        dismissDialogIfAny()
        XCTAssertNotEqual((strict.value as? String) == "1", wasOn, "Strict lock switched")
        let guardSwitch = app.switches["Deletion protection"].firstMatch
        for _ in 0..<4 where !guardSwitch.isHittable { app.swipeUp() }
        flip(guardSwitch)
        dismissDialogIfAny()
        XCTAssertEqual(guardSwitch.value as? String, "1", "deletion protection on")
        flip(guardSwitch)
        let keep = app.buttons["Keep it on"].firstMatch
        if keep.waitForExistence(timeout: 2) {
            // the other choice turns it off
            app.sheets.buttons.allElementsBoundByIndex.first { $0.label != "Keep it on" && $0.label != "Cancel" }?.tap()
        }
        XCTAssertTrue(mainTabs().isHittable, "nothing stuck on screen")
        attach("settings")
    }

    func testLockInHoldStartsIt() {
        launch("strict")
        tab("Home")
        let entry = app.buttons["Lock in"].firstMatch
        for _ in 0..<4 where !entry.isHittable { app.swipeUp() }
        entry.tap()
        let word = app.textFields.firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 5), "the LOCK field")
        word.tap()
        word.typeText("LOCK")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lock in through'")).firstMatch.tap()
        let hold = app.buttons["I am sure"].firstMatch
        XCTAssertTrue(hold.waitForExistence(timeout: 5), "the hold-to-confirm button")
        hold.press(forDuration: 3.6)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Locked in through'")).firstMatch
                        .waitForExistence(timeout: 5), "Home shows the lock-in")
        attach("locked in")
    }

    private func dismissDialogIfAny() {
        let sheetButtons = app.sheets.buttons
        if sheetButtons.firstMatch.waitForExistence(timeout: 1) {
            sheetButtons.allElementsBoundByIndex.first { $0.label != "Cancel" }?.tap()
        }
    }
}
