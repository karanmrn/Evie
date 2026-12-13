import Foundation

let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: root) }
let vault = Vault(root: root)
let now = Date(timeIntervalSince1970: 1_800_000_000)
let old = now.addingTimeInterval(-183 * 86400)
let first = try vault.save(
  "Use SQLite for Atlas because we need offline search", app: "editor", date: old)
let notes = try Vault(root: root).load()
precondition(notes.count == 1 && notes.first?.text.contains("offline") == true)
precondition(search("What did we decide about atlas?", notes).first?.id == first.id)
precondition(search("bananas", notes).isEmpty)
precondition(hint("editor", notes, now) != nil)
precondition(hint("browser", notes, now) == nil)
precondition(hint("editor", notes, old) == nil)
try vault.dismiss(first)
let after = try vault.load()
precondition(hint("editor", after, now) == nil && after.count == 1)
precondition(address("Hey Evie, recall Atlas") == "recall Atlas")
precondition(address("Evie") == "")
precondition(address("Eviest") == nil && address("I said Evie") == nil)
try vault.delete(first)
let empty = try vault.load()
precondition(empty.isEmpty)
print(
  "PASS: wake boundary, persisted six-month recall, topic miss, app scope, age, dismissal, delete")
