import Foundation
import XCTest
@testable import TrainerCore

final class CoachingEvaluationTests: XCTestCase {
    @MainActor
    func testNavigatingAwayKeepsTheFirstEvaluationOutcomeAndBlocksRedispatch() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = CoachingFixture.highEstimatesLast
        var finish: CheckedContinuation<Void, Never>?
        let started = expectation(description: "Admitted evaluation is waiting for its answer")
        let observer = Task {
            let attempt = try XCTUnwrap(CoachingEvaluation.start(fixture, request: .onDeviceOnly, in: directory) { session in
                await withCheckedContinuation { finish = $0; started.fulfill() }
                XCTAssertFalse(Task.isCancelled)
                let answer = CoachSelection(citation: "4.first.estimateHigh", priorities: ["estimate"])
                return session.resolve(.answered(answer, .onDevice, modelVersion: "apple-foundation-models-system-language-model",
                                                 providerJSON: #"{"citation":"4.first.estimateHigh","priorities":["estimate"]}"#),
                                       request: .onDeviceOnly)
            })
            return try await attempt.value
        }
        await fulfillment(of: [started], timeout: 3)
        observer.cancel()
        let duplicate = try CoachingEvaluation.start(fixture, request: .onDeviceOnly, in: directory) { _ in
            XCTFail("A second request was dispatched"); return nil
        }
        XCTAssertNil(duplicate)
        finish?.resume()
        let result = try await observer.value
        XCTAssertEqual(result.disposition, .accepted)
        let saved = try CoachingEvaluation.savedResponses(for: fixture, in: directory)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.rawAnswer, result.rawAnswer)
        XCTAssertEqual(saved.first?.displayed.citation, result.citation)
        XCTAssertFalse(try CoachingEvaluation.reserve(fixture, request: .onDeviceOnly, in: directory))
        XCTAssertTrue(try CoachingEvaluation.savedResponses(for: .landmarkMissesLast, in: directory).isEmpty)
    }

    func testOfflineExampleRequiresMatchingFrozenInputsOriginalResponseAndKnownRoute() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = CoachingFixture.highEstimatesLast
        let answer = CoachSelection(citation: "4.first.estimateHigh", priorities: ["estimate"])
        let session = CoachingSession(evaluationCase: fixture)
        let capture = try XCTUnwrap(session.resolve(.answered(answer, .cloud, modelVersion: "gemini-test",
                                                providerJSON: #"{"citation":"4.first.estimateHigh","priorities":["estimate"]}"#),
                                            request: .cloudThenOnDevice)?.capture)
        try capture.save(in: directory)
        let file = directory.appendingPathComponent(capture.attemptID.uuidString + ".json")
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(try CoachingEvaluation.savedResponses(for: fixture, in: directory).first?.rawAnswer, answer)
        for (field, value): (String, Any?) in [("inputReps", []), ("inputReps", nil), ("actualRoute", nil),
                                               ("modelVersion", "unknown"), ("providerJSON", "{}"), ("disposition", "unavailable")] {
            var changed = original
            changed[field] = value
            try JSONSerialization.data(withJSONObject: changed).write(to: file)
            XCTAssertTrue(try CoachingEvaluation.savedResponses(for: fixture, in: directory).isEmpty, field)
        }
    }

    func testRuleOnlyCapturePreservesEachFirstRecordWithoutUsingModelSlots() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        for fixture in CoachingFixture.allCases {
            let first = try CoachingEvaluation.recordRules(fixture, in: directory)
            let url = directory.appendingPathComponent("rules/\(fixture.rawValue).json")
            let bytes = try Data(contentsOf: url)
            XCTAssertEqual(first.reps, fixture.reps)
            XCTAssertEqual(try CoachingEvaluation.recordRules(fixture, in: directory), first)
            XCTAssertEqual(try Data(contentsOf: url), bytes)
            XCTAssertTrue(try CoachingEvaluation.reserve(fixture, request: .onDeviceOnly, in: directory))
            XCTAssertTrue(try CoachingEvaluation.reserve(fixture, request: .cloudThenOnDevice, in: directory))
        }
    }

    func testReservationSurvivesInterruptionAndOnlyEightSlotsCanBeClaimed() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        for fixture in CoachingFixture.allCases {
            for request in [CoachReach.onDeviceOnly, .cloudThenOnDevice] {
                XCTAssertTrue(try CoachingEvaluation.reserve(fixture, request: request, in: directory))
                // No result was written. Another launch must still leave this slot alone.
                XCTAssertFalse(try CoachingEvaluation.reserve(fixture, request: request, in: directory))
            }
            XCTAssertThrowsError(try CoachingEvaluation.reserve(fixture, request: .onDeviceThenCloud, in: directory))
        }
    }
}

extension CoachingEvaluationTests {
    func testLegacyResultBlocksReplayAndUnreadableCapturesFailClosed() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = CoachingSession(evaluationCase: .fourClean)
        let old = try XCTUnwrap(session.resolve(.unavailable, request: .onDeviceOnly)?.capture)
        try old.save(in: directory)
        XCTAssertFalse(try CoachingEvaluation.reserve(.fourClean, request: .onDeviceOnly, in: directory))
        try Data("{".utf8).write(to: directory.appendingPathComponent("interrupted.json"))
        XCTAssertThrowsError(try CoachingEvaluation.reserve(.fourClean, request: .cloudThenOnDevice, in: directory))
    }
}
