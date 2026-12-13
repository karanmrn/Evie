import Foundation

// Synthetic history only. Run manually with a trusted, already loaded LM Studio model.
@main struct Continuity {
  static func main() async throws {
    guard CommandLine.arguments.count == 2 else { fatalError("Supply a local model key") }
    let model = CommandLine.arguments[1]
    let filler = String(
      repeating: "The rehearsal includes a short introduction and a full equipment check. ",
      count: 20)
    let distraction = ChatTurn(question: "What should the rehearsal include?", answer: filler)
    let gap = Array(repeating: distraction, count: 5)
    let start = ChatTurn(question: "Our Atlas project codename is LUNOR.", answer: "Noted.")
    let change = ChatTurn(
      question: "Correction: Atlas now uses the codename VELIN.", answer: "Understood.")
    let name =
      "What is the current Atlas codename? Reply with only the codename, or UNKNOWN if missing."
    let cases: [(String, [ChatTurn], String, String)] = [
      ("recent", [start], name, "LUNOR"),
      ("distant", [start] + gap, name, "LUNOR"),
      ("correction", [start, change] + gap, name, "VELIN"),
      ("latest", [start] + gap + [change], name, "VELIN"),
      (
        "tail", [ChatTurn(question: "Choose a label.", answer: filler + " Final label: KETRA.")],
        "What final label did you choose? Reply with only the label, or UNKNOWN if missing.",
        "KETRA"
      ),
      (
        "unicode",
        [
          ChatTurn(
            question: "The venue code is ZORAN.", answer: String(repeating: "🌊", count: 1400))
        ],
        "What venue code did I give? Reply with only the code, or UNKNOWN if missing.", "ZORAN"
      ),
      (
        "recent-middle",
        gap + [
          ChatTurn(
            question: "Describe the equipment check.",
            answer: String(filler.prefix(530)) + " Equipment code: SAREL. "
              + String(filler.suffix(520)))
        ],
        "What is the equipment code? Reply with only the code, or UNKNOWN if missing.", "SAREL"
      ),
      ("outside", [start] + Array(repeating: distraction, count: 8), name, "UNKNOWN"),
    ]
    for trial in 1...3 {
      for (id, turns, question, expected) in cases {
        let input = ChatTurn.prompt(question, turns: turns)
        let before = ContinuousClock.now
        let answer = try await LMStudio.ask(input, model: model, typed: true)
        let result = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        print(
          trial, id, result == expected ? "pass" : "miss", input.utf8.count,
          before.duration(to: .now), result.debugDescription)
      }
    }
  }
}
