import SwiftUI

struct ExampleSessions: View {
    var body: some View {
        List {
            Section {
                ForEach(ExampleSession.pair, id: \.fixture) { example in
                    NavigationLink(example.name) { ExampleSessionDetail(example: example) }
                }
            } header: {
                Text("Choose a four-rep history")
            } footer: {
                Text("These scripted histories and their prewritten explanations are available offline. Only reps you complete yourself enter your practice history.")
            }
        }
        .navigationTitle("Example sessions")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ExampleSession {
    let fixture: CoachingFixture
    let name: String
    let explanation: String

    static let pair = [
        Self(fixture: .highEstimatesLast, name: "High POGO estimates last",
             explanation: "On reps 1 and 2, the first-view epiglottis tag was unsure. On reps 3 and 4, the tag matched and the first POGO estimate was one band above the reference."),
        Self(fixture: .landmarkMissesLast, name: "Landmark misses last",
             explanation: "On reps 1 and 2, the first POGO estimate was one band above the reference. On reps 3 and 4, the estimate matched and the first-view epiglottis tag was unsure.")
    ]
}

private struct ExampleSessionDetail: View {
    let example: ExampleSession
    @State private var savedResponses = [CoachingCapture]()

    var body: some View {
        let reps = example.fixture.reps
        let tags = reps.flatMap(\.scoredLandmarkFindings)
        let views = reps.flatMap { [$0.first, $0.recovered] }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(example.name).font(.title.bold()).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Scripted history · \(reps.count) reps").font(.headline).accessibilityAddTraits(.isHeader)
                    Text("\(tags.filter { $0 == .correct }.count) of \(tags.count) scored landmark tags matched")
                    Text("\(views.filter { $0.estimate == $0.reference }.count) of \(views.count) POGO ranges matched")
                }

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(reps.enumerated()), id: \.element.id) { index, rep in
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: 12) {
                                markedView("First view", rep.first)
                                markedView("Recovered view", rep.recovered)
                                Text("Interval between marks: \(rep.recoverySeconds.formatted()) seconds")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Rep \(index + 1)").font(.headline)
                                Text("\(rep.landmarkMatchCount) landmark tags matched")
                                Text("First POGO estimate: \(rep.first.estimateDifference.lowercased())")
                            }
                            .font(.subheadline)
                            .padding(.vertical, 8)
                            .accessibilityElement(children: .combine)
                        }
                        Divider()
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Prewritten explanation").font(.headline).accessibilityAddTraits(.isHeader)
                    Text(example.explanation)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Saved model responses").font(.headline).accessibilityAddTraits(.isHeader)
                    if savedResponses.isEmpty {
                        Text("No matching model response is saved for this example.")
                    }
                    ForEach(savedResponses, id: \.attemptID) { record in
                        if let route = record.actualRoute, let selection = record.rawAnswer {
                            Text("Saved response · \(route.rawValue)").font(.subheadline.bold())
                            Text("Selected evidence: \(selection.citation)")
                            Text("Requested drill order: \(selection.priorities.joined(separator: ", "))")
                            Text(record.disposition == .accepted ? "The app accepted this selection." : "The app rejected this selection and showed a built-in finding.")
                        }
                    }
                }

                if let focus = RepSummary.latestScoredMiss(reps) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Built-in drill · \(focus.title)").font(.headline).accessibilityAddTraits(.isHeader)
                        Text("The app selects this drill from the most recent rep with a scored miss.")
                        Text(focus.drill)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        NavigationLink("Start personal practice") { GuidedPractice(assignment: PracticeAssignment(focus)) }
                            .buttonStyle(.borderedProminent).tint(trainerActionFill)
                            .controlSize(.large)
                        Text("Completing the rep compares it with your own practice or establishes your first personal baseline.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .task(id: example.fixture) {
            let local = (try? CoachingEvaluation.savedResponses(for: example.fixture, in: CoachingEvaluation.directory)) ?? []
            let bundled = Bundle.main.resourceURL?.appendingPathComponent("GuidedAirway/SavedCoachingResponses")
            let examples = bundled.flatMap { try? CoachingEvaluation.savedResponses(for: example.fixture, in: $0) } ?? []
            savedResponses = local + examples.filter { saved in !local.contains { $0.request == saved.request } }
        }
        .navigationTitle("Example session")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func markedView(_ name: String, _ view: RepSummary.MarkedView) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.headline)
            Text("Epiglottis: \(view.epiglottis.rawValue)")
            Text("Glottic opening: \(view.opening.rawValue)")
            Text("POGO estimate \(view.estimate.band), reference \(view.reference.band)")
        }
        .accessibilityElement(children: .combine)
    }
}
