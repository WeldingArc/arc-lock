// The rest of 1.3's controls from the code inventory, walked through the real screens: the New block sheet's four
// kinds, the place editor (picker, map, size −/+ and typed, ends, "Lasts"), Block the workarounds from an editor, a
// Home dial arc opening its block, and Settings (theme, switches, About, the guides).
import XCTest

final class RedesignWalkTests: QATestCase {
    /// Each kind in the New block sheet opens its own editor, and Cancel (nothing changed) closes it at once.
    func testNewBlockSheetOpensEachKind() {
        launch()
        let titles = ["schedule": "New schedule", "limit": "New daily limit", "timeout": "New time-out", "place": "New place block"]
        for kind in ["schedule", "limit", "timeout", "place"] {
            tab("Blocks")
            app.buttons["Add a block"].firstMatch.tap()
            let entry = app.buttons["newblock.\(kind)"].firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 5), kind)
            entry.tap()
            XCTAssertTrue(app.navigationBars[titles[kind]!].waitForExistence(timeout: 5), "\(kind): its editor")
            attach("new \(kind)")
            app.navigationBars.buttons["Cancel"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[titles[kind]!].waitForNonExistence(timeout: 3), "\(kind): Cancel closes it")
        }
        // the dashed New row under a section does the same
        tab("Blocks")
        let row = app.buttons["New daily limit"].firstMatch
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.navigationBars["New daily limit"].waitForExistence(timeout: 5), "the section's New row")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
    }

    /// A place block: pick a spot on the map, size it with −/+ and typing, end after a set time, change "Lasts".
    func testPlaceEditorMapSizeEndsAndLasts() {
        launch()
        newBlock("New place block", name: "QA place")
        let choose = app.buttons["Choose a place"].firstMatch
        XCTAssertTrue(choose.waitForExistence(timeout: 3), "Choose a place")
        choose.tap()
        let map = app.maps.firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 8), "the place picker's map")
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        let done = app.navigationBars["Place"].buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        XCTAssertTrue(waitUntilEnabled(done), "a spot was picked")
        done.doubleTap()
        let area = app.buttons["Area"].firstMatch
        XCTAssertTrue(area.waitForExistence(timeout: 5), "the size control under the map")
        XCTAssertEqual(value(area), "150 m")
        app.buttons["Bigger area"].firstMatch.tap()
        XCTAssertEqual(value(area), "200 m", "+ adds 50 m")
        area.tap()
        let meters = app.textFields["entry.number"].firstMatch
        XCTAssertTrue(meters.waitForExistence(timeout: 2), "the meters typing box")
        replace(meters, with: "50")
        tapSet()
        XCTAssertTrue(app.staticTexts["Choose an area from 100 to 1000 meters."].waitForExistence(timeout: 2), "too small is refused")
        replace(meters, with: "320")
        tapSet()
        XCTAssertEqual(value(area), "320 m", "typed size")
        // drag the circle's edge outward: bigger
        let knob = any("Area size")
        if knob.waitForExistence(timeout: 2) {
            let c = knob.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            c.press(forDuration: 0.1, thenDragTo: c.withOffset(CGVector(dx: 30, dy: 30)))
            XCTAssertNotEqual(value(area), "320 m", "dragging the edge changed the size (now \(value(area)))")
        }
        let afterTime = app.buttons["After a set time"].firstMatch
        for _ in 0..<4 where !afterTime.isHittable { app.swipeUp() }
        afterTime.tap()
        XCTAssertTrue(afterTime.isSelected, "ends after a set time")
        let lasts = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lasts'")).firstMatch
        XCTAssertTrue(lasts.waitForExistence(timeout: 2), "the Lasts row")
        lasts.tap()
        XCTAssertTrue(app.navigationBars["Lasts"].waitForExistence(timeout: 3), "the Lasts sheet")
        app.buttons["2 hr"].firstMatch.tap()
        app.navigationBars["Lasts"].buttons["Done"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '2 hr after you arrive'")).firstMatch.waitForExistence(timeout: 2),
                      "Lasts set to 2 hr")
        pick(apps: [6])
        save(doubleTap: true, confirmStart: true)
        XCTAssertEqual(rows("QA place"), 1, "exactly one place block")
    }

    /// Block the workarounds from an editor's websites card, then back; the Home dial: tap a running schedule's arc.
    func testGapsFromEditorAndDialArcOpensBlock() {
        launch()
        newBlock("New schedule", name: "QA arc")
        let gaps = app.buttons["Block the workarounds"].firstMatch
        for _ in 0..<5 where !gaps.isHittable { app.swipeUp() }
        gaps.tap()
        XCTAssertTrue(app.staticTexts["YouTube in the Google app"].firstMatch.waitForExistence(timeout: 3), "the guides open")
        app.buttons["Done"].firstMatch.tap()
        // a window around now (Strict lock is off in this state), so its arc covers the dial's now dot
        let h = Calendar.current.component(.hour, from: Date()), start = max(0, h - 1), end = (h + 2) % 24
        func type(_ chip: String, _ hour: Int) {
            let b = app.buttons[chip].firstMatch
            for _ in 0..<4 where !b.isHittable { app.swipeDown() }
            b.tap()
            replace(app.textFields["entry.hour"].firstMatch, with: "\(hour % 12 == 0 ? 12 : hour % 12)")
            replace(app.textFields["entry.minute"].firstMatch, with: "00")
            app.buttons[hour >= 12 ? "PM" : "AM"].firstMatch.tap()
            tapSet()
        }
        type("To", end)
        type("From", start)
        pick(apps: [1])
        includeToday()                      // a new schedule starts on weekdays: on a weekend it wouldn't run now
        save(doubleTap: false, confirmStart: true)
        tab("Home")
        let dial = any("Today on a 24-hour dial")
        XCTAssertTrue(dial.waitForExistence(timeout: 3), "the Home dial")
        // the ring: radius 100 of the dial's 328-point drawing; now is at (minutes / 4) degrees from the top
        let f = dial.frame, side = min(f.width, f.height), r = side * 100 / 328
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        // a little after now, inside the arc; after 23:30 a little before now instead, as 24 minutes later is tomorrow
        // on the dial, where today's window (a weekday rule plus today) may not reach (failed at 23:50 on 2026-12-06)
        let minutes = (now.hour ?? 0) * 60 + (now.minute ?? 0)
        let deg = Double(minutes) / 4 + (minutes >= 23 * 60 + 30 ? -6 : 6)
        let a = (deg - 90) * .pi / 180
        let point = CGVector(dx: f.midX + r * cos(a), dy: f.midY + r * sin(a))
        app.coordinate(withNormalizedOffset: .zero).withOffset(point).tap()
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 3), "tapping the arc opens its block")
        attach("arc opened its block")
        app.navigationBars.buttons.matching(NSPredicate(format: "label IN {'Cancel', 'Close'}")).firstMatch.tap()
    }

    /// Settings: a theme (the app redraws on it), heads-ups, About and its friend guide, Block the workarounds' pages.
    func testSettingsThemeAboutAndGuides() {
        launch()
        tab("Settings")
        // the four looks (1.2.0): Dusk until one is picked; pick Midnight, Aurora and Sky, then Dusk again
        XCTAssertTrue(app.buttons["Dusk"].firstMatch.waitForExistence(timeout: 3) && app.buttons["Dusk"].firstMatch.isSelected,
                      "Dusk until one is picked")
        for look in ["Midnight", "Aurora", "Sky"] {
            app.buttons[look].firstMatch.tap()
            XCTAssertTrue(app.buttons[look].firstMatch.waitForExistence(timeout: 3) && app.buttons[look].firstMatch.isSelected,
                          "\(look) chosen, still on Settings")
            attach(look.lowercased())
        }
        app.buttons["Dusk"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Dusk"].firstMatch.waitForExistence(timeout: 3) && app.buttons["Dusk"].firstMatch.isSelected, "Dusk again")
        let heads = app.switches["Heads-up notifications"].firstMatch
        XCTAssertTrue(heads.exists)
        let was = heads.value as? String
        flip(heads)
        XCTAssertNotEqual(heads.value as? String, was, "heads-ups switched")
        flip(heads)
        let about = app.buttons["About"].firstMatch
        for _ in 0..<5 where !about.isHittable { app.swipeUp() }
        about.tap()
        let friend = app.buttons["Extra protection with a friend"].firstMatch
        XCTAssertTrue(friend.waitForExistence(timeout: 3), "About opens in place")
        XCTAssertTrue(app.links.matching(NSPredicate(format: "label CONTAINS 'Source code'")).firstMatch.exists, "its links")
        friend.tap()
        XCTAssertTrue(app.staticTexts["Extra protection"].waitForExistence(timeout: 3), "the friend guide")
        app.buttons["Done"].firstMatch.doubleTap()
        XCTAssertTrue(app.staticTexts["Extra protection"].waitForNonExistence(timeout: 3), "Done closes it")
        let gaps = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Block the workarounds'")).firstMatch
        for _ in 0..<5 where !gaps.isHittable { app.swipeUp() }
        gaps.tap()
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'YouTube in the Google app'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 3), "the guides list")
        first.tap()
        XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 3))
        attach("a guide page")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(mainTabs().isHittable, "nothing stuck")
    }
}
