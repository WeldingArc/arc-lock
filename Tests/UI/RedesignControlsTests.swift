// 1.3's controls, walked through the real screens (prototype v6): the schedule ring's knobs (dragged), the From/To
// steppers and typed times, the days; the limit's −/+ and typed length, "Starts over at"; the time-out's sentence and
// its small sheets; Block now's presets, typed length and websites; Lock in's chips and typed days; the "Discard your
// changes?" question; and hurried double taps on Save, Start, Stop, Delete and Done (each must act once).
import XCTest

final class RedesignControlsTests: QATestCase {
    /// The schedule ring: drag the end knob, step both ends, type a start time, pick a day; one block saved.
    func testScheduleRingStepsTypingAndDays() {
        launch()
        newBlock("New schedule", name: "QA ring")
        pick(apps: [1])
        let from = app.buttons["From"].firstMatch, to = app.buttons["To"].firstMatch
        XCTAssertTrue(from.waitForExistence(timeout: 3))
        XCTAssertEqual(value(from), "9:00 AM")
        XCTAssertEqual(value(to), "5:00 PM")
        app.buttons["Start 15 minutes later"].firstMatch.tap()
        app.buttons["End 15 minutes earlier"].firstMatch.tap()
        XCTAssertEqual(value(from), "9:15 AM", "+ moves the start")
        XCTAssertEqual(value(to), "4:45 PM", "− moves the end")

        // drag the end knob along the ring, up the left side (4:45 PM → about 9 PM)
        let knob = any("End time")
        XCTAssertTrue(knob.waitForExistence(timeout: 3), "the end knob")
        let start = knob.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let target = start.withOffset(CGVector(dx: -10, dy: -110))
        start.press(forDuration: 0.15, thenDragTo: target)
        XCTAssertNotEqual(value(to), "4:45 PM", "dragging the end knob moved the end (now \(value(to)))")
        attach("end knob dragged")

        // type a start time: 8:30 AM
        from.tap()
        let hour = app.textFields["entry.hour"].firstMatch, minute = app.textFields["entry.minute"].firstMatch
        XCTAssertTrue(hour.waitForExistence(timeout: 3), "the typing box")
        replace(hour, with: "8")
        replace(minute, with: "30")
        app.buttons["AM"].firstMatch.tap()
        tapSet()
        XCTAssertEqual(value(from), "8:30 AM", "the typed start time is set")

        // days: Saturday on
        let saturday = app.buttons["Saturday"].firstMatch
        saturday.tap()
        XCTAssertTrue(saturday.isSelected, "Saturday picked")
        save(doubleTap: true, confirmStart: true)
        XCTAssertEqual(rows("QA ring"), 1, "exactly one block")
    }

    /// The limit: −/+, the typed length, "Starts over at" (on the hour) in its own sheet.
    func testLimitStepsTypingAndReset() {
        launch()
        newBlock("New daily limit", name: "QA timer")
        pick(apps: [2])
        let number = app.buttons["Daily time"].firstMatch
        XCTAssertTrue(number.waitForExistence(timeout: 3))
        XCTAssertEqual(value(number), "30 min")
        app.buttons["More time"].firstMatch.tap()
        XCTAssertEqual(value(number), "35 min")
        app.buttons["Less time"].firstMatch.tap()
        app.buttons["Less time"].firstMatch.tap()
        XCTAssertEqual(value(number), "25 min")
        number.tap()
        let hours = app.textFields["entry.hours"].firstMatch, minutes = app.textFields["entry.minutes"].firstMatch
        XCTAssertTrue(hours.waitForExistence(timeout: 3), "the typing box")
        replace(hours, with: "1")
        replace(minutes, with: "15")
        tapSet()
        XCTAssertEqual(value(number), "1 hr, 15 min", "the typed length is set")
        // a length out of range says so and keeps the box open
        number.tap()
        replace(app.textFields["entry.hours"].firstMatch, with: "9")
        tapSet()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Choose between'")).firstMatch.waitForExistence(timeout: 2),
                      "an out-of-range length is refused")
        app.buttons["typing.cancel"].firstMatch.tap()

        let reset = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Starts over at'")).firstMatch
        for _ in 0..<4 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        XCTAssertTrue(app.navigationBars["Start over at"].waitForExistence(timeout: 3), "the reset sheet")
        // (iOS writes "4 AM" with a narrow space)
        app.buttons.matching(NSPredicate(format: "label MATCHES %@", "4.AM")).firstMatch.tap()
        app.navigationBars["Start over at"].buttons["Done"].doubleTap()
        XCTAssertTrue(app.navigationBars["Start over at"].waitForNonExistence(timeout: 3), "Done closes it once")
        XCTAssertTrue(app.navigationBars.buttons["Save"].exists, "the editor is still open under it")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*4.AM.*")).firstMatch.exists, "4 AM chosen")
        save(doubleTap: true)
        XCTAssertEqual(rows("QA timer"), 1, "exactly one limit")
    }

    /// The time-out's sentence: each value opens its sheet; presets, −/+ and Done change it.
    func testTimeOutSentence() {
        launch()
        newBlock("New time-out", name: "QA sentence")
        pick(apps: [3])
        let use = app.buttons["Use time"].firstMatch, pause = app.buttons["Break"].firstMatch
        XCTAssertTrue(use.waitForExistence(timeout: 3), "the use value in the sentence")
        XCTAssertEqual(value(use), "20 min")
        XCTAssertEqual(value(pause), "10 min")
        use.tap()
        XCTAssertTrue(app.navigationBars["Use before a break"].waitForExistence(timeout: 3))
        app.buttons["30 min"].firstMatch.tap()
        app.navigationBars["Use before a break"].buttons["Done"].tap()
        XCTAssertEqual(value(use), "30 min", "the preset is set")
        pause.tap()
        XCTAssertTrue(app.navigationBars["Break length"].waitForExistence(timeout: 3))
        app.buttons["More"].firstMatch.tap()
        app.navigationBars["Break length"].buttons["Done"].tap()
        XCTAssertEqual(value(pause), "15 min", "+ steps 10 → 15 minutes")
        // a changed small sheet asks before Cancel throws it away
        pause.tap()
        app.buttons["5 min"].firstMatch.tap()
        app.navigationBars["Break length"].buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Discard"].waitForExistence(timeout: 2), "asks first")
        app.buttons["Discard"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Break length"].waitForNonExistence(timeout: 3), "Discard closes the sheet")
        XCTAssertEqual(value(pause), "15 min", "discarded")
        XCTAssertEqual(value(app.buttons["Apps"].firstMatch), "1 app", "the sentence counts the chosen apps")
        save(doubleTap: true)
        XCTAssertEqual(rows("QA sentence"), 1, "exactly one time-out")
    }

    /// Block now: presets, the typed length, −/+, websites added and removed; Start twice → one Block now; Stop twice.
    func testBlockNowControlsAndHurriedStartStop() {
        launch()
        app.buttons["Block now"].firstMatch.tap()
        pick(apps: [1])
        let number = app.buttons["Block now length"].firstMatch
        XCTAssertTrue(number.waitForExistence(timeout: 3))
        app.buttons["30 min"].firstMatch.tap()
        XCTAssertEqual(value(number), "30 min")
        app.buttons["15 minutes more"].firstMatch.tap()
        XCTAssertEqual(value(number), "45 min")
        number.tap()
        replace(app.textFields["entry.hours"].firstMatch, with: "2")
        replace(app.textFields["entry.minutes"].firstMatch, with: "0")
        tapSet()
        XCTAssertEqual(value(number), "2 hr")
        addWebsite("example.com")
        let remove = app.buttons["Remove example.com"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 2), "the address is added as a chip")
        remove.tap()
        XCTAssertFalse(app.buttons["Remove example.com"].exists, "and removed")
        // Strict lock off, so it can be stopped
        let strict = app.switches["Strict lock"].firstMatch
        for _ in 0..<4 where !strict.isHittable { app.swipeUp() }
        if (strict.value as? String) == "1" { flip(strict) }
        let start = app.buttons.matching(NSPredicate(format: "label == 'Start'")).firstMatch
        start.doubleTap()
        let confirm = app.sheets.buttons["Start"].firstMatch.exists ? app.sheets.buttons["Start"].firstMatch
            : app.buttons.matching(NSPredicate(format: "label == 'Start'")).element(boundBy: 1)
        XCTAssertTrue(confirm.waitForExistence(timeout: 3), "asks to confirm")
        confirm.doubleTap()
        let running = app.buttons["Block now is running"].firstMatch
        XCTAssertTrue(running.waitForExistence(timeout: 5), "one Block now runs")
        XCTAssertTrue(mainTabs().isHittable, "the sheet closed")
        running.tap()
        let stop = app.buttons["Stop Block now"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 3))
        stop.tap()
        app.buttons.matching(NSPredicate(format: "label == 'Stop Block now'")).element(boundBy: 1).doubleTap()
        XCTAssertTrue(app.buttons["Block now"].firstMatch.waitForExistence(timeout: 5), "stopped once, back to Block now")
        XCTAssertTrue(mainTabs().isHittable, "nothing stuck on screen")
    }

    /// Lock in: chips and the typed days change the end; typing LOCK closes the keyboard; Cancel asks, then discards.
    func testLockInChipsTypedDaysAndDiscard() {
        launch("strict")
        tab("Home")
        let entry = app.buttons["Lock in"].firstMatch
        for _ in 0..<4 where !entry.isHittable { app.swipeUp() }
        entry.tap()
        let go = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lock in through'")).firstMatch
        XCTAssertTrue(go.waitForExistence(timeout: 5))
        let seven = go.label
        app.buttons["3 days"].firstMatch.tap()
        XCTAssertNotEqual(go.label, seven, "a chip changes the end")
        let count = app.buttons["Number of days"].firstMatch
        XCTAssertEqual(value(count), "3 days")
        count.tap()
        let days = app.textFields["entry.number"].firstMatch
        XCTAssertTrue(days.waitForExistence(timeout: 2), "the days typing box")
        replace(days, with: "15")
        tapSet()
        XCTAssertTrue(app.staticTexts["Choose from 1 to 14 days."].waitForExistence(timeout: 2), "15 days is refused")
        replace(days, with: "14")
        tapSet()
        XCTAssertEqual(value(count), "14 days", "typed days")
        let word = app.textFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH 'Type'")).firstMatch
        word.tap()
        word.typeText("LOCK")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "typing LOCK closes the keyboard")
        XCTAssertTrue(go.isEnabled && go.isHittable, "the button is in view and on")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Discard"].waitForExistence(timeout: 2), "asks before throwing it away")
        keepEditing()
        XCTAssertTrue(app.buttons["Discard"].waitForNonExistence(timeout: 2) && go.exists, "still open")
        cancelAndDiscard()
        XCTAssertTrue(mainTabs().waitForExistence(timeout: 5) && mainTabs().isHittable, "closed")
    }

    /// Stop and End break from the editor, tapped twice: once.
    func testEditorStopTappedTwiceStopsOnce() {
        launch()
        newBlock("New schedule", name: "QA stop me")
        pick(apps: [5])
        // a window around now, so it starts at once (Strict lock is off in this state: it can be stopped)
        // the end first, then the start (each typed time must keep 15 minutes to 22 hours with the other end)
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let h = now.hour ?? 0, start = max(0, h - 1), end = (h + 2) % 24
        func type(_ chip: String, _ hour: Int) {
            app.buttons[chip].firstMatch.tap()
            replace(app.textFields["entry.hour"].firstMatch, with: "\(hour % 12 == 0 ? 12 : hour % 12)")
            replace(app.textFields["entry.minute"].firstMatch, with: "00")
            app.buttons[hour >= 12 ? "PM" : "AM"].firstMatch.tap()
            tapSet()
        }
        type("To", end)
        type("From", start)
        let strict = app.switches["Strict lock"].firstMatch
        for _ in 0..<6 where !strict.isHittable { app.swipeUp() }
        if (strict.value as? String) == "1" { flip(strict) }
        save(doubleTap: false, confirmStart: true)
        app.cells.containing(NSPredicate(format: "label CONTAINS 'QA stop me'")).firstMatch.tap()
        let stop = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Stop until'")).firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 3), "the editor offers Stop for a running block without Strict lock")
        stop.tap()
        let sure = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Stop until'")).element(boundBy: 1)
        XCTAssertTrue(sure.waitForExistence(timeout: 2), "asks first")
        sure.doubleTap()
        XCTAssertTrue(app.navigationBars.buttons["Save"].waitForNonExistence(timeout: 4), "the editor closes once")
        XCTAssertTrue(mainTabs().isHittable, "nothing stuck")
        XCTAssertTrue(app.cells.containing(NSPredicate(format: "label CONTAINS 'Stopped until'")).firstMatch.waitForExistence(timeout: 3),
                      "the row says it's stopped")
    }

    /// Slow iOS (every Screen Time call takes 8 s, as iOS's took up to 31 s on Josh's iPhone): Save, Delete, Block now's
    /// Start and Stop, and Lock in's screens all close or answer at once, with no main-thread hang.
    func testSlowIOSNeverHoldsTheNewScreens() {
        launch(slow: 8)
        Thread.sleep(forTimeInterval: 3.5)           // the hang meter starts 3 s after launch
        // hangs counted around the actions only (a first opening of the keyboard or a sheet can stall in the
        // simulator; the release check measures those on the phone)
        var hangs = 0
        func measure(_ what: String, _ action: () -> Void) {
            let before = qa("hangs")
            action()
            let added = qa("hangs") - before
            if added > 0 { print("SLOW: \(what) hangs +\(added) (\(status))") }
            hangs += added
        }
        newBlock("New schedule", name: "QA slow")
        pick(apps: [2])
        measure("Save") { XCTAssertLessThan(save(confirmStart: true), 3.5, "the editor closed at once (\(status))") }
        app.cells.containing(NSPredicate(format: "label CONTAINS 'QA slow'")).firstMatch.tap()
        let delete = app.buttons["Delete block"].firstMatch
        for _ in 0..<6 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        let started = Date()
        measure("Delete") {
            app.buttons["Delete"].firstMatch.doubleTap()
            XCTAssertTrue(app.navigationBars.buttons["Save"].waitForNonExistence(timeout: 3), "Delete closed the editor at once")
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 3.5)
        tab("Home")
        app.buttons["Block now"].firstMatch.tap()
        pick(apps: [4])
        app.buttons.matching(NSPredicate(format: "label == 'Start'")).firstMatch.tap()
        let confirm = app.sheets.buttons["Start"].firstMatch.exists ? app.sheets.buttons["Start"].firstMatch
            : app.buttons.matching(NSPredicate(format: "label == 'Start'")).element(boundBy: 1)
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        let running = app.buttons["Block now is running"].firstMatch
        measure("Start") {
            confirm.tap()
            XCTAssertTrue(running.waitForExistence(timeout: 3), "Start closed at once")
        }
        running.tap()
        app.buttons["Stop Block now"].firstMatch.tap()
        measure("Stop") {
            app.buttons.matching(NSPredicate(format: "label == 'Stop Block now'")).element(boundBy: 1).tap()
            XCTAssertTrue(app.buttons["Block now"].firstMatch.waitForExistence(timeout: 3), "Stop closed at once")
        }
        XCTAssertEqual(hangs, 0, "no main-thread hang of 250 ms or more during Save, Delete, Start or Stop: \(status)")
        XCTAssertTrue(waitFor("monitors", timeout: 60) { $0 >= 1 }, "iOS got there in the end: \(status)")
        XCTAssertEqual(qa("stalls"), 0, "iOS never waited on Arc Lock: \(status)")
    }

    /// A time typed but not Set counts when Save is pressed, also after switching from the start's box to the end's
    /// (the refute check's case: the new box can appear before the old one has gone).
    func testTypedTimeAppliesOnSaveAfterSwitchingBoxes() {
        launch()
        newBlock("New schedule", name: "QA typed save")
        pick(apps: [2])
        app.buttons["From"].firstMatch.tap()
        replace(app.textFields["entry.hour"].firstMatch, with: "8")
        app.buttons["To"].firstMatch.tap()                         // switches boxes: the start's text is dropped
        let hour = app.textFields["entry.hour"].firstMatch
        XCTAssertTrue(hour.waitForExistence(timeout: 2), "the end's box")
        replace(hour, with: "10")
        replace(app.textFields["entry.minute"].firstMatch, with: "30")
        tapWhenStill(app.buttons["PM"].firstMatch)
        save(doubleTap: true, confirmStart: true)                  // no Set: Save applies what's typed
        app.cells.containing(NSPredicate(format: "label CONTAINS 'QA typed save'")).firstMatch.tap()
        let to = app.buttons["To"].firstMatch
        XCTAssertTrue(to.waitForExistence(timeout: 3))
        XCTAssertEqual(value(to), "10:30 PM", "the typed end time was saved")
        XCTAssertEqual(value(app.buttons["From"].firstMatch), "9:00 AM", "the start's dropped text changed nothing")
        app.navigationBars.buttons.matching(NSPredicate(format: "label IN {'Cancel', 'Close'}")).firstMatch.tap()
    }
}
