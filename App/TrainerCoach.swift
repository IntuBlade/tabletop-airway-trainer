import Foundation
import FoundationModels
import Security
import SwiftUI

enum CoachRoute: String {
    case onDevice = "On-device coaching"
    case cloud = "OpenAI coaching"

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

enum CoachReach {
    case onDeviceOnly, onDeviceThenCloud, cloudThenOnDevice
}

@Generable
struct RepNote: Decodable {
    @Guide(description: "One sentence about the measured differences in this simulated rep.")
    var observation: String
    @Guide(description: "One short reflection question about the reference and the learner's result.")
    var question: String
}

@Generable
struct SessionNote: Decodable {
    @Guide(description: "Two sentences about which measurements stayed consistent and which differed from the reference.")
    var pattern: String
    @Guide(description: "Distinct focus codes in priority order. Use only landmarks, estimate, recovery, angle.", .count(3))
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
}

private final class NoCoachRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor enum TrainerCoach {
    static var hasLocalModel: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["TRAINER_ON_DEVICE_MODEL_OFF"] != nil { return false }
        #endif
        return SystemLanguageModel.default.isAvailable
    }

    private static let instructions = """
        You read results from a simulated airway exercise. Summarize only the measurements supplied.         Keep questions about comparing the recorded result with the reference. Give no clinical or physical technique advice.
        """
    private static let network = URLSession(configuration: .ephemeral, delegate: NoCoachRedirects(), delegateQueue: nil)

    static func note(for rep: RepSummary, reach: CoachReach) async -> RepCoaching? {
        guard let (answer, route) = await ask(reach, facts: rep.facts, payload: .init(kind: "rep", reps: [.init(rep)]),
                                               type: RepNote.self),
              let observation = usable(answer.observation), let question = usable(answer.question) else { return nil }
        return .init(observation: observation, question: question, route: route)
    }

    static func debrief(for reps: [RepSummary], reach: CoachReach) async -> SessionCoaching? {
        let recent = Array(reps.suffix(SessionRecord.limit))
        guard !recent.isEmpty,
              let (answer, route) = await ask(reach, facts: RepSummary.sessionFacts(recent),
                                               payload: .init(kind: "session", reps: recent.map(CoachRequest.Rep.init)),
                                               type: SessionNote.self),
              let pattern = usable(answer.pattern) else { return nil }
        var priorities = [RepSummary.Focus]()
        for word in answer.priorities {
            if let focus = RepSummary.Focus(rawValue: word.lowercased()), !priorities.contains(focus) { priorities.append(focus) }
        }
        guard !priorities.isEmpty else { return nil }
        return .init(pattern: pattern, priorities: priorities, route: route)
    }

    private static func ask<Answer: Generable & Decodable>(
        _ reach: CoachReach, facts: String, payload: CoachRequest, type: Answer.Type
    ) async -> (Answer, CoachRoute)? {
        let routes: [CoachRoute] = switch reach {
        case .onDeviceOnly: [.onDevice]
        case .onDeviceThenCloud: [.onDevice, .cloud]
        case .cloudThenOnDevice: [.cloud, .onDevice]
        }
        for route in routes {
            guard !Task.isCancelled else { return nil }
            do {
                let answer: Answer
                switch route {
                case .onDevice:
                    guard hasLocalModel else { continue }
                    let session = LanguageModelSession(instructions: instructions)
                    answer = try await session.respond(to: facts, generating: type).content
                case .cloud:
                    guard let connection = CoachConnection.current else { continue }
                    var request = URLRequest(url: connection.endpoint, timeoutInterval: 45)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("Bearer " + connection.token, forHTTPHeaderField: "Authorization")
                    request.httpBody = try JSONEncoder().encode(payload)
                    let (data, response) = try await network.data(for: request)
                    guard (response as? HTTPURLResponse)?.statusCode == 200,
                          data.count <= 8_192,
                          let envelope = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                          envelope["provider"] as? String == "openai-codex-subscription",
                          let body = envelope["answer"] else { continue }
                    answer = try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: body))
                }
                if !Task.isCancelled { return (answer, route) }
            } catch {
                if Task.isCancelled { return nil }
            }
        }
        return nil
    }

    private static func usable(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return (12...360).contains(trimmed.count) ? trimmed : nil
    }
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
            if TrainerCoach.hasLocalModel || CoachConnection.current != nil {
                if pending != nil {
                    ProgressView("Checking coaching")
                } else if attempted && coaching == nil {
                    Text("Coaching unavailable. The drill above still applies.").font(.callout).foregroundStyle(.secondary)
                }
                CoachButtons(onDevice: "Coach on this iPhone", cloud: "Allow cloud fallback", busy: pending != nil, cloudConfigured: CoachConnection.current != nil,
                             askOnDevice: { pending = .onDeviceOnly }, askCloud: { askingCloud = true })
            }
        }
        .task(id: pending) {
            guard let pending else { return }
            let result = await TrainerCoach.note(for: summary, reach: pending)
            guard !Task.isCancelled else { return }
            coaching = result
            attempted = true
            self.pending = nil
        }
        .confirmationDialog("Allow cloud coaching for this rep?", isPresented: $askingCloud, titleVisibility: .visible) {
            Button("Allow for this rep") { pending = .onDeviceThenCloud }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("If the iPhone model is unavailable, OpenAI receives this simulated rep's tag results, POGO ranges and recovery time.")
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
                if TrainerCoach.hasLocalModel || CoachConnection.current != nil {
                    if pending != nil {
                        ProgressView("Reading the session")
                    } else if attempted && coaching == nil {
                        Text("Debrief unavailable. The drill above still applies.").font(.callout).foregroundStyle(.secondary)
                    }
                    CoachButtons(onDevice: "Debrief on this iPhone", cloud: "Debrief with OpenAI", busy: pending != nil, cloudConfigured: CoachConnection.current != nil,
                                 askOnDevice: { pending = .onDeviceOnly }, askCloud: { askingCloud = true })
                }
            }.padding(20).frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .navigationTitle("Session debrief")
        .navigationBarTitleDisplayMode(.inline)
        .tint(trainerTint)
        .task(id: pending) {
            guard let pending else { return }
            let result = await TrainerCoach.debrief(for: reps, reach: pending)
            guard !Task.isCancelled else { return }
            coaching = result
            attempted = true
            self.pending = nil
        }
        .confirmationDialog("Send this session to OpenAI?", isPresented: $askingCloud, titleVisibility: .visible) {
            Button("Send \(reps.count) reps") { pending = .cloudThenOnDevice }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("OpenAI receives these simulated reps' tag results, POGO ranges and recovery times. If OpenAI is unavailable, the iPhone model can answer when available.")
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
