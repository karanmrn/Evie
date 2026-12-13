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
    let route: String
    let firstMS: Int?
    let totalMS: Int
  }
  @MainActor static func main() async throws {
    let arguments = Array(CommandLine.arguments.dropFirst())
    let extended = arguments.contains("--extended")
    let routed = arguments.contains("--routed")
    let modelArguments = arguments.filter { !["--extended", "--routed"].contains($0) }
    guard modelArguments.count == 1 else { exit(2) }
    let model = modelArguments[0]
    var cases = [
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
    if extended {
      cases += [
        ("chain_math", "Calculate (18 × 7) − 26. Reply with the number only.", "100"),
        (
          "discount",
          "An $80 item is discounted by 25%. What is the sale price in dollars? Digits only.", "60"
        ),
        ("unit_convert", "Convert 2.5 kilometers to meters. Reply with the number only.", "2500"),
        (
          "count_list",
          "How many entries are listed: cedar, maple, birch, pine, ash? Reply with one digit.", "5"
        ),
        (
          "extract_email",
          "Extract the email address only: Contact: Mira Chen <mira.chen@example.test>; phone 555-0100.",
          "mira.chen@example.test"
        ),
        (
          "extract_second",
          "In the ordered list [red, green, blue, gold], return the second item only.", "green"
        ),
        (
          "ambiguous_time",
          "Alex meets Jordan after lunch. What exact time? If the text does not specify one, reply UNKNOWN.",
          "UNKNOWN"
        ),
        (
          "unknown_city",
          "A receipt says the shop is open 9–5 and sells bread. What city is it in? Reply UNKNOWN if absent.",
          "UNKNOWN"
        ),
        ("grade_true", "Grade the claim: 9 × 8 = 72. Reply only CORRECT or INCORRECT.", "CORRECT"),
        (
          "grade_false", "Grade the claim: 15 + 17 = 31. Reply only CORRECT or INCORRECT.",
          "INCORRECT"
        ),
        (
          "two_step",
          "Sam has 12 marbles, gets 9 more, then gives away 8. How many remain? Reply with the number only.",
          "13"
        ),
        (
          "packages",
          "There are 3 boxes with 8 pencils each and 5 extra pencils. How many pencils total? Digits only.",
          "29"
        ),
        ("ratio", "Simplify the ratio 4:6 to smallest whole numbers. Use format a:b only.", "2:3"),
        (
          "sort_words",
          "Sort these words alphabetically and return comma-separated words only: cobalt, amber, blue.",
          "amber,blue,cobalt"
        ),
        (
          "count_vowels",
          "Count the letters a, e, i, o, u in the word 'matrix'. Reply with the number only.", "2"
        ),
        (
          "deduction", "All blips are green. Nori is a blip. Is Nori green? Reply YES or NO only.",
          "YES"
        ),
        (
          "extract_id",
          "Return the id value only from this JSON: {\"id\":\"Q7-19\",\"status\":\"open\"}.",
          "Q7-19"
        ),
        ("compare", "Which is larger, 0.7 or 0.65? Reply with the decimal only.", "0.7"),
      ]
    }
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
        c.submit(prompt, useCalculator: routed)
        let immediate = c.job == nil
        var first: Int? = immediate ? elapsed() : nil
        let sub = c.$reply.dropFirst().sink { text in
          if first == nil && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            first = elapsed()
          }
        }
        await c.job?.value
        sub.cancel()
        let trial = Trial(
          model: routed ? "Evie + " + model : model, round: round, id: id, prompt: prompt,
          expected: expected, answer: c.reply,
          route: immediate ? "local" : "provider", firstMS: first, totalMS: elapsed())
        print(String(decoding: try JSONEncoder().encode(trial), as: UTF8.self))
      }
    }
    c.halt()
  }
}
