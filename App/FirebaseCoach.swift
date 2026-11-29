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

private extension CoachRoute {
    var symbol: String { self == .onDevice ? "iphone" : "cloud" }
}

#if canImport(FirebaseAILogic) && canImport(FirebaseAppCheck)
@Generable
struct EvidenceNote {
    @Guide(description: "Copy one supplied citation exactly, including rep number, view and relationship.")
    var citation: String
    @Guide(description: "Rank only supported skills. Start with the skill belonging to the chosen citation. Use each skill once.")
    var priorities: [String]
}
#endif

@MainActor enum FirebaseCoach {
    // The UI acceptance run exercises consent and missing-model fallback with transport disabled.
    private static let noModelRequests = TrainerApp.usesWorkflowHistory
        && ProcessInfo.processInfo.arguments.contains("--no-model-requests")

    static var isConfigured: Bool {
        #if canImport(FirebaseAILogic) && canImport(FirebaseAppCheck)
        configURL != nil
        #else
        // Expose the same consent controls for the isolated, provider-free simulator test.
        noModelRequests
        #endif
    }

    /// Rep and session requests use the same evidence vocabulary, validation and route reporting.
    static func debrief(for session: CoachingSession, reach: CoachReach) async -> (display: CheckedCoaching, capture: CoachingCapture?)? {
        guard let evidence = session.evidence else { return nil }
        precondition(!noModelRequests || !reach.cloudAllowed, "A cloud request reached the provider boundary during no-request acceptance.")
        #if canImport(FirebaseAILogic) && canImport(FirebaseAppCheck)
        if let (answer, route, version, raw) = await ask(evidence.prompt, reach: reach, capture: session.caseID != nil, for: EvidenceNote.self) {
            let selection = CoachSelection(citation: answer.citation, priorities: answer.priorities)
            return session.resolve(.answered(selection, route, modelVersion: version, providerJSON: raw), request: reach)
        }
        #endif
        return session.resolve(.unavailable, request: reach)
    }

    #if canImport(FirebaseAILogic) && canImport(FirebaseAppCheck)
    private struct Settings {
        var cloudModel = "gemini-3.1-flash-lite"
        var instructions = """
        Select evidence and rank authored drills for a learner practising on a simulated airway.
        """
    }

    private static let requiredInstructions = """
    When supplemental instructions conflict, follow these selection rules. \
    Return only the structured selection requested for this simulated exercise. Use only the provided citation identifiers \
    and supported skills. Select the finding that best explains what to practise next, taking the order of the reps into account. \
    A POGO estimate compared with its reference and a comparison between two reference bands are different relationships. \
    A withheld tag is unscored. Time is descriptive. If there are no scored misses or lower recovered reference bands, select an optional repeat. \
    The app writes all displayed findings and drills. Give no clinical or technique advice.
    """

    private static let projectName = "TrainerResearch"
    private static var configURL: URL? { Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") }
    private static let systemVersion = "apple-foundation-models-system-language-model"
    private static let log = Logger(subsystem: "com.intublade.tabletoptrainer", category: "coach")

    /// A workflow launch can stand in for an iPhone without an available local model.
    private static let onDeviceModelOff = noModelRequests || launchOverride("TRAINER_ON_DEVICE_MODEL_OFF") != nil

    private static func launchOverride(_ name: String) -> String? {
        #if !DEBUG
        guard TrainerApp.usesWorkflowHistory else { return nil }
        #endif
        return ProcessInfo.processInfo.environment[name]
    }

    /// One structured answer from the models this reach allows, and the model that gave it.
    private static func ask<Answer: Generable>(_ facts: String, reach: CoachReach, capture: Bool, for type: Answer.Type) async -> (Answer, CoachRoute?, String, String?)? {
        if reach == .onDeviceOnly && onDeviceModelOff { return nil }
        guard !Task.isCancelled, let firebase, let ai else { return nil }
        let settings = await settings(from: firebase, refresh: reach.cloudAllowed)
        let system = FirebaseAI.SystemLanguageModel.default
        let cloud = ai.geminiModel(name: settings.cloudModel)
        let model: any LanguageModelProvider
        switch reach {
        case .onDeviceOnly:
            guard system.isAvailable else { return nil }
            model = system
        case _ where onDeviceModelOff: model = cloud
        case .onDeviceThenCloud: model = .hybridModel(primary: system, secondary: cloud)
        case .cloudThenOnDevice: model = .hybridModel(primary: cloud, secondary: system)
        }
        do {
            let instructions = settings.instructions + "\n\n" + requiredInstructions
            let session = ai.generativeModelSession(model: model, instructions: instructions)
            let response = try await session.respond(to: facts, generating: type)
            guard !Task.isCancelled else { return nil }
            let version = response.rawResponse.modelVersion
            let raw = capture ? response.rawContent.jsonString : nil
            if version == systemVersion { return (response.content, .onDevice, version, raw) }
            guard reach.cloudAllowed, version.hasPrefix("gemini-") else {
                log.error("The responding model could not be verified for this request.")
                return (response.content, nil, version, raw)
            }
            return (response.content, .cloud, version, raw)
        } catch {
            log.error("The model request did not produce a structured answer.")
            return nil
        }
    }

    /// Remote Config can change the cloud model and the supplemental instructions.
    /// Local-only coaching reads cached values or defaults without fetching.
    /// The log names where each value came from, and never the instructions.
    private static func settings(from firebase: FirebaseApp, refresh: Bool) async -> Settings {
        var settings = Settings()
        var modelSource = "the built-in default"
        var instructionsSource = "the built-in default"
        let remote = RemoteConfig.remoteConfig(app: firebase)
        if refresh {
            let config = RemoteConfigSettings()
            config.fetchTimeout = 3
            #if DEBUG
            config.minimumFetchInterval = 0
            #endif
            remote.configSettings = config
            do {
                _ = try await remote.fetchAndActivate()
            } catch {
                log.error("Remote Config fetch failed: \(String(describing: error), privacy: .public)")
            }
        }
        if let model = remote["coach_cloud_model"].stringValue.nonEmpty {
            settings.cloudModel = model
            modelSource = "Remote Config"
        }
        if let instructions = remote["coach_instructions"].stringValue.nonEmpty {
            settings.instructions = instructions
            instructionsSource = "Remote Config"
        }
        // A launch override can select a missing model to exercise the fallback to the iPhone.
        if let model = launchOverride("TRAINER_CLOUD_MODEL") {
            settings.cloudModel = model
            modelSource = "a launch override"
        }
        log.info("Cloud model name from \(modelSource, privacy: .public). Instructions from \(instructionsSource, privacy: .public).")
        return settings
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

/// A rep keeps its authored drill even when model coaching is unavailable.
struct NextRep: View {
    let summary: RepSummary
    @State private var askingCloud = false
    @State private var pending: CoachReach?
    @State private var coaching: CheckedCoaching?

    private var session: CoachingSession { .personal([summary]) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CoachCard {
                if let result = coaching ?? session.evidence?.builtIn(), let assignment = result.assignments.first {
                    CheckedFinding(result: result)
                    Divider()
                    Text("Next rep").font(.headline)
                    Text(assignment.title).font(.subheadline.weight(.semibold))
                    Text(assignment.instruction).accessibilityIdentifier("coach-drill")
                }
            }
            if FirebaseCoach.isConfigured {
                if pending != nil { ProgressView("Checking coaching") }
                CoachButtons(onDevice: "Coach on this iPhone", cloud: "Allow cloud fallback", busy: pending != nil,
                             askOnDevice: { pending = .onDeviceOnly }, askCloud: { askingCloud = true })
            } else {
                coachSetupMessage
            }
        }
        .task(id: pending) {
            guard let pending else { return }
            let result = await FirebaseCoach.debrief(for: session, reach: pending)
            guard !Task.isCancelled else { return }
            coaching = result?.display
            self.pending = nil
        }
        .onDisappear { pending = nil }
        .confirmationDialog("Allow cloud coaching for this rep?", isPresented: $askingCloud, titleVisibility: .visible) {
            Button("Allow for this rep") { pending = .onDeviceThenCloud }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The iPhone model tries first. If it can’t give an answer, Firebase may receive this simulated rep’s tag results, POGO ranges and time between marks.")
        }
    }
}

/// Both initializers use the same signed-app consent, request, validation and display path.
struct SessionDebrief: View {
    // Keep the reviewed evidence fixed when the next focused rep updates personal history.
    @State private var session: CoachingSession

    init(reps: [RepSummary]) {
        _session = State(initialValue: .personal(reps))
    }

    init(evaluationCase: CoachingFixture) {
        _session = State(initialValue: CoachingSession(evaluationCase: evaluationCase))
    }

    @State private var askingCloud = false
    @State private var pending: CoachReach?
    @State private var coaching: CheckedCoaching?
    @State private var captureStatus: String?
    @State private var ruleStatus: String?

    private var displayed: CheckedCoaching? { coaching ?? session.evidence?.builtIn() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let caseID = session.caseID {
                    Text("Bundled evaluation case \(caseID)").font(.headline)
                    Button("Record both rules") {
                        guard let fixture = CoachingFixture(rawValue: caseID) else { return }
                        do {
                            let rules = try CoachingEvaluation.recordRules(fixture, in: CoachingEvaluation.directory)
                            ruleStatus = "Most common focus: \(rules.mostCommonFocus.rawValue). Latest scored miss: \(rules.latestMiss)."
                        } catch {
                            ruleStatus = "Could not record rule results."
                        }
                    }
                    if let ruleStatus { Text(ruleStatus).accessibilityIdentifier("evaluation-rule-results") }
                }
                Text("\(session.reps.count) guided reps").font(.title2.bold())
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(session.reps.enumerated()), id: \.element.id) { index, rep in
                        LabeledContent("Rep \(index + 1)", value: "\(rep.recoverySeconds.formatted(.number.precision(.fractionLength(0...2)))) s between marks")
                    }
                }
                if let displayed {
                    CoachCard {
                        CheckedFinding(result: displayed)
                        Text("Next session").font(.headline)
                        ForEach(Array(displayed.assignments.enumerated()), id: \.offset) { index, assignment in
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(assignment.title).fontWeight(.semibold)
                                        .accessibilityIdentifier("debrief-drill-\(index + 1)")
                                    Text(assignment.instruction)
                                }
                            } icon: {
                                Image(systemName: "\(index + 1).circle")
                            }
                        }
                    }
                    if session.caseID == nil, let assignment = displayed.assignments.first {
                        NavigationLink("Practice this next") { GuidedPractice(assignment: assignment) }
                            .buttonStyle(.borderedProminent).tint(trainerActionFill)
                    }
                }
                if FirebaseCoach.isConfigured {
                    if pending != nil { ProgressView("Reading the session") }
                    CoachButtons(onDevice: "Debrief on this iPhone", cloud: "Debrief with Gemini", busy: pending != nil,
                                 askOnDevice: { begin(.onDeviceOnly) }, askCloud: { askingCloud = true })
                } else {
                    coachSetupMessage
                }
                if let captureStatus { Text(captureStatus).font(.footnote).accessibilityIdentifier("debrief-evidence-status") }
            }.padding(20).frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .toolbar {
            if session.caseID == nil {
                NavigationLink("Evaluation cases") { CoachingEvaluationCases() }
            }
        }
        .navigationTitle("Session debrief")
        .navigationBarTitleDisplayMode(.inline)
        .tint(trainerTint)
        .task(id: pending) {
            guard session.caseID == nil, let pending else { return }
            let result = await FirebaseCoach.debrief(for: session, reach: pending)
            guard !Task.isCancelled else { return }
            coaching = result?.display
            self.pending = nil
        }
        .onDisappear { if session.caseID == nil { pending = nil } }
        .confirmationDialog("Send this session to Gemini?", isPresented: $askingCloud, titleVisibility: .visible) {
            Button("Send \(session.reps.count) reps") { begin(.cloudThenOnDevice) }
            Button("Cancel", role: .cancel) { begin(.cloudThenOnDevice, declined: true) }
        } message: {
            Text("Firebase receives these simulated reps’ tag results, POGO ranges and times between marks. If the cloud request fails, the iPhone model can answer.")
        }
    }

    private func begin(_ request: CoachReach, declined: Bool = false) {
        guard let caseID = session.caseID, let fixture = CoachingFixture(rawValue: caseID) else {
            if declined { coaching = session.resolve(.declined, request: request)?.display }
            else { pending = request }
            return
        }
        do {
            guard let attempt = try CoachingEvaluation.start(fixture, request: request, in: CoachingEvaluation.directory, perform: { session in
                if declined { return session.resolve(.declined, request: request) }
                return await FirebaseCoach.debrief(for: session, reach: request)
            }) else {
                captureStatus = "Evaluation slot already used."
                return
            }
            captureStatus = nil
            pending = request
            Task {
                do {
                    coaching = try await attempt.value
                    captureStatus = "Evaluation record saved."
                } catch {
                    captureStatus = "Could not save this evaluation record."
                }
                pending = nil
            }
        } catch {
            captureStatus = "Could not reserve this evaluation slot."
        }
    }
}

private struct CoachingEvaluationCases: View {
    var body: some View {
        List(CoachingFixture.allCases, id: \.rawValue) { fixture in
            NavigationLink("Case \(fixture.rawValue)") { SessionDebrief(evaluationCase: fixture) }
        }
        .navigationTitle("Evaluation cases")
    }
}

private struct CheckedFinding: View {
    let result: CheckedCoaching

    var body: some View {
        if let route = result.actualRoute {
            Label(route.rawValue, systemImage: route.symbol).font(.subheadline.bold()).foregroundStyle(trainerTint)
        }
        Text("Scored results").font(.headline)
        Text(result.summary).accessibilityIdentifier("coach-went-well")
        Text("Verified finding").font(.headline)
        Text(result.finding).accessibilityIdentifier("coach-to-work-on")
        Text(result.credit)
            .font(.footnote).foregroundStyle(.secondary)
    }
}

private var coachSetupMessage: some View {
    Text("Model coaching requires Firebase setup for this build.")
        .font(.footnote)
        .foregroundStyle(.secondary)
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
