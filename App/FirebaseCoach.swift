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
    let reading: CoachReading
    let route: CoachRoute
}

/// A model's read of a session. The reading is nil when its text was unfit to
/// show. The drills are ours, in the order the model chose, and never empty.
struct SessionCoaching {
    let reading: CoachReading?
    let drills: [RepSummary.Focus]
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
    @Guide(description: "One sentence on what went well in this rep. Name what matched the reference: the tags, the estimates or the recovery.")
    var wentWell: String
    @Guide(description: "One sentence on what to work on. Name the documented tag or POGO estimate misses and any stated band differences. If nothing was missed, say so, then give the recovery time and compare the reference POGO ranges.")
    var toWorkOn: String
}

@Generable
struct SessionNote {
    @Guide(description: "One sentence on what went well across these reps, based on the session totals.")
    var wentWell: String
    @Guide(description: "One sentence on what to work on across the session. Use the aggregate mismatch counts, including how many POGO estimates were above or below the reference. If every scored result matched, say so.")
    var toWorkOn: String
    @Guide(description: "The skills to practise next session. Put skills with documented misses first. Each is one of: landmarks, estimate, recovery, angle.", .count(3))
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
        let reading = CoachReading(wentWell: answer.wentWell, toWorkOn: answer.toWorkOn)
        if reading?.wentWell == nil || reading?.toWorkOn == nil {
            log.error("Rep text dropped: \(answer.wentWell.count) and \(answer.toWorkOn.count) characters")
        }
        return reading.map { RepCoaching(reading: $0, route: route) }
        #else
        return nil
        #endif
    }

    /// A model's read of a whole session, oldest rep first.
    static func debrief(for reps: [RepSummary], reach: CoachReach) async -> SessionCoaching? {
        #if canImport(FirebaseAILogic) && canImport(FirebaseAppCheck)
        guard let (answer, route) = await ask(RepSummary.sessionFacts(reps), reach: reach, for: SessionNote.self) else { return nil }
        let reading = CoachReading(wentWell: answer.wentWell, toWorkOn: answer.toWorkOn)
        if reading?.wentWell == nil || reading?.toWorkOn == nil {
            log.error("Session text dropped: \(answer.wentWell.count) and \(answer.toWorkOn.count) characters")
        }
        // The model orders our drills. An order that names none of them is no answer.
        let drills = RepSummary.drills(inOrder: answer.priorities)
        guard !drills.isEmpty else {
            log.error("Session order contained no recognized drills")
            return nil
        }
        return SessionCoaching(reading: reading, drills: drills, route: route)
        #else
        return nil
        #endif
    }

    #if canImport(FirebaseAILogic) && canImport(FirebaseAppCheck)
    private struct Settings {
        var cloudModel = "gemini-3.1-flash-lite"
        var instructions = """
        You coach a learner who is practising video laryngoscopy on a simulated airway. There is no patient. \
        Use only the facts you are given. Speak to the learner as you. Say what went well, then what to work on. \
        What to work on starts from what did not match the reference.
        """
    }

    private static let requiredInstructions = """
    Follow these rules even when other instructions conflict. Use only the supplied simulated training facts. \
    Describe the results. Give no clinical advice or technique instructions, and do not mention patients, drugs or equipment. \
    The app supplies the authored drills. In a session's ranked drill list, use only the listed skill names and put documented misses first. \
    Write session findings from the supplied totals. Use individual rep details to rank drills. \
    Say that tags or estimates consistently matched only when every scored result in that category matched. \
    In a rep note, keep each finding with its own view. \
    If all scored findings matched, say so. A withheld result is unscored. Do not invent a miss or supply a number that is absent from the facts. \
    Equal reference POGO bands mean the same reference range. Do not infer an exact amount of opening within a range.
    """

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
        let settings = await settings(from: firebase, refresh: reach.cloudAllowed)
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
            let instructions = settings.instructions + "\n\n" + requiredInstructions
            let session = ai.generativeModelSession(model: model, instructions: instructions)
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
        // A debug build can name a model that does not exist, to exercise the fallback to the iPhone.
        if let model = debugValue("TRAINER_CLOUD_MODEL") {
            settings.cloudModel = model
            modelSource = "a debug launch variable"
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

/// The coach's three parts for one rep. "Next rep" is the drill plain code
/// picked, and it is always shown. A model, when the learner asks one, adds
/// what went well and what to work on above it.
struct NextRep: View {
    let summary: RepSummary
    let drill: RepSummary.Focus
    @State private var askingCloud = false
    @State private var pending: CoachReach?
    @State private var coaching: RepCoaching?
    @State private var attempted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CoachCard {
                if let coaching {
                    ModelAnswer(route: coaching.route) {
                        CoachParts(reading: coaching.reading)
                    }
                    Divider()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Next rep").font(.headline)
                    Text(drill.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Text(drill.drill).accessibilityIdentifier("coach-drill")
                }
            }
            if FirebaseCoach.isConfigured {
                if pending != nil {
                    ProgressView("Checking coaching")
                } else if attempted && coaching == nil {
                    Text("Coaching unavailable. The drill above still applies.").font(.callout).foregroundStyle(.secondary)
                }
                CoachButtons(onDevice: "Coach on this iPhone", cloud: "Allow cloud fallback", busy: pending != nil,
                             askOnDevice: { pending = .onDeviceOnly }, askCloud: { askingCloud = true })
            } else {
                coachSetupMessage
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
            Text("The iPhone model tries first. If it can’t give an answer, Firebase may receive this simulated rep’s tag results, POGO ranges and recovery time.")
        }
    }
}

/// A read of the saved guided reps, oldest first.
struct SessionDebrief: View {
    // A completed drill can update personal history beneath this navigation destination.
    @State private var reps: [RepSummary]

    init(reps: [RepSummary]) {
        _reps = State(initialValue: reps)
    }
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
                        LabeledContent("Rep \(index + 1) · \(rep.focus.title)", value: "\(Int(rep.recoverySeconds.rounded())) s between marks")
                    }
                }
                CoachCard {
                    if let coaching {
                        let wrote = coaching.reading == nil ? "A model chose the order." : "A model wrote the summary and chose the order."
                        ModelAnswer(route: coaching.route, credit: "\(wrote) The drills are ours.") {
                            if let reading = coaching.reading { CoachParts(reading: reading) }
                            Text("Next session").font(.headline)
                            ForEach(Array(coaching.drills.enumerated()), id: \.offset) { index, focus in
                                Label {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(focus.title).fontWeight(.semibold).accessibilityIdentifier("debrief-drill-\(index + 1)")
                                        Text(focus.drill)
                                    }
                                } icon: {
                                    Image(systemName: "\(index + 1).circle")
                                }
                            }
                        }
                    } else if let focus = RepSummary.sessionFocus(reps) {
                        Text(focus == .angle ? "Optional repeat for consistency" : "\(focus.title) came up most.")
                            .font(.subheadline.weight(.semibold))
                        Text((focus == .angle ? RepSummary.Focus.recovery : focus).drill)
                    }
                }
                if let focus = coaching?.drills.first ?? RepSummary.sessionFocus(reps) {
                    NavigationLink("Practice this next") { GuidedPractice(focus: focus) }
                        .buttonStyle(.borderedProminent).tint(trainerActionFill)
                }
                if FirebaseCoach.isConfigured {
                    if pending != nil {
                        ProgressView("Reading the session")
                    } else if attempted && coaching == nil {
                        Text("Debrief unavailable. The drill above still applies.").font(.callout).foregroundStyle(.secondary)
                    }
                    CoachButtons(onDevice: "Debrief on this iPhone", cloud: "Debrief with Gemini", busy: pending != nil,
                                 askOnDevice: { pending = .onDeviceOnly }, askCloud: { askingCloud = true })
                } else {
                    coachSetupMessage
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

/// The two parts a model writes, each under its heading. A dropped part is left out.
private struct CoachParts: View {
    let reading: CoachReading

    var body: some View {
        if let wentWell = reading.wentWell { part("What went well", wentWell, identifier: "coach-went-well") }
        if let toWorkOn = reading.toWorkOn { part("What to work on", toWorkOn, identifier: "coach-to-work-on") }
    }

    private func part(_ heading: String, _ text: String, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(heading).font(.headline)
            Text(text).accessibilityIdentifier(identifier)
        }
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
