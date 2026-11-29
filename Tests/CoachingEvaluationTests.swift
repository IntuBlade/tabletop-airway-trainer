import Foundation
import XCTest
@testable import TrainerCore

final class CoachingEvaluationTests: XCTestCase {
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
