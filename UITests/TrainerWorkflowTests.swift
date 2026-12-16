import XCTest

final class TrainerWorkflowTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    #if targetEnvironment(simulator)
    func testEmptyHistoryLaunchDoesNotSaveIntoNormalPractice() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let recent = app.staticTexts["Recent practice"]
        let debrief = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Debrief '")).firstMatch
        let hadPractice = recent.exists
        let originalDebrief = debrief.exists ? debrief.label : nil

        launchWithEmptyHistory(app)
        walkGuidedRep(in: app)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        app.launchArguments.removeAll { $0 == "--empty-practice-history" }
        app.launch()
        XCTAssertEqual(recent.exists, hadPractice, "A test rep changed ordinary practice history")
        XCTAssertEqual(debrief.exists ? debrief.label : nil, originalDebrief)
        launchWithEmptyHistory(app)
    }
    #endif

    /// The first screen offers one way to start a rep. The older practice
    /// modes wait under one "More practice" row.
    func testFirstScreenKeepsOlderModesUnderMorePractice() {
        let app = XCUIApplication()
        launchWithEmptyHistory(app)
        XCTAssertTrue(app.buttons["Start a guided rep"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Play marker replay"].exists)
        XCTAssertFalse(app.buttons["Try recorded practice"].exists)
        app.buttons["More practice"].tap()
        XCTAssertTrue(app.buttons["Play marker replay"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Try recorded practice"].exists)
    }

    /// After two reps the session debrief sits on the first screen beside the
    /// way to start another rep.
    func testFirstScreenKeepsTheSessionDebriefBesideTheStart() {
        let app = XCUIApplication()
        launchWithEmptyHistory(app)
        let start = app.buttons["Start a guided rep"]
        let debrief = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Debrief'")).firstMatch
        XCTAssertFalse(debrief.exists)

        walkGuidedRep(in: app)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Recent practice"].exists)
        XCTAssertFalse(debrief.exists)

        walkGuidedRep(in: app)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(debrief.waitForExistence(timeout: 5))
        XCTAssertEqual(debrief.label, "Debrief 2 guided reps")
        XCTAssertTrue(start.exists)
        XCTAssertTrue(app.buttons["More practice"].exists)
    }

    func testPersonalDebriefStartsTheAssignedRepAndComparesTheLatestCompletedPractice() {
        let app = XCUIApplication()
        launchWithEmptyHistory(app)
        walkGuidedRep(in: app)
        app.buttons["Try another rep"].tap()
        walkGuidedRep(in: app, firstRange: "55–75%", started: true)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Debrief 2 guided reps"].waitForExistence(timeout: 5))

        app.buttons["Start a guided rep"].tap()
        walkGuidedRep(in: app, firstRange: "80–100%", started: true, captureEstimate: true)
        let open = app.buttons["Debrief 3 guided reps"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        XCTAssertTrue(app.staticTexts["Verified finding"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["debrief-drill-1"].label, "POGO estimate")
        keepScreen(app, "Personal session debrief")
        let practice = app.buttons["Practice this next"]
        XCTAssertTrue(practice.waitForExistence(timeout: 5))
        practice.tap()
        let focus = app.navigationBars["POGO estimate practice"]
        XCTAssertTrue(focus.waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["3 guided reps"].waitForExistence(timeout: 5))

        practice.tap()
        XCTAssertTrue(focus.waitForExistence(timeout: 5))
        keepScreen(app, "Start assigned POGO estimate rep")
        walkGuidedRep(in: app, started: true)
        XCTAssertTrue(app.staticTexts["Previous personal rep"].exists)
        let rows = app.descendants(matching: .any)
        let current = rows["This rep, first view estimate against reference"].firstMatch
        let previous = rows["Previous personal rep, first view estimate against reference"].firstMatch
        XCTAssertEqual(current.value as? String, "Same band")
        XCTAssertEqual(previous.value as? String, "2 bands above")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "review-marked-image").count, 2)
        XCTAssertTrue(app.buttons["Debrief 4 guided reps"].exists)

        keepScreen(app, "Focused rep review")
        for _ in 0..<6 where !previous.isHittable { app.swipeUp() }
        XCTAssertTrue(previous.isHittable)
        keepScreen(app, "Previous personal rep comparison")
    }

    func keepScreen(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testConsentedEvidenceUsesLiveOpenAI() throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["TRAINER_COACH_URL"] != nil, "Configure the live relay to run this test.")
        let app = XCUIApplication()
        app.launchArguments = ["--openai-coach-proof"]
        app.launchEnvironment["TRAINER_COACH_URL"] = try XCTUnwrap(env["TRAINER_COACH_URL"])
        app.launchEnvironment["TRAINER_COACH_TOKEN"] = try String(
            contentsOfFile: XCTUnwrap(env["TRAINER_COACH_CODE_FILE"]), encoding: .utf8
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        app.launchEnvironment["TRAINER_ON_DEVICE_MODEL_OFF"] = "1"
        app.launch()
        app.buttons["Debrief with OpenAI"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Send ")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["OpenAI coaching"].waitForExistence(timeout: 50))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "The model selected")).firstMatch.exists)
        let evidence = XCTAttachment(screenshot: app.screenshot())
        evidence.name = "OpenAI response checked against measured evidence"
        evidence.lifetime = .keepAlways
        add(evidence)
    }

    func testRecordedRepKeepsAnswersHiddenAndCanRepeat() {
        let app = XCUIApplication()
        launchWithEmptyHistory(app)
        app.buttons["More practice"].tap()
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
        launchWithEmptyHistory(app)
        app.buttons["Start a guided rep"].tap()
        let airway = app.descendants(matching: .any)["guided-airway"].firstMatch
        XCTAssertTrue(airway.waitForExistence(timeout: 6))
        XCTAssertEqual(airway.label, "Rendered airway frame")
        XCTAssertTrue(app.staticTexts["Rendered training model / Not a patient"].exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'BodyParts3D'")).firstMatch.exists)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Published airway at rest"
        capture.lifetime = .keepAlways
        add(capture)

        walkGuidedRep(in: app, started: true)
        XCTAssertTrue(app.staticTexts["Authored references"].exists)
        XCTAssertTrue(app.staticTexts["This rep establishes your personal baseline."].exists)
        let review = XCTAttachment(screenshot: app.screenshot())
        review.name = "Authored reference review"
        review.lifetime = .keepAlways
        add(review)
    }

    func testPublicBuildExplainsSetupAndOffersAnOptionalRepeatForACleanRep() throws {
        let app = XCUIApplication()
        launchWithEmptyHistory(app)
        walkGuidedRep(in: app)
        try XCTSkipIf(app.buttons["Coach on this iPhone"].exists, "Run on a device with neither model configured.")
        let message = app.staticTexts["Pair the OpenAI coach in settings or use an iPhone with Apple Intelligence."]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Next rep"].exists)
        XCTAssertTrue(app.staticTexts["Optional repeat for consistency"].exists)
        XCTAssertEqual(app.staticTexts["coach-drill"].label,
                       "Repeat the view-recovery rep with Lift and Release. Compare the reference ranges on your two marked views.")
    }

    func testCleanSessionKeepsItsOptionalAssignmentThroughReview() {
        let app = XCUIApplication()
        launchWithEmptyHistory(app)
        walkGuidedRep(in: app)
        XCTAssertTrue(app.staticTexts["This rep establishes your personal baseline."].exists)
        app.buttons["Try another rep"].tap()
        walkGuidedRep(in: app, started: true)
        XCTAssertFalse(app.staticTexts["This rep establishes your personal baseline."].exists)
        app.buttons["Debrief 2 guided reps"].tap()
        let title = "Optional repeat for consistency"
        let instruction = "Repeat the view-recovery rep with Lift and Release. Compare the reference ranges on your two marked views."
        XCTAssertEqual(app.staticTexts["debrief-drill-1"].label, title)
        app.buttons["Practice this next"].tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[instruction].exists)
        walkGuidedRep(in: app, firstRange: "80–100%", started: true)
        XCTAssertTrue(app.staticTexts["This rep · " + title].exists)
        XCTAssertTrue(app.staticTexts[instruction].exists)
        assertCurrentRanges(in: app, firstEstimate: "80–100%")
        XCTAssertTrue(app.staticTexts["Previous personal rep"].exists)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Recovered reference against first")).count, 2)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Interval between marks")).count, 2)
        XCTAssertFalse(app.descendants(matching: .any)["previous-estimate-0"].exists)
        keepScreen(app, "Completed optional repeat")
    }

    func assertCurrentRanges(in app: XCUIApplication, firstEstimate: String) {
        for (index, estimate) in [firstEstimate, "30–50%"].enumerated() {
            let rows = app.descendants(matching: .any)
            XCTAssertEqual(rows["current-estimate-\(index)"].firstMatch.value as? String, estimate)
            XCTAssertEqual(rows["current-reference-\(index)"].firstMatch.value as? String, "30–50%")
        }
    }

    /// Runs against the trainer build with a configured project. The hybrid
    /// session answers on the device when its model is available, and through
    /// the paired relay otherwise.
    func testGuidedRepReviewGetsHybridCoaching() throws {
        try requireLiveCoaching()
        let app = XCUIApplication()
        launchWithEmptyHistory(app)
        walkGuidedRep(in: app)
        let fallback = app.buttons["Allow cloud fallback"]
        try XCTSkipUnless(fallback.waitForExistence(timeout: 3), "This build has no coaching route configured.")
        // The on-device model answers only where Apple Intelligence is available.
        // Record what this device did, then exercise the hybrid session.
        app.buttons["Coach on this iPhone"].tap()
        let onDevice = app.staticTexts["On-device coaching"]
        let unavailable = app.staticTexts["Model coaching was unavailable. The finding and drill shown here are built in."]
        let deadline = Date().addingTimeInterval(30)
        while !onDevice.exists && !unavailable.exists && Date() < deadline { Thread.sleep(forTimeInterval: 0.5) }
        print("ON-DEVICE ONLY: \(onDevice.exists ? "On-device coaching" : "unavailable")")
        fallback.tap()
        app.buttons["Allow for this rep"].tap()
        // Wait for this request to finish, so the label read below is its own.
        let checking = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Checking coaching'")).firstMatch
        _ = checking.waitForExistence(timeout: 5)
        let finished = Date().addingTimeInterval(45)
        while checking.exists && Date() < finished { Thread.sleep(forTimeInterval: 0.5) }
        let route = app.staticTexts.matching(NSPredicate(format: "label IN %@", ["On-device coaching", "OpenAI coaching"])).firstMatch
        XCTAssertTrue(route.waitForExistence(timeout: 5))
        add(XCTAttachment(string: route.label))
        print("HYBRID ROUTE: \(route.label)")
        assertCheckedFinding(in: app, isRep: true)
    }

    /// A paced walkthrough for screen recording: the guided rep, then the coach
    /// on the device and through the cloud fallback. Runs only when DEMO_PACE is
    /// set, against the trainer build with the rendered airway views bundled.
    func testPacedWalkthroughForRecording() throws {
        try requireLiveCoaching()
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEMO_PACE"] != nil, "Set DEMO_PACE to record the walkthrough.")
        let app = XCUIApplication()
        launchWithEmptyHistory(app)
        Thread.sleep(forTimeInterval: 3)
        walkGuidedRep(in: app, record: true)
        Thread.sleep(forTimeInterval: 4)
        let onDevice = app.buttons["Coach on this iPhone"]
        try XCTSkipUnless(onDevice.waitForExistence(timeout: 3), "This build has no coaching route configured.")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 2)
        app.swipeUp()
        Thread.sleep(forTimeInterval: 2)
        onDevice.tap()
        let answered = app.staticTexts.matching(NSPredicate(format: "label IN %@", ["On-device coaching", "OpenAI coaching"])).firstMatch
        _ = answered.waitForExistence(timeout: 30)
        print("PACED ON-DEVICE: \(answered.exists ? answered.label : "no answer")")
        Thread.sleep(forTimeInterval: 10)
    }

    /// A rep asks the on-device model first, and the review shows the coach's
    /// three parts. Set DEMO_PACE to pace it for screen capture.
    func testRepCoachAnswersOnThePhone() throws {
        try requireLiveCoaching()
        let app = XCUIApplication()
        try openRepCoach(in: app)
        app.buttons["Coach on this iPhone"].tap()
        let answered = app.staticTexts["On-device coaching"]
        XCTAssertTrue(answered.waitForExistence(timeout: 30))
        print("PACED ON-DEVICE: \(answered.label)")
        assertCheckedFinding(in: app, isRep: true)
        if paced { Thread.sleep(forTimeInterval: 8) }
    }

    func testUnavailableCoachAndDeclinedConsentKeepThePersonalDrill() {
        let app = XCUIApplication()
        app.launchArguments.append("--no-model-requests")
        launchWithEmptyHistory(app)
        walkGuidedRep(in: app, firstRange: "55–75%")
        let local = app.buttons["Coach on this iPhone"]
        XCTAssertTrue(local.waitForExistence(timeout: 5))
        local.tap()
        let fallback = app.staticTexts["Model coaching was unavailable. The finding and drill shown here are built in."]
        XCTAssertTrue(fallback.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Verified finding"].exists)
        let drill = app.staticTexts["coach-drill"].label
        XCTAssertEqual(drill, "Say your POGO range out loud before you select it, then compare it with the reference range.")

        app.buttons["Allow cloud fallback"].tap()
        let repConsent = "The iPhone model tries first. If it can’t give an answer, OpenAI may receive this simulated rep’s tag results, POGO ranges and time between marks."
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", repConsent)).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Allow for this rep"].exists)
        keepScreen(app, "Rep cloud consent")
        dismissConsent(in: app, confirmation: app.buttons["Allow for this rep"])
        XCTAssertTrue(fallback.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["coach-drill"].label, drill)
        XCTAssertFalse(app.staticTexts["OpenAI coaching"].exists)

        app.buttons["Try another rep"].tap()
        walkGuidedRep(in: app, started: true)
        app.buttons["Debrief 2 guided reps"].tap()
        app.buttons["Debrief on this iPhone"].tap()
        XCTAssertTrue(fallback.waitForExistence(timeout: 5))
        let finding = app.staticTexts["coach-to-work-on"].label
        app.buttons["Debrief with OpenAI"].tap()
        XCTAssertTrue(app.buttons["Send 2 reps"].waitForExistence(timeout: 5))
        let sessionConsent = "OpenAI receives these simulated reps’ tag results, POGO ranges and times between marks. If the cloud request fails, the iPhone model can answer."
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", sessionConsent)).firstMatch.waitForExistence(timeout: 5))
        keepScreen(app, "Personal session cloud consent")
        dismissConsent(in: app, confirmation: app.buttons["Send 2 reps"])
        XCTAssertTrue(app.staticTexts["Cloud review was declined. The finding and drill shown here are built in."].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["coach-to-work-on"].label, finding)
        XCTAssertEqual(app.staticTexts["debrief-drill-1"].label, "POGO estimate")
        XCTAssertFalse(app.staticTexts["OpenAI coaching"].exists)
        XCTAssertFalse(app.staticTexts["On-device coaching"].exists)
        app.buttons["Debrief with OpenAI"].tap()
        XCTAssertTrue(app.buttons["Send 2 reps"].waitForExistence(timeout: 5))
        dismissConsent(in: app, confirmation: app.buttons["Send 2 reps"])
    }

    private func dismissConsent(in app: XCUIApplication, confirmation: XCUIElement) {
        let cancel = app.buttons["Cancel"]
        if cancel.exists {
            cancel.tap()
        } else {
            // Compact popovers can expose only the affirmative action. Tap outside to dismiss.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
        }
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
    }

    /// The app launches with its on-device model switched off, as on an iPhone
    /// without one. Nothing goes to OpenAI until the learner says yes for this
    /// rep, and the drill stays on the review meanwhile. Set DEMO_PACE to pace
    /// it for screen capture.
    func testRepCoachAsksOpenAIOnlyAfterAYes() throws {
        try requireLiveCoaching()
        let app = XCUIApplication()
        app.launchEnvironment["TRAINER_ON_DEVICE_MODEL_OFF"] = "1"
        try openRepCoach(in: app)
        app.buttons["Coach on this iPhone"].tap()
        let unavailable = app.staticTexts["Model coaching was unavailable. The finding and drill shown here are built in."]
        XCTAssertTrue(unavailable.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["OpenAI coaching"].exists)
        XCTAssertTrue(app.staticTexts["Next rep"].exists)
        if paced { Thread.sleep(forTimeInterval: 5) }
        app.buttons["Allow cloud fallback"].tap()
        if paced { Thread.sleep(forTimeInterval: 4) }
        app.buttons["Allow for this rep"].tap()
        let cloud = app.staticTexts["OpenAI coaching"]
        XCTAssertTrue(cloud.waitForExistence(timeout: 45))
        print("PACED CLOUD: \(cloud.label)")
        assertCheckedFinding(in: app, isRep: true)
        if paced { Thread.sleep(forTimeInterval: 8) }
    }

    private func requireLiveCoaching() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TRAINER_LIVE_COACHING"] == "1",
                          "This legacy check makes live requests outside the frozen comparison.")
    }

    private var paced: Bool { ProcessInfo.processInfo.environment["DEMO_PACE"] != nil }

    /// Walks a rep to its review and scrolls to the coach. A paced run then
    /// waits so the capture has a still screen before the first tap.
    private func openRepCoach(in app: XCUIApplication) throws {
        launchWithEmptyHistory(app)
        // A first estimate one band above the reference gives the coach something to read.
        walkGuidedRep(in: app, firstRange: "55–75%")
        try XCTSkipUnless(app.buttons["Coach on this iPhone"].waitForExistence(timeout: 3), "This build has no coaching route configured.")
        app.swipeUp()
        if paced { Thread.sleep(forTimeInterval: 1) }
        app.swipeUp()
        if paced { Thread.sleep(forTimeInterval: 4) }
    }

    private func assertCheckedFinding(in app: XCUIApplication, isRep: Bool) {
        for heading in ["Scored results", "Verified finding", isRep ? "Next rep" : "Next session"] {
            XCTAssertTrue(app.staticTexts[heading].exists, heading)
        }
        for part in ["coach-went-well", "coach-to-work-on"] {
            XCTAssertFalse(app.staticTexts[part].label.isEmpty, part)
        }
        let accepted = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "The model selected ")).firstMatch
        let rejected = "The app could not verify the model’s selection. The finding and drill shown here are built in."
        XCTAssertTrue(accepted.exists || app.staticTexts[rejected].exists)
        XCTAssertTrue(app.staticTexts[isRep ? "coach-drill" : "debrief-drill-1"].exists)
    }

    /// Two reps, then the session debrief. OpenAI reads the session first.
    func testSessionDebriefReadsTheSavedReps() throws {
        try requireLiveCoaching()
        let app = XCUIApplication()
        let route = try debrief(in: app, with: "Debrief with OpenAI")
        print("SESSION DEBRIEF: \(route)")
        XCTAssertEqual(route, "OpenAI coaching")
    }

    /// An unreachable paired endpoint causes the app to try the on-device model.
    func testSessionDebriefFallsBackToTheIPhoneWhenOpenAIFails() throws {
        try requireLiveCoaching()
        let app = XCUIApplication()
        app.launchEnvironment["TRAINER_COACH_URL"] = "http://127.0.0.1:1/coach"
        app.launchEnvironment["TRAINER_COACH_TOKEN"] = String(repeating: "x", count: 43)
        let route = try debrief(in: app, with: "Debrief with OpenAI")
        print("SESSION FALLBACK: \(route)")
        XCTAssertEqual(route, "On-device coaching")
    }

    func testSessionDebriefReadsAMixedSessionOnThisIPhone() throws {
        try requireLiveCoaching()
        let app = XCUIApplication()
        let route = try debrief(in: app, with: "Debrief on this iPhone", firstRanges: ["55–75%", nil, "5–25%"])
        XCTAssertEqual(route, "On-device coaching")
    }

    private func debrief(in app: XCUIApplication, with button: String, firstRanges: [String?] = ["55–75%", nil]) throws -> String {
        launchWithEmptyHistory(app)
        walkGuidedRep(in: app, firstRange: firstRanges[0])
        try XCTSkipUnless(app.buttons["Coach on this iPhone"].waitForExistence(timeout: 3), "This build has no coaching route configured.")
        for range in firstRanges.dropFirst() {
            app.buttons["Try another rep"].tap()
            walkGuidedRep(in: app, firstRange: range, started: true)
        }
        app.navigationBars.buttons.firstMatch.tap()
        let open = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Debrief'")).firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertEqual(open.label, "Debrief \(firstRanges.count) guided reps")
        if paced { Thread.sleep(forTimeInterval: 3) }
        open.tap()
        XCTAssertTrue(app.buttons[button].waitForExistence(timeout: 5))
        if paced { Thread.sleep(forTimeInterval: 4) }
        app.buttons[button].tap()
        if button == "Debrief with OpenAI" {
            if paced { Thread.sleep(forTimeInterval: 3) }
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Send'")).firstMatch.tap()
        }
        let route = app.staticTexts.matching(NSPredicate(format: "label IN %@", ["On-device coaching", "OpenAI coaching"])).firstMatch
        XCTAssertTrue(route.waitForExistence(timeout: 60))
        assertCheckedFinding(in: app, isRep: false)
        if paced { Thread.sleep(forTimeInterval: 10) }
        return route.label
    }

    private struct GuidedReference: Decodable {
        struct Point: Decodable {
            let x: CGFloat
            let y: CGFloat
        }

        struct Region: Decodable {
            let center: Point
        }

        let id: Int
        let opening: String
        let renderedEpiglottis: Region
        let renderedOpening: Region?

        var band: String {
            switch opening {
            case "hidden": "0%"
            case "narrow": "5–25%"
            case "partial": "30–50%"
            case "broad": "55–75%"
            case "full": "80–100%"
            default: ""
            }
        }
    }

    func launchWithEmptyHistory(_ app: XCUIApplication) {
        app.launchArguments += ["--empty-practice-history", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        let env = ProcessInfo.processInfo.environment
        if app.launchEnvironment["TRAINER_COACH_URL"] == nil,
           let url = env["TRAINER_COACH_URL"], let path = env["TRAINER_COACH_CODE_FILE"],
           let token = try? String(contentsOfFile: path, encoding: .utf8) {
            app.launchEnvironment["TRAINER_COACH_URL"] = url
            app.launchEnvironment["TRAINER_COACH_TOKEN"] = token.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        app.launch()
        XCTAssertTrue(app.buttons["Start a guided rep"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Recent practice"].exists)
    }

    func walkGuidedRep(in app: XCUIApplication, firstRange: String? = nil, started: Bool = false,
                       record: Bool = false, captureEstimate: Bool = false) {
        let bundle = Bundle(for: TrainerWorkflowTests.self)
        guard let url = bundle.url(forResource: "references", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let frames = try? JSONDecoder().decode([GuidedReference].self, from: data),
              let starting = frames.first,
              let lost = frames.last(where: { $0.opening == "hidden" }) else {
            return XCTFail("The bundled walkthrough references are missing")
        }
        let markable = frames.filter { $0.opening == "partial" && $0.renderedOpening != nil }
        guard markable.count >= 2, let first = markable.dropLast().last, let recovered = markable.last else {
            return XCTFail("The lesson needs two useful partial views with both landmark regions")
        }

        func pause(_ seconds: Double) {
            if record { Thread.sleep(forTimeInterval: seconds) }
        }

        func tap(_ image: XCUIElement, _ point: GuidedReference.Point) {
            image.coordinate(withNormalizedOffset: CGVector(dx: point.x, dy: point.y)).tap()
        }

        func move(_ button: XCUIElement, _ steps: Int) {
            for _ in 0..<steps {
                button.tap()
                pause(0.75)
            }
        }

        if !started { app.buttons["Start a guided rep"].tap() }
        let airway = app.descendants(matching: .any)["guided-airway"].firstMatch
        XCTAssertTrue(airway.waitForExistence(timeout: 6))
        XCTAssertEqual(airway.label, "Rendered airway frame")
        let lift = app.buttons["Lift"]
        let release = app.buttons["Release"]
        let firstMark = app.buttons["Mark useful view"]
        let recoveryMark = app.buttons["Mark recovered view"]

        pause(3)
        if !record {
            tap(airway, .init(x: 0.09, y: 0.92))
            XCTAssertFalse(firstMark.exists)
        }
        tap(airway, starting.renderedEpiglottis.center)
        pause(2.5)
        if !record {
            firstMark.tap()
            XCTAssertFalse(recoveryMark.exists)
        }
        move(lift, first.id)
        pause(1.5)
        firstMark.tap()
        pause(2.5)
        XCTAssertFalse(recoveryMark.exists)
        move(release, first.id - lost.id)
        XCTAssertTrue(recoveryMark.waitForExistence(timeout: 6))
        pause(2)
        move(lift, recovered.id - lost.id)
        pause(1.5)
        recoveryMark.tap()
        pause(2)

        for (slot, frame) in [first, recovered].enumerated() {
            guard let opening = frame.renderedOpening else {
                return XCTFail("The marked view is missing its glottic opening region")
            }
            let next = app.buttons[slot == 0 ? "Next view" : "Reveal both views"]
            XCTAssertFalse(next.isEnabled)
            let image = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", "Rendered airway frame")).firstMatch
            tap(image, frame.renderedEpiglottis.center)
            pause(1.5)
            app.segmentedControls.buttons["Glottic opening"].tap()
            pause(1)
            tap(image, opening.center)
            pause(1.5)
            app.buttons.containing(NSPredicate(format: "label CONTAINS 'POGO range'")).firstMatch.tap()
            pause(1.2)
            app.buttons[(slot == 0 ? firstRange : nil) ?? frame.band].tap()
            pause(1.5)
            XCTAssertFalse(app.staticTexts["Reference range"].exists)
            if captureEstimate && slot == 0 { keepScreen(app, "First marked view before reveal") }
            next.tap()
            pause(2)
        }
        let heading = (firstRange ?? first.band) == first.band ? "Both views matched" : "View recovered · Review your marks"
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
