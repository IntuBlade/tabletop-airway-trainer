import XCTest
@testable import TrainerCore

final class CoachingFixtureTests: XCTestCase {
    func testFrozenReviewContainsOnlyTheDocumentedFirstViewExceptionsInPresentationOrder() {
        let expected: [(String, [Finding], [Int])] = [
            ("K54", [.correct, .correct, .correct, .correct], [0, 0, 0, 0]),
            ("K92", [.correct, .correct, .unsure, .unsure], [1, 1, 0, 0]),
            ("K17", [.correct, .correct, .correct, .correct], [0, 0, 0, 1]),
            ("K38", [.unsure, .unsure, .correct, .correct], [0, 0, 1, 1])
        ]
        XCTAssertEqual(CoachingFixture.allCases.map(\.rawValue), expected.map { $0.0 })
        for (id, epiglottis, gaps) in expected {
            guard let history = CoachingFixture(rawValue: id)?.reps else {
                XCTFail("Missing prompt \(id)")
                continue
            }
            XCTAssertEqual(history.map(\.first.epiglottis), epiglottis)
            XCTAssertEqual(history.map(\.first.estimateGap), gaps)
            for rep in history {
                XCTAssertEqual(rep.first.opening, .correct)
                XCTAssertEqual(rep.recovered.epiglottis, .correct)
                XCTAssertEqual(rep.recovered.opening, .correct)
                XCTAssertEqual(rep.recovered.estimateGap, 0)
                XCTAssertEqual(rep.recovered.reference, rep.first.reference)
                XCTAssertEqual(rep.recoverySeconds, 4)
            }
        }
    }

    func testBothRulesUseTheSameChronologicalRepsAndKeepTheExistingTieOrder() {
        let histories = CoachingFixture.allCases.map(\.reps)
        XCTAssertEqual(histories.map(RepSummary.sessionFocus), [.angle, .landmarks, .angle, .landmarks])
        XCTAssertEqual(histories.map(RepSummary.latestScoredMiss), [nil, .landmarks, .estimate, .estimate])

        let withTrailingClean = CoachingFixture.highEstimatesLast.reps + CoachingFixture.fourClean.reps
        XCTAssertEqual(RepSummary.latestScoredMiss(withTrailingClean), .estimate)
    }

    func testLatestScoredMissHonorsWithinRepPriorityAndWithheldTags() throws {
        var first = PracticeFrame(id: 0, time: 0, opening: .broad, shift: 0)
        let recovered = PracticeFrame(id: 1, time: 4, opening: .partial, shift: 0)
        var firstAnswer = StillAnswer(epiglottis: .unsure, opening: .point(first.region(for: .opening)!.center), estimate: .full)
        let recoveredAnswer = StillAnswer(epiglottis: .point(recovered.region(for: .epiglottis)!.center),
                                          opening: .point(recovered.region(for: .opening)!.center), estimate: .partial)
        func latest() throws -> RepSummary.Focus? {
            let rep = try XCTUnwrap(RepSummary(first: first, recovered: recovered,
                                               answers: [firstAnswer, recoveredAnswer], recoverySeconds: 16))
            return RepSummary.latestScoredMiss([rep])
        }

        XCTAssertEqual(try latest(), .landmarks)
        first.ambiguous = .epiglottis
        XCTAssertEqual(try latest(), .estimate)
        firstAnswer.estimate = .broad
        XCTAssertEqual(try latest(), .recovery)
        first = PracticeFrame(id: 0, time: 0, opening: .partial, shift: 0, ambiguous: .epiglottis)
        firstAnswer.estimate = .partial
        XCTAssertNil(try latest(), "A withheld tag and a longer interval alone do not indicate a scored miss")
    }

    func testSessionPromptNamesEachTagAndBothRangesOnItsOwnMarkedView() throws {
        let text = RepSummary.sessionFacts(CoachingFixture.landmarkMissesLast.reps)
        let rep3 = try XCTUnwrap(text.range(of: "Rep 3:"))
        let rep4 = try XCTUnwrap(text.range(of: "Rep 4:"))
        let facts = text[rep3.upperBound..<rep4.lowerBound]
        XCTAssertTrue(facts.contains("First marked view: epiglottis tag was marked unsure; glottic opening tag matches the reference; estimated 30–50% open against a reference of 30–50%"))
        XCTAssertTrue(facts.contains("Recovered marked view: epiglottis tag matches the reference; glottic opening tag matches the reference; estimated 30–50% open against a reference of 30–50%"))
    }

    func testPairedHistoriesReverseTheFourRepsWithoutChangingTheirFindings() {
        let highLast = CoachingFixture.highEstimatesLast.reps
        let landmarksLast = CoachingFixture.landmarkMissesLast.reps
        XCTAssertEqual(highLast.count, 4)
        XCTAssertEqual(highLast.map(\.focus), [.landmarks, .landmarks, .estimate, .estimate])
        XCTAssertEqual(highLast.map(\.facts), landmarksLast.reversed().map(\.facts))
        XCTAssertEqual(landmarksLast.map(\.date), landmarksLast.map(\.date).sorted())
        XCTAssertEqual(Set(highLast.map(\.id)).count, 4)
        XCTAssertEqual(highLast, CoachingFixture.highEstimatesLast.reps)
        XCTAssertTrue(RepSummary.sessionFacts(highLast).contains("14 of 16 scored landmark tags matched"))
        XCTAssertTrue(RepSummary.sessionFacts(highLast).contains("6 of 8 POGO estimates matched"))
    }
}
