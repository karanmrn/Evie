import Foundation

// swiftc -O Core.swift Tests/IndexBench.swift -o /tmp/evie-index && /tmp/evie-index
@main struct IndexBench {
  static func main() {
    let day = Date(timeIntervalSince1970: 1_735_689_600)
    let start = day.addingTimeInterval(-86_400)
    let yesterday = start..<day
    func note(_ text: String, at date: Date, id: UUID = UUID(), app: String? = nil) -> Note {
      Note(id: id, date: date, app: app, text: text)
    }
    let longWord = String(repeating: "é", count: 20_000)
    let first = note("CAFÉ, Atlas! 42", at: day)
    let second = note("cafe\u{301} Atlas", at: day)
    let third = note("atlas 42", at: start)
    let oversized = note("\(longWord) atlas", at: start)
    let original = [third, first, second, oversized]
    let queries = [
      RecallQuery(terms: ["atlas"], window: nil),
      RecallQuery(terms: ["café", "atlas", "atlas"], window: nil),
      RecallQuery(terms: ["atlas", "42"], window: yesterday),
      RecallQuery(terms: [], window: yesterday),
      RecallQuery(terms: [], window: nil),
      RecallQuery(terms: ["missing"], window: nil),
      RecallQuery(terms: ["ATLAS"], window: nil),
      RecallQuery(terms: [longWord], window: nil),
    ]
    for budget in [0, 320, 4 * 1024 * 1024] {
      var index = ExactIndex(byteBudget: budget)
      let edited = note("CAFÉ, Delta! 42", at: start, id: first.id, app: "Synthetic")
      let moved = note(second.text, at: start, id: second.id, app: "Synthetic")
      let empty = note("", at: day, id: second.id)
      for notes in [
        original, original, [second, first, third, oversized], [edited, moved, oversized],
        [first, edited, first, moved], [empty], [], [first],
      ] {
        for (i, query) in queries.enumerated() {
          precondition(
            index.matches(query, notes: notes) == exactMatches(query, notes),
            "Parity failed for query \(i) with budget \(budget)")
          precondition(index.cachedBytes <= budget)
          if notes.isEmpty { precondition(index.cachedBytes == 0) }
        }
      }
    }
    print("PASS: ordered parity across queries, edits, deletes, duplicate IDs, and budget overflow")

    let body = String(repeating: "Synthetic route plan supplies timing and venue. ", count: 10)
    let notes = (0..<2_000).map { i in
      note("\(body) District\(i % 200) Item\(i) Café", at: start.addingTimeInterval(Double(i)))
    }
    let workload = (0..<40).map { i in
      RecallQuery(terms: ["district\(i)", "café"], window: i.isMultiple(of: 2) ? yesterday : nil)
    }
    func measure(_ search: (RecallQuery) -> [Note]) -> (ms: Double, results: [[Note]]) {
      let start = ContinuousClock.now
      let results = workload.map(search)
      let elapsed = start.duration(to: .now).components
      return (Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15, results)
    }
    let baseline = measure { exactMatches($0, notes) }
    var index = ExactIndex()
    let startBuild = ContinuousClock.now
    let firstResult = index.matches(workload[0], notes: notes)
    let cold = startBuild.duration(to: .now).components
    let warm = measure { index.matches($0, notes: notes) }
    precondition(firstResult == baseline.results[0] && warm.results == baseline.results)
    precondition(index.cachedBytes > 0)
    index.prune([])
    precondition(index.cachedBytes == 0)
    let format =
      "2,000 notes / 40 distinct queries: scan %.2f ms, warm index %.2f ms (%.1fx), "
      + "cold first query %.2f ms"
    print(
      String(
        format: format, baseline.ms, warm.ms, baseline.ms / warm.ms,
        Double(cold.seconds) * 1_000 + Double(cold.attoseconds) / 1e15))
  }
}
