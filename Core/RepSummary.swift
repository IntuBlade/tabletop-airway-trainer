import Foundation

/// What one rep showed, in the terms the review screen uses. It is the only
/// thing a coaching model is sent, and the record a session debrief reads.
struct RepSummary: Codable, Equatable, Identifiable {
    struct MarkedView: Codable, Equatable {
        let epiglottis: Finding
        let opening: Finding
        let estimate: Opening
        let reference: Opening

        var tagsMatch: Bool { epiglottis.matchesOrWithheld && opening.matchesOrWithheld }

        /// Bands between the learner's estimate and the reference. Negative is an underestimate.
        var estimateGap: Int { RepSummary.rank(estimate) - RepSummary.rank(reference) }

        var estimateDifference: String { RepSummary.bandDifference(estimateGap) }

        /// Each answer on this view that differs from the reference, in words.
        fileprivate func mismatches(on view: String) -> [String] {
            var found = [String]()
            if !epiglottis.matchesOrWithheld { found.append("the epiglottis tag on the \(view) view") }
            if !opening.matchesOrWithheld { found.append("the glottic opening tag on the \(view) view") }
            if estimateGap != 0 {
                let bands = "\(abs(estimateGap)) band\(abs(estimateGap) == 1 ? "" : "s")"
                found.append("the POGO estimate on the \(view) view, \(bands) \(estimateGap < 0 ? "below" : "above") the reference")
            }
            return found
        }

        fileprivate var facts: String {
            let estimated: String = switch estimateGap {
            case 0: "the estimate matches"
            case ..<0: "the estimate is \(-estimateGap) band\(estimateGap == -1 ? "" : "s") below the reference"
            default: "the estimate is \(estimateGap) band\(estimateGap == 1 ? "" : "s") above the reference"
            }
            return "epiglottis tag \(RepSummary.phrase(epiglottis)); glottic opening tag \(RepSummary.phrase(opening)); "
                + "estimated \(estimate.band) open against a reference of \(reference.band), so \(estimated)."
        }
    }

    /// The one skill a rep points to. Each has a drill we wrote.
    enum Focus: String, Codable, CaseIterable {
        case landmarks, estimate, recovery, angle

        var title: String {
            switch self {
            case .landmarks: "Landmarks"
            case .estimate: "POGO estimate"
            case .recovery: "Recovery"
            case .angle: "A different angle"
            }
        }

        var drill: String {
            switch self {
            case .landmarks: "Tag the epiglottis and the opening on each view before you pick a range, then check each tag against its outline."
            case .estimate: "Say your POGO range out loud before you select it, then compare it with the reference range."
            case .recovery: "Ease off until the opening is gone, then bring back the same amount of opening you marked first."
            case .angle: "See if you can recover the view at a different angle."
            }
        }
    }

    /// A recovery slower than this many seconds is worth practising. Authored for this exercise.
    static let slowRecovery = 12.0

    var id = UUID()
    var date = Date()
    var lessonRevision: GuidedLesson.Revision?
    let first: MarkedView
    let recovered: MarkedView
    let recoverySeconds: Double

    /// Nil unless both marked frames have a reference opening and both answers are complete.
    init?(first: PracticeFrame, recovered: PracticeFrame, answers: [StillAnswer], recoverySeconds: Double) {
        guard answers.count == 2, recoverySeconds >= 0,
              let first = MarkedView(frame: first, answer: answers[0]),
              let recovered = MarkedView(frame: recovered, answer: answers[1]) else { return nil }
        self.first = first
        self.recovered = recovered
        self.recoverySeconds = recoverySeconds
    }

    private var referenceBandChange: Int { Self.rank(recovered.reference) - Self.rank(first.reference) }

    var referenceChange: String { Self.bandDifference(referenceBandChange) }

    var landmarkMatchCount: String {
        let scored = scoredLandmarkFindings
        return "\(scored.filter { $0 == .correct }.count) of \(scored.count)"
    }

    private static func bandDifference(_ gap: Int) -> String {
        guard gap != 0 else { return "Same band" }
        let count = abs(gap)
        return "\(count) band\(count == 1 ? "" : "s") \(gap > 0 ? "above" : "below")"
    }

    var recoveredLessOpening: Bool { referenceBandChange < 0 }

    private var recoveredViewComparison: String {
        switch referenceBandChange {
        case ..<0: "showed less of the opening than the first view"
        case 0: "was in the same reference POGO range as the first view"
        default: "showed more of the opening than the first view"
        }
    }

    /// The focus the facts point to with no model involved. The review screen
    /// shows its drill whether or not a model answers.
    var focus: Focus {
        if !first.tagsMatch || !recovered.tagsMatch { return .landmarks }
        if first.estimateGap != 0 || recovered.estimateGap != 0 { return .estimate }
        if recoveredLessOpening || recoverySeconds > Self.slowRecovery { return .recovery }
        return .angle
    }

    func nextDrill(allowsAngle: Bool) -> Focus {
        let focus = self.focus
        return focus == .angle && !allowsAngle ? .recovery : focus
    }

    /// The rep in plain sentences, for a coaching model.
    var facts: String {
        let seconds = Int(recoverySeconds.rounded())
        let mismatches = first.mismatches(on: "first") + recovered.mismatches(on: "recovered")
        // A small model invents a miss when a clean rep gives it none to name,
        // so a clean rep ends with what there is to say instead.
        let hasWithheldTags = [first.epiglottis, first.opening, recovered.epiglottis, recovered.opening].contains(.withheld)
        let matched = hasWithheldTags
            ? "Every scored tag and estimate matched the reference."
            : "Every tag and estimate matched the reference, so nothing was missed."
        let recoveryOutcome = switch referenceBandChange {
        case ..<0: "brought back less of the opening than the first view"
        case 0: "returned to the same reference POGO range as the first view"
        default: "brought back more of the opening than the first view"
        }
        let outcome = mismatches.isEmpty
            ? "\(matched) The recovery took \(seconds) seconds and \(recoveryOutcome)."
            : "Did not match the reference: \(mismatches.joined(separator: "; "))."
        return """
        The learner marked a useful view, lost it, and marked a recovered view \(seconds) seconds after the first mark.
        First marked view: \(first.facts)
        Recovered view: \(recovered.facts)
        The recovered view \(recoveredViewComparison).
        \(outcome)
        """
    }

    fileprivate var landmarkFindings: [Finding] {
        [first.epiglottis, first.opening, recovered.epiglottis, recovered.opening]
    }

    private var scoredLandmarkFindings: [Finding] { landmarkFindings.filter { $0 != .withheld } }

    /// Totals followed by the individual reps, oldest first, for a session debrief.
    static func sessionFacts(_ reps: [RepSummary]) -> String {
        guard !reps.isEmpty else { return "" }
        let tags = reps.flatMap(\.scoredLandmarkFindings)
        let matchingTags = tags.filter { $0 == .correct }.count
        let estimates = reps.flatMap { [$0.first.estimateGap, $0.recovered.estimateGap] }
        let matchingEstimates = estimates.filter { $0 == 0 }.count
        let above = estimates.filter { $0 > 0 }.count
        let below = estimates.filter { $0 < 0 }.count
        let repsWithEstimateMisses = reps.filter { $0.first.estimateGap != 0 || $0.recovered.estimateGap != 0 }.count
        let totals = [
            "Across \(reps.count) reps, \(matchingTags) of \(tags.count) scored landmark tags matched the reference and \(tags.count - matchingTags) did not match.",
            "Across both views, \(matchingEstimates) of \(estimates.count) POGO estimates matched the reference and \(above + below) did not match.",
            "The number of POGO estimates above the reference was \(above). The number below the reference was \(below).",
            "At least one POGO estimate did not match in \(repsWithEstimateMisses) of \(reps.count) reps."
        ]

        let details = reps.enumerated().map { index, rep in
            let tags = rep.scoredLandmarkFindings
            let gaps = [rep.first.estimateGap, rep.recovered.estimateGap].map { gap in
                if gap == 0 { return "matched the reference" }
                let bands = abs(gap)
                return "\(bands) band\(bands == 1 ? "" : "s") \(gap < 0 ? "below" : "above") the reference"
            }
            return "Rep \(index + 1): \(tags.filter { $0 == .correct }.count) of \(tags.count) scored landmark tags matched; "
                + "first POGO estimate \(gaps[0]); recovered POGO estimate \(gaps[1]); "
                + "recovery took \(Int(rep.recoverySeconds.rounded())) seconds; the recovered view \(rep.recoveredViewComparison)."
                + "\nFirst marked view: \(rep.first.facts)\nRecovered marked view: \(rep.recovered.facts)"
        }
        return (totals + details).joined(separator: "\n")
    }

    /// The focus most reps in a session point to. Ties go to the earlier case.
    static func sessionFocus(_ reps: [RepSummary]) -> Focus? {
        var commonest: Focus?
        var most = 0
        for focus in Focus.allCases {
            let count = reps.filter { $0.focus == focus }.count
            if count > most {
                commonest = focus
                most = count
            }
        }
        return commonest
    }

    /// Latest rep with a scored miss, using the same within-rep priority as focus.
    /// A nonempty history without a miss offers an optional repeat. Timing is descriptive.
    static func latestScoredMiss(_ reps: [RepSummary]) -> Focus? {
        reps.last { rep in
            !rep.first.tagsMatch || !rep.recovered.tagsMatch ||
                rep.first.estimateGap != 0 || rep.recovered.estimateGap != 0 || rep.recoveredLessOpening
        }?.focus
    }

    /// Our drills in the order a model named them. A word that names no drill
    /// is dropped, and a drill named twice keeps its first place.
    static func drills(inOrder words: [String]) -> [Focus] {
        var ordered = [Focus]()
        for word in words {
            let name = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let focus = Focus(rawValue: name), !ordered.contains(focus) { ordered.append(focus) }
        }
        return ordered
    }

    private static func rank(_ opening: Opening) -> Int { Opening.allCases.firstIndex(of: opening)! }

    private static func phrase(_ finding: Finding) -> String {
        switch finding {
        case .correct: "matches the reference"
        case .different: "does not match the reference"
        case .unsure: "was marked unsure"
        case .withheld: "was not scored"
        }
    }
}

/// What a model wrote about a rep or a session: what went well, and what to
/// work on. A part that is empty or too long to show is dropped. The drill
/// never depends on either part.
struct CoachReading: Equatable {
    /// The lengths, in characters, of model text we show.
    static let shownLengths = 12...360

    let wentWell: String?
    let toWorkOn: String?

    /// Nil when neither part is fit to show.
    init?(wentWell: String, toWorkOn: String) {
        self.wentWell = Self.shown(wentWell)
        self.toWorkOn = Self.shown(toWorkOn)
        if self.wentWell == nil && self.toWorkOn == nil { return nil }
    }

    private static func shown(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return shownLengths.contains(trimmed.count) ? trimmed : nil
    }
}

/// The guided reps kept on the phone for a session debrief, oldest first.
enum SessionRecord {
    static let key = "trainer-guided-reps"
    static let limit = 10

    static func reps(in data: Data) -> [RepSummary] {
        (try? JSONDecoder().decode([RepSummary].self, from: data)) ?? []
    }

    /// Older summaries have the same findings but can come from different lessons.
    /// Keep them for the debrief and require a known revision for comparisons.
    static func baseline(for focus: RepSummary.Focus, comparing current: RepSummary, in data: Data) -> RepSummary? {
        guard let revision = current.lessonRevision else { return nil }
        return reps(in: data).last { prior in
            guard prior.lessonRevision == revision, prior.id != current.id else { return false }
            switch focus {
            case .landmarks:
                return zip(prior.landmarkFindings, current.landmarkFindings).contains { $0 != .withheld && $1 != .withheld }
            case .estimate:
                return true
            case .recovery, .angle:
                return prior.recoverySeconds >= 0 && prior.recoverySeconds.isFinite
            }
        }
    }

    static func adding(_ rep: RepSummary, to data: Data) -> Data {
        (try? JSONEncoder().encode(Array((reps(in: data) + [rep]).suffix(limit)))) ?? data
    }
}

private extension RepSummary.MarkedView {
    init?(frame: PracticeFrame, answer: StillAnswer) {
        guard let reference = frame.opening, let estimate = answer.estimate else { return nil }
        self.init(epiglottis: frame.assess(answer.epiglottis, for: .epiglottis),
                  opening: frame.assess(answer.opening, for: .opening), estimate: estimate, reference: reference)
    }
}
