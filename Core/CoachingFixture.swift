import Foundation

/// Scripted examples, oldest rep first. The raw values identify the blind review prompts.
enum CoachingFixture: String, CaseIterable {
    // Declaration order is the frozen A-D presentation order.
    case fourClean = "K54"
    case landmarkMissesLast = "K92"
    case singleHighLast = "K17"
    case highEstimatesLast = "K38"

    var reps: [RepSummary] {
        typealias View = RepSummary.MarkedView
        let match = View(epiglottis: .correct, opening: .correct, estimate: .partial, reference: .partial)
        let unsure = View(epiglottis: .unsure, opening: .correct, estimate: .partial, reference: .partial)
        let high = View(epiglottis: .correct, opening: .correct, estimate: .broad, reference: .partial)
        let firstViews: [View] = switch self {
        case .fourClean: [match, match, match, match]
        case .landmarkMissesLast: [high, high, unsure, unsure]
        case .singleHighLast: [match, match, match, high]
        case .highEstimatesLast: [unsure, unsure, high, high]
        }
        return firstViews.enumerated().map { index, first in
            let suffix = rawValue.dropFirst() + String(format: "%010d", index + 1)
            return RepSummary(
                exampleID: UUID(uuidString: "00000000-0000-4000-8000-" + suffix)!,
                date: Date(timeIntervalSinceReferenceDate: Double(index) * 60),
                first: first, recovered: match, seconds: 4
            )
        }
    }
}

private extension RepSummary {
    init(exampleID: UUID, date: Date, first: MarkedView, recovered: MarkedView, seconds: Double) {
        self.id = exampleID
        self.date = date
        self.first = first
        self.recovered = recovered
        self.recoverySeconds = seconds
    }
}
