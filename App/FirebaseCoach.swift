import Foundation
import OSLog
import SwiftUI
#if canImport(FirebaseAILogic) && canImport(FirebaseAppCheck)
import FirebaseAILogic
import FirebaseAppCheck
import FirebaseCore
import FirebaseRemoteConfig
import FoundationModels
#endif

/// Which model answered. Every answer is shown with it.
enum CoachRoute: String {
    case onDevice = "On-device coaching", cloud = "Cloud coaching"
    var symbol: String { self == .onDevice ? "iphone" : "cloud" }
}

struct RepCoaching {
    let observation: String
    let question: String
    let route: CoachRoute
}

struct SessionCoaching {
    let pattern: String
    let priorities: [RepSummary.Focus]
    let route: CoachRoute
}

/// Where a request may go. A rep's note is short, so the iPhone's model comes
/// first and Gemini is the fallback the learner allows. A session debrief reads
/// every rep, so Gemini comes first and the iPhone's model answers offline.
enum CoachReach {
    case onDeviceOnly, onDeviceThenCloud, cloudThenOnDevice
    var cloudAllowed: Bool { self != .onDeviceOnly }
}

#if canImport(FirebaseAILogic) && canImport(FirebaseAppCheck)
@Generable
struct RepNote {
    @Guide(description: "One sentence saying what this rep showed. Name each tag or estimate that did not match, and by how much.")
    var observation: String
    @Guide(description: "One short question for the learner to answer for themselves on the next rep.")
    var question: String
}

@Generable
struct SessionNote {
    @Guide(description: "Two sentences on the pattern across these reps: what stayed consistent, and what kept missing.")
    var pattern: String
    @Guide(description: "The skills to practise next session, most important first. Each is one of: landmarks, estimate, recovery, angle.", .count(3))
    var priorities: [String]
}
#endif

@MainActor enum FirebaseCoach {
    static var isConfigured: Bool {
        #if canImport(FirebaseAILogic) && canImport(FirebaseAppCheck)
        configURL != nil
        #else
        false
        #endif
    }

    /// A model's read of one rep. Nil when no permitted model gave a usable answer.
    static func note(for rep: RepSummary, reach: CoachReach) async -> RepCoaching? {
        #if canImport(FirebaseAILogic) && canImport(FirebaseAppCheck)
        guard let (answer, route) = await ask(rep.facts, reach: reach, for: RepNote.self) else { return nil }
        guard let observation = usable(answer.observation), let question = usable(answer.question) else {
            log.error("Rep note rejected: \(answer.observation.count) and \(answer.question.count) characters")
            return nil
        }
        return RepCoaching(observation: observation, question: question, route: route)
        #else
        return nil
        #endif
    }

    /// A model's read of a whole session, oldest rep first.
    static func debrief(for reps: [RepSummary], reach: CoachReach) async -> SessionCoaching? {
        #if canImport(FirebaseAILogic) && canImport(FirebaseAppCheck)
        guard let (answer, route) = await ask(RepSummary.sessionFacts(reps), reach: reach, for: SessionNote.self) else { return nil }
        // The model orders our drills. A word that names none of them is dropped.
        var priorities = [RepSummary.Focus]()
        for word in answer.priorities {
            if let focus = RepSummary.Focus(rawValue: word.lowercased()), !priorities.contains(focus) { priorities.append(focus) }
        }
        guard let pattern = usable(answer.pattern), !priorities.isEmpty else {
            log.error("Session note rejected: \(answer.pattern.count) characters, priorities \(answer.priorities, privacy: .public)")
            return nil
        }
        return SessionCoaching(pattern: pattern, priorities: priorities, route: route)
        #else
        return nil
        #endif
    }

    #if canImport(FirebaseAILogic) && canImport(FirebaseAppCheck)
    private struct Settings {
        var cloudModel = "gemini-3.1-flash-lite"
        var instructions = """
        You coach a learner who is practising video laryngoscopy on a simulated airway. There is no patient. \
        Use only the facts you are given. Speak to the learner as you. Start from what did not match the reference. \
        If everything matched, say so, then point to the recovery time or the amount of opening recovered. \
        Give no clinical advice, and do not mention patients, drugs or equipment.
        """
    }

    private static let projectName = "TrainerResearch"
    private static var configURL: URL? { Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") }
    private static let systemVersion = "apple-foundation-models-system-language-model"
    private static let log = Logger(subsystem: "com.intublade.tabletoptrainer", category: "coach")

    /// A simulator on a Mac with Apple Intelligence always has the on-device
    /// model. A debug build launched with this variable stands in for an iPhone
    /// without one, so the cloud route can be exercised on its own.
    private static let onDeviceModelOff = debugValue("TRAINER_ON_DEVICE_MODEL_OFF") != nil

    private static func debugValue(_ name: String) -> String? {
        #if DEBUG
        ProcessInfo.processInfo.environment[name]
        #else
        nil
        #endif
    }

    /// One structured answer from the models this reach allows, and the model that gave it.
    private static func ask<Answer: Generable>(_ facts: String, reach: CoachReach, for type: Answer.Type) async -> (Answer, CoachRoute)? {
        guard !Task.isCancelled, let firebase, let ai else { return nil }
        let settings = await settings(from: firebase)
        let system = FirebaseAI.SystemLanguageModel.default
        let cloud = ai.geminiModel(name: settings.cloudModel)
        let model: any LanguageModelProvider
        switch (reach, onDeviceModelOff) {
        case (.onDeviceOnly, true): return nil
        case (.onDeviceOnly, false):
            guard system.isAvailable else { return nil }
            model = system
        case (_, true): model = cloud
        case (.onDeviceThenCloud, false): model = .hybridModel(primary: system, secondary: cloud)
        case (.cloudThenOnDevice, false): model = .hybridModel(primary: cloud, secondary: system)
        }
        do {
            let session = ai.generativeModelSession(model: model, instructions: settings.instructions)
            let response = try await session.respond(to: facts, generating: type)
            guard !Task.isCancelled else { return nil }
            let version = response.rawResponse.modelVersion
            if version == systemVersion { return (response.content, .onDevice) }
            guard reach.cloudAllowed, version.hasPrefix("gemini-") else {
                log.error("Unexpected model answered: \(version, privacy: .public)")
                return nil
            }
            return (response.content, .cloud)
        } catch {
            log.error("No answer: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Remote Config can change the cloud model and the coach's instructions
    /// without a new build. The values in Settings apply until a fetch succeeds.
    private static func settings(from firebase: FirebaseApp) async -> Settings {
        var settings = Settings()
        let remote = RemoteConfig.remoteConfig(app: firebase)
        _ = try? await remote.fetchAndActivate()
        if let model = remote["coach_cloud_model"].stringValue.nonEmpty { settings.cloudModel = model }
        if let instructions = remote["coach_instructions"].stringValue.nonEmpty { settings.instructions = instructions }
        // A debug build can name a model that does not exist, to exercise the fallback to the iPhone.
        if let model = debugValue("TRAINER_CLOUD_MODEL") { settings.cloudModel = model }
        return settings
    }

    /// Model text short enough to show. A long or empty reply is dropped.
    private static func usable(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return (12...360).contains(trimmed.count) ? trimmed : nil
    }

    private static let firebase: FirebaseApp? = {
        guard let configURL, let options = FirebaseOptions(contentsOfFile: configURL.path),
              options.bundleID == Bundle.main.bundleIdentifier,
              options.apiKey?.isEmpty == false, options.projectID?.isEmpty == false else { return nil }
        // A research build carries an App Check debug token that is registered in
        // the Firebase console. The debug provider reads it from this defaults key.
        let debugToken = NSDictionary(contentsOf: configURL)?["APP_CHECK_DEBUG_TOKEN"] as? String
        if let debugToken { UserDefaults.standard.set(debugToken, forKey: "GACAppCheckDebugToken") }
        #if targetEnvironment(simulator)
        AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
        #else
        if debugToken == nil {
            AppCheck.setAppCheckProviderFactory(AppAttestProviderFactory())
        } else {
            AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
        }
        #endif
        FirebaseApp.configure(name: projectName, options: options)
        return FirebaseApp.app(name: projectName)
    }()

    private static let ai: FirebaseAI? = firebase.map { FirebaseAI.firebaseAI(app: $0, backend: .googleAI()) }
    #endif
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// What to practise next. The drill is ours and is always shown. A model, when
/// the learner asks one, adds what it read in this rep and a question to carry into the next.
struct NextRep: View {
    let summary: RepSummary
    @State private var askingCloud = false
    @State private var pending: CoachReach?
    @State private var coaching: RepCoaching?
    @State private var attempted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Next rep").font(.headline)
            CoachCard {
                if let coaching {
                    ModelAnswer(route: coaching.route) {
                        Text(coaching.observation)
                        Text(coaching.question).fontWeight(.semibold)
                    }
                    Divider()
                }
                Text(summary.focus.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Text(summary.focus.drill)
            }
            if FirebaseCoach.isConfigured {
                if pending != nil {
                    ProgressView("Checking coaching")
                } else if attempted && coaching == nil {
                    Text("Coaching unavailable. The drill above still applies.").font(.callout).foregroundStyle(.secondary)
                }
                CoachButtons(onDevice: "Coach on this iPhone", cloud: "Allow cloud fallback", busy: pending != nil,
                             askOnDevice: { pending = .onDeviceOnly }, askCloud: { askingCloud = true })
            }
        }
        .task(id: pending) {
            guard let pending else { return }
            let result = await FirebaseCoach.note(for: summary, reach: pending)
            guard !Task.isCancelled else { return }
            coaching = result
            attempted = true
            self.pending = nil
        }
        .confirmationDialog("Allow cloud coaching for this rep?", isPresented: $askingCloud, titleVisibility: .visible) {
            Button("Allow for this rep") { pending = .onDeviceThenCloud }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("If the iPhone model is unavailable, Firebase receives this simulated rep's tag results, POGO ranges and recovery time.")
        }
    }
}

/// A read of the saved guided reps, oldest first.
struct SessionDebrief: View {
    let reps: [RepSummary]
    @State private var askingCloud = false
    @State private var pending: CoachReach?
    @State private var coaching: SessionCoaching?
    @State private var attempted = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("\(reps.count) guided reps").font(.title2.bold())
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(reps.enumerated()), id: \.element.id) { index, rep in
                        LabeledContent("Rep \(index + 1) · \(rep.focus.title)", value: "\(Int(rep.recoverySeconds.rounded())) s to recover")
                    }
                }
                CoachCard {
                    if let coaching {
                        ModelAnswer(route: coaching.route, credit: "A model wrote the summary and chose the order. The drills are ours.") {
                            Text(coaching.pattern)
                            ForEach(Array(coaching.priorities.enumerated()), id: \.offset) { index, focus in
                                Label {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(focus.title).fontWeight(.semibold)
                                        Text(focus.drill)
                                    }
                                } icon: {
                                    Image(systemName: "\(index + 1).circle")
                                }
                            }
                        }
                    } else if let focus = RepSummary.sessionFocus(reps) {
                        Text("\(focus.title) came up most.").font(.subheadline.weight(.semibold))
                        Text(focus.drill)
                    }
                }
                if FirebaseCoach.isConfigured {
                    if pending != nil {
                        ProgressView("Reading the session")
                    } else if attempted && coaching == nil {
                        Text("Debrief unavailable. The drill above still applies.").font(.callout).foregroundStyle(.secondary)
                    }
                    CoachButtons(onDevice: "Debrief on this iPhone", cloud: "Debrief with Gemini", busy: pending != nil,
                                 askOnDevice: { pending = .onDeviceOnly }, askCloud: { askingCloud = true })
                }
            }.padding(20).frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .navigationTitle("Session debrief")
        .navigationBarTitleDisplayMode(.inline)
        .tint(trainerTint)
        .task(id: pending) {
            guard let pending else { return }
            let result = await FirebaseCoach.debrief(for: reps, reach: pending)
            guard !Task.isCancelled else { return }
            coaching = result
            attempted = true
            self.pending = nil
        }
        .confirmationDialog("Send this session to Gemini?", isPresented: $askingCloud, titleVisibility: .visible) {
            Button("Send \(reps.count) reps") { pending = .cloudThenOnDevice }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Firebase receives these simulated reps' tag results, POGO ranges and recovery times. With no connection, the iPhone model answers instead.")
        }
    }
}

/// One filled card for what to practise.
private struct CoachCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))
    }
}

/// A model's words, with the route that produced them and a line saying a model wrote them.
private struct ModelAnswer<Content: View>: View {
    let route: CoachRoute
    var credit = "Written by a model from these practice results. A simulated exercise."
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(route.rawValue, systemImage: route.symbol).font(.subheadline.bold()).foregroundStyle(trainerTint)
            content
            Text(credit).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

private struct CoachButtons: View {
    let onDevice: String
    let cloud: String
    let busy: Bool
    let askOnDevice: () -> Void
    let askCloud: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Button(action: askOnDevice) { Label(onDevice, systemImage: "iphone").frame(maxWidth: .infinity, minHeight: 32) }
            Button(action: askCloud) { Label(cloud, systemImage: "cloud").frame(maxWidth: .infinity, minHeight: 32) }
        }
        .buttonStyle(.bordered)
        .disabled(busy)
    }
}
