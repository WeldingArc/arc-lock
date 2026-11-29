// Apple's accessibility audit (contrast, Dynamic Type, labels, hit areas) on every main screen, in English, in
// Korean and at the largest text size. Every issue is listed in the failure message.
import XCTest

final class AccessibilityTests: QATestCase {
    func testAuditEnglish() throws { try auditMainScreens() }
    func testAuditKorean() throws { try auditMainScreens(language: "ko") }
    func testAuditLargestText() throws { try auditMainScreens(textSize: "UICTContentSizeCategoryAccessibilityXXXL") }

    private func auditMainScreens(language: String? = nil, textSize: String? = nil) throws {
        launch(language: language, textSize: textSize)
        var issues: [String] = []
        func audit(_ screen: String) throws {
            attach(screen)
            try app.performAccessibilityAudit { issue in
                if issue.element?.identifier == "qa.status" { return true }
                let el = issue.element
                let what = el.map { e in [e.label, e.identifier, e.placeholderValue ?? ""].first { !$0.isEmpty } ?? "\(e.elementType)" } ?? "?"
                issues.append("\(screen): \(issue.compactDescription) — \(what.prefix(70)) | \(issue.detailedDescription.prefix(140))")
                return true
            }
        }
        let names = language == "ko" ? ["홈", "차단", "설정"] : ["Home", "Blocks", "Settings"]
        let isPad = !app.tabBars.firstMatch.exists
        func open(_ i: Int) {
            if isPad { app.buttons[names[i]].firstMatch.tap() } else { app.tabBars.buttons.element(boundBy: i).tap() }
        }
        open(0); try audit("Home")
        open(1); try audit("Blocks")
        open(2); try audit("Settings")
        if language == nil {
            // Block now (its button floats on Home and Blocks), then the editor last (an audit can scroll a sheet away)
            open(0)
            app.buttons["Block now"].firstMatch.tap()
            if app.navigationBars["Block now"].waitForExistence(timeout: 3) {
                try audit("Block now")
                if app.buttons["Cancel"].firstMatch.exists { app.buttons["Cancel"].firstMatch.tap() }
            }
            newBlock("New daily limit", name: "Audit")
            try audit("Editor")
        }
        let ui = issues.joined(separator: "\n")
        let note = XCTAttachment(string: ui.isEmpty ? "no issues" : ui)
        note.name = "accessibility issues"
        note.lifetime = .keepAlways
        add(note)
        XCTAssertTrue(issues.isEmpty, "\(issues.count) accessibility issue(s):\n\(ui)")
    }
}
