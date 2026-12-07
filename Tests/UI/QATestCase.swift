// Arc Lock QA's UI tests: the real app, tapped through its real screens. In the iOS Simulator the fake iOS runs inside
// the app (Tests/Fakes); each test starts it from a known state (`-qa-reset`) and reads it through the "qa.status" line
// (hangs, monitors, shields). On an iPhone only SmokeTests-style checks make sense (real Screen Time, real blocks).
import XCTest

class QATestCase: XCTestCase {
    var app: XCUIApplication!
    /// Set by the test's first failure. (In tearDown and teardown blocks `testRun.hasSucceeded` still reads false for
    /// a passing test, so it can't tell.)
    private(set) var failed = false

    override func setUp() {
        continueAfterFailure = false
        AnimationIdleWait.skipIfAsked()
    }

    /// The first failure takes a screenshot of that very moment ("at failure"), before any teardown cleanup changes the
    /// screen. The screen's, not the app's: an app that crashed can't take one.
    override func record(_ issue: XCTIssue) {
        if !failed {
            failed = true
            let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            s.name = "at failure"
            s.lifetime = .keepAlways
            add(s)
        }
        super.record(issue)
    }

    @discardableResult
    func launch(_ reset: String = "onboarded", slow: Double? = nil, language: String? = nil,
                textSize: String? = nil) -> XCUIApplication {
        let a = XCUIApplication()
        a.launchArguments = ["-qa-reset", reset]
        if let language {
            a.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "ko" ? "ko_KR" : "en_US"]
        }
        if let textSize { a.launchArguments += ["-UIPreferredContentSizeCategoryName", textSize] }
        if let slow { a.launchEnvironment["QA_SLOW"] = String(slow) }
        a.launch()
        app = a
        if reset != "fresh" { XCTAssertTrue(mainTabs(a).waitForExistence(timeout: 20), "main tabs appear") }
        return a
    }

    // MARK: the fake iOS's status line

    var status: String { app.staticTexts["qa.status"].firstMatch.label }
    func qa(_ name: String) -> Int { Int(field(name)) ?? -1 }
    func field(_ name: String) -> String {
        status.split(separator: " ").first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) } ?? ""
    }
    /// Waits until a status number satisfies `ok` (iOS's part can still be under way).
    func waitFor(_ name: String, timeout: TimeInterval = 10, _ ok: (Int) -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if ok(qa(name)) { return true }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return ok(qa(name))
    }

    func attach(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }

    // MARK: getting around

    /// The main tabs: a tab bar at the bottom on iPhone, a bar of buttons at the top on iPad.
    func mainTabs(_ a: XCUIApplication? = nil) -> XCUIElement {
        let a = a ?? app!
        if a.tabBars.firstMatch.exists { return a.tabBars.firstMatch }
        return a.buttons.matching(NSPredicate(format: "label IN {'Blocks', '차단'}")).firstMatch
    }
    func tab(_ name: String) {
        let bar = app.tabBars.buttons[name].firstMatch
        (bar.exists ? bar : app.buttons[name].firstMatch).tap()
    }

    /// Blocks tab → + → "New …" (1.3: the New block sheet's rows are named newblock.<kind>).
    func newBlock(_ item: String, name: String) {
        tab("Blocks")
        app.buttons["Add a block"].firstMatch.tap()
        let kind = ["New schedule": "schedule", "New daily limit": "limit", "New time-out": "timeout", "New place block": "place"][item] ?? item
        let entry = app.buttons["newblock.\(kind)"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5), item)
        entry.tap()
        XCTAssertTrue(app.navigationBars.buttons["Save"].waitForExistence(timeout: 5), "the editor opens")
        // the name is the form's first field (it shows a placeholder, not its title)
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3), "the name field")
        field.tap()
        field.typeText(name)
        tapKeyboardDone()
    }

    /// The keyboard's Done or Return key in any keyboard language (a Korean keyboard's Done reads 완료 but keeps the
    /// identifier "Done"; 2026-12-03 phone run), tapped by position once the keyboard has finished sliding up: a key
    /// tapped mid-slide is still below the screen, and XCUITest can't scroll a key into view.
    func tapKeyboardDone(file: StaticString = #filePath, line: UInt = #line) {
        let key = app.keyboards.buttons.matching(NSPredicate(
            format: "identifier IN {'Done', 'Return'} OR label IN {'done', 'Done', 'return', 'Return'}")).firstMatch
        guard key.waitForExistence(timeout: 3) else {
            XCTFail("the keyboard's Done key", file: file, line: line)
            return
        }
        waitUntilStill(key, onScreen: true)
        key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 2)
    }

    /// Turns on today's day chip in the schedule being edited, if it's off. A new schedule starts on weekdays, so a test
    /// that makes one "around now" to see it run found it not running on a Saturday or Sunday (tidy session's run,
    /// Saturday 2026-12-05). The chips are named by weekday in English ("Saturday").
    func includeToday() {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        let today = f.weekdaySymbols[Calendar.current.component(.weekday, from: Date()) - 1]
        let chip = app.buttons[today].firstMatch
        for _ in 0..<5 where !chip.isHittable { app.swipeUp() }
        XCTAssertTrue(chip.waitForExistence(timeout: 3), "today's day chip (\(today))")
        if !chip.isSelected { chip.tap() }
        XCTAssertTrue(chip.isSelected, "\(today) is on")
    }

    /// Opens the stand-in app picker and chooses fake apps and sites.
    func pick(apps: [Int] = [], sites: [Int] = []) {
        var open = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose apps'")).firstMatch
        if !open.waitForExistence(timeout: 3) { open = app.buttons["Add apps & websites"].firstMatch }
        XCTAssertTrue(open.waitForExistence(timeout: 3), "the app picker's button")
        open.tap()
        let bar = app.navigationBars["Choose (QA)"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "the stand-in picker opens")
        for n in apps { app.buttons["App \(n)"].firstMatch.tap() }
        for n in sites { app.buttons["Website \(n)"].firstMatch.tap() }
        bar.buttons["Done"].tap()
    }

    func addWebsite(_ domain: String) {
        let field = app.textFields["Website"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3), "the website field")
        bringIntoView(field)
        field.tap()
        field.typeText(domain)
        // iPad: the first tap after XCUITest's hardware-key typing can go to unfolding the keyboard (the sheet moves
        // under it) instead of to Add. Tap again only when Add moved under the tap and the address isn't added yet,
        // as in replace() (release check, 2026-12-07).
        let add = app.buttons["Add"].firstMatch
        let chip = app.buttons["Remove \(domain)"].firstMatch
        for attempt in 1...3 {
            waitUntilStill(add)
            let aimed = add.frame
            add.tap()
            if chip.waitForExistence(timeout: 1.5) || attempt == 3 || !add.exists || add.frame == aimed { break }
            print("QA addWebsite: Add moved under tap \(attempt) (\(aimed) -> \(add.frame)), tapping again")
        }
    }

    /// Drags the page until `element` sits wholly between the top bars and the keyboard (or the screen's bottom), in
    /// whichever direction it lies. Swiping up until it is hittable can't do that: on the iPhone 17e, Block now stays
    /// scrolled down after its typing box closes, which leaves the Website box under the sheet's top bar, where XCUITest
    /// still calls it hittable but a tap lands on the bar (no keyboard focus; 2026-12-04). Each drag is short, slow and
    /// held before letting go, so the page doesn't coast past. It starts in the page's side margin, 6 pt in from the
    /// frontmost sheet's edge, where no control sits: a first version started on text inside Block now's ring, where the
    /// ring could take the drag. The drag is vertical, so it's no edge swipe.
    func bringIntoView(_ element: XCUIElement) {
        var last = CGRect.null
        for _ in 0..<6 {
            let f = element.frame
            let bars = app.navigationBars.allElementsBoundByIndex.filter { $0.frame.maxY < app.frame.midY }
            let top = bars.map(\.frame.maxY).max() ?? app.frame.minY
            let keyboard = app.keyboards.firstMatch
            let bottom = keyboard.exists ? keyboard.frame.minY : app.frame.maxY - 40
            let step = (bottom - top) / 4
            let dy: CGFloat
            if f.minY < top + 8 { dy = min(top + 60 - f.minY, step) }                   // above: move the page down
            else if f.maxY > bottom - 8 { dy = -min(f.maxY - (bottom - 60), step) }     // below: move it up
            else { return }
            if f == last { return }                                                     // the page can't go further
            last = f
            // the frontmost sheet's bar starts lowest; on an iPad its sheet doesn't start at the screen's edge
            let left = (bars.max(by: { $0.frame.minY < $1.frame.minY })?.frame.minX ?? app.frame.minX) + 6
            let y = top + (bottom - top) * (dy > 0 ? 0.3 : 0.7)
            let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: left, dy: y))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: dy)),
                       withVelocity: .slow, thenHoldForDuration: 0.3)
            waitUntilStill(element)
        }
    }

    /// Taps Save twice in quick succession, as a hurried person might, confirms "starts right away" if asked, and
    /// waits for the editor to close. Returns how long that took from the last tap: when the question comes (a block
    /// that starts at once, e.g. a 9-to-5 schedule saved at 4 PM), finding and tapping it takes XCUITest about 2 s by
    /// itself, which made the "closed at once" checks fail during the day only.
    @discardableResult
    func save(doubleTap: Bool = true, confirmStart: Bool = false, file: StaticString = #filePath, line: UInt = #line) -> TimeInterval {
        let save = app.navigationBars.buttons["Save"].firstMatch
        XCTAssertTrue(save.isEnabled, "Save is enabled", file: file, line: line)
        var started = Date()
        if doubleTap { save.doubleTap() } else { save.tap() }
        if confirmStart {
            let startNow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Save and'")).firstMatch
            if startNow.waitForExistence(timeout: 0.8) {
                startNow.tap()
                started = Date()
            }
        }
        XCTAssertTrue(save.waitForNonExistence(timeout: 5), "the editor closes after Save", file: file, line: line)
        return Date().timeIntervalSince(started)
    }

    /// Waits up to `timeout` for an element to turn enabled. A tap on the place picker's map reaches it a moment late
    /// (MapKit holds a single tap back to rule out a double tap), so Done can still be off right after the tap; a tap
    /// on a disabled button does nothing (release check, 2026-12-05: the picker stayed open).
    @discardableResult
    func waitUntilEnabled(_ element: XCUIElement, timeout: TimeInterval = 3) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if element.exists && element.isEnabled { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return element.exists && element.isEnabled
    }

    /// Replaces what a text field holds with `text` (tapped at its end, so every old character is deleted). Waits for the
    /// box to stop moving first: on an iPad the typing box's sheet slides up as the keyboard comes, and a tap aimed a
    /// moment earlier gave no keyboard focus (release check, 2026-12-05). The sheet can also move under the tap itself:
    /// XCUITest types with hardware key events, so iPadOS folds its keyboard to the shortcut bar and unfolds it on the
    /// next tap, and on a busy Mac the tap lands beside the box. So a tap that gave no cursor is tried again (3 taps at
    /// most), but only when the box moved under it: a box that stayed put and still has no cursor is a real bug, like
    /// the iPadOS 26 floating number pad that swallowed the tap (release check, 2026-12-07), and fails at typeText.
    func replace(_ field: XCUIElement, with text: String) {
        for attempt in 1...3 {
            waitUntilStill(field)
            let aimed = field.frame
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            if hasKeyboardFocus(field) || attempt == 3 || field.frame == aimed { break }
            print("QA replace: \(field.identifier) moved under tap \(attempt) (\(aimed) -> \(field.frame)), tapping again")
        }
        // (a value can look like the placeholder: the hour 9 under the prompt 9; deleting from an empty box is harmless)
        let old = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: max(old.count, 4) + 1))
        field.typeText(text)
    }

    /// Whether `field` holds the cursor, waiting up to `timeout` for it.
    func hasKeyboardFocus(_ field: XCUIElement, timeout: TimeInterval = 1.5) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if (field.value(forKey: "hasKeyboardFocus") as? Bool) == true { return true }
            Thread.sleep(forTimeInterval: 0.15)
        } while Date() < end
        return false
    }

    /// Taps an element once it has stopped moving (on an iPad a sheet slides up when a box gets focus: a tap aimed a
    /// moment earlier lands where the button was).
    func tapWhenStill(_ element: XCUIElement) {
        waitUntilStill(element)
        element.tap()
    }

    /// Waits up to 2.5 s for an element to stop moving (and, with `onScreen`, to sit wholly on the screen).
    func waitUntilStill(_ element: XCUIElement, onScreen: Bool = false) {
        var last = element.frame
        for _ in 0..<10 {
            Thread.sleep(forTimeInterval: 0.25)
            let now = element.frame
            if now == last && (!onScreen || app.frame.contains(now)) { return }
            last = now
        }
    }

    /// Set in the open typing box. On the iPad simulator the first tap after typing often doesn't take: the sheet shifts
    /// down as the tap lands (Set moved from y 535 to 737) and the press is cancelled; a second tap applies it (release
    /// check, 2026-12-05; whether a real iPad does the same is on the device check list). So when the box is still open
    /// and Set has moved since the tap, it taps once more, as a person would.
    func tapSet() {
        let set = app.buttons["Set"].firstMatch
        waitUntilStill(set)
        let before = set.frame
        set.tap()
        Thread.sleep(forTimeInterval: 0.8)
        if set.exists && set.frame != before {
            tapWhenStill(set)
        }
    }

    /// The value VoiceOver reads for a control ("9:00 AM", "30 min"), with iOS's narrow spaces made plain.
    func value(_ element: XCUIElement) -> String {
        ((element.value as? String) ?? "").replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    /// An element anywhere by its label (dial knobs and rings aren't buttons).
    func any(_ label: String) -> XCUIElement { app.descendants(matching: .any)[label].firstMatch }

    /// Cancel on a sheet with changes asks first: answers Discard.
    func cancelAndDiscard() {
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        let discard = app.buttons["Discard"].firstMatch
        if discard.waitForExistence(timeout: 2) { discard.tap() }
    }

    /// Closes "Discard your changes?" without discarding (iOS 26 and later show it as a popover with only Discard:
    /// a tap outside keeps editing).
    func keepEditing() {
        let keep = app.buttons["Keep editing"].firstMatch
        if keep.exists && keep.isHittable { keep.tap(); return }
        let outside = app.otherElements["PopoverDismissRegion"].firstMatch
        if outside.exists { outside.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap() }
    }

    /// Flips a switch (tapping the middle of its row only selects the row).
    func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    /// Rows anywhere on screen whose text contains `text`.
    func rows(_ text: String) -> Int {
        app.cells.containing(NSPredicate(format: "label CONTAINS %@", text)).count
    }
}

/// Opt-in, for iPad runs only (runner environment QA_SKIP_ANIMATION_IDLE=1, i.e. xcodebuild's
/// TEST_RUNNER_QA_SKIP_ANIMATION_IDLE=1). Before and after every tap or typed text, XCUITest waits up to 60 s for the
/// app's animations to report done. On the iPad simulator (iPadOS 26), after the time boxes were typed into with the test
/// tool's hardware key events, one animation stopped reporting done: nothing moved on screen (identical screenshots), the
/// app sat at 0% CPU, but every later step of that test waited the full 60 s (2026-12-07, fix4-ui-ipad.log: 18 waits in
/// testEditorStopTappedTwiceStopsOnce, which never finished). With this the test tool waits for the app's main run loop
/// only, then 0.6 s after each event for ordinary animations (sheets, the keyboard).
enum AnimationIdleWait {
    private static var done = false

    static func skipIfAsked() {
        guard !done, ProcessInfo.processInfo.environment["QA_SKIP_ANIMATION_IDLE"] == "1" else { return }
        done = true
        let sel = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:usingActivity:isPreEvent:")
        // Xcode 26's signature: three BOOLs (animations idle, using activity, pre-event). Anything else: leave it alone.
        guard let cls = NSClassFromString("XCUIApplicationProcess"), let method = class_getInstanceMethod(cls, sel),
              let types = method_getTypeEncoding(method).map({ String(cString: $0) }), types == "v28@0:8B16B20B24" else {
            print("QA animation wait: XCUIApplicationProcess method not found or changed, left as it was")
            return
        }
        typealias Original = @convention(c) (AnyObject, Selector, Bool, Bool, Bool) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: Original.self)
        let replacement: @convention(block) (AnyObject, Bool, Bool, Bool) -> Void = { process, animations, activity, preEvent in
            original(process, sel, false, activity, preEvent)
            if animations && !preEvent { Thread.sleep(forTimeInterval: 0.6) }
        }
        method_setImplementation(method, imp_implementationWithBlock(replacement))
        print("QA animation wait: main run loop only, then 0.6 s after each event (\(types))")
    }
}
