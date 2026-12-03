// A remote control for Arc Lock QA in the iOS Simulator, for checks by hand (tools/qa_remote.py): this UI test waits
// for numbered command files in $REMOTE_DIR and carries them out (launch, tap by label or identifier, type, swipe,
// read the screen's accessibility tree, screenshot), writing each result next to it. Used to set blocks up in an older
// release's own screens and to read the new screens after the update (tools/make_old_qa_app.py builds the old ones).
// It does nothing unless $REMOTE_DIR is set.
import XCTest

final class RemoteControl: XCTestCase {
    /// What went wrong in the command being carried out (an element that wasn't there): reported as its result,
    /// instead of ending the remote.
    private var issue: String?
    override func record(_ issue: XCTIssue) { self.issue = issue.compactDescription }

    func testRemote() throws {
        continueAfterFailure = true
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["REMOTE_DIR"] else { throw XCTSkip("REMOTE_DIR not set") }
        let minutes = Double(env["REMOTE_MINUTES"] ?? "") ?? 45
        let app = XCUIApplication(bundleIdentifier: "io.github.weldingarc.arclock.qa")
        let fm = FileManager.default
        var n = 0
        let end = Date().addingTimeInterval(minutes * 60)
        try? "ready".write(toFile: "\(dir)/ready", atomically: true, encoding: .utf8)
        while Date() < end {
            let path = "\(dir)/cmd-\(n).json"
            guard let data = fm.contents(atPath: path),
                  let cmd = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                Thread.sleep(forTimeInterval: 0.2)
                continue
            }
            var result = "ok"
            issue = nil
            switch cmd["do"] as? String ?? "" {
            case "launch":
                app.launchArguments = cmd["args"] as? [String] ?? []
                app.launch()
            case "activate":
                app.activate()
            case "terminate":
                app.terminate()
            case "tap":
                result = tap(app, label: cmd["label"] as? String ?? "", index: cmd["index"] as? Int ?? 0,
                             type: cmd["type"] as? String)
            case "tapId":
                let e = app.descendants(matching: .any)[cmd["id"] as? String ?? ""].firstMatch
                if e.waitForExistence(timeout: 5) { e.tap() } else { result = "not found" }
            case "tapXY":
                let x = cmd["x"] as? Double ?? 0, y = cmd["y"] as? Double ?? 0
                app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap()
            case "hold":
                let x = cmd["x"] as? Double ?? 0, y = cmd["y"] as? Double ?? 0
                app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
                    .press(forDuration: cmd["seconds"] as? Double ?? 1)
            case "type":
                app.typeText(cmd["text"] as? String ?? "")
            case "typeInto":
                // a text field by its label, placeholder or identifier: tapped, emptied if `clear`, then typed into
                let key = cmd["label"] as? String ?? ""
                let field = app.descendants(matching: .any).matching(
                    NSPredicate(format: "(elementType == %d OR elementType == %d) AND (label == %@ OR placeholderValue == %@ OR identifier == %@)",
                                XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue, key, key, key)).firstMatch
                if field.waitForExistence(timeout: 5) {
                    field.tap()
                    if cmd["clear"] as? Bool == true, let v = field.value as? String, !v.isEmpty, v != field.placeholderValue {
                        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count))
                    }
                    field.typeText(cmd["text"] as? String ?? "")
                } else { result = "not found" }
            case "wheel":
                let wheels = app.pickerWheels
                let i = cmd["index"] as? Int ?? 0
                if wheels.element(boundBy: i).waitForExistence(timeout: 5) {
                    wheels.element(boundBy: i).adjust(toPickerWheelValue: cmd["value"] as? String ?? "")
                } else { result = "no wheel \(i)" }
            case "swipe":
                switch cmd["dir"] as? String ?? "up" {
                case "down": app.swipeDown()
                case "left": app.swipeLeft()
                case "right": app.swipeRight()
                default: app.swipeUp()
                }
            case "wait":
                Thread.sleep(forTimeInterval: cmd["seconds"] as? Double ?? 1)
            case "exists":
                let e = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", cmd["label"] as? String ?? "")).firstMatch
                result = e.waitForExistence(timeout: cmd["timeout"] as? Double ?? 5) ? "yes" : "no"
            case "dump":
                result = app.debugDescription
            case "shot":
                let png = app.screenshot().pngRepresentation
                fm.createFile(atPath: "\(dir)/\(cmd["name"] as? String ?? "shot-\(n)").png", contents: png)
            case "springboard":
                let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
                if cmd["shot"] as? String != nil {
                    fm.createFile(atPath: "\(dir)/\(cmd["shot"] as? String ?? "home").png", contents: sb.screenshot().pngRepresentation)
                } else {
                    result = sb.debugDescription
                }
            case "alert":
                // a system alert (an app icon change, a permission): tap its button
                let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
                let b = sb.buttons[cmd["button"] as? String ?? "OK"]
                if b.waitForExistence(timeout: 5) { b.tap() } else { result = "no alert" }
            case "home":
                XCUIDevice.shared.press(.home)
            case "quit":
                try? "done".write(toFile: "\(dir)/res-\(n).txt", atomically: true, encoding: .utf8)
                return
            default:
                result = "unknown command"
            }
            if let issue { result = "failed: \(issue)" }
            try? result.write(toFile: "\(dir)/res-\(n).txt", atomically: true, encoding: .utf8)
            n += 1
        }
    }

    /// Taps the `index`th element whose label is `label` (exactly, else containing it), of `type` if given.
    private func tap(_ app: XCUIApplication, label: String, index: Int, type: String?) -> String {
        let kinds: [String: XCUIElement.ElementType] = ["button": .button, "cell": .cell, "text": .staticText, "field": .textField,
                                                       "switch": .switch, "tab": .tab, "link": .link, "image": .image]
        let query = type.flatMap { kinds[$0] }.map { app.descendants(matching: $0) } ?? app.descendants(matching: .any)
        var matches = query.matching(NSPredicate(format: "label == %@ OR placeholderValue == %@ OR identifier == %@", label, label, label))
        if !matches.firstMatch.waitForExistence(timeout: 4) {
            matches = query.matching(NSPredicate(format: "label CONTAINS %@", label))
            guard matches.firstMatch.waitForExistence(timeout: 2) else { return "not found" }
        }
        let all = matches.allElementsBoundByIndex.filter { $0.isHittable }
        guard index < all.count else { return "only \(all.count) hittable" }
        all[index].tap()
        return "ok"
    }
}
