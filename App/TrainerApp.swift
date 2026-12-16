import SwiftUI

let trainerActionFill = Color(red: 0, green: 0.36, blue: 0.34)

let trainerTint = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.34, green: 0.83, blue: 0.78, alpha: 1)
        : UIColor(red: 0.00, green: 0.36, blue: 0.34, alpha: 1)
})

@main struct TrainerApp: App {
    private static let evaluationArgument = ProcessInfo.processInfo.arguments.first {
        $0.hasPrefix("--coaching-evaluation-case=")
    }

    init() {
        #if canImport(BaseCamera)
        if Self.evaluationArgument == nil { TrainerBlade.shared.start() }
        #endif
    }

    static let usesWorkflowHistory = ProcessInfo.processInfo.arguments.contains("--empty-practice-history")

    private static let practiceDefaults: UserDefaults = {
        guard usesWorkflowHistory else { return .standard }
        let suite = "com.intublade.tabletoptrainer.workflow.history"
        guard let defaults = UserDefaults(suiteName: suite) else {
            preconditionFailure("Cannot open the isolated workflow history.")
        }
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }()

    var body: some Scene {
        WindowGroup {
            if let argument = Self.evaluationArgument {
                if let fixture = CoachingFixture(rawValue: String(argument.dropFirst("--coaching-evaluation-case=".count))) {
                    NavigationStack { SessionDebrief(evaluationCase: fixture) }
                } else {
                    Text("Unknown bundled evaluation case.")
                }
            } else {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--openai-coach-proof") {
                    NavigationStack { SessionDebrief(reps: CoachingFixture.singleHighLast.reps) }
                } else {
                    normalStart
                }
                #else
                normalStart
                #endif
            }
        }
        .defaultAppStorage(Self.practiceDefaults)
    }

    @ViewBuilder private var normalStart: some View {
            #if DEBUG && canImport(BaseCamera)
            #if FIXTURE_TRACKING
            if ProcessInfo.processInfo.arguments.contains("--fixture-replay") {
                FixtureSweepReplay()
            } else if ProcessInfo.processInfo.arguments.contains("--fixture-live") {
                NavigationStack { FixturePractice() }
            } else { researchStart }
            #else
            researchStart
            #endif
            #else
            TrainerHome()
            #endif
    }

    #if DEBUG && canImport(BaseCamera)
    @ViewBuilder private var researchStart: some View {
            if ProcessInfo.processInfo.arguments.contains("--station-replay") {
                NavigationStack { StationReplayView() }
            } else if ProcessInfo.processInfo.arguments.contains("--blade-setup") {
                NavigationStack { LiveBladeMotion() }
            } else {
                TrainerHome()
            }
    }
    #endif
}

private struct TrainerHome: View {
    @AppStorage("trainer-reps") private var savedReps = Data()
    @AppStorage(SessionRecord.key) private var savedSession = Data()
    @State private var showingClear = false

    private var history: [CompletedRep] {
        (try? JSONDecoder().decode([CompletedRep].self, from: savedReps)) ?? []
    }

    private var session: [RepSummary] { SessionRecord.reps(in: savedSession) }

    private func saveRecordedRep(_ rep: CompletedRep) {
        if let data = try? JSONEncoder().encode(Array(([rep] + history).prefix(2))) {
            savedReps = data
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Image("TrainingTable")
                        .resizable()
                        .scaledToFit()
                        .clipShape(.rect(cornerRadius: 14))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Find the view. Get it back.").font(.title2.bold())
                        Text("Find the epiglottis, mark a useful view and recover it after a loss.")
                            .foregroundStyle(.secondary)
                    }

                    VStack(spacing: 12) {
                        NavigationLink {
                            GuidedPractice()
                        } label: {
                            Label("Start a guided rep", systemImage: "scope")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.borderedProminent).tint(trainerActionFill)
                        PersonalDebriefLink(reps: session)
                        NavigationLink {
                            ExampleSessions()
                        } label: {
                            Label("Explore two example sessions", systemImage: "list.bullet.rectangle")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered)
                        #if canImport(BaseCamera)
                        #if FIXTURE_TRACKING
                        NavigationLink("Wall and slider practice") { FixturePractice() }
                        #endif
                        NavigationLink { LiveBladeMotion() } label: {
                            Label("Open blade tracking", systemImage: "viewfinder")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered)
                        #endif
                        NavigationLink { MorePractice(saveRecordedRep: saveRecordedRep) } label: {
                            HStack {
                                Text("More practice")
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal, 16)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))
                        }.buttonStyle(.plain)
                    }

                    if !history.isEmpty || !session.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Recent practice").font(.headline)
                            ForEach(history) { rep in
                                NavigationLink {
                                    PracticeReview(rep: rep)
                                } label: {
                                    Label(rep.date.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                                        .frame(minHeight: 44)
                                }
                            }
                            Button("Clear practice history", role: .destructive) { showingClear = true }
                                .frame(minHeight: 44)
                        }
                    }
                }
                .frame(maxWidth: 600)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Airway practice")
            .toolbar {
                NavigationLink { CoachConnectionForm() } label: {
                    Label("OpenAI coach settings", systemImage: "gearshape")
                }
            }
            .tint(trainerTint)
            .confirmationDialog("Clear the saved practice reps?", isPresented: $showingClear, titleVisibility: .visible) {
                Button("Clear history", role: .destructive) {
                    savedReps = Data()
                    savedSession = Data()
                }
            }
        }
    }
}

struct PersonalDebriefLink: View {
    let reps: [RepSummary]

    var body: some View {
        if reps.count >= 2 {
            NavigationLink { SessionDebrief(reps: reps) } label: {
                Label("Debrief \(reps.count) guided reps", systemImage: "list.bullet.clipboard")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.bordered)
        }
    }
}

/// The practice modes that came before the guided rep, one row away from the
/// first screen.
private struct MorePractice: View {
    let saveRecordedRep: (CompletedRep) -> Void

    var body: some View {
        List {
            NavigationLink { StationReplayView() } label: {
                Label("Play marker replay", systemImage: "play.square.stack")
            }
            NavigationLink { RecordedPractice(save: saveRecordedRep) } label: {
                Label("Try recorded practice", systemImage: "play.rectangle")
            }
        }
        .navigationTitle("More practice")
        .navigationBarTitleDisplayMode(.inline)
        .tint(trainerTint)
    }
}
