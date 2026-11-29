import XCTest

extension TrainerWorkflowTests {
    func testOfflineExamplesShowTheScriptedOrderAndBuiltInChoice() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXS"]
        app.launchArguments.append("--no-model-requests")
        launchWithEmptyHistory(app)

        let explore = app.buttons["Explore two example sessions"]
        XCTAssertTrue(explore.waitForExistence(timeout: 3))
        explore.tap()
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription])
        for (name, drill, first, last) in [
            ("High POGO estimates last", "POGO estimate", "3 of 4 landmark tags matched", "4 of 4 landmark tags matched"),
            ("Landmark misses last", "Landmarks", "4 of 4 landmark tags matched", "3 of 4 landmark tags matched")
        ] {
            app.buttons[name].tap()
            let saved = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Saved response · ")).firstMatch
            XCTAssertTrue(app.staticTexts["No matching model response is saved for this example."].exists || saved.exists)
            XCTAssertTrue(app.staticTexts["Prewritten explanation"].waitForExistence(timeout: 3))
            XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'On reps 1 and 2'")).firstMatch.exists)
            XCTAssertTrue(app.staticTexts["Built-in drill · \(drill)"].exists)
            XCTAssertTrue(app.staticTexts["14 of 16 scored landmark tags matched"].exists)
            XCTAssertTrue(app.staticTexts["6 of 8 POGO ranges matched"].exists)
            let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Rep '"))
            XCTAssertEqual(rows.count, 4)
            XCTAssertTrue(rows.element(boundBy: 0).label.contains(first))
            XCTAssertTrue(rows.element(boundBy: 3).label.contains(last))
            keepScreen(app, name)
            rows.element(boundBy: 3).tap()
            XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Recovered view'")).firstMatch.exists)
            try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription])
            app.navigationBars.buttons.firstMatch.tap()
        }
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertFalse(app.staticTexts["Recent practice"].exists)
    }

    func testExampleExplanationAndPersonalStartAtAccessibilityTextSize() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchArguments.append("--no-model-requests")
        launchWithEmptyHistory(app)

        app.buttons["Explore two example sessions"].tap()
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription])
        app.buttons["High POGO estimates last"].tap()
        let explanation = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'On reps 1 and 2'")).firstMatch
        for _ in 0..<12 where !explanation.isHittable { app.swipeUp() }
        XCTAssertTrue(explanation.isHittable)
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription])
        let start = app.buttons["Start personal practice"]
        for _ in 0..<6 where !start.isHittable { app.swipeUp() }
        XCTAssertTrue(start.isHittable)
    }

    func testExampleRetriesEstablishThenUseOnlyPersonalPractice() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments.append("--no-model-requests")
        launchWithEmptyHistory(app)
        app.buttons["Explore two example sessions"].tap()
        app.buttons["Landmark misses last"].tap()

        let start = app.buttons["Start personal practice"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        start.tap()
        XCTAssertTrue(app.navigationBars["Landmarks practice"].waitForExistence(timeout: 3))
        walkGuidedRep(in: app, firstRange: "80–100%", started: true)
        assertCurrentRanges(in: app, firstEstimate: "80–100%")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Scored landmark tags matched")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["This rep establishes your personal baseline."].exists)

        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["High POGO estimates last"].tap()
        start.tap()
        XCTAssertTrue(app.navigationBars["POGO estimate practice"].waitForExistence(timeout: 3))
        walkGuidedRep(in: app, started: true)
        let prior = app.descendants(matching: .any)["Previous personal rep, first view estimate against reference"].firstMatch
        XCTAssertEqual(prior.value as? String, "2 bands above")

        // Revisit both examples after completion, then inspect the personal debrief.
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Landmark misses last"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Debrief 2 guided reps"].tap()
        XCTAssertTrue(app.staticTexts["2 guided reps"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["coach-went-well"].label.contains("8 of 8 scored landmark tags matched"))
    }
}
