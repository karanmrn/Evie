import Foundation

// Manual local probe; no microphone, stored conversations or text output.
@main
struct FirstText {
  @MainActor static func main() async throws {
    guard CommandLine.arguments.count == 2 else {
      print("Supply one installed LM Studio model key.")
      throw CocoaError(.fileReadInvalidFileName)
    }
    let start = ContinuousClock.now
    var first: Duration?
    var updates = 0
    let result = try await LMStudio.ask(
      "Explain how rain forms in eight numbered steps of about 15 words each.",
      model: CommandLine.arguments[1]
    ) { partial in
      if first == nil && !partial.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        first = start.duration(to: .now)
      }
      updates += 1
    }
    let total = start.duration(to: .now)
    guard let first, first < total, !result.isEmpty else {
      throw LMStudio.Problem.empty
    }
    print("First visible delta:", first, "Completion:", total, "Updates:", updates)
  }
}
