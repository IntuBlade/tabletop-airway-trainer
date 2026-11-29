import XCTest
@testable import TrainerCore

final class FocusedPracticeTests: XCTestCase {
    func testPersonalBaselineSkipsLaterIncompatibleRepsAndPreservesLegacyHistory() throws {
        // This is the complete summary format written by build 9 and earlier.
        // The same storage key was also used by the older schematic lesson.
        let old = Data("""
        [{"id":"A887133E-B84D-46EA-AEF6-5B29A7768FFE","date":0,"recoverySeconds":3,
          "first":{"epiglottis":"Marked unsure","opening":"Withheld","estimate":"broad","reference":"partial"},
          "recovered":{"epiglottis":"Matches the reference","opening":"Matches the reference",
                       "estimate":"partial","reference":"partial"}}]
        """.utf8)
        let revision = try GuidedLesson.load(from: .module).revision
        let legacy = try XCTUnwrap(SessionRecord.reps(in: old).first)
        var rep = legacy
        rep.id = UUID()
        rep.lessonRevision = revision
        let current = rep
        XCTAssertNil(SessionRecord.baseline(for: .estimate, comparing: current, in: old))
        rep.id = UUID()
        var saved = SessionRecord.adding(rep, to: old)
        rep.id = UUID()
        let latest = rep
        saved = SessionRecord.adding(latest, to: saved)
        rep.id = UUID()
        rep.lessonRevision = .init(lesson: revision.lesson, reference: "earlier-reference")
        saved = SessionRecord.adding(rep, to: saved)
        rep.id = UUID()
        rep.lessonRevision = .init(lesson: "other-lesson", reference: revision.reference)
        saved = SessionRecord.adding(rep, to: saved)

        XCTAssertEqual(SessionRecord.baseline(for: .estimate, comparing: current, in: saved), latest)
        XCTAssertEqual(SessionRecord.reps(in: saved).first, legacy)
        XCTAssertEqual(SessionRecord.reps(in: saved).count, 5)
    }

    func testLandmarksNeedASharedScoredItemButWithheldTagsDoNotHidePOGOComparisons() throws {
        let revision = try GuidedLesson.load(from: .module).revision
        func completed(withholding landmark: Landmark) throws -> RepSummary {
            let view = PracticeFrame(id: 6, time: 0, opening: .partial, shift: 0, ambiguous: landmark)
            let response = StillAnswer(epiglottis: .unsure, opening: .unsure, estimate: .broad)
            var result = try XCTUnwrap(RepSummary(first: view, recovered: view,
                                                  answers: [response, response], recoverySeconds: 2))
            result.lessonRevision = revision
            return result
        }
        let current = try completed(withholding: .opening)
        let shared = try completed(withholding: .opening)
        let disjoint = try completed(withholding: .epiglottis)
        let saved = SessionRecord.adding(disjoint, to: SessionRecord.adding(shared, to: Data()))
        XCTAssertEqual(SessionRecord.baseline(for: .landmarks, comparing: current, in: saved), shared)
        XCTAssertEqual(SessionRecord.baseline(for: .estimate, comparing: current, in: saved), disjoint)
    }

    func testReviewMeasuresSeparateAnEstimateErrorFromAReferenceChange() throws {
        let first = PracticeFrame(id: 6, time: 0, opening: .partial, shift: 0, ambiguous: .opening)
        let recovered = PracticeFrame(id: 8, time: 0, opening: .broad, shift: 0)
        let answer = StillAnswer(epiglottis: .point(.init(x: 0.5, y: 0.33)), opening: .unsure, estimate: .full)
        let second = StillAnswer(epiglottis: .unsure, opening: .notVisible, estimate: .narrow)
        let rep = try XCTUnwrap(RepSummary(first: first, recovered: recovered, answers: [answer, second],
                                           recoverySeconds: 3.4))
        XCTAssertEqual(rep.landmarkMatchCount, "1 of 3")
        XCTAssertEqual(rep.first.estimateDifference, "2 bands above")
        XCTAssertEqual(rep.recovered.estimateDifference, "2 bands below")
        XCTAssertEqual(rep.referenceChange, "1 band above")
        let equal = try XCTUnwrap(RepSummary(first: first, recovered: first, answers: [answer, answer],
                                             recoverySeconds: 3.4))
        XCTAssertEqual(equal.referenceChange, "Same band")
    }

    func testPersonalRepIsRecordedOnlyOnRevealAndNextCompletionComparesWithIt() throws {
        let revision = try GuidedLesson.load(from: .module).revision
        let view = PracticeFrame(id: 6, time: 0, opening: .partial, shift: 0)
        let lost = PracticeFrame(id: 1, time: 0, opening: .hidden, shift: 0)
        let answer = StillAnswer(epiglottis: .unsure, opening: .unsure, estimate: .broad)
        func capture() -> GuidedRep {
            var rep = GuidedRep()
            rep.observe(view, at: 0)
            XCTAssertTrue(rep.identify(view.region(for: .epiglottis)!.center))
            XCTAssertTrue(rep.mark())
            for tick in 1...11 { rep.observe(lost, at: Double(tick) / 10) }
            rep.observe(view, at: 1.2)
            XCTAssertTrue(rep.mark())
            return rep
        }

        var history = Data()
        var rep = capture()
        rep.answers[0] = answer
        XCTAssertNil(rep.submit(focus: .estimate, revision: revision, history: &history))
        XCTAssertNil(rep.submit(focus: .estimate, revision: revision, history: &history))
        XCTAssertTrue(history.isEmpty)
        rep.answers[1] = answer
        let first = try XCTUnwrap(rep.submit(focus: .estimate, revision: revision, history: &history))
        XCTAssertNil(first.previous)
        XCTAssertEqual(SessionRecord.reps(in: history), [first.current])

        let before = history
        // An accidental second submit, then a rep abandoned after one answer.
        XCTAssertNil(rep.submit(focus: .estimate, revision: revision, history: &history))
        var abandoned = capture()
        abandoned.answers[0] = answer
        XCTAssertNil(abandoned.submit(focus: .estimate, revision: revision, history: &history))
        XCTAssertEqual(history, before)

        var next = capture()
        next.answers[0] = answer
        XCTAssertNil(next.submit(focus: .recovery, revision: revision, history: &history))
        next.answers[1] = answer
        let review = try XCTUnwrap(next.submit(focus: .recovery, revision: revision, history: &history))
        XCTAssertEqual(review.previous, first.current)
        XCTAssertEqual(review.current.recoverySeconds, 1.2, accuracy: 0.001)
        XCTAssertEqual(SessionRecord.reps(in: history), [first.current, review.current])
    }
}
