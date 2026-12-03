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
            let started = startBlockNow("round \(round)")
            XCTAssertLessThan(Date().timeIntervalSince(started), 6, "the sheet closed at once")
            let running = app.buttons["Block now is running"].firstMatch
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
        if app.navigationBars.buttons["Cancel"].firstMatch.exists { cancelAndDiscard() }
    }

    /// The save that was slowest on Josh's iPhone (21–31 s before 1.2.0): a time-out, whose all-day monitor iOS reports
    /// back while it registers it. Chooses the Games category in Apple's real picker (test4 showed UI tests can see
    /// inside it on an iPhone). Nothing locks: 20 minutes of use can't pass before the block is deleted, seconds later.
    func test5_TimeoutSaveAndDelete() {
        launch()
        newBlock("New time-out", name: "QA phone time-out")
        let open = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose apps'")).firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5), "the picker's button")
        open.tap()
        let games = app.buttons["Games"].firstMatch
        XCTAssertTrue(games.waitForExistence(timeout: 8), "Apple's picker shows Games")
        // the row's selection circle near the screen's left edge (the rest of the row may open the category instead)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 44, dy: games.frame.midY)).tap()
        Thread.sleep(forTimeInterval: 1)
        attach("Games chosen")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars.buttons["Save"].waitForExistence(timeout: 5), "back in the editor")
        guard app.buttons["Change apps & websites"].firstMatch.exists else {      // 1.3: the tile says Change once chosen
            attach("nothing chosen")
            cancelAndDiscard()
            XCTFail("Games wasn't chosen")
            return
        }
        XCTAssertLessThan(save(doubleTap: false), 3.5, "the editor closed at once")
        let row = app.cells.containing(NSPredicate(format: "label CONTAINS 'QA phone time-out'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "saved once")
        XCTAssertEqual(rows("QA phone time-out"), 1, "exactly one")
        Thread.sleep(forTimeInterval: 5)          // iOS's callbacks for the new monitor land in the log
        attach("time-out saved")
        row.tap()
        let delete = app.buttons["Delete block"].firstMatch
        for _ in 0..<6 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        let confirm = app.buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 6), "deleted")
    }

    /// iOS's own callback rather than an echo of Arc Lock's call: a 15-minute Block now of example.com, left to run out
    /// with Arc Lock QA in the background, so iOS has to end it by itself. Afterwards the log must show "end session"
    /// (without "Arc Lock's own call") at its end time. Run it alone and last: it leaves that Block now running.
    func test6_BlockNowLeftToRunOut() {
        launch()
        _ = startBlockNow("left to run out")
        attach("Block now left running for 15 min")
        XCUIDevice.shared.press(.home)
    }

    /// Home › Block now › example.com typed › 15 min › Start (and its confirmation, if asked), until Home shows it
    /// running. Returns when Start was tapped.
    /// Lock in on a real iPhone, in Arc Lock QA only (Josh, 2026-12-01): a 3-minute lock-in (the QA launch option
    /// `-qaLockInMinutes 3`) over a schedule of its own that isn't strict and blocks only example.com (a daily limit
    /// can't count a typed website, and Apple's picker is for real apps). During it, adding Saturday (stricter)
    /// saves; taking Monday out (looser) can't (Save off, a note says why) and there's no Delete. When it has ended by
    /// itself, taking Monday out saves and the block can be deleted. Leaves Strict lock off, like test1, also when a
    /// step fails (a teardown waits for the lock-in to end, turns Strict lock off and deletes the block). While the 3
    /// minutes run, no app on the phone can be deleted: that is what a lock-in does. Turning Strict lock on and off
    /// again keeps any strict block of Josh's own in Arc Lock QA that is running right then locked until it ends
    /// (the app's rule for switching Strict lock off).
    func test7_LockInTakesStricterOnly() {
        let a = XCUIApplication()
        a.launchArguments = ["-qaLockInMinutes", "3"]
        a.launch()
        app = a
        // a failed run on 2026-12-03 left Strict lock on in Arc Lock QA
        addTeardownBlock { if self.failed { self.leaveSafeAfterFailure() } }
        XCTAssertTrue(mainTabs(a).waitForExistence(timeout: 20), "main tabs appear")

        tab("Settings")
        let strict = app.switches["Strict lock"].firstMatch
        XCTAssertTrue(strict.waitForExistence(timeout: 5))
        if (strict.value as? String) != "1" { flip(strict) }
        XCTAssertEqual(strict.value as? String, "1", "Strict lock on (Lock in needs it)")

        deleteLeftovers()

        newBlock("New schedule", name: "QA lockin")
        let site = app.textFields.matching(NSPredicate(format: "placeholderValue == 'youtube.com'")).firstMatch
        for _ in 0..<5 where !site.isHittable { app.swipeUp() }
        XCTAssertTrue(site.waitForExistence(timeout: 5), "the website field")
        site.tap()
        site.typeText("example.com")
        app.buttons["Add"].firstMatch.tap()
        hideKeyboard()
        let own = app.switches["Strict lock"].firstMatch           // the block's own switch
        for _ in 0..<6 where !own.isHittable { app.swipeUp() }
        if (own.value as? String) == "1" { flip(own) }
        XCTAssertEqual(own.value as? String, "0", "the block's own Strict lock is off, so it can be deleted afterwards")
        save(doubleTap: false, confirmStart: true)

        tab("Home")
        let entry = app.buttons["Lock in"].firstMatch
        for _ in 0..<4 where !entry.isHittable { app.swipeUp() }
        entry.tap()
        let word = app.textFields.firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 5), "the LOCK field")
        word.tap()
        word.typeText("LOCK")
        // typing LOCK closes the keyboard by itself, so the button under it shows
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "the keyboard closes once LOCK is typed")
        let go = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lock in through'")).firstMatch
        XCTAssertTrue(go.waitForExistence(timeout: 3) && go.isHittable, "the Lock in button is in view")
        go.tap()
        let hold = app.buttons["I am sure"].firstMatch
        XCTAssertTrue(hold.waitForExistence(timeout: 5), "the hold-to-confirm button")
        hold.press(forDuration: 3.6)
        let started = Date()
        XCTAssertTrue(hold.waitForNonExistence(timeout: 8), "the confirmation closes")
        for _ in 0..<20 where !mainTabs().isHittable { Thread.sleep(forTimeInterval: 0.25) }
        attach("locked in for 3 minutes")

        func openBlock() {
            tab("Blocks")
            let row = app.cells.containing(NSPredicate(format: "label CONTAINS 'QA lockin'")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "the block's row")
            row.tap()
            XCTAssertTrue(app.navigationBars.buttons["Save"].firstMatch.waitForExistence(timeout: 5), "the editor opens")
        }
        func day(_ name: String) -> XCUIElement {
            let d = app.buttons[name].firstMatch
            for _ in 0..<4 where !d.isHittable { app.swipeUp() }
            return d
        }

        // stricter: adding Saturday saves during the lock-in
        openBlock()
        day("Saturday").tap()
        save(doubleTap: false)
        // looser: taking Monday out can't, and says why; no Delete
        openBlock()
        day("Monday").tap()
        XCTAssertTrue(app.descendants(matching: .any)["lockin.looser"].firstMatch.waitForExistence(timeout: 3), "the note")
        XCTAssertFalse(app.navigationBars.buttons["Save"].firstMatch.isEnabled, "Save is off for a looser change")
        for _ in 0..<5 { app.swipeUp() }
        XCTAssertFalse(app.buttons["Delete block"].exists, "no Delete during the lock-in")
        attach("looser change during the lock-in")
        cancelAndDiscard()          // 1.3: Cancel asks before throwing a change away

        // the lock-in ends by itself (Arc Lock QA stays open: its tick notices)
        tab("Home")
        let free = app.buttons["Lock in"].firstMatch
        while Date() < started.addingTimeInterval(4 * 60 + 30) && !free.exists { Thread.sleep(forTimeInterval: 5) }
        XCTAssertTrue(free.exists, "the lock-in ended by itself (\(Int(Date().timeIntervalSince(started))) s after it started)")

        // now taking Monday out saves, and the block can be deleted
        openBlock()
        day("Monday").tap()
        save(doubleTap: false)
        openBlock()
        let delete = app.buttons["Delete block"].firstMatch
        for _ in 0..<6 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        let confirm = app.buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.cells.containing(NSPredicate(format: "label CONTAINS 'QA lockin'")).firstMatch
                        .waitForNonExistence(timeout: 6), "deleted once the lock-in ended")

        tab("Settings")
        let strictAgain = app.switches["Strict lock"].firstMatch
        XCTAssertTrue(strictAgain.waitForExistence(timeout: 5))
        if (strictAgain.value as? String) == "1" { flip(strictAgain); confirmOffIfAsked() }
        XCTAssertEqual(strictAgain.value as? String, "0", "Strict lock off again in Arc Lock QA")
        let guardSwitch = app.switches["Deletion protection"].firstMatch
        for _ in 0..<4 where !guardSwitch.isHittable { app.swipeUp() }
        XCTAssertEqual(guardSwitch.value as? String, "0", "deletion protection off: apps can be deleted again")
        attach("cleaned up")
    }

    private func startBlockNow(_ what: String) -> Date {
        tab("Home")
        app.buttons["Block now"].firstMatch.tap()
        let site = app.textFields.firstMatch
        for _ in 0..<4 where !site.isHittable { app.swipeUp() }
        XCTAssertTrue(site.waitForExistence(timeout: 5), "the website field (\(what))")
        site.tap()
        site.typeText("example.com")
        app.buttons["Add"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["example.com"].firstMatch.waitForExistence(timeout: 3), "example.com added")
        // on an iPhone the keyboard stays up after Add and covers Start (the 2026-12-01 run tapped the keyboard)
        hideKeyboard()
        app.buttons["15 min"].firstMatch.tap()          // the shortest, in case a later step fails
        let start = app.buttons["Start"].firstMatch
        for _ in 0..<4 where !start.isHittable || start.frame.maxY > app.frame.maxY - 30 { app.swipeUp() }
        let started = Date()
        start.tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Start'")).element(boundBy: 1)
        if confirm.waitForExistence(timeout: 3) { confirm.tap() }
        XCTAssertTrue(app.buttons["Block now is running"].firstMatch.waitForExistence(timeout: 5), "Block now runs (\(what))")
        return started
    }

    /// The keyboard's ✓ (an empty field's submit adds nothing).
    private func hideKeyboard() {
        guard app.keyboards.firstMatch.exists else { return }
        tapKeyboardDone()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "the keyboard is gone")
    }

    /// "QA lockin" blocks left by a run that stopped half way: deleted (they're never strict, so none is held, except
    /// during a lock-in, when Delete isn't offered).
    private func deleteLeftovers() {
        tab("Blocks")
        for _ in 0..<3 {
            let left = app.cells.containing(NSPredicate(format: "label CONTAINS 'QA lockin'")).firstMatch
            guard left.waitForExistence(timeout: 2) else { break }
            left.tap()
            let del = app.buttons["Delete block"].firstMatch
            for _ in 0..<6 where !del.isHittable { app.swipeUp() }
            guard del.exists else { app.navigationBars.buttons["Cancel"].firstMatch.tap(); break }
            del.tap()
            let ok = app.buttons["Delete"].firstMatch
            if ok.waitForExistence(timeout: 3) { ok.tap() }
            _ = left.waitForNonExistence(timeout: 6)
        }
    }

    /// After test7 fails: Arc Lock QA is left as test1 leaves it. Relaunched (no sheet or question left open), it waits
    /// for a running lock-in to end by itself (Strict lock can't go off during one; 3 minutes at most), turns Strict
    /// lock off and deletes the test's block.
    private func leaveSafeAfterFailure() {
        app.terminate()
        app.launch()
        guard mainTabs().waitForExistence(timeout: 20) else { return }
        // the Lock in row reads "Locked in through …" until the lock-in has ended
        tab("Blocks")
        let free = app.buttons["Lock in"].firstMatch
        if !free.waitForExistence(timeout: 3) {
            print("cleanup: waiting for the lock-in to end")
            let end = Date().addingTimeInterval(4 * 60)
            while Date() < end && !free.exists { Thread.sleep(forTimeInterval: 5) }
        }
        tab("Settings")
        let strict = app.switches["Strict lock"].firstMatch
        if strict.waitForExistence(timeout: 5) {
            // refused while the lock-in is still ending (its alert is answered), or a tap that didn't take: again
            for _ in 0..<6 where (strict.value as? String) == "1" {
                flip(strict)
                confirmOffIfAsked()
                if (strict.value as? String) == "1" { Thread.sleep(forTimeInterval: 10) }
            }
        }
        let strictOff = (strict.value as? String) == "0"
        deleteLeftovers()
        let leftover = app.cells.containing(NSPredicate(format: "label CONTAINS 'QA lockin'")).firstMatch.exists
        attach("cleaned up after the failure")
        XCTAssertTrue(strictOff, "cleanup: Strict lock is off in Arc Lock QA (if not, turn it off in its Settings)")
        XCTAssertFalse(leftover, "cleanup: the QA lockin block is gone")
    }

    private func confirmOffIfAsked() {
        let buttons = app.sheets.buttons.count > 0 ? app.sheets.buttons : app.alerts.buttons
        if buttons.firstMatch.waitForExistence(timeout: 2) {
            buttons.allElementsBoundByIndex.first { !["Keep it on", "Cancel"].contains($0.label) }?.tap()
        }
    }
}
