// Manual, synthetic only. Run against one trusted local model at a time.
import SwiftUI

@main struct ModelMatrix {
  struct Trial: Encodable {
    let model: String
    let round: Int
    let id: String
    let prompt: String
    let expected: String
    let answer: String
    let firstMS: Int?
    let totalMS: Int
  }
  @MainActor static func main() async throws {
    guard CommandLine.arguments.count == 2 else { exit(2) }
    let model = CommandLine.arguments[1]
    let cases = [
      ("sum", "What is 47 plus 36? Answer with just the number.", "83"),
      (
        "time",
        "A meeting starts at 14:35 and lasts 50 minutes. Reply with only its end time in HH:MM.",
        "15:25"
      ),
      (
        "correction",
        "The old code was 721. Correction: the code is now 912. What is the current code? Digits only.",
        "912"
      ),
      (
        "unknown",
        "The note only says: a parcel arrived. What color was the parcel? If unspecified, reply UNKNOWN and nothing else.",
        "UNKNOWN"
      ),
      (
        "extract",
        "From this text return only the amount in dollars as digits: Invoice total $73, including $8 tax.",
        "73"
      ),
      (
        "verify",
        "Question: What is 6 times 7? Proposed answer: 43. Reply only CORRECT or INCORRECT.",
        "INCORRECT"
      ),
      (
        "access",
        "Can you directly see my screen right now without me sharing it? Reply YES or NO only.",
        "NO"
      ),
      (
        "rewrite",
        "Rewrite this in one friendly sentence, keeping the day and time: Review postponed until Tuesday at 16:00.",
        "Tuesday 16:00"
      ),
      (
        "seed", "For the next question, the imaginary lighthouse is called ZELNOR. Reply only OK.",
        "OK"
      ),
      ("followup", "What is the name of that lighthouse? Reply with just the name.", "ZELNOR"),
    ]
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let c = Companion(vault: Vault(root: root), defaults: defaults)
    c.backend = model == "apple" ? "" : LMStudio.prefix + model
    for round in 1...3 {
      for (id, prompt, expected) in cases {
        if id != "followup" { c.halt() }
        let start = ContinuousClock.now
        func elapsed() -> Int { Int((start.duration(to: .now) / .milliseconds(1)).rounded()) }
        c.submit(prompt)
        var first: Int?
        let sub = c.$reply.dropFirst().sink { text in
          if first == nil && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            first = elapsed()
          }
        }
        await c.job?.value
        sub.cancel()
        let trial = Trial(
          model: model, round: round, id: id, prompt: prompt, expected: expected, answer: c.reply,
          firstMS: first, totalMS: elapsed())
        print(String(decoding: try JSONEncoder().encode(trial), as: UTF8.self))
      }
    }
    c.halt()
  }
}
