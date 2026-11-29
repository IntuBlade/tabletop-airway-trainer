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
        return (display, caseID.map { CoachingCapture(caseID: $0, request: request, result: display, providerJSON: rawJSON) })
    }
}

/// One immutable event for a bundled case. Each attempt gets its own JSON file.
struct CoachingCapture: Encodable {
    struct Display: Encodable {
        struct Drill: Encodable {
            let focus: RepSummary.Focus
            let title: String
            let instruction: String
        }
        let summary: String
        let citation: String
        let finding: String
        let credit: String
        let drills: [Drill]
        let optionalRepeat: Bool
    }

    let schemaVersion = 1
    let attemptID = UUID()
    let recordedAt = Date()
    let caseID: String
    let request: CoachReach
    let actualRoute: CoachRoute?
    let modelVersion: String?
    let disposition: CheckedCoaching.Disposition
    let rawAnswer: CoachSelection?
    let providerJSON: String?
    let displayed: Display

    fileprivate init(caseID: String, request: CoachReach, result: CheckedCoaching, providerJSON: String?) {
        self.providerJSON = providerJSON
        self.caseID = caseID
        self.request = request
        actualRoute = result.actualRoute
        modelVersion = result.modelVersion
        disposition = result.disposition
        rawAnswer = result.rawAnswer
        displayed = Display(summary: result.summary, citation: result.citation, finding: result.finding,
                            credit: result.credit, drills: result.drills.map {
            Display.Drill(focus: $0, title: result.title(for: $0), instruction: result.instruction(for: $0))
        }, optionalRepeat: result.optionalRepeat)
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
