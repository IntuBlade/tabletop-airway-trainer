import Foundation

enum CoachRoute: String, Codable {
    case onDevice = "On-device coaching", cloud = "Cloud coaching"
}

/// The entire structured answer, before any interpretation. Neither field is displayed as prose.
struct CoachSelection: Codable, Equatable {
    let citation: String
    let priorities: [String]
}

struct PracticeAssignment: Codable, Equatable {
    let focus: RepSummary.Focus
    let title: String
    let instruction: String

    init(_ focus: RepSummary.Focus, optionalRepeat: Bool = false) {
        self.focus = focus
        title = optionalRepeat ? "Optional repeat for consistency" : focus.title
        instruction = optionalRepeat
            ? "Repeat the view-recovery rep with Lift and Release. Compare the reference ranges on your two marked views."
            : focus.drill
    }

    var practiceTitle: String { title == focus.title ? "\(title) practice" : title }
}

struct CheckedCoaching: Encodable {
    enum Disposition: String, Codable { case accepted, rejected, builtIn, unavailable, declined }

    let disposition: Disposition
    let actualRoute: CoachRoute?
    let modelVersion: String?
    let rawAnswer: CoachSelection?
    let summary: String
    let citation: String
    let finding: String
    let drills: [RepSummary.Focus]
    let optionalRepeat: Bool

    var credit: String {
        switch disposition {
        case .accepted:
            if let selected = rawAnswer?.citation.split(separator: "."), selected.count == 3, rawAnswer?.citation != citation {
                "The model selected the \(selected[1]) view of rep \(selected[0]) and ranked the drills. The app added the comparison with other reps and supplied the figures. The drills are ours."
            } else {
                "The model selected the cited evidence and ranked the drills. The app supplied the figures and supporting context. The drills are ours."
            }
        case .rejected: "The app could not verify the model’s selection. The finding and drill shown here are built in."
        case .unavailable: "Model coaching was unavailable. The finding and drill shown here are built in."
        case .declined: "Cloud review was declined. The finding and drill shown here are built in."
        case .builtIn: "Built-in finding and authored drill."
        }
    }

    var assignments: [PracticeAssignment] { drills.map { PracticeAssignment($0, optionalRepeat: optionalRepeat) } }
}

/// A citation names a rep, a marked view and a relationship. Only citations generated from
/// the supplied measurements can produce a displayed finding. Timing is descriptive.
struct CoachingEvidence {
    private enum Pattern: String {
        case landmarks = "Landmark tags needed review on consecutive reps."
        case high = "The POGO estimate was above its reference on consecutive reps."
        case low = "The POGO estimate was below its reference on consecutive reps."
        case lowerReference = "The recovered reference band was lower on consecutive reps."
    }

    private enum Measure {
        case tag(Landmark), estimateHigh, estimateLow, reference

        var pattern: Pattern {
            switch self {
            case .tag: .landmarks
            case .estimateHigh: .high
            case .estimateLow: .low
            case .reference: .lowerReference
            }
        }
    }

    private struct Choice {
        let citation: String
        let finding: String
        let drill: RepSummary.Focus
        let view: String
        let measure: Measure

        func laterMatch(in rep: RepSummary) -> String? {
            let mark = view == "first" ? rep.first : rep.recovered
            switch measure {
            case let .tag(landmark):
                let finding = landmark == .epiglottis ? mark.epiglottis : mark.opening
                guard finding == .correct else { return nil }
                return "The \(view)-view \(landmark.title.lowercased()) tag"
            case .estimateHigh, .estimateLow:
                guard mark.estimateGap == 0 else { return nil }
                return "The \(view)-view POGO estimate and reference"
            case .reference:
                guard rep.first.reference == rep.recovered.reference else { return nil }
                return "The first and recovered reference bands"
            }
        }
    }

    private let linkedEvidence: [String: Choice]
    private let choices: [Choice]
    private let fallback: Choice
    let prompt: String
    let offeredDrills: [String: String]
    private let summary: String
    private let optionalRepeat: Bool

    init?(_ reps: [RepSummary]) {
        guard !reps.isEmpty else { return nil }
        var corrective = [Choice]()
        var repeats = [Choice]()
        var repsWithMisses = [RepSummary]()
        var missesByRep = [[Choice]]()
        var tags = [Finding]()
        var matchedEstimates = 0
        for (index, rep) in reps.enumerated() {
            guard rep.recoverySeconds.isFinite, rep.recoverySeconds >= 0, rep.recoverySeconds < Double(Int.max) else { return nil }
            let previousCount = corrective.count
            for (view, mark) in [("first", rep.first), ("recovered", rep.recovered)] {
                tags.append(contentsOf: [mark.epiglottis, mark.opening])
                for (landmark, finding) in [(Landmark.epiglottis, mark.epiglottis), (.opening, mark.opening)] {
                    guard !finding.matchesOrWithheld else { continue }
                    let unsure = finding == .unsure
                    let relation = landmark.rawValue + (unsure ? "Unsure" : "Different")
                    let scored = [mark.epiglottis, mark.opening].filter { $0 != .withheld }
                    let matched = scored.filter { $0 == .correct }.count
                    let detail = unsure ? "you marked the \(landmark.title.lowercased()) unsure" : "your \(landmark.title.lowercased()) tag differed from the reference"
                    corrective.append(Choice(citation: "\(index + 1).\(view).\(relation)",
                                             finding: "Rep \(index + 1), \(view) view: \(detail). \(matched) of \(scored.count) scored tags on this view matched.",
                                             drill: .landmarks, view: view, measure: .tag(landmark)))
                }
                let gap = mark.estimateGap
                if gap == 0 {
                    matchedEstimates += 1
                } else {
                    let relation = gap > 0 ? "estimateHigh" : "estimateLow"
                    let difference = "\(abs(gap)) band\(abs(gap) == 1 ? "" : "s") \(gap > 0 ? "above" : "below")"
                    corrective.append(Choice(citation: "\(index + 1).\(view).\(relation)",
                                             finding: "Rep \(index + 1), \(view) view: your POGO estimate was \(mark.estimate.band). The reference was \(mark.reference.band), so your estimate was \(difference) the reference.",
                                             drill: .estimate, view: view, measure: gap > 0 ? .estimateHigh : .estimateLow))
                }
            }
            let first = rep.first.reference, recovered = rep.recovered.reference
            let equal = first == recovered
            let relation = equal ? "Same" : (rep.recoveredLessOpening ? "Lower" : "Higher")
            let comparison = equal ? "in the same reference band" : "in a \(relation.lowercased()) reference band"
            let seconds = rep.recoverySeconds.formatted(.number.precision(.fractionLength(0...2)))
            let recovery = Choice(citation: "\(index + 1).recovered.reference\(relation)",
                                  finding: "Rep \(index + 1), recovered view: the reference was \(first.band) on the first view and \(recovered.band) on the recovered view, \(comparison). There were \(seconds) s between marks.",
                                  drill: .recovery, view: "recovered", measure: .reference)
            if rep.recoveredLessOpening { corrective.append(recovery) } else { repeats.append(recovery) }
            missesByRep.append(Array(corrective[previousCount...]))
            if corrective.count > previousCount { repsWithMisses.append(rep) }
        }
        let withheld = tags.filter { $0 == .withheld }.count
        let matches = tags.filter { $0 == .correct }.count
        summary = "\(matches) of \(tags.count - withheld) scored landmark tags matched (\(withheld) withheld). \(matchedEstimates) of \(2 * reps.count) POGO estimates matched."
        optionalRepeat = corrective.isEmpty
        let sequences = Self.consecutiveFindings(missesByRep, in: reps)
        linkedEvidence = sequences.linked
        let singles = corrective.isEmpty ? repeats : corrective
        choices = singles + sequences.pairs
        // Keep the authored within-rep priority and tie order among reps with a measured miss.
        let common = RepSummary.sessionFocus(repsWithMisses)
        let point = singles.last(where: { $0.drill == common }) ?? singles[singles.count - 1]
        fallback = sequences.linked[point.citation] ?? point
        let offered = singles + sequences.suggested
        offeredDrills = Dictionary(offered.map { ($0.citation, $0.drill.rawValue) }, uniquingKeysWith: { first, _ in first })
        let allowed = offered.map { "\($0.citation) → \($0.drill.rawValue)" }.joined(separator: ", ")
        prompt = [RepSummary.sessionFacts(reps),
            optionalRepeat ? "No corrective priority. Select an optional recovery repeat." : "Select the strongest next practice priority.",
            "A + joins evidence on consecutive reps. Prefer a supported sequence when it explains the next drill. Choose one citation below verbatim. Its skill must be first. Rank only distinct listed skills supported in this session.",
            allowed
        ].joined(separator: "\n")
    }

    /// Preserve every verified pairing for validation. Offer one pair per pattern per
    /// consecutive-rep interval in the prompt to keep long sessions within the phone model's budget.
    private static func consecutiveFindings(_ misses: [[Choice]], in reps: [RepSummary])
        -> (pairs: [Choice], suggested: [Choice], linked: [String: Choice]) {
        var pairs = [Choice]()
        var suggested = [Choice]()
        var linked = [String: Choice]()
        for right in reps.indices.dropFirst() {
            let left = right - 1
            var offered = Set<Pattern>()
            for a in misses[left] {
                for b in misses[right] where a.measure.pattern == b.measure.pattern {
                    var text = "\(a.measure.pattern.rawValue) \(a.finding) \(b.finding)"
                    // A different earlier gap may explain the shift. Verify the same marked
                    // measure on BOTH later reps. Unsure and withheld cannot establish resolution.
                    let earlier = misses[..<left].reversed().joined().first {
                        $0.drill != a.drill && $0.laterMatch(in: reps[left]) != nil && $0.laterMatch(in: reps[right]) != nil
                    }
                    if let earlier, let measure = earlier.laterMatch(in: reps[left]) {
                        text += " Earlier finding: \(earlier.finding) \(measure) matched on reps \(left + 1) and \(right + 1)."
                    }
                    let pair = Choice(citation: "\(a.citation)+\(b.citation)", finding: text, drill: a.drill,
                                      view: b.view, measure: b.measure)
                    pairs.append(pair)
                    if offered.insert(a.measure.pattern).inserted { suggested.append(pair) }
                    linked[a.citation] = pair
                    linked[b.citation] = pair
                }
            }
        }
        return (pairs, suggested, linked)
    }

    func builtIn(_ disposition: CheckedCoaching.Disposition = .builtIn) -> CheckedCoaching {
        result(choice: fallback, drills: [fallback.drill], disposition: disposition)
    }

    func review(_ answer: CoachSelection, route: CoachRoute?, modelVersion: String) -> CheckedCoaching {
        let order = answer.priorities.compactMap(RepSummary.Focus.init(rawValue:))
        let supported = Set(choices.map(\.drill))
        guard route != nil, let choice = choices.first(where: { $0.citation == answer.citation }),
              order.first == choice.drill, order.count == answer.priorities.count,
              Set(order).count == order.count, supported.isSuperset(of: order) else {
            return result(choice: fallback, drills: [fallback.drill], disposition: .rejected,
                          answer: answer, route: route, modelVersion: modelVersion)
        }
        return result(choice: linkedEvidence[choice.citation] ?? choice, drills: order, disposition: .accepted, answer: answer, route: route, modelVersion: modelVersion)
    }

    private func result(choice: Choice, drills: [RepSummary.Focus], disposition: CheckedCoaching.Disposition, answer: CoachSelection? = nil,
                        route: CoachRoute? = nil, modelVersion: String? = nil) -> CheckedCoaching {
        CheckedCoaching(disposition: disposition, actualRoute: route, modelVersion: modelVersion, rawAnswer: answer,
                        summary: summary, citation: choice.citation, finding: choice.finding, drills: drills,
                        optionalRepeat: optionalRepeat)
    }
}
