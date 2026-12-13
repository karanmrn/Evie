import Foundation

// Run: swiftc -O Core.swift Tests/RelatedPerf.swift -o /tmp/evie-related && /tmp/evie-related
@main struct RelatedPerf {
  typealias Distance = (String, String) -> Double
  typealias Search = (String, [Note], Date, Calendar, Distance) -> [UUID]

  // Frozen baseline: only the tokenization helper is inlined here.
  static func reference(
    _ query: String, _ notes: [Note], now: Date, calendar: Calendar, distance: Distance
  ) -> [UUID] {
    func words(_ text: String) -> [String] {
      text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
    guard let parsed = parseRecallQuery(query, now: now, calendar: calendar),
      (1...4).contains(parsed.terms.count)
    else { return [] }
    let keys = Set(parsed.terms)
    var scores: [(UUID, Double)] = []
    for note in notes.lazy.filter({ parsed.window?.contains($0.date) ?? true }).prefix(250) {
      if Task.isCancelled { return [] }
      let tokens = Set(words(String(note.text.prefix(1200))))
      let missing = keys.subtracting(tokens)
      guard !missing.isEmpty else { continue }
      if note.text.count > 1200 && keys.isSubset(of: words(note.text)) { continue }
      var worst = 0.0
      for key in missing {
        guard key.count >= 3, key.allSatisfy(\.isLetter) else {
          worst = .infinity
          break
        }
        var best = Double.infinity
        for word in tokens where word.count >= 3 && word.allSatisfy(\.isLetter) {
          best = min(best, distance(key, word))
        }
        worst = max(worst, best)
        if worst > 0.96 { break }
      }
      if worst <= 0.96 { scores.append((note.id, worst)) }
    }
    return scores.sorted { $0.1 < $1.1 }.prefix(5).map(\.0)
  }

  static func main() async {
    let now = Date(timeIntervalSince1970: 1_735_732_800)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    func note(_ text: String, daysAgo: Int = 0) -> Note {
      Note(
        id: UUID(), date: now.addingTimeInterval(Double(-daysAgo) * 86_400), app: nil, text: text)
    }
    let long = String(repeating: "fleet engine café λογαριασμός ", count: 70)
    let head = [
      note("vehicle café"), note(long + "vehicle café"), note(long),
      note("fleet cafe\u{301}", daysAgo: 1), note("fleet engine", daysAgo: 1),
      note("carriage café"), note("wagon café"), note("42 fleet"), note("unknown"),
    ]
    let vocabulary = "engine road fleet wheel axle diesel petrol garage motor fuel café".split(
      separator: " ")
    let notes =
      head
      + (0..<300).map { i in
        note(
          vocabulary[(i % vocabulary.count)...].joined(separator: " "),
          daysAgo: i.isMultiple(of: 3) ? 1 : 0)
      }
    let queries = [
      "vehicle café", "vehicle yesterday", "vehicle vehicle", "vehicle today", "vehicle 42",
      "today", "a b c d e f", "vehicle 999999999 days ago", "vehicle unavailable",
    ]
    func distance(_ key: String, _ word: String) -> Double {
      if key == "vehicle" {
        switch word {
        case "wagon": return 0.96
        case "fleet", "carriage": return 0.43
        default: break
        }
      }
      return .infinity
    }
    let baseline: Search = reference
    let optimized: Search = relatedNotes
    for query in queries {
      let expected = baseline(query, notes, now, calendar, distance)
      precondition(optimized(query, notes, now, calendar, distance) == expected, query)
    }
    precondition(
      optimized("vehicle café", notes, now, calendar, distance).prefix(4) == [
        head[2].id, head[3].id, head[5].id, notes[9].id,
      ])
    let capped = Array(repeating: note("unknown"), count: 250) + [note("wagon")]
    precondition(optimized("vehicle", capped, now, calendar, distance).isEmpty)
    let wagon = note("wagon")
    precondition(optimized("vehicle", [wagon], now, calendar, distance) == [wagon.id])
    let outsideWindow = Array(repeating: note("unknown", daysAgo: 1), count: 250)
    precondition(
      optimized("vehicle today", outsideWindow + [wagon], now, calendar, distance) == [wagon.id])

    let spellings = [note("café"), note("cafe\u{301}")]
    precondition(
      optimized("vehicle", spellings, now, calendar) { _, word in
        word.utf8.count == 5 ? 0.4 : .infinity
      } == [spellings[0].id])

    let unique = (0..<600).map { i in
      "word" + String(UnicodeScalar(97 + i / 26)!) + String(UnicodeScalar(97 + i % 26)!)
    }
    let fill = stride(from: 0, to: unique.count, by: 100).map {
      note(unique[$0..<($0 + 100)].joined(separator: " "))
    }
    let overflow = note("overflow")
    var overflowCalls = 0
    let overflowMatches = optimized("vehicle", fill + [overflow, overflow], now, calendar) {
      _, word in
      guard word == "overflow" else { return .infinity }
      overflowCalls += 1
      return 0.43
    }
    precondition(overflowMatches == [overflow.id, overflow.id] && overflowCalls == 2)
    precondition(optimized("vehicle", [overflow], now, calendar) { _, _ in .infinity }.isEmpty)

    let cancelled = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return relatedNotes("vehicle", notes) { _, _ in
        preconditionFailure("A cancelled search must not perform a lookup")
      }
    }
    let cancelledResults = await cancelled.value
    precondition(cancelledResults.isEmpty)
    let interrupted = Task {
      relatedNotes("vehicle", [head[6]]) { _, _ in
        withUnsafeCurrentTask { $0?.cancel() }
        return 0.43
      }
    }
    let interruptedResults = await interrupted.value
    precondition(interruptedResults.isEmpty)
    print("PASS: ordered parity, date and scan limits, Unicode, bounded cache and cancellation")

    // Synthetic vectors model lookup/scoring work without loading an embedding or any notes.
    let terms =
      vocabulary.map(String.init) + [
        "vehicle", "wagon", "carriage", "λογαριασμός", "unknown",
      ]
    let vectors = Dictionary(
      uniqueKeysWithValues: terms.enumerated().map { index, word in
        (word, (0..<512).map { Double((index * 23 + $0 * 41) % 127) / 127 })
      })
    func vectorDistance(_ key: String, _ word: String) -> Double {
      guard let lhs = vectors[key], let rhs = vectors[word] else { return .infinity }
      var squared = 0.0
      for i in lhs.indices {
        let delta = lhs[i] - rhs[i]
        squared += delta * delta
      }
      return (squared / Double(lhs.count)).squareRoot()
    }
    func measure(_ search: Search) -> (ms: Double, calls: Int, ids: [[UUID]]) {
      var calls = 0
      let start = ContinuousClock.now
      let ids = ["vehicle café", "vehicle yesterday", "vehicle vehicle"].map { query in
        search(query, notes, now, calendar) { key, word in
          calls += 1
          return vectorDistance(key, word)
        }
      }
      let elapsed = start.duration(to: .now).components
      return (Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15, calls, ids)
    }
    _ = measure(baseline)
    _ = measure(optimized)
    var before: [Double] = []
    var after: [Double] = []
    for trial in 0..<5 {
      let first = measure(trial.isMultiple(of: 2) ? baseline : optimized)
      let second = measure(trial.isMultiple(of: 2) ? optimized : baseline)
      let old = trial.isMultiple(of: 2) ? first : second
      let new = trial.isMultiple(of: 2) ? second : first
      precondition(old.ids == new.ids && new.calls < old.calls / 10)
      before.append(old.ms)
      after.append(new.ms)
      print(
        String(
          format: "Trial %d: %.3f → %.3f ms; %d → %d lookups", trial + 1, old.ms, new.ms,
          old.calls, new.calls))
    }
    print(String(format: "Median: %.3f → %.3f ms", before.sorted()[2], after.sorted()[2]))
  }
}
