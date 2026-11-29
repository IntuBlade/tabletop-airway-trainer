import XCTest

final class FrozenCoachingTests: XCTestCase {
    func testFourProviderFreeRuleRecords() throws {
        #if !targetEnvironment(simulator)
        try XCTSkipUnless(ProcessInfo.processInfo.environment["INT4186_PHASE"] == "rules",
                          "Select the provider-free rules phase for the signed iPhone.")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        for (id, common, latest) in [("K54", "angle", "optionalRepeat"), ("K92", "landmarks", "landmarks"),
                                     ("K17", "angle", "estimate"), ("K38", "landmarks", "estimate")] {
            app.launchArguments = ["--coaching-evaluation-case=\(id)", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            app.launch()
            app.buttons["Record both rules"].tap()
            let result = app.staticTexts["evaluation-rule-results"]
            XCTAssertTrue(result.waitForExistence(timeout: 5))
            XCTAssertEqual(result.label, "Most common focus: \(common). Latest scored miss: \(latest).")
            attach(app, name: "rules-\(id)")
        }
    }

    func testFourLocalOnly() throws { try evaluate(cloud: false) }

    func testFourRequestedGemini() throws { try evaluate(cloud: true) }

    private func evaluate(cloud: Bool) throws {
        let phase = cloud ? "gemini" : "local"
        try XCTSkipUnless(ProcessInfo.processInfo.environment["INT4186_PHASE"] == phase,
                          "Requires the operator's physical iPhone and explicit phase selection.")
        #if targetEnvironment(simulator)
        throw XCTSkip("The comparison requires the signed physical iPhone.")
        #else
        continueAfterFailure = false
        let app = XCUIApplication()
        var consentCaptured = false
        for id in ["K54", "K92", "K17", "K38"] {
            app.launchArguments = ["--coaching-evaluation-case=\(id)", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            app.launch()
            XCTAssertTrue(app.staticTexts["Bundled evaluation case \(id)"].waitForExistence(timeout: 12))
            let button = app.buttons[cloud ? "Debrief with Gemini" : "Debrief on this iPhone"]
            reveal(button, in: app, towardBottom: true)
            button.tap()
            let status = app.staticTexts["debrief-evidence-status"]
            if cloud {
                let send = app.buttons["Send 4 reps"]
                XCTAssertTrue(send.waitForExistence(timeout: 5), "Missing per-session consent for \(id)")
                if !consentCaptured {
                    attach(app, name: "\(phase)-\(id)-consent")
                    consentCaptured = true
                }
                send.tap()
            }
            XCTAssertTrue(status.waitForExistence(timeout: 180), "No terminal outcome for \(phase) \(id). Preserve the slot.")
            if status.label == "Evaluation slot already used." {
                print("Preserved existing \(phase) slot for \(id)")
                app.terminate()
                continue
            }
            XCTAssertEqual(status.label, "Evaluation record saved.")
            let finding = app.staticTexts["coach-to-work-on"]
            reveal(finding, in: app, towardBottom: false)
            attach(app, name: "\(phase)-\(id)-finding")
            let drill = app.staticTexts["debrief-drill-1"]
            if !drill.isHittable { reveal(drill, in: app, towardBottom: true) }
            attach(app, name: "\(phase)-\(id)-first-drill")
            app.terminate()
        }
        #endif
    }

    private func reveal(_ item: XCUIElement, in app: XCUIApplication, towardBottom: Bool) {
        for _ in 0..<8 {
            if item.isHittable && app.frame.insetBy(dx: 0, dy: 24).contains(item.frame.center) { return }
            let scroll = app.scrollViews.firstMatch
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: towardBottom ? 0.72 : 0.35))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: towardBottom ? 0.35 : 0.72))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        XCTAssertTrue(item.isHittable, "Could not reveal \(item)")
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
