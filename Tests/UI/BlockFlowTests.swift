// Adding, opening and deleting blocks through the real screens, with a hurried double tap on every Save, and once
// with iOS made slow (the 1.1.2 freeze: the editor stuck after Save while iOS registered the time-out).
import XCTest

final class BlockFlowTests: QATestCase {
    func testScheduleDoubleTappedSaveMakesOneBlock() {
        launch()
        Thread.sleep(forTimeInterval: 3.5)           // the hang meter starts 3 s after launch
        var steps: [String] = []
        func step(_ what: String) { steps.append("\(what): hangs=\(qa("hangs")) worst=\(qa("worstMs"))") }
        step("launched")
        let hangs = qa("hangs")
        tab("Blocks"); step("Blocks tab")
        app.buttons["Add a block"].firstMatch.tap()
        app.buttons["New schedule"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars.buttons["Save"].waitForExistence(timeout: 5)); step("editor open")
        let field = app.textFields.firstMatch
        field.tap(); step("keyboard up")
        field.typeText("QA schedule"); step("name typed")
        app.keyboards.buttons.matching(NSPredicate(format: "label IN {'done', 'Done', 'return', 'Return'}")).firstMatch.tap()
        step("keyboard down")
        pick(apps: [1]); step("apps picked")
        let beforeSave = qa("hangs")
        let took = save(confirmStart: true); step("saved")
        print("HANG STEPS (to Save)\n" + steps.joined(separator: "\n"))
        XCTAssertEqual(qa("hangs"), beforeSave, "Save itself: no main-thread hang of 250 ms or more (\(status))")
        // the same screens a second time: is the first opening's cost a one-off?
        let beforeAgain = qa("hangs")
        app.buttons["Add a block"].firstMatch.tap()
        app.buttons["New schedule"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars.buttons["Save"].waitForExistence(timeout: 5))
        step("editor open again")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        tab("Home"); tab("Blocks"); step("Blocks tab again")
        let againHangs = qa("hangs") - beforeAgain
        let log = XCTAttachment(string: steps.joined(separator: "\n")); log.name = "hang steps"; log.lifetime = .keepAlways; add(log)
        print("HANG STEPS\n" + steps.joined(separator: "\n"))
        XCTAssertLessThan(took, 3.5, "closed at once (XCUITest's own steps take ~1–2 s)")
        XCTAssertEqual(rows("QA schedule"), 1, "exactly one new block")
        XCTAssertTrue(waitFor("monitors") { $0 == 2 }, "its monitor and the daily one are registered: \(status)")
        XCTAssertEqual(qa("stalls"), 0, "iOS never waited on Arc Lock: \(status)")
        steps.append("hangs on the second opening: \(againHangs) (total since launch: \(qa("hangs") - hangs))")
        let log2 = XCTAttachment(string: steps.joined(separator: "\n")); log2.name = "hang steps, final"; log2.lifetime = .keepAlways; add(log2)
        print("HANG STEPS FINAL\n" + steps.joined(separator: "\n"))
        attach("schedule saved")
    }

    func testNewTimeOutWhileOthersExistNeverWaitsOnASlowIOS() {
        launch(slow: 8)                 // every Screen Time call takes 8 s, as iOS's took 21–31 s on Josh's iPhone
        newBlock("New daily limit", name: "QA limit")
        pick(apps: [1])
        var hangs = qa("hangs")
        XCTAssertLessThan(save(), 3.5, "the limit's editor closed at once (\(status))")
        XCTAssertEqual(qa("hangs"), hangs, "no hang saving the limit: \(status)")
        newBlock("New time-out", name: "QA time-out")
        pick(apps: [2])
        hangs = qa("hangs")
        XCTAssertLessThan(save(), 3.5, "the time-out's editor closed at once while iOS is still busy (\(status))")
        XCTAssertEqual(qa("hangs"), hangs, "no hang saving the time-out while iOS is busy: \(status)")
        XCTAssertEqual(rows("QA limit"), 1, "one limit")
        XCTAssertEqual(rows("QA time-out"), 1, "one time-out")
        // the app stays usable meanwhile: open the time-out again and close it
        app.cells.containing(NSPredicate(format: "label CONTAINS 'QA time-out'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars.buttons["Save"].waitForExistence(timeout: 2), "the editor opens at once")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(waitFor("monitors", timeout: 60) { $0 == 3 }, "both registered in the end: \(status)")
        XCTAssertEqual(qa("stalls"), 0, "iOS never waited on Arc Lock: \(status)")
    }

    func testDeleteRemovesTheBlock() {
        launch()
        newBlock("New schedule", name: "QA delete me")
        pick(apps: [4])
        save(confirmStart: true)
        app.cells.containing(NSPredicate(format: "label CONTAINS 'QA delete me'")).firstMatch.tap()
        let delete = app.buttons["Delete block"].firstMatch
        for _ in 0..<5 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        let confirm = app.buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3), "asks first")
        confirm.doubleTap()
        XCTAssertTrue(app.cells.containing(NSPredicate(format: "label CONTAINS 'QA delete me'")).firstMatch
                        .waitForNonExistence(timeout: 3), "the block is gone")
        XCTAssertTrue(mainTabs().isHittable, "back on the list, nothing stuck on screen")
    }

    func testBlockNowStartsAndStops() {
        launch()
        app.buttons["Block now"].firstMatch.tap()
        pick(apps: [3])
        app.buttons["Start"].firstMatch.tap()
        let start = app.sheets.buttons["Start"].firstMatch.exists ? app.sheets.buttons["Start"].firstMatch
            : app.buttons.matching(NSPredicate(format: "label == 'Start'")).element(boundBy: 1)
        XCTAssertTrue(start.waitForExistence(timeout: 3), "asks to confirm")
        start.tap()
        XCTAssertTrue(waitFor("monitors", timeout: 3) { _ in self.field("shielding").contains("session") },
                      "Block now shields at once: \(status)")
        // the floating button now shows the time left
        let running = app.buttons["Block now is running"].firstMatch
        XCTAssertTrue(running.waitForExistence(timeout: 3),
                      "the running Block now's button; buttons: \(app.buttons.allElementsBoundByIndex.map(\.label).prefix(20))")
        running.tap()
        let stop = app.buttons["Stop Block now"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 3), "the running sheet offers Stop")
        stop.tap()
        app.buttons.matching(NSPredicate(format: "label == 'Stop Block now'")).element(boundBy: 1).tap()
        XCTAssertTrue(waitFor("monitors", timeout: 5) { _ in !self.field("shielding").contains("session") }, "lifted: \(status)")
    }
}
