// Local freeze exporter. Only the worksheet generator consumes inputs.json.
import Foundation

struct CaseInput: Encodable {
    let letter: String
    let promptID: String
    let reps: [RepSummary]
    let sessionFacts: String
}

struct Inputs: Encodable {
    let version: String
    let pogoBands: [String: String]
    let cases: [CaseInput]
}

struct RuleOutput: Encodable {
    let letter: String
    let promptID: String
    let mostCommonFocus: RepSummary.Focus
    let latestMiss: String
}

let labels = ["A", "B", "C", "D"]
precondition(labels.count == CoachingFixture.allCases.count)
let cases = zip(labels, CoachingFixture.allCases).map { letter, fixture in
    let reps = fixture.reps
    return CaseInput(letter: letter, promptID: fixture.rawValue, reps: reps, sessionFacts: RepSummary.sessionFacts(reps))
}
let inputs = Inputs(version: "INT-4181-v1",
                    pogoBands: Dictionary(uniqueKeysWithValues: Opening.allCases.map { ($0.rawValue, $0.band) }),
                    cases: cases)
let outputs = cases.map { item in
    RuleOutput(letter: item.letter, promptID: item.promptID,
               mostCommonFocus: RepSummary.sessionFocus(item.reps)!,
               latestMiss: RepSummary.latestScoredMiss(item.reps)?.rawValue ?? "optionalRepeat")
}

let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]

func write(_ value: some Encodable, to filename: String) throws {
    var data = try encoder.encode(value)
    data.append(0x0a)
    try data.write(to: destination.appendingPathComponent(filename), options: .atomic)
}

try write(inputs, to: "inputs.json")
try write(outputs, to: "rule-outputs.json")
