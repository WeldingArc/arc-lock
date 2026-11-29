// On a real iPhone, with real Screen Time, in Arc Lock QA (its own App Group: the owner's real blocks are never
// touched). Harmless blocks only (example.com typed by address), and Strict lock and deletion protection are switched
// off first, so nothing made here can hold anything. Debug build (diag.log keeps how long each iOS call took):
//   xcodebuild test -project ArcLockQA.xcodeproj -scheme ArcLock -configuration Debug -destination 'id=<iPhone>'
//     -only-testing:ArcLockQAUITests/DeviceTests
// Needs the iPhone unlocked with Auto-Lock off and Settings › Developer › Enable UI Automation on.
import XCTest

final class DeviceTests: QATestCase {
    override func setUpWithError() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("runs on a real iPhone only")
        #endif
        continueAfterFailure = false
    }

    func test1_SafeSettings() {
        launch()
        tab("Settings")
        let strict = app.switches["Strict lock"].firstMatch
        XCTAssertTrue(strict.waitForExistence(timeout: 5))
        if (strict.value as? String) == "1" { flip(strict); confirmOffIfAsked() }
        XCTAssertEqual(strict.value as? String, "0", "Strict lock is off in Arc Lock QA")
        let guardSwitch = app.switches["Deletion protection"].firstMatch
        for _ in 0..<4 where !guardSwitch.isHittable { app.swipeUp() }
        if (guardSwitch.value as? String) == "1" { flip(guardSwitch); confirmOffIfAsked() }
        XCTAssertEqual(guardSwitch.value as? String, "0", "deletion protection is off in Arc Lock QA")
        attach("safe settings")
    }

    func test2_BlockNowStartsAndStops() {
        launch()
        for round in 1...2 {
            tab("Home")
            app.buttons["Block now"].firstMatch.tap()
            let site = app.textFields.firstMatch
            for _ in 0..<4 where !site.isHittable { app.swipeUp() }
            XCTAssertTrue(site.waitForExistence(timeout: 5), "the website field (round \(round))")
            site.tap()
            site.typeText("example.com")
            app.buttons["Add"].firstMatch.tap()
            for _ in 0..<4 where !app.buttons["Start"].firstMatch.isHittable { app.swipeUp() }
            let started = Date()
            app.buttons["Start"].firstMatch.tap()
            let confirm = app.buttons.matching(NSPredicate(format: "label == 'Start'")).element(boundBy: 1)
            if confirm.waitForExistence(timeout: 3) { confirm.tap() }
            let running = app.buttons["Block now is running"].firstMatch
            XCTAssertTrue(running.waitForExistence(timeout: 5), "Block now runs (round \(round))")
            XCTAssertLessThan(Date().timeIntervalSince(started), 6, "the sheet closed at once")
            Thread.sleep(forTimeInterval: 4)
            running.tap()
            let stop = app.buttons["Stop Block now"].firstMatch
            XCTAssertTrue(stop.waitForExistence(timeout: 5))
            stop.tap()
            let sure = app.buttons.matching(NSPredicate(format: "label == 'Stop Block now'")).element(boundBy: 1)
            if sure.waitForExistence(timeout: 3) { sure.tap() }
            XCTAssertTrue(app.buttons["Block now"].firstMatch.waitForExistence(timeout: 6), "stopped (round \(round))")
            Thread.sleep(forTimeInterval: 3)
        }
        attach("after Block now rounds")
    }

    func test3_ScheduleSaveAndDelete() {
        launch()
        for round in 1...2 {
            newBlock("New schedule", name: "QA phone \(round)")
            let site = app.textFields.matching(NSPredicate(format: "placeholderValue == 'youtube.com'")).firstMatch
            for _ in 0..<5 where !site.isHittable { app.swipeUp() }
            XCTAssertTrue(site.waitForExistence(timeout: 5), "the website field")
            site.tap()
            site.typeText("example.com")
            app.buttons["Add"].firstMatch.tap()
            save(confirmStart: true)
            let row = app.cells.containing(NSPredicate(format: "label CONTAINS 'QA phone \(round)'")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "saved once (round \(round))")
            XCTAssertEqual(rows("QA phone \(round)"), 1, "exactly one")
            Thread.sleep(forTimeInterval: 3)
            row.tap()
            let delete = app.buttons["Delete block"].firstMatch
            for _ in 0..<6 where !delete.isHittable { app.swipeUp() }
            delete.tap()
            let confirm = app.buttons["Delete"].firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 3))
            confirm.tap()
            XCTAssertTrue(row.waitForNonExistence(timeout: 6), "deleted (round \(round))")
            Thread.sleep(forTimeInterval: 3)
        }
    }

    /// Exploratory: can UI tests see inside Apple's app picker on a real iPhone? (No source said so.)
    func test4_RealPickerProbe() {
        launch()
        newBlock("New time-out", name: "QA picker probe")
        let open = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose apps'")).firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        Thread.sleep(forTimeInterval: 4)
        attach("Apple's picker")
        let seen = "cells: \(app.cells.count), buttons: \(app.buttons.allElementsBoundByIndex.prefix(30).map(\.label)), "
            + "texts: \(app.staticTexts.allElementsBoundByIndex.prefix(30).map(\.label))"
        let note = XCTAttachment(string: seen)
        note.name = "what the test can see in the picker"
        note.lifetime = .keepAlways
        add(note)
        print("PICKER PROBE: \(seen)")
        // close it without choosing, then the editor without saving
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists { cancel.tap() } else { app.swipeDown(velocity: .fast) }
        Thread.sleep(forTimeInterval: 1)
        let editorCancel = app.navigationBars.buttons["Cancel"].firstMatch
        if editorCancel.exists { editorCancel.tap() }
    }

    private func confirmOffIfAsked() {
        let buttons = app.sheets.buttons.count > 0 ? app.sheets.buttons : app.alerts.buttons
        if buttons.firstMatch.waitForExistence(timeout: 2) {
            buttons.allElementsBoundByIndex.first { !["Keep it on", "Cancel"].contains($0.label) }?.tap()
        }
    }
}
