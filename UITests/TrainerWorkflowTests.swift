import XCTest

final class TrainerWorkflowTests: XCTestCase {
    func testRecordedRepKeepsAnswersHiddenAndCanRepeat() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Try recorded practice"].tap()
        let mark = app.buttons["Mark view"]
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        mark.tap()
        app.buttons["Play example"].tap()
        XCTAssertTrue(app.buttons["Play example"].waitForExistence(timeout: 15))
        mark.tap()

        answer(in: app)
        XCTAssertFalse(app.staticTexts["View recovered"].exists)
        app.buttons["Next view"].tap()
        let reveal = app.buttons["Reveal both views"]
        XCTAssertFalse(reveal.isEnabled)
        answer(in: app)
        reveal.tap()
        XCTAssertTrue(app.staticTexts["View recovered"].waitForExistence(timeout: 5))
        app.buttons["Try another rep"].tap()
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
    }

    func testGuidedCaptureLossAndIndependentAnswers() throws {
        let app = XCUIApplication()
        app.launch()
        walkGuidedRep(in: app)
    }

    func testConsentedRepUsesLiveOpenAI() throws {
        let app = XCUIApplication()
        try configureLiveCoach(in: app)
        app.launchArguments = ["--coach-fixture-rep"]
        app.launch()
        let fallback = app.buttons["Allow cloud fallback"]
        XCTAssertTrue(fallback.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["OpenAI coaching"].exists)
        fallback.tap()
        let confirmation = app.buttons["Allow for this rep"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        if app.buttons["Cancel"].exists {
            app.buttons["Cancel"].tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
        }
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["OpenAI coaching"].exists)
        app.buttons["Coach on this iPhone"].tap()
        XCTAssertTrue(app.staticTexts["Coaching unavailable. The drill above still applies."].waitForExistence(timeout: 8))
        fallback.tap()
        app.buttons["Allow for this rep"].tap()
        XCTAssertTrue(app.staticTexts["OpenAI coaching"].waitForExistence(timeout: 50))
        let evidence = XCTAttachment(screenshot: app.screenshot())
        evidence.name = "Rep answered by OpenAI"
        evidence.lifetime = .keepAlways
        add(evidence)
    }

    private func configureLiveCoach(in app: XCUIApplication) throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["TRAINER_COACH_URL"] != nil, "Configure the live relay to run this test.")
        let url = try XCTUnwrap(env["TRAINER_COACH_URL"], "Expected the live relay URL")
        let codePath = try XCTUnwrap(env["TRAINER_COACH_CODE_FILE"], "Expected the pairing file path")
        app.launchEnvironment["TRAINER_COACH_URL"] = url
        app.launchEnvironment["TRAINER_COACH_TOKEN"] = try String(contentsOfFile: codePath, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        app.launchEnvironment["TRAINER_ON_DEVICE_MODEL_OFF"] = "1"
    }

    /// A paced walkthrough for screen recording: the guided rep, then the coach
    /// on the device and through the cloud fallback. Runs only when DEMO_PACE is
    /// set, against the trainer build with the rendered airway views bundled.
    func testPacedWalkthroughForRecording() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEMO_PACE"] != nil, "Set DEMO_PACE to record the walkthrough.")
        let app = XCUIApplication()
        app.launch()
        func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }
        func tap(_ element: XCUIElement, _ x: CGFloat, _ y: CGFloat) {
            element.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
        }
        pause(3)
        app.buttons["Start a guided rep"].tap()
        let airway = app.descendants(matching: .any)["guided-airway"].firstMatch
        XCTAssertTrue(airway.waitForExistence(timeout: 6))
        try XCTSkipUnless(airway.label == "Rendered airway frame", "Bundle the rendered airway views for this recording.")
        let lift = app.buttons["Lift"]
        let release = app.buttons["Release"]
        pause(3)
        tap(airway, 0.44, 0.17)
        pause(2.5)
        for _ in 0..<6 { lift.tap(); pause(0.7) }
        pause(1.5)
        app.buttons["Mark useful view"].tap()
        pause(2.5)
        lift.tap()
        pause(1)
        for _ in 0..<4 { release.tap(); pause(0.8) }
        XCTAssertTrue(app.buttons["Mark recovered view"].waitForExistence(timeout: 6))
        pause(2)
        for _ in 0..<4 { lift.tap(); pause(0.8) }
        pause(1.5)
        app.buttons["Mark recovered view"].tap()
        pause(2)
        for slot in 0..<2 {
            let image = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Rendered airway frame")).firstMatch
            tap(image, 0.45, slot == 0 ? 0.112 : 0.09)
            pause(1.5)
            app.segmentedControls.buttons["Glottic opening"].tap()
            pause(1)
            tap(image, 0.468, 0.23)
            pause(1.5)
            app.buttons.containing(NSPredicate(format: "label CONTAINS 'POGO range'")).firstMatch.tap()
            pause(1.2)
            app.buttons["30–50%"].tap()
            pause(1.5)
            app.buttons[slot == 0 ? "Next view" : "Reveal both views"].tap()
            pause(2)
        }
        XCTAssertTrue(app.staticTexts["Both views matched"].waitForExistence(timeout: 5))
        pause(4)
        let onDevice = app.buttons["Coach on this iPhone"]
        try XCTSkipUnless(onDevice.waitForExistence(timeout: 3), "This build has no coaching route configured.")
        app.swipeUp()
        pause(2)
        app.swipeUp()
        pause(2)
        onDevice.tap()
        let answered = app.staticTexts.matching(NSPredicate(format: "label IN %@", ["On-device coaching", "OpenAI coaching"])).firstMatch
        _ = answered.waitForExistence(timeout: 30)
        print("PACED ON-DEVICE: \(answered.exists ? answered.label : "no answer")")
        pause(10)
    }

    /// The coach on the device, paced for screen capture.
    func testPacedDeviceCoachForRecording() throws {
        let app = XCUIApplication()
        try openCoachForRecording(in: app)
        app.buttons["Coach on this iPhone"].tap()
        let answered = app.staticTexts["On-device coaching"]
        XCTAssertTrue(answered.waitForExistence(timeout: 30))
        print("PACED ON-DEVICE: \(answered.label)")
        Thread.sleep(forTimeInterval: 8)
    }

    /// The cloud route, paced for screen capture. The app launches with its
    /// on-device model switched off, as on an iPhone without one, so the
    /// learner's per-rep yes sends the request to OpenAI after pairing the relay.
    func testPacedCloudFallbackForRecording() throws {
        let app = XCUIApplication()
        try configureLiveCoach(in: app)
        try openCoachForRecording(in: app)
        app.buttons["Coach on this iPhone"].tap()
        let unavailable = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Coaching unavailable'")).firstMatch
        XCTAssertTrue(unavailable.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 5)
        app.buttons["Allow cloud fallback"].tap()
        Thread.sleep(forTimeInterval: 4)
        app.buttons["Allow for this rep"].tap()
        let cloud = app.staticTexts["OpenAI coaching"]
        XCTAssertTrue(cloud.waitForExistence(timeout: 45))
        print("PACED CLOUD: \(cloud.label)")
        Thread.sleep(forTimeInterval: 8)
    }

    /// Walks a rep to its review and scrolls to the coach, then waits so the
    /// capture has a still screen before the first tap.
    private func openCoachForRecording(in app: XCUIApplication) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEMO_PACE"] != nil, "Set DEMO_PACE to record the walkthrough.")
        app.launch()
        // A first estimate one band above the reference gives the coach something to read.
        walkGuidedRep(in: app, firstRange: "55–75%")
        try XCTSkipUnless(app.buttons["Coach on this iPhone"].waitForExistence(timeout: 3), "This build has no coaching route configured.")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        app.swipeUp()
        Thread.sleep(forTimeInterval: 4)
    }

    func testConsentedSessionUsesLiveOpenAI() throws {
        let app = XCUIApplication()
        try configureLiveCoach(in: app)
        app.launchArguments = ["--coach-fixture-session"]
        app.launch()
        app.buttons["Debrief with OpenAI"].tap()
        app.buttons["Send 2 reps"].tap()
        XCTAssertTrue(app.staticTexts["OpenAI coaching"].waitForExistence(timeout: 50))
        let evidence = XCTAttachment(screenshot: app.screenshot())
        evidence.name = "Session answered by OpenAI"
        evidence.lifetime = .keepAlways
        add(evidence)
    }

    private func walkGuidedRep(in app: XCUIApplication, firstRange: String = "30–50%", started: Bool = false) {
        if !started { app.buttons["Start a guided rep"].tap() }
        let airway = app.descendants(matching: .any)["guided-airway"].firstMatch
        XCTAssertTrue(airway.waitForExistence(timeout: 6))
        let rendered = airway.label == "Rendered airway frame"
        let lift = app.buttons["Lift"]
        let release = app.buttons["Release"]
        func tap(_ image: XCUIElement, _ x: CGFloat, _ y: CGFloat) {
            image.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
        }
        tap(airway, 0.09, 0.92)
        XCTAssertFalse(app.buttons["Mark useful view"].exists)
        tap(airway, 0.44, rendered ? 0.17 : 0.33)
        app.buttons["Mark useful view"].tap()
        XCTAssertFalse(app.buttons["Mark recovered view"].exists)
        for _ in 0..<6 { lift.tap() }
        app.buttons["Mark useful view"].tap()
        lift.tap()
        XCTAssertFalse(app.buttons["Mark recovered view"].exists)
        for _ in 0..<4 { release.tap() }
        XCTAssertTrue(app.buttons["Mark recovered view"].waitForExistence(timeout: 4))
        for _ in 0..<4 { lift.tap() }
        app.buttons["Mark recovered view"].tap()
        for slot in 0..<2 {
            let key = slot == 0 ? "Next view" : "Reveal both views"
            XCTAssertFalse(app.buttons[key].isEnabled)
            let label = rendered ? "Rendered airway frame" : "Synthetic airway frame"
            let image = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
            tap(image, rendered ? 0.45 : 0.50, rendered ? (slot == 0 ? 0.112 : 0.09) : 0.33)
            app.segmentedControls.buttons["Glottic opening"].tap()
            tap(image, rendered ? 0.468 : 0.50, rendered ? 0.23 : 0.61)
            app.buttons.containing(NSPredicate(format: "label CONTAINS 'POGO range'")).firstMatch.tap()
            app.buttons[slot == 0 ? firstRange : "30–50%"].tap()
            XCTAssertFalse(app.staticTexts["Reference range"].exists)
            app.buttons[key].tap()
        }
        let heading = firstRange == "30–50%" ? "Both views matched" : "View recovered · Review your marks"
        XCTAssertTrue(app.staticTexts[heading].waitForExistence(timeout: 5))
    }

    private func answer(in app: XCUIApplication) {
        app.buttons["Unsure"].tap()
        app.segmentedControls.buttons["Glottic opening"].tap()
        app.buttons["Unsure"].tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'POGO range'")).firstMatch.tap()
        app.buttons["30–50%"].tap()
    }
}
