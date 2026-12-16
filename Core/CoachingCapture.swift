import Foundation

enum CoachReach: String, Codable {
    case onDeviceOnly, onDeviceThenCloud, cloudThenOnDevice
    var cloudAllowed: Bool { self != .onDeviceOnly }
}

struct CoachingSession {
    let reps: [RepSummary]
    let evidence: CoachingEvidence?
    let caseID: String?

    static func personal(_ reps: [RepSummary]) -> Self {
        Self(reps: reps, caseID: nil)
    }

    init(evaluationCase: CoachingFixture) {
        self.init(reps: evaluationCase.reps, caseID: evaluationCase.rawValue)
    }

    private init(reps: [RepSummary], caseID: String?) {
        self.reps = reps
        self.evidence = CoachingEvidence(reps)
        self.caseID = caseID
    }

    enum Attempt {
        case answered(CoachSelection, CoachRoute?, modelVersion: String, providerJSON: String? = nil)
        case unavailable, declined
    }

    /// Check the response against this session and capture that very same display, if eligible.
    func resolve(_ attempt: Attempt, request: CoachReach) -> (display: CheckedCoaching, capture: CoachingCapture?)? {
        guard let evidence else { return nil }
        let display: CheckedCoaching
        var rawJSON: String?
        switch attempt {
        case let .answered(answer, route, version, json):
            rawJSON = json
            display = evidence.review(answer, route: route, modelVersion: version)
        case .unavailable:
            display = evidence.builtIn(.unavailable)
        case .declined:
            display = evidence.builtIn(.declined)
        }
        return (display, caseID.map { CoachingCapture(caseID: $0, request: request, result: display, providerJSON: rawJSON, inputReps: reps) })
    }
}

/// One immutable event for a bundled case. Each attempt gets its own JSON file.
struct CoachingCapture: Codable {
    struct Display: Codable {
        let summary: String
        let citation: String
        let finding: String
        let credit: String
        let drills: [PracticeAssignment]
        let optionalRepeat: Bool
    }

    let schemaVersion: Int
    let attemptID: UUID
    let recordedAt: Date
    let inputReps: [RepSummary]?
    let caseID: String
    let request: CoachReach
    let actualRoute: CoachRoute?
    let modelVersion: String?
    let disposition: CheckedCoaching.Disposition
    let rawAnswer: CoachSelection?
    let providerJSON: String?
    let displayed: Display

    fileprivate init(caseID: String, request: CoachReach, result: CheckedCoaching, providerJSON: String?, inputReps: [RepSummary]) {
        schemaVersion = 1
        attemptID = UUID()
        recordedAt = Date()
        self.inputReps = inputReps
        self.providerJSON = providerJSON
        self.caseID = caseID
        self.request = request
        actualRoute = result.actualRoute
        modelVersion = result.modelVersion
        disposition = result.disposition
        rawAnswer = result.rawAnswer
        displayed = Display(summary: result.summary, citation: result.citation, finding: result.finding,
                            credit: result.credit, drills: result.assignments, optionalRepeat: result.optionalRepeat)
    }

    func save(in directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent(attemptID.uuidString + ".json"), options: .atomic)
    }
}

/// A slot belongs to this installation's first evaluation of one frozen case and reach.
enum CoachingEvaluation {
    #if os(iOS)
    static var directory: URL { URL.documentsDirectory.appendingPathComponent("CoachingEvidence") }
    #endif

    // A view can stop waiting for this task. The admitted synthetic attempt still owns its capture.
    @MainActor
    static func start(_ fixture: CoachingFixture, request: CoachReach, in directory: URL,
                      perform: @escaping @MainActor (CoachingSession) async -> (display: CheckedCoaching, capture: CoachingCapture?)?)
        throws -> Task<CheckedCoaching, Error>? {
        guard try reserve(fixture, request: request, in: directory) else { return nil }
        return Task {
            guard let result = await perform(CoachingSession(evaluationCase: fixture)), let capture = result.capture else {
                throw CocoaError(.fileWriteUnknown)
            }
            try capture.save(in: directory)
            return result.display
        }
    }

    // Only immutable records created by the synthetic evaluation path are eligible for replay.
    static func savedResponses(for fixture: CoachingFixture, in directory: URL) throws -> [CoachingCapture] {
        let files = FileManager.default
        guard files.fileExists(atPath: directory.path) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let captures = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> CoachingCapture? in
                let capture = try decoder.decode(CoachingCapture.self, from: Data(contentsOf: url))
                guard capture.schemaVersion == 1, url.deletingPathExtension().lastPathComponent == capture.attemptID.uuidString,
                      capture.caseID == fixture.rawValue else { return nil }
                return capture
            }
        return [.onDeviceOnly, .cloudThenOnDevice].compactMap { (reach: CoachReach) in
            let slot = captures.filter { $0.request == reach }
            guard slot.count == 1, let capture = slot.first, capture.inputReps == fixture.reps,
                  let answer = capture.rawAnswer, let json = capture.providerJSON,
                  (try? decoder.decode(CoachSelection.self, from: Data(json.utf8))) == answer,
                  let version = capture.modelVersion, let route = capture.actualRoute,
                  route == .onDevice ? version == "apple-foundation-models-system-language-model"
                                     : (reach.cloudAllowed && version.hasPrefix("gemini-")),
                  [.accepted, .rejected].contains(capture.disposition) else { return nil }
            return capture
        }
    }

    struct Rules: Codable, Equatable {
        let caseID: String
        let platform: String
        let reps: [RepSummary]
        let mostCommonFocus: RepSummary.Focus
        let latestMiss: String
    }

    static func recordRules(_ fixture: CoachingFixture, in directory: URL) throws -> Rules {
        #if targetEnvironment(simulator)
        let platform = "simulator"
        #elseif os(iOS)
        let platform = "iPhone"
        #else
        let platform = "host"
        #endif
        let folder = directory.appendingPathComponent("rules", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(fixture.rawValue + ".json")
        func existing() throws -> Rules {
            let record = try JSONDecoder().decode(Rules.self, from: Data(contentsOf: file))
            guard record.caseID == fixture.rawValue, record.reps == fixture.reps, record.platform == platform else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return record
        }
        if FileManager.default.fileExists(atPath: file.path) { return try existing() }
        let reps = fixture.reps
        guard let common = RepSummary.sessionFocus(reps) else { throw CocoaError(.fileReadCorruptFile) }
        let record = Rules(caseID: fixture.rawValue, platform: platform, reps: reps, mostCommonFocus: common,
                           latestMiss: RepSummary.latestScoredMiss(reps)?.rawValue ?? "optionalRepeat")
        do {
            try JSONEncoder().encode(record).write(to: file, options: .withoutOverwriting)
        } catch let error as CocoaError where error.code == .fileWriteFileExists {
            return try existing()
        }
        return record
    }

    private struct Slot: Decodable {
        let caseID: String
        let request: CoachReach
    }

    static func reserve(_ fixture: CoachingFixture, request: CoachReach, in directory: URL) throws -> Bool {
        guard request == .onDeviceOnly || request == .cloudThenOnDevice else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        for url in try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) where url.pathExtension == "json" {
            let slot = try JSONDecoder().decode(Slot.self, from: Data(contentsOf: url))
            if slot.caseID == fixture.rawValue && slot.request == request { return false }
        }
        let marker = directory.appendingPathComponent("INT-4181-v1-\(fixture.rawValue)-\(request.rawValue).reserved")
        // Atomic exclusive creation, including between two windows or two launches.
        do {
            try Data().write(to: marker, options: .withoutOverwriting)
        } catch let error as CocoaError where error.code == .fileWriteFileExists {
            return false
        }
        return true
    }
}
