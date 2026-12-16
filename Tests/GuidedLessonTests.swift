import CryptoKit
import ImageIO
import XCTest
@testable import TrainerCore

final class GuidedLessonTests: XCTestCase {
    func testDefaultLessonLoadsEveryRenderedFrameAcrossAllFivePOGORanges() throws {
        let lesson = try GuidedLesson.load(from: Bundle.module)
        let referenceURL = try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("GuidedAirway/references.json")
        let reference = SHA256.hash(data: try Data(contentsOf: referenceURL)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(lesson.revision.reference, reference)
        XCTAssertEqual(lesson.frames.map(\.id), Array(0..<13))
        XCTAssertEqual(Set(lesson.frames.compactMap(\.opening)), Set(Opening.allCases))
        let ranges = try lesson.frames.map { frame in
            let opening = try XCTUnwrap(frame.opening)
            return try XCTUnwrap(Opening.allCases.firstIndex(of: opening))
        }
        XCTAssertEqual(ranges, ranges.sorted())
        let names = try lesson.frames.map { frame in
            let url = try XCTUnwrap(lesson.imageURL(for: frame))
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual(image.width, 960)
            XCTAssertEqual(image.height, 600)
            return url.lastPathComponent
        }
        XCTAssertEqual(Set(names).count, 13)
    }

    func testAuthoredLandmarksAreWithinThePictureAndAmbiguityIsWithheld() throws {
        let lesson = try GuidedLesson.load(from: Bundle.module)
        var withheld = 0
        for frame in lesson.frames {
            XCTAssertNotNil(frame.region(for: .epiglottis))
            for landmark in Landmark.allCases {
                if frame.ambiguous == landmark {
                    withheld += 1
                    XCTAssertNil(frame.region(for: landmark))
                    XCTAssertEqual(frame.assess(.notVisible, for: landmark), .withheld)
                    XCTAssertEqual(frame.assess(.point(.init(x: 0.5, y: 0.5)), for: landmark), .withheld)
                } else if let region = frame.region(for: landmark) {
                    XCTAssertGreaterThan(region.radiusX, 0)
                    XCTAssertGreaterThan(region.radiusY, 0)
                    XCTAssertGreaterThanOrEqual(region.center.x - region.radiusX, 0)
                    XCTAssertGreaterThanOrEqual(region.center.y - region.radiusY, 0)
                    XCTAssertLessThanOrEqual(region.center.x + region.radiusX, 1)
                    XCTAssertLessThanOrEqual(region.center.y + region.radiusY, 1)
                    XCTAssertEqual(frame.assess(.point(region.center), for: landmark), .correct)
                } else {
                    XCTAssertEqual(frame.opening, .hidden)
                    XCTAssertEqual(frame.assess(.notVisible, for: landmark), .correct)
                }
            }
        }
        XCTAssertGreaterThan(withheld, 0)
    }
}
