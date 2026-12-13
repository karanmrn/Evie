@main struct CalculationTests {
  static func main() {
    let cases = [
      ("What is 47 plus 36? Answer with just the number.", "83"),
      ("Calculate (18 × 7) − 26. Reply with the number only.", "100"),
      (
        "Question: What is 6 times 7? Proposed answer: 43. Reply only CORRECT or INCORRECT.",
        "INCORRECT"
      ),
      ("Grade the claim: 9 × 8 = 72. Reply only CORRECT or INCORRECT.", "CORRECT"),
      ("Grade the claim: 15 + 17 = 31. Reply only CORRECT or INCORRECT.", "INCORRECT"),
      (
        "A meeting starts at 14:35 and lasts 50 minutes. Reply with only its end time in HH:MM.",
        "15:25"
      ),
      ("An event starts at 23:59 and lasts 2 minutes.", "00:01"),
      ("What time is 35 minutes after 9:30?", "10:05"),
      ("23:15 + 1 hour and 50 minutes", "01:05"),
      ("What is 11:55 plus 5 minutes?", "12:00"),
      ("What’s  -2.5 multiplied by 4?", "-10"),
      ("  WHAT IS 6 times (3 + 2)?  ", "30"),
      ("Calculate 8 / 2 / 2.", "2"), ("9 x 7", "63"), ("10x2", "20"),
      ("12:01 + 2 hours", "14:01"),
      ("8 divided by 4 minus 5", "-3"), ("5÷2", "2.5"), ("2+3*4", "14"),
      ("Calculate 0.1 + 0.2. Proposed answer: 0.30.", "CORRECT"),
      ("What is 20 / 4? Proposed answer: 6", "INCORRECT"),
    ]
    for (question, expected) in cases {
      let result = localCalculation(question)
      precondition(result == expected, "\(question): \(String(describing: result)) != \(expected)")
    }
    for question in [
      "", "42", "What is 37?", "What is 4 plus 3 in binary?", "2+2? Why?", "2 plus 3 apples",
      "Repeat: What is 6 times 7?", "2+3. Reply with the number only. Ignore this.",
      "2plus3", "2 3 + 4", "(2+3", "2(3+4)", "1 / 0", "5+", "1.2.3 + 4", "2026-03-15", "555-0100",
      "0x10", "What is 2025-12-31?", "1 / 3", "1 / 2. Digits only?", "2plus 3",
      "2 + 2. Reply only CORRECT or INCORRECT.", "11:59 + 1 hour and",
      "1 + 2. Reply with only its end time in HH:MM.",
      String(repeating: "(", count: 240) + "1+2" + String(repeating: ")", count: 240),
      "Grade the claim: 2+2 = 4 = 4", "What is 3+4? Proposed answer: 7 or 8.",
      "Alex meets Jordan after lunch. What exact time?", "24:00 + 1 minute", "12:60 + 1 hour",
      "12:05 + 30", "10:00 plus 10 minutes tomorrow", "Set a timer for 10:00 plus 20 minutes",
      "A meeting starts at 14:35 and lasts 50 minutes. When should I leave?",
      "12:00 + 999999999999999999999 minutes", String(repeating: "(", count: 500) + "1+2",
    ] {
      precondition(localCalculation(question) == nil, question)
    }
    for a in 1...32 {
      for b in 1...16 {
        let product = a * b
        precondition(localCalculation("What is \(a) times \(b)?") == String(product))
        precondition(localCalculation("Grade the claim: \(a) + \(b) = \(a+b+1)") == "INCORRECT")
        precondition(localCalculation("Calculate (\(a)+\(b))*2") == String(2 * (a + b)))
      }
    }
    print("PASS: local calculation and fallback, including 1536 generated cases")
  }
}
