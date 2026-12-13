import Foundation

// Only the newest linked checkpoint can be relevant. Don't skip past newer
// work to make an older note pass the age filter.
struct CheckpointOffers {
  private var muted: Set<String> = []
  // Session-only feedback. Never retain checkpoint bodies or infer intent from inactivity.
  private var deferredUntil: [UUID: Date] = [:]
  mutating func deferCheckpoint(_ id: UUID, now: Date) {
    deferredUntil[id] = deferredUntil[id] == nil ? now.addingTimeInterval(4 * 3600) : .distantFuture
  }
  mutating func mute(_ app: String) { muted.insert(app) }
  func candidate(app: String, notes: [Note], now: Date) -> Note? {
    guard !app.isEmpty, !muted.contains(app),
      let note = notes.lazy.filter({ $0.app == app && $0.text.hasPrefix("Checkpoint: ") })
        .max(by: { $0.date < $1.date })
    else { return nil }
    if let until = deferredUntil[note.id], now < until { return nil }
    let age = now.timeIntervalSince(note.date)
    guard (1800...2_592_000).contains(age), note.text.utf8.count <= 2048,
      !note.text.dropFirst(12).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return nil }
    return note
  }
}

enum Checkpoint {
  static func resume(_ query: String, notes: [Note]) -> String {
    let topic = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let checkpoints =
      notes
      .filter { note in
        note.text.hasPrefix("Checkpoint: ")
          && (topic.isEmpty || note.text.range(of: topic, options: .caseInsensitive) != nil)
      }
      .sorted { $0.date > $1.date }

    guard !checkpoints.isEmpty else { return "No checkpoint found." }

    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd"

    return checkpoints.prefix(3).map { "\(formatter.string(from: $0.date)): \($0.text)" }
      .joined(separator: "\n")
  }
}
