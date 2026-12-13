import Foundation
// Manual only. Synthetic cases; never read the user's vault.
import FoundationModels

@main struct GroundedMatrix {
  struct Fixture: Decodable {
    struct Entry: Decodable { let date, text: String }
    let id, question: String
    let notes: [Entry]
    let required, forbidden: [String]
    let citation: Int
  }
  static func main() async throws {
    guard CommandLine.arguments.count == 2 else { exit(2) }
    let model = CommandLine.arguments[1]
    let cases = try JSONDecoder().decode(
      [Fixture].self, from: Data(contentsOf: URL(fileURLWithPath: "Tests/grounded_cases.json")))
    let dates = ISO8601DateFormatter()
    var pass = 0
    for round in 1...3 {
      for f in cases {
        let notes = f.notes.map {
          Note(id: UUID(), date: dates.date(from: $0.date + "T12:00:00Z")!, app: nil, text: $0.text)
        }
        let request = Grounding(question: f.question, notes: notes)!
        let raw: String
        if model == "apple" {
          raw = try await LanguageModelSession().respond(to: request.prompt).content
        } else {
          raw = try await LMStudio.ask(request.prompt, model: model)
        }
        let accepted = request.validated(raw) != nil
        let enough =
          f.citation == 0
          ? raw.trimmingCharacters(in: .whitespacesAndNewlines) == "INSUFFICIENT_EVIDENCE"
          : raw.contains("[\(f.citation)]")
            && f.required.allSatisfy { raw.localizedCaseInsensitiveContains($0) }
        let ok =
          accepted && enough && !f.forbidden.contains { raw.localizedCaseInsensitiveContains($0) }
        if ok { pass += 1 }
        print(round, f.id, ok ? "pass" : accepted ? "content" : "citation")
      }
    }
    print(pass, "/", cases.count * 3)
  }
}
