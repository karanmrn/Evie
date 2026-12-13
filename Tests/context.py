"""Run production reminder methods with synthetic workspace and in-memory notes only."""
from pathlib import Path
import subprocess
import tempfile

source = Path("Evie.swift").read_text()
start = source.index("  func refresh()")
end = source.index("  func submit(", start)
methods = source[start:end].replace("Bundle.main.bundleIdentifier", '"evie.test"')
swift = r'''
import Foundation
struct App { let bundleIdentifier: String? }
final class NSWorkspace {
  static let shared = NSWorkspace()
  static let didActivateApplicationNotification = Notification.Name("synthetic-activation")
  let notificationCenter = NotificationCenter()
  var frontmostApplication: App?
}
struct FakeVault {
  var contents = [Note]()
  var reads = 0
  mutating func load() throws -> [Note] { reads += 1; return contents }
}
@MainActor final class Companion {
  var vault = FakeVault()
  var notes = [Note]()
  var suggestion: Note?
  var watching = false
  var currentApp: String?
  var bindApp = false
  var error = ""
  var events: NSObjectProtocol?
  var lastHint = Date.distantPast
''' + methods + r'''
}
@main struct ContextTests {
  @MainActor static func main() {
    let c = Companion()
    let old = Date().addingTimeInterval(-100 * 86400)
    let editor = Note(id: UUID(), date: old, app: "editor", text: "Synthetic editor")
    let browser = Note(id: UUID(), date: old, app: "browser", text: "Synthetic browser")
    c.vault.contents = [editor, browser]
    NSWorkspace.shared.frontmostApplication = App(bundleIdentifier: "editor")
    c.activated()
    precondition(c.currentApp == nil && c.suggestion == nil, "opt-in required")
    c.watch(true)
    precondition(c.suggestion?.id == editor.id)
    let shown = c.lastHint
    c.bindApp = true
    c.activated()
    precondition(c.bindApp, "duplicate activation must preserve explicit link choice")
    NSWorkspace.shared.frontmostApplication = App(bundleIdentifier: "evie.test")
    c.activated()
    precondition(c.currentApp == "editor" && c.bindApp, "opening Evie keeps external context")
    NSWorkspace.shared.frontmostApplication = App(bundleIdentifier: "browser")
    c.activated()
    precondition(c.currentApp == "browser" && !c.bindApp && c.suggestion == nil,
                 "switch clears stale hint and app-link opt-in even during cooldown")
    precondition(c.lastHint == shown, "clearing must not reset cooldown")
    c.lastHint = Date().addingTimeInterval(-3601)
    c.activated()
    precondition(c.suggestion?.id == browser.id)
    c.vault.contents = [Note(id: browser.id, date: old, app: "editor", text: "Relinked")]
    c.refresh()
    precondition(c.suggestion == nil, "refresh rejects relinked notes")
    c.lastHint = Date().addingTimeInterval(-3601)
    let beforeSelfActivation = c.lastHint
    c.vault.contents = [editor, browser]
    NSWorkspace.shared.frontmostApplication = App(bundleIdentifier: "evie.test")
    c.activated()
    precondition(c.suggestion == nil && c.lastHint == beforeSelfActivation,
                 "Evie activation must not trigger an external-app hint")
    c.bindApp = true
    NSWorkspace.shared.frontmostApplication = App(bundleIdentifier: "editor")
    c.refresh()
    precondition(c.currentApp == "editor" && !c.bindApp, "refresh catches queued activation before save")
    c.bindApp = true
    NSWorkspace.shared.frontmostApplication = App(bundleIdentifier: nil)
    c.activated()
    precondition(c.currentApp == nil && !c.bindApp && c.suggestion == nil, "unknown app clears context")
    c.watch(false)
    NSWorkspace.shared.frontmostApplication = App(bundleIdentifier: "editor")
    c.activated()
    c.refresh()
    precondition(c.currentApp == nil && c.suggestion == nil && !c.bindApp)
    c.vault.contents = [editor]
    NSWorkspace.shared.frontmostApplication = App(bundleIdentifier: "unlinked")
    c.lastHint = .distantPast
    c.watch(true)
    let baseline = c.vault.reads
    for i in 0..<500 {
      NSWorkspace.shared.frontmostApplication = App(bundleIdentifier: "unrelated-\(i)")
      c.activated()
    }
    print("500 unrelated activations: \(c.vault.reads - baseline) vault reads")
    precondition(c.vault.reads == baseline, "unrelated app switches must not rescan the vault")
    c.vault.contents = []
    NSWorkspace.shared.frontmostApplication = App(bundleIdentifier: "editor")
    c.activated()
    precondition(c.suggestion == nil && c.vault.reads == baseline + 1, "revalidate before surfacing")
    c.watch(false)
    print("PASS: synthetic opt-in, app switches, self activation, cooldown, refresh, unknown app, stop")
  }
}
'''
with tempfile.TemporaryDirectory(prefix="evie-context-") as directory:
    path = Path(directory)
    (path / "ContextTests.swift").write_text(swift)
    subprocess.run(["swiftc", "-parse-as-library", "Core.swift", str(path / "ContextTests.swift"),
                    "-o", str(path / "tests")], check=True)
    subprocess.run([str(path / "tests")], check=True)
