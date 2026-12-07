// 1.3's controls, walked through the real screens (prototype v6): the schedule ring's knobs (dragged), the From/To
// steppers and typed times, the days; the limit's −/+ and typed length, "Limit resets at"; the time-out's sentence and
// its small sheets; Block now's presets, typed length and websites; Lock in's chips and typed days; the "Discard your
// changes?" question; hurried double taps on Save, Start, Stop, Delete and Done (each must act once); and that a touch
// on a dial without moving keeps a value that isn't on its drag step.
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

    /// The limit: −/+, the typed length, "Limit resets at" (on the hour) in its own sheet.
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

        let reset = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Limit resets at'")).firstMatch
        for _ in 0..<4 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        XCTAssertTrue(app.navigationBars["Limit resets at"].waitForExistence(timeout: 3), "the reset sheet")
        // (iOS writes "4 AM" with a narrow space)
        app.buttons.matching(NSPredicate(format: "label MATCHES %@", "4.AM")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "Limit resets at 4.AM")).firstMatch.exists,
                      "the line under the choices")
        app.navigationBars["Limit resets at"].buttons["Done"].doubleTap()
        XCTAssertTrue(app.navigationBars["Limit resets at"].waitForNonExistence(timeout: 3), "Done closes it once")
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
        // the last value is the reset time: a time-out's sheet says "Resets at" (a limit's says "Limit resets at")
        let reset = app.buttons["Resets at"].firstMatch
        XCTAssertEqual(value(reset), "midnight")
        reset.tap()
        XCTAssertTrue(app.navigationBars["Resets at"].waitForExistence(timeout: 3), "the time-out's reset sheet")
        XCTAssertTrue(app.staticTexts["Resets at midnight"].exists, "the line under the choices")
        app.navigationBars["Resets at"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Resets at"].waitForNonExistence(timeout: 3), "Cancel closes it")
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
        XCTAssertEqual(value(number), "2 hr", "adding and removing a website changed nothing else")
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
        XCTAssertTrue(sheetClosed(), "the sheet closed")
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
        includeToday()                      // a new schedule starts on weekdays: on a weekend it wouldn't run now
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
            // The status line is refreshed once a second: let it catch up first, so a stall just before isn't counted
            // as this action's. A confirmation's first appearance in a launch can stall the simulator 300-700 ms; read
            // too early, that showed up as "+1 hang at Delete" (or Start) in 5 of 6 runs, while the same Delete and
            // Start measured after the dialog had settled gave 0 in every run (2026-12-05).
            Thread.sleep(forTimeInterval: 1.2)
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
        let confirmDelete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 3), "asks first")
        measure("Delete") {
            let started = Date()
            confirmDelete.doubleTap()
            XCTAssertTrue(app.navigationBars.buttons["Save"].waitForNonExistence(timeout: 3), "Delete closed the editor at once")
            XCTAssertLessThan(Date().timeIntervalSince(started), 3.5)
        }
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
        // switches boxes: the start's text is dropped. On an iPad a tap that lands while the sheet shifts (keyboard up)
        // is cancelled, so it taps again until the end's box is the one open (both boxes' fields share identifiers).
        let endBox = app.staticTexts["End time. Type it, then press Set."]
        for _ in 0..<3 where !endBox.exists {
            tapWhenStill(app.buttons["To"].firstMatch)
            _ = endBox.waitForExistence(timeout: 1.5)
        }
        XCTAssertTrue(endBox.exists, "the end's box")
        let hour = app.textFields["entry.hour"].firstMatch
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

    /// iPad's keyboard has ":" and "." on its first page (release check, 2026-12-07): in a time, "9:" then 30 and 11
    /// then ":45" read the separator as the colon, "9." then 5 is refused; in a length, "0.5" hours is refused, never
    /// read as 5 hours.
    func testTypedSeparatorsInATimeAndARefusedDecimalLength() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the iPad keyboard's ':' and '.'")
        launch()
        newBlock("New schedule", name: "QA colon")
        pick(apps: [2])
        app.buttons["To"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["End time. Type it, then press Set."].waitForExistence(timeout: 3), "the end's box")
        replace(app.textFields["entry.hour"].firstMatch, with: "9:")        // two characters: on to the minutes
        replace(app.textFields["entry.minute"].firstMatch, with: "30")
        tapWhenStill(app.buttons["PM"].firstMatch)
        tapSet()
        XCTAssertEqual(value(app.buttons["To"].firstMatch), "9:30 PM", "\"9:\" then 30")
        let startBox = app.staticTexts["Start time. Type it, then press Set."]
        for _ in 0..<3 where !startBox.exists {
            tapWhenStill(app.buttons["From"].firstMatch)
            _ = startBox.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(startBox.exists, "the start's box")
        replace(app.textFields["entry.hour"].firstMatch, with: "11")
        replace(app.textFields["entry.minute"].firstMatch, with: ":45")
        tapWhenStill(app.buttons["AM"].firstMatch)
        tapSet()
        XCTAssertEqual(value(app.buttons["From"].firstMatch), "11:45 AM", "11 then \":45\"")
        // "9.5" isn't a time: refused (one minute digit after the separator), and the end stays 9:30 PM
        let endBox = app.staticTexts["End time. Type it, then press Set."]
        for _ in 0..<3 where !endBox.exists {
            tapWhenStill(app.buttons["To"].firstMatch)
            _ = endBox.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(endBox.exists, "the end's box again")
        replace(app.textFields["entry.hour"].firstMatch, with: "9.")
        replace(app.textFields["entry.minute"].firstMatch, with: "5")
        tapSet()
        XCTAssertTrue(app.staticTexts["Type the hour first."].waitForExistence(timeout: 2), "\"9.5\" is refused")
        XCTAssertEqual(value(app.buttons["To"].firstMatch), "9:30 PM", "and the end time is unchanged")
        cancelAndDiscard()

        app.buttons["Block now"].firstMatch.tap()
        pick(apps: [1])
        let number = app.buttons["Block now length"].firstMatch
        XCTAssertTrue(number.waitForExistence(timeout: 3))
        let before = value(number)
        number.tap()
        replace(app.textFields["entry.hours"].firstMatch, with: "0.5")
        tapSet()
        XCTAssertTrue(app.staticTexts["Use whole numbers for hours and minutes."].waitForExistence(timeout: 2), "0.5 hours is refused")
        XCTAssertEqual(value(number), before, "and the length is unchanged")
    }

    // MARK: a touch alone changes nothing (2026-12-03 update check)

    /// An old block's 9:07 (older versions had a 1-minute picker, and typed times can be any minute): touching its
    /// start knob or its arc, without moving, must not round it to 9:05, and nothing counts as changed (during a
    /// lock-in that would be a looser change and turn Save off for no visible reason).
    func testScheduleDialTouchKeepsAnOffStepTime() {
        launch()
        newBlock("New schedule", name: "QA seven")
        pick(apps: [1])
        let from = app.buttons["From"].firstMatch
        XCTAssertTrue(from.waitForExistence(timeout: 3))
        from.tap()
        replace(app.textFields["entry.hour"].firstMatch, with: "9")
        replace(app.textFields["entry.minute"].firstMatch, with: "07")
        tapWhenStill(app.buttons["AM"].firstMatch)
        tapSet()
        XCTAssertEqual(value(from), "9:07 AM", "typed")
        save(doubleTap: false, confirmStart: true)

        app.cells.containing(NSPredicate(format: "label CONTAINS 'QA seven'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars.buttons["Save"].firstMatch.waitForExistence(timeout: 5), "the editor opens")
        let startKnob = any("Start time"), endKnob = any("End time")
        XCTAssertTrue(startKnob.waitForExistence(timeout: 3) && endKnob.exists, "the knobs")
        XCTAssertEqual(value(app.buttons["From"].firstMatch), "9:07 AM", "saved as typed")
        startKnob.tap()
        XCTAssertEqual(value(app.buttons["From"].firstMatch), "9:07 AM", "a touch on the start knob keeps 9:07")
        // the arc between the knobs (the ring isn't an accessibility element: found from where the knobs sit)
        scheduleRingPoint(225, start: (startKnob, 9 * 60 + 7), end: (endKnob, 17 * 60)).tap()
        XCTAssertEqual(value(app.buttons["From"].firstMatch), "9:07 AM", "a touch on the arc keeps 9:07")
        XCTAssertEqual(value(app.buttons["To"].firstMatch), "5:00 PM", "and the end")
        attach("touched, unchanged")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertFalse(app.buttons["Discard"].waitForExistence(timeout: 1.5), "nothing counts as changed: Cancel doesn't ask")
        XCTAssertTrue(app.navigationBars.buttons["Save"].firstMatch.waitForNonExistence(timeout: 3), "Cancel closes the editor")
    }

    /// The timer rings keep a typed length that isn't on their drag step when touched: a daily limit's 37 minutes
    /// (steps of 5) and Block now's 50 minutes (steps of 15), on the knob and on the arc.
    func testTimerRingsKeepAnOffStepLengthOnATouch() {
        launch()
        newBlock("New daily limit", name: "QA thirty-seven")
        pick(apps: [2])
        let limit = app.buttons["Daily time"].firstMatch
        XCTAssertTrue(limit.waitForExistence(timeout: 3))
        limit.tap()
        replace(app.textFields["entry.hours"].firstMatch, with: "0")
        replace(app.textFields["entry.minutes"].firstMatch, with: "37")
        tapSet()
        XCTAssertEqual(value(limit), "37 min", "typed")
        let limitRing = ring("Daily time")
        tapRing(limitRing, at: 37 * 6)                       // the knob
        XCTAssertEqual(value(limit), "37 min", "a touch on the limit's knob keeps 37")
        tapRing(limitRing, at: 90)                           // the arc
        XCTAssertEqual(value(limit), "37 min", "a touch on the limit's arc keeps 37")
        cancelAndDiscard()
        XCTAssertTrue(sheetClosed(), "the editor closed")

        app.buttons["Block now"].firstMatch.tap()
        let length = app.buttons["Block now length"].firstMatch
        XCTAssertTrue(length.waitForExistence(timeout: 3))
        length.tap()
        replace(app.textFields["entry.hours"].firstMatch, with: "0")
        replace(app.textFields["entry.minutes"].firstMatch, with: "50")
        tapSet()
        XCTAssertEqual(value(length), "50 min", "typed")
        let sessionRing = ring("Block now length")
        tapRing(sessionRing, at: 50 * 6)
        XCTAssertEqual(value(length), "50 min", "a touch on Block now's knob keeps 50")
        tapRing(sessionRing, at: 90)
        XCTAssertEqual(value(length), "50 min", "a touch on Block now's arc keeps 50")
        cancelAndDiscard()
        XCTAssertTrue(sheetClosed(), "closed")
    }

    /// Lock in's days ring (whole days) and a place circle's edge keep their value when touched. The edge's drag used
    /// to measure from where the finger landed, so touching the knob off its middle changed the size (typed sizes are
    /// whole 10 m, so 140 m here).
    func testDaysRingAndPlaceEdgeKeepTheirValueOnATouch() {
        launch("strict")
        tab("Home")
        let entry = app.buttons["Lock in"].firstMatch
        for _ in 0..<4 where !entry.isHittable { app.swipeUp() }
        entry.tap()
        let count = app.buttons["Number of days"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        app.buttons["3 days"].firstMatch.tap()
        XCTAssertEqual(value(count), "3 days")
        let days = ring("Days")
        tapRing(days, at: 3 * 360 / 14)
        XCTAssertEqual(value(count), "3 days", "a touch on the days knob keeps 3")
        tapRing(days, at: 1.5 * 360 / 14)
        XCTAssertEqual(value(count), "3 days", "a touch on the filled days keeps 3")
        cancelAndDiscard()
        XCTAssertTrue(sheetClosed(), "the Lock in sheet closed")

        newBlock("New place block", name: "QA edge")
        app.buttons["Choose a place"].firstMatch.tap()
        let map = app.maps.firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 8), "the place picker's map")
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        let done = app.navigationBars["Place"].buttons["Done"]
        XCTAssertTrue(waitUntilEnabled(done), "a spot was picked")
        done.tap()
        let area = app.buttons["Area"].firstMatch
        XCTAssertTrue(area.waitForExistence(timeout: 5), "the size control under the map")
        area.tap()
        replace(app.textFields["entry.number"].firstMatch, with: "140")
        tapSet()
        XCTAssertEqual(value(area), "140 m", "typed")
        let knob = any("Area size")
        XCTAssertTrue(knob.waitForExistence(timeout: 3), "the circle's edge knob")
        waitUntilStill(knob)                                 // the map zooms to the new size
        knob.tap()
        XCTAssertEqual(value(area), "140 m", "a touch on the edge knob keeps 140 m")
        waitUntilStill(knob)
        knob.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2)).tap()
        XCTAssertEqual(value(area), "140 m", "a touch off the knob's middle keeps 140 m")
        cancelAndDiscard()
    }

    /// Waits for a sheet to finish closing (Discard closes it 350 ms later; a tap aimed at the screen under it before
    /// then is lost).
    private func sheetClosed(timeout: TimeInterval = 4) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while !mainTabs().isHittable && Date() < end { Thread.sleep(forTimeInterval: 0.25) }
        return mainTabs().isHittable
    }

    /// A timer or days ring: the largest element with that name (the number in its middle shares it).
    private func ring(_ label: String) -> XCUIElement {
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
        let r = all.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        XCTAssertNotNil(r, "the \(label) ring")
        return r ?? app.descendants(matching: .any)[label].firstMatch
    }

    /// Taps a timer or days ring `deg` degrees clockwise from the top, on the ring (radius 88 of its 240-point drawing).
    private func tapRing(_ ring: XCUIElement, at deg: Double) {
        let f = ring.frame, r = min(f.width, f.height) * 88 / 240, a = (deg - 90) * .pi / 180
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX + r * cos(a), dy: f.midY + r * sin(a))).tap()
    }

    /// A point on the schedule ring `deg` degrees clockwise from the top, worked out from the two knobs' centers and
    /// the times they show (minutes since midnight, a quarter degree each).
    private func scheduleRingPoint(_ deg: Double, start: (XCUIElement, Int), end: (XCUIElement, Int)) -> XCUICoordinate {
        func unit(_ d: Double) -> CGVector { CGVector(dx: sin(d * .pi / 180), dy: -cos(d * .pi / 180)) }
        let s = CGPoint(x: start.0.frame.midX, y: start.0.frame.midY), e = CGPoint(x: end.0.frame.midX, y: end.0.frame.midY)
        let us = unit(Double(start.1) / 4), ue = unit(Double(end.1) / 4)
        let r = hypot(s.x - e.x, s.y - e.y) / hypot(us.dx - ue.dx, us.dy - ue.dy)
        let c = CGPoint(x: s.x - r * us.dx, y: s.y - r * us.dy), u = unit(deg)
        return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: c.x + r * u.dx, dy: c.y + r * u.dy))
    }
}
