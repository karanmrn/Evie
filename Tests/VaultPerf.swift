import Foundation

// Compare revisions with the same harness:
// swiftc -O Core.swift Tests/VaultPerf.swift -o /tmp/vault-perf && /tmp/vault-perf
@main struct VaultPerf {
  static func main() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? fm.removeItem(at: root) }
    let vault = Vault(root: root)
    func expect(_ notes: [Note]) throws {
      let actual = try vault.load()
      precondition(actual == notes, "Unexpected vault contents")
    }
    func expectReadError(_ code: CocoaError.Code? = nil) throws {
      do {
        _ = try vault.load()
      } catch {
        if let code { precondition((error as? CocoaError)?.code == code) }
        return
      }
      preconditionFailure("Corrupt note did not throw")
    }

    try expect([])
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let first = try vault.save("alpha\n👋", app: "fixture", date: date)
    let second = try vault.save("second", app: nil, date: date.addingTimeInterval(1))
    try expect([second, first])
    try expect([second, first])

    let file = vault.path(first.id)
    let marker = file.appendingPathExtension("muted")
    try vault.dismiss(first)
    try expect([second, Note(id: first.id, date: date, app: nil, text: first.text)])
    try fm.removeItem(at: marker)
    try expect([second, first])

    let original = try Data(contentsOf: file)
    let changed = Data(
      String(decoding: original, as: UTF8.self)
        .replacingOccurrences(of: "alpha", with: "bravo").utf8)
    precondition(changed.count == original.count)
    let oldMtime = try fm.attributesOfItem(atPath: file.path)[.modificationDate] as! Date
    // In-place, equal-sized edit with mtime restored.
    try changed.write(to: file)
    try fm.setAttributes([.modificationDate: oldMtime], ofItemAtPath: file.path)
    let edited = Note(id: first.id, date: date, app: first.app, text: "bravo\n👋")
    try expect([second, edited])
    for (corrupt, code): (Data, CocoaError.Code?) in [
      (Data(), .fileReadCorruptFile), (Data("not a note".utf8), .fileReadCorruptFile),
      (Data([0xff]), nil),
    ] {
      try corrupt.write(to: file, options: .atomic)
      try expectReadError(code)
      try changed.write(to: file, options: .atomic)
      try expect([second, edited])
    }

    let target = root.appendingPathComponent("unrelated")
    try changed.write(to: target)
    try fm.removeItem(at: file)
    try fm.createSymbolicLink(at: file, withDestinationURL: target)
    try expect([second])
    try fm.removeItem(at: target)
    try expect([second])
    try fm.removeItem(at: file)
    try fm.createDirectory(at: file, withIntermediateDirectories: false)
    try expect([second])
    try fm.removeItem(at: file)
    try original.write(to: file)
    try expect([second, first])
    try vault.delete(first)
    try expect([second])
    try fm.removeItem(at: root)
    try expect([])
    print("PASS: vault load, edits, corruption, mutes, symlinks, directories and deletion")

    let count = 400
    let body = String(repeating: "Synthetic vault note with café and emoji 📝.\n", count: 24)
    for index in 0..<count {
      let note = try vault.save(body, app: "fixture", date: date.addingTimeInterval(Double(index)))
      if index.isMultiple(of: 5) { try vault.dismiss(note) }
    }
    func measure(_ loader: Vault, repeats: Int) throws -> Double {
      let start = ContinuousClock.now
      for _ in 0..<repeats {
        let notes = try loader.load()
        precondition(notes.count == count && notes.first?.text == body)
      }
      let elapsed = start.duration(to: .now).components
      return (Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15)
        / Double(repeats)
    }
    // Cold means a fresh Vault instance, not an evicted OS page cache.
    var cold = [Double]()
    var warm = [Double]()
    for _ in 0..<5 {
      let loader = Vault(root: root)
      cold.append(try measure(loader, repeats: 1))
      warm.append(try measure(loader, repeats: 4))
    }
    print(
      String(
        format: "%d notes, median ms/load: cold %.2f, repeated %.2f",
        count, cold.sorted()[2], warm.sorted()[2]))
  }
}
