import Darwin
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
  var factRevision: Int? = nil
}

struct FactProposal: Identifiable {
  let id = UUID()
  let key: String
  let value: String
  let previous: Note?

  static func current(_ key: String, in notes: [Note]) -> Note? {
    notes.filter { note in
      guard note.factRevision != nil, let end = note.text.range(of: " = ") else { return false }
      return note.text[..<end.lowerBound].lowercased() == key.lowercased()
    }.max { ($0.factRevision ?? 0) < ($1.factRevision ?? 0) }
  }
}

// Recognize complete statements only. Never infer a project from an open app or chat.
enum FactPhrase {
  case propose(String, String)
  case lookup(String)
  case invalid

  private static let patterns = [
    #"^who owns (.+?)\??$"#,
    #"^what(?: is|['’]s) (.+?)['’]s (priority|owner|status|deadline)\??$"#,
    #"^(.+?)['’]s (priority|owner|status|deadline) is (.+?)\.?$"#,
    #"^change (.+?)['’]s (priority|owner|status|deadline) to (.+?)\.?$"#,
    #"^(.+?) owns (.+?)\.?$"#,
    #"^(?:let['’]s|we should) focus on (.+?) for (.+?)\.?$"#,
  ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }

  init?(_ line: String) {
    guard line.utf8.count <= 1024, !line.contains(where: \.isNewline) else { return nil }
    let text = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    for (i, pattern) in Self.patterns.enumerated() {
      guard let m = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
      else { continue }
      func part(_ n: Int) -> String { (text as NSString).substring(with: m.range(at: n)) }
      let subject = i >= 4 ? part(2) : part(1)
      let field = i == 0 || i == 4 ? "owner" : i == 5 ? "priority" : part(2).lowercased()
      let key = subject + " / " + field
      guard subject.utf8.count <= 96, !subject.contains(where: { "/=?!".contains($0) }) else {
        self = .invalid
        return
      }
      if i < 2 {
        self = .lookup(key)
        return
      }
      let value = i >= 4 ? part(1) : part(3)
      guard !text.contains("?"), value.utf8.count <= 512 else {
        self = .invalid
        return
      }
      self = .propose(key, value)
      return
    }
    return nil
  }
}

// Reserve malformed commands too: a typo in a private assignment must not fall through to chat.
enum FactCommand {
  case invalid
  case set(String, String)
  case read(String, history: Bool, subjectOnly: Bool = false)

  init?(_ line: String) {
    let words = line.split(whereSeparator: \.isWhitespace)
    if words.prefix(2).map({ $0.lowercased() }) == ["facts", "about"] {
      let name = words.dropFirst(2).joined(separator: " ")
      guard !name.isEmpty, !name.contains("/"), !name.contains("="),
        !line.contains(where: \.isNewline)
      else {
        self = .invalid
        return
      }
      self = .read(name, history: false, subjectOnly: true)
      return
    }
    let write = words.first?.lowercased() == "set"
    let rest = words.dropFirst(write ? 1 : 0)
    guard rest.first?.lowercased() == "fact" else { return nil }
    self = .invalid
    guard !line.contains(where: \.isNewline) else { return }
    let body = rest.dropFirst()
    let history = !write && body.first?.lowercased() == "history" && body.dropFirst().first != "/"
    guard let start = body.dropFirst(history ? 1 : 0).first?.startIndex else { return }
    let fields = line[start...].split(
      separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
    guard fields.count == (write ? 2 : 1) else { return }
    let parts = fields[0].components(separatedBy: "/").map {
      $0.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    guard parts.count == 2, !parts.contains("") else { return }
    let key = parts.joined(separator: " / ")
    if write {
      let value = fields[1].trimmingCharacters(in: .whitespaces)
      guard !value.isEmpty else { return }
      self = .set(key, value)
    } else {
      self = .read(key, history: history)
    }
  }

  func run(in vault: Vault, notes: [Note]) throws -> String {
    switch self {
    case .invalid:
      return
        "Use set fact subject / key = value, fact subject / key or fact history subject / key."
    case .set(let key, let value):
      let revision = notes.compactMap(\.factRevision).max() ?? 0
      guard revision < Int.max else { throw CocoaError(.fileWriteUnknown) }
      _ = try vault.save("\(key) = \(value)", app: nil, factRevision: revision + 1)
      return "Fact saved on this Mac."
    case .read(let key, let history, let subjectOnly):
      // The vault timestamp only has second resolution. Order by persisted write sequence.
      let wanted = key.lowercased()
      var seen = Set<String>()
      let matches = notes.filter { $0.factRevision != nil }
        .sorted { ($0.factRevision ?? 0) > ($1.factRevision ?? 0) }
        .filter { note in
          guard let end = note.text.range(of: " = ") else { return false }
          let field = note.text[..<end.lowerBound].lowercased()
          guard subjectOnly ? field.hasPrefix(wanted + " / ") : field == wanted else {
            return false
          }
          return history || seen.insert(field).inserted
        }
      guard !matches.isEmpty else { return "No saved fact for that key." }
      let dates = ISO8601DateFormatter()
      return matches.enumerated().map { index, note in
        let status = history && index > 0 ? "Superseded" : "Current"
        return "\(status) · \(dates.string(from: note.date)) · Typed\n\(note.text)"
      }.joined(separator: "\n\n")
    }
  }
}

struct Vault {
  let root: URL
  func path(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString + ".md") }
  func save(_ text: String, app: String?, date: Date = Date(), factRevision: Int? = nil) throws
    -> Note
  {
    try FileManager.default.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let note = Note(id: UUID(), date: date, app: app, text: text, factRevision: factRevision)
    let tag = factRevision.map { "Typed fact: \($0)" } ?? ""
    let md =
      "# Evie · \(ISO8601DateFormatter().string(from: date))\nApp: \(app ?? "-")\n\(tag)\n\(text)"
    try Data(md.utf8).write(to: path(note.id), options: .withoutOverwriting)
    return note
  }
  func load() throws -> [Note] {
    let fm = FileManager.default
    guard fm.fileExists(atPath: root.path) else { return [] }
    let files = try fm.contentsOfDirectory(atPath: root.path)
    // Reuse the date parser within this scan, not decoded notes across scans.
    // In-place edits (even with restored mtime), replacements and mute changes
    // must be visible on the next load without keeping private text in a cache.
    let dates = ISO8601DateFormatter()
    return try files.compactMap { name -> Note? in
      guard name.hasSuffix(".md"), let id = UUID(uuidString: String(name.dropLast(3))) else {
        return nil
      }
      let url = root.appendingPathComponent(name, isDirectory: false)
      guard let contents = try readNoteFile(at: url) else { return nil }
      let lines = contents.split(separator: "\n", maxSplits: 3, omittingEmptySubsequences: false)
      guard lines.count == 4, lines[0].hasPrefix("# Evie · "),
        let date = dates.date(from: String(lines[0].dropFirst(9))),
        lines[1].hasPrefix("App: ")
      else { throw CocoaError(.fileReadCorruptFile) }
      let app = lines[1].dropFirst(5)
      let muted = app != "-" && fm.fileExists(atPath: url.path + ".muted")
      return Note(
        id: id, date: date, app: muted || app == "-" ? nil : String(app), text: String(lines[3]),
        factRevision: lines[2].hasPrefix("Typed fact: ")
          ? Int(lines[2].dropFirst("Typed fact: ".count)) : nil)
    }.sorted { $0.date > $1.date }
  }

  private func readNoteFile(at url: URL) throws -> String? {
    try url.withUnsafeFileSystemRepresentation { path in
      guard let path else { throw CocoaError(.fileReadInvalidFileName) }
      func posixError() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
      var info = stat()
      guard lstat(path, &info) == 0 else { throw posixError() }
      guard info.st_mode & S_IFMT == S_IFREG else { return nil }
      // Do not follow a link swapped in after lstat or block on a replaced FIFO.
      let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
      guard fd >= 0 else {
        if errno == ELOOP { return nil }
        throw posixError()
      }
      let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
      guard fstat(fd, &info) == 0 else { throw posixError() }
      guard info.st_mode & S_IFMT == S_IFREG else { return nil }
      let data = try file.readToEnd() ?? Data()
      guard let contents = String(data: data, encoding: .utf8) else {
        throw CocoaError(.fileReadInapplicableStringEncoding)
      }
      return contents
    }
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
/// A bounded forward token index. The supplied snapshot is authoritative; offsets, dates,
/// and app metadata are never cached. Notes that do not fit are matched without caching.
struct ExactIndex {
  private struct Entry {
    let source: Data
    let words: Set<String>
    let cost: Int

    func hasSource(_ content: String) -> Bool {
      // Compare bytes, not Swift's canonically equivalent String values.
      var text = content
      return text.withUTF8 { bytes in
        source.withUnsafeBytes { saved in
          guard bytes.count == saved.count else { return false }
          if bytes.isEmpty { return true }
          guard let lhs = bytes.baseAddress, let rhs = saved.baseAddress else { return false }
          return memcmp(lhs, rhs, bytes.count) == 0
        }
      }
    }
  }

  private static let maxBudget = 4 * 1024 * 1024
  private let byteBudget: Int
  private var entries: [UUID: Entry] = [:]
  /// Accounted UTF-8 payload and collection overhead, not measured heap usage.
  private(set) var cachedBytes = 0

  init(byteBudget: Int = 4 * 1024 * 1024) {
    self.byteBudget = max(0, min(byteBudget, Self.maxBudget))
  }

  // Refresh can delete a note while Notes is closed. Drop its cached content
  // immediately instead of waiting for the next query.
  mutating func prune(_ notes: [Note]) {
    guard !entries.isEmpty else { return }
    var stale = Set(entries.keys)
    for note in notes where entries[note.id]?.hasSource(note.text) == true {
      stale.remove(note.id)
    }
    for id in stale { remove(id) }
  }

  mutating func matches(_ query: RecallQuery, notes: [Note]) -> [Note] {
    let keys = Set(query.terms)
    var unseen = Set(entries.keys)
    var results: [Note] = []
    for note in notes {
      unseen.remove(note.id)
      if let entry = entries[note.id], !entry.hasSource(note.text) { remove(note.id) }
      if let window = query.window, !window.contains(note.date) { continue }
      if keys.isEmpty {
        results.append(note)
        continue
      }
      if let entry = entries[note.id] {
        if keys.isSubset(of: entry.words) { results.append(note) }
        continue
      }
      let words = Set(recallWords(note.text))
      if keys.isSubset(of: words) { results.append(note) }
      let sourceLength = note.text.utf8.count
      let available = byteBudget - cachedBytes
      // Account for both UTF-8 payloads and per-entry/token collection overhead.
      guard sourceLength <= min(16 * 1024, available - 128) else { continue }
      let cost = words.reduce(128 + sourceLength) { $0 + 64 + $1.utf8.count }
      guard cost <= available else { continue }
      entries[note.id] = Entry(source: Data(note.text.utf8), words: words, cost: cost)
      cachedBytes += cost
    }
    for id in unseen { remove(id) }
    // Swift's stable sort keeps the current input order for equal dates, as in exactMatches.
    return results.sorted { $0.date > $1.date }
  }

  private mutating func remove(_ id: UUID) {
    if let entry = entries.removeValue(forKey: id) { cachedBytes -= entry.cost }
  }
}

// Suggestions only: exact search, app hints and model context never use these IDs.
// Distance must be deterministic for the duration of a search.
func relatedNotes(
  _ query: String, _ notes: [Note], now: Date = Date(), calendar: Calendar = .current,
  literal: Bool = false, distance: (String, String) -> Double
) -> [UUID] {
  let request =
    literal
    ? RecallQuery(terms: recallWords(query), window: nil)
    : parseRecallQuery(query, now: now, calendar: calendar)
  guard !Task.isCancelled, let parsed = request,
    (1...4).contains(parsed.terms.count)
  else { return [] }
  let keys = Set(parsed.terms)
  let semanticKeys = keys.filter { $0.count >= 3 && $0.allSatisfy(\.isLetter) }
  // At most four keys × 512 short words, discarded on return. Score uncached pairs normally.
  var distances: [String: [Data: Double]] = [:]
  var scores: [(UUID, Double)] = []
  var remaining = 250
  for note in notes where note.factRevision == nil {
    if Task.isCancelled { return [] }
    if remaining == 0 { break }
    if let window = parsed.window, !window.contains(note.date) { continue }
    remaining -= 1
    let prefix = note.text.prefix(1200)
    let words = Set(recallWords(String(prefix)))
    let missing = keys.subtracting(words)
    guard !missing.isEmpty, missing.isSubset(of: semanticKeys) else { continue }
    if prefix.endIndex != note.text.endIndex && keys.isSubset(of: recallWords(note.text)) {
      continue
    }
    var worst = 0.0
    for key in missing {
      var best = Double.infinity
      for word in words where word.count >= 3 && word.allSatisfy(\.isLetter) {
        // String equality folds canonical spellings; an embedding lookup might not.
        let bytes = word.utf8.count <= 64 ? Data(word.utf8) : nil
        if let bytes, let cached = distances[key]?[bytes] {
          best = min(best, cached)
        } else {
          if Task.isCancelled { return [] }
          let score = distance(key, word)
          if let bytes, (distances[key]?.count ?? 0) < 512 {
            distances[key, default: [:]][bytes] = score
          }
          best = min(best, score)
        }
      }
      worst = max(worst, best)
      if worst > 0.96 { break }
    }
    if worst <= 0.96 { scores.append((note.id, worst)) }
  }
  guard !Task.isCancelled else { return [] }
  return scores.sorted { $0.1 < $1.1 }.prefix(5).map(\.0)
}
private let contextQuestion = try! NSRegularExpression(
  pattern:
    #"^(?:who|what|when|where|why|how|which|whose|is|are|was|were|do|does|did|can|could|will|would|should|has|have|had)(?:['’](?:s|re|d|ll|ve)|n['’]t)?[ \t]+[\p{Latin}\p{M}0-9 \t,'’–—()/-]+\?$"#,
  options: .caseInsensitive)

private let contextGenericWords = Set(
  recallWords(
    """
    about above across after again against already also always among another around asked away back
    been before below being both came come comes coming could current details discuss discussed done
    down during each else enough even ever every everything find first follow from further general
    going gone good happened have having help here into just keep kind know last later latest like
    list long look looking made make many maybe mean meeting meetings mentioned might mine more most
    much must need needs next note notes nothing number often once only onto open other others ours
    outside over past people plan plans please point previous project projects put quick rather really
    recall recent recently related remember report right said same second seem several shall should
    since some something sometimes stand start status step steps still stuff such summary take talk
    tell than that their them then there these they thing things think this those through time times
    today together tomorrow took under until update updates upon used using very want week weeks well
    went were what when where whether which while whom whose will wish with within without work would
    year yesterday your yours answer decide decided decision decisions question review change changes
    """))

// Deliberately overblock common credential labels and shapes. This is not a secret detector.
private let contextSensitive = try! NSRegularExpression(
  pattern: #"""
    (?x)
    (?<![\p{L}\p{N}])(?:pass(?:word|code|phrase)s?|passwd|pwd|credentials?|secrets?|private|confidential|
      tokens?|bearer|(?:api|access|ssh|encryption)[\s_.-]*keys?|(?:recovery|backup|verification|auth)[\s_.-]*codes?|
      seed[\s_.-]*phrases?|session[\s_.-]*cookies?|connection[\s_.-]*strings?|credit[\s_.-]*cards?|
      social[\s_.-]*security|do\s+not\s+share|(?:otp|totp|2fa|mfa|ssn|cvv))(?![\p{L}\p{N}])
    | \bpin\s*[:=]
    | ://[^\s/@]+:[^\s/@]+@
    | \b(?:sk|rk|gh[pousr]|github_pat|xox[baprs]|akia|asia)[_-]?[a-z0-9_-]{10,}\b
    | \beyJ[a-z0-9_-]+\.[a-z0-9_-]+\.[a-z0-9_-]*
    | \b(?:[0-9][\x20-]?){12,18}[0-9]\b
    | \b[a-z0-9_+/=-]{20,}\b
    """#,
  options: .caseInsensitive)

// Explicit multi-word topic links, not inferred relationships or filesystem paths.
private func sharedTopics(_ text: String) -> Set<String> {
  guard text.contains("[[") else { return [] }
  let pattern = #/\[\[([\p{L}\p{N}-]+(?: [\p{L}\p{N}-]+)+)\]\]/#
  return Set(
    text.matches(of: pattern).prefix(8).compactMap { match in
      let label = match.1
      guard label.utf8.count <= 64 else { return nil }
      return label.lowercased()
    })
}

/// For opt-in typed questions only; the caller must verify input provenance. This heuristic
/// favors missed matches over incidental recall. Supply newest-first notes (as Vault.load does)
/// to consider the newest 250; results are newest-first within the supplied prefix even if unsorted.
func contextualNotes(_ question: String, notes: [Note]) -> [Note] {
  func matches(_ pattern: NSRegularExpression, _ text: String) -> Bool {
    pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
  }

  func fits(_ text: String, limit: Int) -> Bool {
    text.utf8.prefix(limit + 1).count <= limit
  }

  guard fits(question, limit: 512) else { return [] }
  let prompt = question.trimmingCharacters(in: .whitespaces)
  guard matches(contextQuestion, prompt), prompt.last == "?", !matches(contextSensitive, prompt)
  else { return [] }
  let keys = Set(
    recallWords(prompt).dropFirst().filter {
      $0.count >= 4 && $0.allSatisfy(\.isLetter) && !contextGenericWords.contains($0)
    })
  guard keys.count >= 2 else { return [] }

  func eligible(_ note: Note) -> Bool {
    guard note.factRevision == nil else { return false }
    if let app = note.app, !fits(app, limit: 256) || matches(contextSensitive, app) { return false }
    return !matches(contextSensitive, note.text)
  }

  let window = notes.prefix(250).sorted(by: { $0.date > $1.date })
  var result: [Note] = []
  for note in window {
    if Task.isCancelled { return [] }
    // Screen the full returned note, never just a prefix that could hide sensitive material.
    guard fits(note.text, limit: 2_048) else { continue }
    let words = Set(recallWords(note.text))
    guard keys.intersection(words).count >= 2, eligible(note) else { continue }
    result.append(note)
    if result.count == 3 { return result }
  }

  // Freeze the frontier: linked records cannot introduce additional topics.
  let topics = Set(result.flatMap { sharedTopics($0.text) })
  guard !topics.isEmpty else { return result }
  var frequency: [String: Int] = [:]
  var candidates: [(note: Note, links: Set<String>)] = []
  var seen = Set(result.map(\.id))
  for note in window {
    if Task.isCancelled { return [] }
    guard fits(note.text, limit: 2_048), seen.insert(note.id).inserted else { continue }
    let links = topics.intersection(sharedTopics(note.text))
    guard !links.isEmpty, eligible(note) else { continue }
    for link in links { frequency[link, default: 0] += 1 }
    candidates.append((note, links))
  }

  // Prefer the most specific shared topic, not the largest number of links.
  // Stable sorting retains recency for ties. Direct matches always keep their slots.
  let ranked = candidates.map { candidate in
    (candidate.note, candidate.links.compactMap { frequency[$0] }.min() ?? Int.max)
  }.sorted { $0.1 < $1.1 }
  result.append(contentsOf: ranked.prefix(3 - result.count).map { $0.0 })
  return result.sorted { $0.date > $1.date }
}

func hint(_ app: String, _ notes: [Note], _ now: Date) -> Note? {
  notes.first { $0.app == app && now.timeIntervalSince($0.date) >= 90 * 86400 }
}
func address(_ phrase: String) -> String? {
  guard
    let prefix = phrase.range(
      of:
        #"^(?:evie|(?:hey|hello|ok(?:ay)?)(?:[ ,…–—]+evie|[ ,]+(?:eevee|e[ .]*v)))\b[ ,.!?:…–—-]*"#,
      options: [.regularExpression, .caseInsensitive])
  else { return nil }
  let tail = String(phrase[prefix.upperBound...])
  // The spelling alias “EV” also starts ordinary electric-vehicle phrases.
  // Suppress that alias only, not a request actually addressed to Evie.
  if phrase[prefix].range(of: #"e[ .]*v\b"#, options: [.regularExpression, .caseInsensitive])
    != nil,
    tail.range(
      of: #"^(?:chargers?|charging|batter(?:y|ies)|sales)\b"#,
      options: [.regularExpression, .caseInsensitive]) != nil
  {
    return nil
  }
  return tail
}

func wakeHints(focused: Bool) -> [String] {
  focused ? ["Hey Evie"] : ["Hey Evie", "Evie", "Okay Evie"]
}

func addressedToSiri(_ text: String) -> Bool {
  text.range(
    of: #"^(?:(?:hey|hello|ok(?:ay)?|hi)[\s,.:!?…–—-]+)?siri\b"#,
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
