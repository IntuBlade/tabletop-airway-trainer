import Foundation
import XCTest
@testable import TrainerCore

final class CoachingEvidenceTests: XCTestCase {
    private let middle = Tag.point(.init(x: 0.5, y: 0.33))

    private func rep(firstEstimate: Opening = .partial, recoveredEstimate: Opening = .partial,
                     firstTag: Tag? = nil, withheldFirstTag: Bool = false) throws -> RepSummary {
        let first = PracticeFrame(id: 1, time: 0, opening: .partial, shift: 0, ambiguous: withheldFirstTag ? .epiglottis : nil)
        let recovered = PracticeFrame(id: 2, time: 3, opening: .partial, shift: 0)
        let opening = Tag.point(.init(x: 0.5, y: 0.61))
        return try XCTUnwrap(RepSummary(first: first, recovered: recovered, answers: [
            StillAnswer(epiglottis: firstTag ?? middle, opening: opening, estimate: firstEstimate),
            StillAnswer(epiglottis: middle, opening: opening, estimate: recoveredEstimate)
        ], recoverySeconds: 3))
    }

    func testReversingTheSameRepsChangesTheSupportedClosingPattern() throws {
        let landmarks = try rep(firstTag: .unsure)
        let highFirst = try rep(firstEstimate: .broad)
        let highRecovered = try rep(recoveredEstimate: .full)
        let estimateFinish = try XCTUnwrap(CoachingEvidence([landmarks, landmarks, highFirst, highRecovered]))
        let estimate = CoachSelection(citation: "3.first.estimateHigh+4.recovered.estimateHigh", priorities: ["estimate"])
        let result = estimateFinish.review(estimate, route: .onDevice, modelVersion: "saved")
        XCTAssertEqual(result.disposition, .accepted)
        XCTAssertTrue(result.finding.contains("Rep 3, first view"))
        XCTAssertTrue(result.finding.contains("Rep 4, recovered view"))
        XCTAssertTrue(result.finding.contains("2 bands above"))
        XCTAssertTrue(result.finding.contains("epiglottis"))
        XCTAssertTrue(result.finding.contains("matched on reps 3 and 4"))
        XCTAssertTrue(estimateFinish.prompt.contains(estimate.citation))

        let tagFinish = try XCTUnwrap(CoachingEvidence([highFirst, highRecovered, landmarks, landmarks]))
        XCTAssertEqual(tagFinish.review(estimate, route: .cloud, modelVersion: "saved").disposition, .rejected)
        let tags = CoachSelection(citation: "3.first.epiglottisUnsure+4.first.epiglottisUnsure", priorities: ["landmarks"])
        let reversed = tagFinish.review(tags, route: .cloud, modelVersion: "saved")
        XCTAssertEqual(reversed.disposition, .accepted)
        XCTAssertTrue(reversed.finding.contains("Rep 3, first view"))
        XCTAssertTrue(reversed.finding.contains("Rep 4, first view"))
        XCTAssertTrue(reversed.finding.contains("POGO"))
        XCTAssertTrue(reversed.finding.contains("matched on reps 3 and 4"))
    }
}

extension CoachingEvidenceTests {
    func testIsolatedMissCannotBecomeARepeatedOrRecoveryFindingOnEitherRoute() throws {
        let reps = try [rep(), rep(), rep(), rep(firstEstimate: .broad)]
        let evidence = try XCTUnwrap(CoachingEvidence(reps))
        // Structured replay of the documented build 9 error: estimate high, equal reference bands.
        let saved = Data(#"{"citation":"4.recovered.referenceLower","priorities":["recovery"]}"#.utf8)
        let loss = try JSONDecoder().decode(CoachSelection.self, from: saved)
        for route in [CoachRoute.onDevice, .cloud] {
            for wrong in [loss, CoachSelection(citation: "3.first.estimateHigh+4.first.estimateHigh", priorities: ["estimate"])] {
                let result = evidence.review(wrong, route: route, modelVersion: "saved")
                XCTAssertEqual(result.disposition, .rejected)
                XCTAssertEqual(result.rawAnswer, wrong)
                XCTAssertEqual(result.actualRoute, route)
                XCTAssertEqual(result.citation, "4.first.estimateHigh")
                XCTAssertEqual(result.drills, [.estimate])
                XCTAssertTrue(result.finding.contains("1 band above"))
                XCTAssertFalse(result.finding.contains("consecutive"))
                XCTAssertTrue(result.credit.contains("built in"))
            }
        }
    }

    func testOppositeDirectionsNonconsecutiveAndIncorrectViewPairsAreRejected() throws {
        let history = try [rep(firstEstimate: .broad), rep(firstEstimate: .narrow), rep(firstEstimate: .broad)]
        let evidence = try XCTUnwrap(CoachingEvidence(history))
        for citation in ["1.first.estimateHigh+2.first.estimateLow", "1.first.estimateHigh+3.first.estimateHigh",
                         "1.first.estimateHigh+2.recovered.estimateHigh", "1.first.estimateHigh+1.first.estimateHigh"] {
            let result = evidence.review(.init(citation: citation, priorities: ["estimate"]), route: .cloud, modelVersion: "saved")
            XCTAssertEqual(result.disposition, .rejected, citation)
        }
    }

    func testWithheldFollowUpCannotConfirmAnEarlierTagWasResolved() throws {
        let history = try [rep(firstTag: .unsure), rep(firstEstimate: .broad, withheldFirstTag: true),
                           rep(firstEstimate: .full)]
        let evidence = try XCTUnwrap(CoachingEvidence(history))
        let result = evidence.review(.init(citation: "2.first.estimateHigh+3.first.estimateHigh", priorities: ["estimate"]),
                                     route: .cloud, modelVersion: "saved")
        XCTAssertEqual(result.disposition, .accepted)
        XCTAssertTrue(result.summary.contains("1 withheld"))
        XCTAssertFalse(result.finding.contains("matched on reps 2 and 3"))
        XCTAssertFalse(result.finding.contains("Earlier finding"))
        let falseTag = CoachSelection(citation: "1.first.epiglottisUnsure+2.first.epiglottisUnsure", priorities: ["landmarks"])
        XCTAssertEqual(evidence.review(falseTag, route: .onDevice, modelVersion: "saved").disposition, .rejected)
    }

    func testSingleCitationAlsoDisplaysItsVerifiedConsecutiveContext() throws {
        let history = try [rep(), rep(recoveredEstimate: .narrow), rep(firstEstimate: .narrow)]
        let evidence = try XCTUnwrap(CoachingEvidence(history))
        let raw = CoachSelection(citation: "3.first.estimateLow", priorities: ["estimate"])
        let result = evidence.review(raw, route: .onDevice, modelVersion: "saved")
        XCTAssertEqual(result.rawAnswer, raw)
        XCTAssertTrue(result.credit.contains("the first view of rep 3"))
        XCTAssertTrue(result.credit.contains("app added the comparison"))
        XCTAssertEqual(result.citation, "2.recovered.estimateLow+3.first.estimateLow")
        XCTAssertTrue(result.finding.contains("below its reference on consecutive reps"))
        XCTAssertEqual(evidence.builtIn().citation, result.citation)
    }

    func testCleanAndWithheldResultsOfferAnOptionalOnScreenDrill() throws {
        let evidence = try XCTUnwrap(CoachingEvidence([rep(withheldFirstTag: true)]))
        let result = evidence.builtIn(.unavailable)
        XCTAssertTrue(result.optionalRepeat)
        XCTAssertEqual(result.drills, [.recovery])
        XCTAssertTrue(result.summary.contains("3 of 3"))
        XCTAssertTrue(result.summary.contains("1 withheld"))
        XCTAssertTrue(try XCTUnwrap(result.assignments.first).instruction.contains("Lift and Release"))
        let angle = CoachSelection(citation: result.citation, priorities: ["angle"])
        XCTAssertEqual(evidence.review(angle, route: .cloud, modelVersion: "saved").disposition, .rejected)
    }

    func testCheckedFirstAssignmentCanDifferFromTheRepRule() throws {
        let mixed = try rep(firstEstimate: .full, firstTag: .unsure)
        XCTAssertEqual(mixed.focus, .landmarks)
        let evidence = try XCTUnwrap(CoachingEvidence([mixed]))
        let result = evidence.review(.init(citation: "1.first.estimateHigh", priorities: ["estimate", "landmarks"]),
                                     route: .onDevice, modelVersion: "test")
        XCTAssertEqual(result.disposition, .accepted)
        XCTAssertEqual(result.assignments.first, PracticeAssignment(.estimate))
    }

    func testPerRepNoteDisplaysOnlyRecordedFactsEvenWhenRawAnswerAddsProse() throws {
        let session = try CoachingSession.personal([rep(firstEstimate: .full)])
        let answer = CoachSelection(citation: "1.first.estimateHigh. The recovered opening was smaller.", priorities: ["estimate"])
        let result = try XCTUnwrap(session.resolve(.answered(answer, .onDevice, modelVersion: "saved"), request: .onDeviceOnly))
        XCTAssertEqual(result.display.disposition, .rejected)
        XCTAssertTrue(result.display.finding.contains("2 bands above"))
        XCTAssertFalse(result.display.finding.contains("smaller"))
        XCTAssertNil(result.capture)
    }
}

extension CoachingEvidenceTests {
    func testCaptureKeepsRawAndDisplayedResultsAndSeparateAttemptsForBundledCasesOnly() throws {
        let session = CoachingSession(evaluationCase: .landmarkMissesLast)
        let raw = CoachSelection(citation: "4.first.epiglottisUnsure", priorities: ["landmarks"])
        let providerJSON = #"{"citation":"4.first.epiglottisUnsure","priorities":["landmarks"]}"#
        let first = try XCTUnwrap(session.resolve(.answered(raw, .onDevice, modelVersion: "saved-apple", providerJSON: providerJSON), request: .cloudThenOnDevice))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let capture = try XCTUnwrap(first.capture)
        try capture.save(in: directory)
        let data = try Data(contentsOf: directory.appendingPathComponent(capture.attemptID.uuidString + ".json"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["caseID"] as? String, "K92")
        XCTAssertEqual(json["request"] as? String, "cloudThenOnDevice")
        XCTAssertEqual(json["actualRoute"] as? String, "On-device coaching")
        XCTAssertEqual(json["modelVersion"] as? String, "saved-apple")
        XCTAssertEqual(json["disposition"] as? String, "accepted")
        XCTAssertEqual(json["providerJSON"] as? String, providerJSON)
        XCTAssertEqual((json["rawAnswer"] as? [String: Any])?["citation"] as? String, raw.citation)
        XCTAssertEqual((json["displayed"] as? [String: Any])?["finding"] as? String, first.display.finding)
        XCTAssertTrue(first.display.citation.contains("+"))
        XCTAssertNil(json["reps"])
        let personal = CoachingSession.personal(session.reps)
        XCTAssertNil(personal.resolve(.answered(raw, .cloud, modelVersion: "saved"), request: .cloudThenOnDevice)?.capture)
        for attempt in [CoachingSession.Attempt.declined, .unavailable] {
            let outcome = try XCTUnwrap(session.resolve(attempt, request: .cloudThenOnDevice)?.capture)
            XCTAssertNil(outcome.rawAnswer)
            XCTAssertNil(outcome.actualRoute)
            try outcome.save(in: directory)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 3)
    }
}

extension CoachingEvidenceTests {
    func testFrozenInputsKeepTheirFactsAndExposeTheVerifiedEndOfEachHistory() throws {
        for (fixture, focus, citation) in [
            (CoachingFixture.highEstimatesLast, RepSummary.Focus.estimate, "3.first.estimateHigh+4.first.estimateHigh"),
            (.landmarkMissesLast, .landmarks, "3.first.epiglottisUnsure+4.first.epiglottisUnsure")
        ] {
            let evidence = try XCTUnwrap(CoachingEvidence(fixture.reps))
            XCTAssertTrue(evidence.prompt.hasPrefix(RepSummary.sessionFacts(fixture.reps)))
            let result = evidence.review(.init(citation: citation, priorities: [focus.rawValue]), route: .onDevice, modelVersion: "saved")
            XCTAssertEqual(result.disposition, .accepted)
            XCTAssertTrue(result.finding.contains("Rep 3, first view"))
            XCTAssertTrue(result.finding.contains("Rep 4, first view"))
            XCTAssertTrue(result.finding.contains("matched on reps 3 and 4"))
        }
    }
}
