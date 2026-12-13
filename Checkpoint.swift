import Foundation

enum Checkpoint {
  static func resume(_ query: String, notes: [Note]) -> String {
    let topic = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let checkpoints =
      notes
      .filter { note in
        note.app == nil && note.text.hasPrefix("Checkpoint: ")
          && (topic.isEmpty || note.text.range(of: topic, options: .caseInsensitive) != nil)
      }
      .sorted { $0.date > $1.date }

    guard !checkpoints.isEmpty else { return "No checkpoint found." }

    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd"

    return checkpoints.map { "\(formatter.string(from: $0.date)): \($0.text)" }
      .joined(separator: "\n")
  }
}
