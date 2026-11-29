// Arc Lock QA's UI tests: the real app, tapped through its real screens. In the iOS Simulator the fake iOS runs inside
// the app (Tests/Fakes); each test starts it from a known state (`-qa-reset`) and reads it through the "qa.status" line
// (hangs, monitors, shields). On an iPhone only SmokeTests-style checks make sense (real Screen Time, real blocks).
import XCTest

class QATestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        if app != nil, testRun?.hasSucceeded == false { attach("at failure") }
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

    /// Blocks tab → + → "New …".
    func newBlock(_ item: String, name: String) {
        tab("Blocks")
        app.buttons["Add a block"].firstMatch.tap()
        let entry = app.buttons[item].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5), item)
        entry.tap()
        XCTAssertTrue(app.navigationBars.buttons["Save"].waitForExistence(timeout: 5), "the editor opens")
        // the name is the form's first field (it shows a placeholder, not its title)
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3), "the name field")
        field.tap()
        field.typeText(name)
        app.keyboards.buttons.matching(NSPredicate(format: "label IN {'done', 'Done', 'return', 'Return'}")).firstMatch.tap()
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
        for _ in 0..<4 where !field.isHittable { app.swipeUp() }
        XCTAssertTrue(field.waitForExistence(timeout: 3), "the website field")
        field.tap()
        field.typeText(domain)
        app.buttons["Add"].firstMatch.tap()
    }

    /// Taps Save twice in quick succession, as a hurried person might, confirms "starts right away" if asked, and
    /// waits for the editor to close. Returns how long that took.
    @discardableResult
    func save(doubleTap: Bool = true, confirmStart: Bool = false, file: StaticString = #filePath, line: UInt = #line) -> TimeInterval {
        let save = app.navigationBars.buttons["Save"].firstMatch
        XCTAssertTrue(save.isEnabled, "Save is enabled", file: file, line: line)
        let started = Date()
        if doubleTap { save.doubleTap() } else { save.tap() }
        if confirmStart {
            let startNow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Save and'")).firstMatch
            if startNow.waitForExistence(timeout: 0.8) { startNow.tap() }
        }
        XCTAssertTrue(save.waitForNonExistence(timeout: 5), "the editor closes after Save", file: file, line: line)
        return Date().timeIntervalSince(started)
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
