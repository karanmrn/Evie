import Foundation

@main struct ChatArchiveTests {
  static func main() throws {
    let long = String(repeating: "👩🏽‍💻", count: 1500)
    let context = (0...8).map {
      ChatTurn(
        question: "Q-\($0) " + long + " END-\($0)", answer: "A-\($0) " + long + " FINAL-\($0)")
    }
    let next = "now?"
    let prompt = ChatTurn.prompt(next, turns: context)
    precondition(prompt.utf8.count <= 5000 + next.utf8.count && prompt.hasSuffix(next))
    precondition(!prompt.contains("Q-0") && !prompt.contains("FINAL-0"))
    for i in 1...8 {
      for label in ["Q", "END", "A", "FINAL"] {
        precondition(prompt.contains("\(label)-\(i)"))
      }
    }
    precondition(!prompt.contains("�") && ChatTurn.prompt(next, turns: []) == next)
    let middle =
      String(repeating: "z", count: 540) + " THIRD ITEM " + String(repeating: "x", count: 540)
    let latest = ChatTurn(question: "list", answer: middle)
    let ordered = ChatTurn.prompt(next, turns: context + [latest])
    precondition(ordered.contains(middle) && ordered.utf8.count <= 5000 + next.utf8.count)
    precondition(ordered.range(of: "Q-2")!.lowerBound < ordered.range(of: "Q-8")!.lowerBound)
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: base, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: base) }
    let root = base.appendingPathComponent("history")
    let file = root.appendingPathComponent("turns.json")
    let archive = ChatArchive(root: root)
    func rejects(_ operation: () throws -> Void) {
      do {
        try operation()
        preconditionFailure("Expected rejection")
      } catch {}
    }
    func check(_ expected: [ChatTurn]) throws {
      let actual = try ChatArchive(root: root).load()
      precondition(actual == expected)
    }
    func permissions(_ url: URL) throws -> Int {
      try fm.attributesOfItem(atPath: url.path)[.posixPermissions] as! Int
    }

    try check([])
    try archive.clear()
    precondition(!fm.fileExists(atPath: root.path))
    let turns = (0..<35).map { ChatTurn(question: "Q\($0)?", answer: "🙂\n\"A\"\u{0}") }
    let recent = Array(turns.suffix(30))
    try archive.save(turns)
    try check(recent)
    let modes = try [permissions(root), permissions(file)]
    precondition(modes == [0o700, 0o600])
    let oversized = ChatTurn(question: String(repeating: "🙂", count: 4097), answer: "A")
    rejects { try archive.save([oversized]) }
    let largeAnswer = String(repeating: "a", count: 65_536)
    let largeBatch = (0..<16).map { ChatTurn(question: "Q\($0)", answer: largeAnswer) }
    rejects { try archive.save(largeBatch) }
    try check(recent)
    try archive.save([turns[0]])
    try check([turns[0]])

    for invalid in [
      Data("[{".utf8), try JSONEncoder().encode([oversized]),
      Data("[]".utf8) + Data(repeating: 32, count: 1_048_575),
    ] {
      try invalid.write(to: file)
      rejects { _ = try archive.load() }
      let unchanged = try Data(contentsOf: file)
      precondition(unchanged == invalid)
    }
    try archive.clear()
    try archive.clear()
    try check([])
    try archive.save(recent)
    try archive.save([])
    precondition(!fm.fileExists(atPath: file.path))

    let target = base.appendingPathComponent("target")
    try ChatArchive(root: target).save(recent)
    func checkLink(_ url: URL, to destination: URL) throws {
      try fm.createSymbolicLink(at: url, withDestinationURL: destination)
      rejects { _ = try archive.load() }
      rejects { try archive.save(turns) }
      rejects { try archive.clear() }
      let intact = try ChatArchive(root: target).load()
      precondition(intact == recent)
      try fm.removeItem(at: url)
    }
    try checkLink(file, to: target.appendingPathComponent("turns.json"))
    try fm.removeItem(at: root)
    try checkLink(root, to: target)
    print("ChatArchive tests passed")
  }
}
