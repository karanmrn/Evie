import Foundation

/// Providers publish cumulative snapshots. Never replay a spoken prefix on revision.
struct SentenceQueue {
  private var spoken = ""
  mutating func consume(_ snapshot: String, final: Bool) -> [String] {
    let text = snapshot.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.hasPrefix(spoken) else { return [] }
    let rest = text.dropFirst(spoken.count)
    var result: [String] = []
    var start = rest.startIndex
    for i in rest.indices where ".?!".contains(rest[i]) {
      let end = rest.index(after: i)
      guard end < rest.endIndex, rest[end].isWhitespace else { continue }
      let sentence = rest[start..<end].trimmingCharacters(in: .whitespacesAndNewlines)
      let word = sentence.lowercased().split(whereSeparator: { $0.isWhitespace }).last ?? ""
      if rest[i] == "."
        && (word.count <= 2 || ["dr.", "mr.", "ms.", "mrs.", "e.g.", "i.e."].contains(word)
          || Int(word.dropLast()) != nil)
      {
        continue
      }
      result.append(sentence)
      start = end
    }
    if final {
      let tail = rest[start...].trimmingCharacters(in: .whitespacesAndNewlines)
      if !tail.isEmpty { result.append(tail) }
      spoken = text
    } else if !result.isEmpty {
      spoken = String(text[..<start])
    }
    return result
  }
}

struct Note: Identifiable, Equatable {
  let id: UUID
  let date: Date
  let app: String?
  let text: String
}

struct Vault {
  let root: URL
  func path(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString + ".md") }
  func save(_ text: String, app: String?, date: Date = Date()) throws -> Note {
    try FileManager.default.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let note = Note(id: UUID(), date: date, app: app, text: text)
    let md = "# Evie · \(ISO8601DateFormatter().string(from: date))\nApp: \(app ?? "-")\n\n\(text)"
    try Data(md.utf8).write(to: path(note.id), options: .withoutOverwriting)
    return note
  }
  func load() throws -> [Note] {
    let fm = FileManager.default
    guard fm.fileExists(atPath: root.path) else { return [] }
    let files = try fm.contentsOfDirectory(
      at: root, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
    return try files.compactMap { url -> Note? in
      guard url.pathExtension == "md",
        let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent)
      else { return nil }
      let props = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
      guard props.isRegularFile == true, props.isSymbolicLink != true else { return nil }
      let lines = try String(contentsOf: url, encoding: .utf8).split(
        separator: "\n", maxSplits: 3, omittingEmptySubsequences: false
      ).map(String.init)
      guard lines.count == 4, lines[0].hasPrefix("# Evie · "),
        let date = ISO8601DateFormatter().date(from: String(lines[0].dropFirst(9))),
        lines[1].hasPrefix("App: ")
      else { throw CocoaError(.fileReadCorruptFile) }
      let app = String(lines[1].dropFirst(5))
      let muted = fm.fileExists(atPath: url.appendingPathExtension("muted").path)
      return Note(id: id, date: date, app: muted || app == "-" ? nil : app, text: lines[3])
    }.sorted { $0.date > $1.date }
  }
  func dismiss(_ note: Note) throws {
    try Data().write(to: path(note.id).appendingPathExtension("muted"), options: .atomic)
  }
  func delete(_ note: Note) throws {
    try FileManager.default.removeItem(at: path(note.id))
    try? FileManager.default.removeItem(at: path(note.id).appendingPathExtension("muted"))
  }
}
func search(_ query: String, _ notes: [Note]) -> [Note] {
  search(query, notes, now: Date())
}

/// Shared lexical/semantic recall constraints. `window` includes its start, not its end.
struct RecallQuery: Equatable {
  let terms: [String]
  let window: Range<Date>?
}

private func recallWords(_ text: String) -> [String] {
  text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
}

/// Pure parser; callers supply the clock and calendar. Nil means an invalid date constraint.
/// Relative date phrases are recognized at the end of the query, ignoring punctuation.
func parseRecallQuery(_ query: String, now: Date, calendar: Calendar = .current) -> RecallQuery? {
  let stop = Set(
    "what did we decide about the a for and why was our on do you remember recall".split(
      separator: " "
    ).map(String.init))
  var terms = recallWords(query)
  var window: Range<Date>?
  let numbers = recallWords("zero one two three four five six seven eight nine ten eleven twelve")
  func period(_ component: Calendar.Component, offset: Int) -> Range<Date>? {
    guard let target = calendar.date(byAdding: component, value: offset, to: now),
      let interval = calendar.dateInterval(of: component, for: target)
    else { return nil }
    return interval.start..<interval.end
  }
  if let last = terms.last, ["today", "yesterday"].contains(last) {
    guard let exact = period(.day, offset: last == "today" ? 0 : -1) else { return nil }
    window = exact
    terms.removeLast()
  } else if terms.count >= 2, terms[terms.count - 2] == "last",
    let last = terms.last, ["week", "month"].contains(last)
  {
    // Calendar weeks respect firstWeekday and minimumDaysInFirstWeek.
    guard let exact = period(last == "week" ? .weekOfYear : .month, offset: -1)
    else { return nil }
    window = exact
    terms.removeLast(2)
  } else if terms.count >= 3, terms.last == "ago",
    ["day", "days"].contains(terms[terms.count - 2])
  {
    let count = terms[terms.count - 3]
    guard let days = Int(count) ?? numbers.firstIndex(of: count), (0...365000).contains(days),
      let exact = period(.day, offset: -days)
    else { return nil }
    window = exact
    terms.removeLast(3)
  } else if terms.count >= 3, terms.last == "ago",
    ["month", "months"].contains(terms[terms.count - 2])
  {
    let count = terms[terms.count - 3]
    // Center on the calendar anniversary (e.g. August 31 -> February 29), not 30-day months.
    guard let months = Int(count) ?? numbers.firstIndex(of: count), (1...1200).contains(months),
      let target = calendar.date(byAdding: .month, value: -months, to: now),
      let start = calendar.date(byAdding: .day, value: -15, to: calendar.startOfDay(for: target)),
      let end = calendar.date(byAdding: .day, value: 16, to: calendar.startOfDay(for: target))
    else { return nil }
    window = start..<end
    terms.removeLast(3)
    if let modifier = terms.last, ["around", "roughly", "approximately"].contains(modifier) {
      terms.removeLast()
    }
  }

  return RecallQuery(terms: terms.filter { !stop.contains($0) }, window: window)
}

func search(_ query: String, _ notes: [Note], now: Date, calendar: Calendar = .current) -> [Note] {
  guard let parsed = parseRecallQuery(query, now: now, calendar: calendar) else { return [] }
  return exactMatches(parsed, notes)
}

func exactMatches(_ parsed: RecallQuery, _ notes: [Note]) -> [Note] {
  let keys = Set(parsed.terms)
  return notes.filter { note in
    if let window = parsed.window, !window.contains(note.date) { return false }
    return keys.isEmpty || keys.isSubset(of: recallWords(note.text))
  }.sorted { $0.date > $1.date }
}
// Suggestions only: exact search, app hints and model context never use these IDs.
func relatedNotes(
  _ query: String, _ notes: [Note], now: Date = Date(), calendar: Calendar = .current,
  distance: (String, String) -> Double
) -> [UUID] {
  guard let parsed = parseRecallQuery(query, now: now, calendar: calendar),
    (1...4).contains(parsed.terms.count)
  else { return [] }
  let keys = Set(parsed.terms)
  var scores: [(UUID, Double)] = []
  for note in notes.lazy.filter({ parsed.window?.contains($0.date) ?? true }).prefix(250) {
    if Task.isCancelled { return [] }
    let words = Set(recallWords(String(note.text.prefix(1200))))
    let missing = keys.subtracting(words)
    guard !missing.isEmpty else { continue }
    if note.text.count > 1200 && keys.isSubset(of: recallWords(note.text)) { continue }
    var worst = 0.0
    for key in missing {
      guard key.count >= 3, key.allSatisfy(\.isLetter) else {
        worst = .infinity
        break
      }
      var best = Double.infinity
      for word in words where word.count >= 3 && word.allSatisfy(\.isLetter) {
        best = min(best, distance(key, word))
      }
      worst = max(worst, best)
      if worst > 0.96 { break }
    }
    if worst <= 0.96 { scores.append((note.id, worst)) }
  }
  return scores.sorted { $0.1 < $1.1 }.prefix(5).map(\.0)
}
func hint(_ app: String, _ notes: [Note], _ now: Date) -> Note? {
  notes.first { $0.app == app && now.timeIntervalSince($0.date) >= 90 * 86400 }
}
func address(_ phrase: String) -> String? {
  guard
    let prefix = phrase.range(
      of: #"^(?:evie|(?:hey|hello|ok(?:ay)?)[ ,]+(?:evie|eevee|e[ .]*v))\b[ ,.!?:…–—-]*"#,
      options: [.regularExpression, .caseInsensitive])
  else { return nil }
  return String(phrase[prefix.upperBound...])
}

func wakeHints(focused: Bool) -> [String] {
  focused ? ["Hey Evie"] : ["Hey Evie", "Evie", "Okay Evie"]
}

func addressedToSiri(_ text: String) -> Bool {
  text.range(
    of: #"^(?:(?:hey|hello|ok(?:ay)?|hi)[\s,.:!?-]+)?siri\b"#,
    options: [.regularExpression, .caseInsensitive]) != nil
}

func voiceTurn(_ phrase: String, match: String?, armed: Bool) -> String? {
  guard !phrase.isEmpty, !addressedToSiri(phrase) else { return nil }
  return match ?? (armed ? phrase : nil)
}

// Only use alternate transcripts for an isolated greeting, never to infer a command.
func wakeCommand(_ candidates: [String], previousGreeting: Bool = false) -> String? {
  guard let first = candidates.first else { return nil }
  if let command = address(first) { return command }
  let words = first.lowercased().split { !$0.isLetter }
  guard words.first == "hey",
    candidates.dropFirst().prefix(2).contains(where: { address($0) == "" })
  else { return nil }
  // Don't interpret another assistant's name as a wake. Apple sometimes
  // revises a matched partial to just “Hey” while keeping the name in second place.
  if words.count == 1 && previousGreeting { return "" }
  guard words.count == 2, ["ivy", "eve", "evy", "evey"].contains(words[1]) else { return nil }
  return ""
}
