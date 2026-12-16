import Foundation
import FoundationModels
import Security
import SwiftUI

private extension CoachRoute {
    var symbol: String { self == .onDevice ? "iphone" : "cloud" }
}

@Generable
struct EvidenceNote: Decodable {
    @Guide(description: "Copy one supplied citation exactly, including rep number, view and relationship.")
    var citation: String
    @Guide(description: "Rank only supported skills. Start with the skill belonging to the chosen citation. Use each skill once.")
    var priorities: [String]
}

struct CoachConnection {
    private static let urlKey = "trainer-coach-endpoint"
    private static let service = "com.intublade.tabletoptrainer.coach"
    private static let keychainItem: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: service,
        kSecAttrAccount as String: "pairing",
    ]

    let endpoint: URL
    let token: String

    init?(endpoint: String, token: String) {
        guard let parts = URLComponents(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil,
              parts.path == "/coach", let url = parts.url,
              token.wholeMatch(of: /[a-zA-Z0-9_-]{43}/) != nil else { return nil }
        #if targetEnvironment(simulator)
        let loopback = parts.scheme == "http" && ["127.0.0.1", "localhost"].contains(host)
        #else
        let loopback = false
        #endif
        guard parts.scheme == "https" || loopback else { return nil }
        self.endpoint = url
        self.token = token
    }

    static var current: Self? {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if let endpoint = env["TRAINER_COACH_URL"], let token = env["TRAINER_COACH_TOKEN"] {
            return Self(endpoint: endpoint, token: token)
        }
        #endif
        return saved
    }

    static var saved: Self? {
        let query = keychainItem.merging([kSecReturnData as String: true]) { first, _ in first }
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let bytes = result as? Data, let token = String(data: bytes, encoding: .utf8),
              let url = UserDefaults.standard.string(forKey: urlKey) else { return nil }
        return Self(endpoint: url, token: token)
    }

    @discardableResult
    func save() -> Bool {
        let attributes = [
            kSecValueData as String: Data(token.utf8),
        ]
        var status = SecItemUpdate(Self.keychainItem as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = Self.keychainItem
            item[kSecValueData as String] = Data(token.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { return false }
        UserDefaults.standard.set(endpoint.absoluteString, forKey: Self.urlKey)
        return true
    }

    @discardableResult
    static func disconnect() -> Bool {
        let status = SecItemDelete(keychainItem as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { return false }
        UserDefaults.standard.removeObject(forKey: urlKey)
        return true
    }
}

struct CoachConnectionForm: View {
    @State private var url = CoachConnection.saved?.endpoint.absoluteString ?? ""
    @State private var token = ""
    @State private var message = ""
    @State private var connected = CoachConnection.saved != nil

    var body: some View {
        Form {
            TextField("Private coach URL", text: $url)
                .textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Pairing code", text: $token)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Save connection") {
                if let connection = CoachConnection(endpoint: url, token: token.trimmingCharacters(in: .whitespacesAndNewlines)),
                   connection.save() {
                    connected = true
                    token = ""
                    message = "Connection saved."
                } else {
                    message = "Enter the coach URL and pairing code from your Mac."
                }
            }
            if connected {
                Button("Disconnect OpenAI coach", role: .destructive) {
                    if CoachConnection.disconnect() {
                        connected = false
                        url = ""
                        token = ""
                        message = "Disconnected."
                    } else {
                        message = "Could not disconnect."
                    }
                }
            }
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
        }
        .navigationTitle("OpenAI coach")
    }
}

private struct CoachRequest: Encodable {
    struct Rep: Encodable {
        struct View: Encodable {
            let epiglottis: Finding
            let opening: Finding
            let estimate: Opening
            let reference: Opening
            init(_ view: RepSummary.MarkedView) {
                epiglottis = view.epiglottis
                opening = view.opening
                estimate = view.estimate
                reference = view.reference
            }
        }
        let first: View
        let recovered: View
        let seconds: Double
        init(_ rep: RepSummary) {
            first = View(rep.first)
            recovered = View(rep.recovered)
            seconds = rep.recoverySeconds
        }
    }

    let kind: String
    let reps: [Rep]
    let choices: [String: String]
}

private final class NoCoachRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor enum TrainerCoach {
    private static let noModelRequests = TrainerApp.usesWorkflowHistory
        && ProcessInfo.processInfo.arguments.contains("--no-model-requests")
    private static let network = URLSession(configuration: .ephemeral, delegate: NoCoachRedirects(), delegateQueue: nil)
    private static let instructions = """
        Select evidence and rank authored drills for this simulated exercise. Use only the offered citation IDs and drill codes.
        Prioritize recent unresolved measurements. Time is descriptive. Give no clinical or technique advice.
        """
    private static var hasLocalModel: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["TRAINER_ON_DEVICE_MODEL_OFF"] != nil { return false }
        #endif
        return SystemLanguageModel.default.isAvailable
    }

    static var canRequestCloud: Bool { noModelRequests || CoachConnection.current != nil }
    static var isConfigured: Bool { hasLocalModel || canRequestCloud }

    static func debrief(for session: CoachingSession, reach: CoachReach) async
        -> (display: CheckedCoaching, capture: CoachingCapture?)? {
        guard let evidence = session.evidence else { return nil }
        precondition(!noModelRequests || !reach.cloudAllowed, "A cloud request reached the provider boundary during no-request acceptance.")
        if noModelRequests { return session.resolve(.unavailable, request: reach) }
        let routes: [CoachRoute] = switch reach {
        case .onDeviceOnly: [.onDevice]
        case .onDeviceThenCloud: [.onDevice, .cloud]
        case .cloudThenOnDevice: [.cloud, .onDevice]
        }
        for route in routes {
            guard !Task.isCancelled else { return nil }
            do {
                let reply: (CoachSelection, String, String?)
                switch route {
                case .onDevice:
                    guard hasLocalModel else { continue }
                    let response = try await LanguageModelSession(instructions: instructions)
                        .respond(to: evidence.prompt, generating: EvidenceNote.self)
                    let answer = response.content
                    reply = (CoachSelection(citation: answer.citation, priorities: answer.priorities),
                             "apple-foundation-models-system-language-model",
                             session.caseID == nil ? nil : response.rawContent.jsonString)
                case .cloud:
                    guard let connection = CoachConnection.current else { continue }
                    var request = URLRequest(url: connection.endpoint, timeoutInterval: 45)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("Bearer " + connection.token, forHTTPHeaderField: "Authorization")
                    request.httpBody = try JSONEncoder().encode(CoachRequest(
                        kind: "evidence", reps: session.reps.map(CoachRequest.Rep.init),
                        choices: evidence.offeredDrills
                    ))
                    let (data, response) = try await network.data(for: request)
                    guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 8_192,
                          let envelope = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                          envelope["provider"] as? String == "openai-codex-subscription",
                          let version = envelope["model"] as? String, let answer = envelope["answer"] else { continue }
                    let raw = try JSONSerialization.data(withJSONObject: answer, options: [.sortedKeys])
                    reply = (try JSONDecoder().decode(CoachSelection.self, from: raw), version,
                             session.caseID == nil ? nil : String(data: raw, encoding: .utf8))
                }
                guard !Task.isCancelled else { return nil }
                return session.resolve(.answered(reply.0, route, modelVersion: reply.1, providerJSON: reply.2), request: reach)
            } catch {
                if Task.isCancelled { return nil }
            }
        }
        return session.resolve(.unavailable, request: reach)
    }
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
            if TrainerCoach.isConfigured {
                if pending != nil { ProgressView("Checking coaching") }
                CoachButtons(onDevice: "Coach on this iPhone", cloud: "Allow cloud fallback", busy: pending != nil, cloudConfigured: TrainerCoach.canRequestCloud,
                             askOnDevice: { pending = .onDeviceOnly }, askCloud: { askingCloud = true })
            } else {
                coachSetupMessage
            }
        }
        .task(id: pending) {
            guard let pending else { return }
            let result = await TrainerCoach.debrief(for: session, reach: pending)
            guard !Task.isCancelled else { return }
            coaching = result?.display
            self.pending = nil
        }
        .onDisappear { pending = nil }
        .confirmationDialog("Allow cloud coaching for this rep?", isPresented: $askingCloud, titleVisibility: .visible) {
            Button("Allow for this rep") { pending = .onDeviceThenCloud }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The iPhone model tries first. If it can’t give an answer, OpenAI may receive this simulated rep’s tag results, POGO ranges and time between marks.")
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
                if TrainerCoach.isConfigured {
                    if pending != nil { ProgressView("Reading the session") }
                    CoachButtons(onDevice: "Debrief on this iPhone", cloud: "Debrief with OpenAI", busy: pending != nil, cloudConfigured: TrainerCoach.canRequestCloud,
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
            let result = await TrainerCoach.debrief(for: session, reach: pending)
            guard !Task.isCancelled else { return }
            coaching = result?.display
            self.pending = nil
        }
        .onDisappear { if session.caseID == nil { pending = nil } }
        .confirmationDialog("Send this session to OpenAI?", isPresented: $askingCloud, titleVisibility: .visible) {
            Button("Send \(session.reps.count) reps") { begin(.cloudThenOnDevice) }
            Button("Cancel", role: .cancel) { begin(.cloudThenOnDevice, declined: true) }
        } message: {
            Text("OpenAI receives these simulated reps’ tag results, POGO ranges and times between marks. If the cloud request fails, the iPhone model can answer.")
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
                return await TrainerCoach.debrief(for: session, reach: request)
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
            Label(route == .cloud ? "OpenAI coaching" : route.rawValue, systemImage: route.symbol).font(.subheadline.bold()).foregroundStyle(trainerTint)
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
    Text("Pair the OpenAI coach in settings or use an iPhone with Apple Intelligence.")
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
    let cloudConfigured: Bool
    let askOnDevice: () -> Void
    let askCloud: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Button(action: askOnDevice) { Label(onDevice, systemImage: "iphone").frame(maxWidth: .infinity, minHeight: 32) }
            if cloudConfigured {
                Button(action: askCloud) { Label(cloud, systemImage: "cloud").frame(maxWidth: .infinity, minHeight: 32) }
            }
        }
        .buttonStyle(.bordered)
        .disabled(busy)
    }
}
