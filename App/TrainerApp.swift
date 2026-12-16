import SwiftUI

let trainerActionFill = Color(red: 0, green: 0.36, blue: 0.34)

let trainerTint = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.34, green: 0.83, blue: 0.78, alpha: 1)
        : UIColor(red: 0.00, green: 0.36, blue: 0.34, alpha: 1)
})

@main struct TrainerApp: App {
    init() {
        #if canImport(BaseCamera)
        TrainerBlade.shared.start()
        #endif
    }
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--coach-fixture-rep"), let rep = Self.coachFixture.first {
                NavigationStack { ScrollView { NextRep(summary: rep).padding() } }
            } else if ProcessInfo.processInfo.arguments.contains("--coach-fixture-session") {
                NavigationStack { SessionDebrief(reps: Self.coachFixture) }
            } else {
                normalStart
            }
            #else
            normalStart
            #endif
        }
    }

    #if DEBUG
    private static let coachFixture: [RepSummary] = {
        let data = Data("""
        [
          {"id":"AABBCCDD-0000-0000-0000-000000000001","date":0,
           "first":{"epiglottis":"Matches the reference","opening":"Matches the reference","estimate":"broad","reference":"partial"},
           "recovered":{"epiglottis":"Matches the reference","opening":"Matches the reference","estimate":"partial","reference":"partial"},"recoverySeconds":8},
          {"id":"AABBCCDD-0000-0000-0000-000000000002","date":0,
           "first":{"epiglottis":"Matches the reference","opening":"Matches the reference","estimate":"broad","reference":"partial"},
           "recovered":{"epiglottis":"Matches the reference","opening":"Matches the reference","estimate":"partial","reference":"partial"},"recoverySeconds":10}
        ]
        """.utf8)
        return (try? JSONDecoder().decode([RepSummary].self, from: data)) ?? []
    }()
    #endif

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
                        if session.count >= 2 {
                            NavigationLink { SessionDebrief(reps: session) } label: {
                                Label("Debrief \(session.count) guided reps", systemImage: "list.bullet.clipboard")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }.buttonStyle(.bordered)
                        }
                        #if canImport(BaseCamera)
                        #if FIXTURE_TRACKING
                        NavigationLink("Wall and slider practice") { FixturePractice() }
                        #endif
                        NavigationLink { LiveBladeMotion() } label: {
                            Label("Open blade tracking", systemImage: "viewfinder")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered)
                        #endif
                        NavigationLink { StationReplayView() } label: {
                            Label("Play marker replay", systemImage: "play.square.stack")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered)
                        NavigationLink {
                            RecordedPractice { rep in
                                if let data = try? JSONEncoder().encode(Array(([rep] + history).prefix(2))) {
                                    savedReps = data
                                }
                            }
                        } label: {
                            Label("Try recorded practice", systemImage: "play.rectangle")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.bordered)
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
