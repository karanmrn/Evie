import Foundation

// Build like Tests/Companion.swift, with -O. No UI, disk notes, model or audio.
@main struct RecallBench {
  @MainActor static func main() {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let c = Companion(
      vault: Vault(root: URL.temporaryDirectory.appendingPathComponent(suite)), defaults: defaults,
      observeVoiceLifecycle: false)
    let now = Date()
    c.notes = (0..<2000).map { i in
      Note(
        id: UUID(), date: now.addingTimeInterval(-Double(i)), app: nil,
        text: "Project \(i) " + (i % 10 == 0 ? "Atlas" : "Other")
          + " planning meeting notes with the design team and next actions for release")
    }
    c.topic = "recall Atlas"
    let expected = search(c.topic, c.notes).map(\.id)
    precondition(expected.count == 200)
    let clock = ContinuousClock()
    let runs = 50
    let baseline = clock.measure {
      for _ in 0..<runs { precondition(search(c.topic, c.notes).map(\.id) == expected) }
    }
    let current = clock.measure {
      for _ in 0..<runs { precondition(c.matchingNotes.map(\.id) == expected) }
    }
    print("50 lookups (includes first miss):", baseline, current, baseline / current)
    let warm = clock.measure {
      for _ in 0..<runs { precondition(c.matchingNotes.map(\.id) == expected) }
    }
    print("50 warm lookups:", warm, baseline / warm)
    c.topic = "recall Other"
    precondition(c.matchingNotes.count == 1800)
    c.notes.remove(at: 1)
    precondition(c.matchingNotes.count == 1799)
    c.notes = []
    precondition(c.matchingNotes.isEmpty)
  }
}
