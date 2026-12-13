import Foundation

struct Note: Identifiable {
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
  let stop = Set(
    "what did we decide about the a for and why was our on do you remember recall".split(
      separator: " "
    ).map(String.init))
  let keys = query.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter {
    !stop.contains($0)
  }
  return notes.filter { note in keys.allSatisfy { note.text.localizedCaseInsensitiveContains($0) } }
}
func hint(_ app: String, _ notes: [Note], _ now: Date) -> Note? {
  notes.first { $0.app == app && now.timeIntervalSince($0.date) >= 90 * 86400 }
}
func address(_ phrase: String) -> String? {
  guard
    let prefix = phrase.range(
      of: #"^(?:hey[ ,]+)?evie\b[ ,.!?:]*"#, options: [.regularExpression, .caseInsensitive])
  else { return nil }
  return String(phrase[prefix.upperBound...])
}
