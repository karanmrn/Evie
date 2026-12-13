import Foundation

// Run: swiftc -O Core.swift Tests/ContextNotes.swift -o .build/context-notes && .build/context-notes
@main struct ContextNotesTests {
  static func main() {
    func note(_ text: String, _ age: Int = 0, app: String? = nil) -> Note {
      Note(id: UUID(), date: Date(timeIntervalSince1970: Double(-age)), app: app, text: text)
    }
    let question = "What did we decide about the Aurora migration?"
    let newest = note("Aurora migration starts Monday.")
    let second = note("Postpone the AURORA MIGRATION until Friday.", 1)
    let third = note("Migration checklist for Aurora.", 2)
    let fourth = note("Aurora migration draft.", 3)
    let notes = [fourth, third, newest, second]
    precondition(contextualNotes(question, notes: notes) == [newest, second, third])
    precondition(
      contextualNotes("  How’s the Aurora migration?  ", notes: notes) == [
        newest, second, third,
      ])
    precondition(
      contextualNotes(question, notes: [newest, note("Aurora migration")]).first == newest)

    for prompt in [
      "", "Aurora migration", "Aurora migration?", "We are doing the Aurora migration?",
      "What did we decide about the Aurora migration", "What changed? Aurora migration?",
      "What changed?\nAurora migration?", "¿Cómo va la migración Aurora?",
      "What about the Aurora Aurora?", "What did we decide about the project update today?",
      "What about my meeting notes and next steps?",
    ] {
      precondition(
        contextualNotes(
          prompt,
          notes: notes + [
            note("Project update today: meeting notes and next steps")
          ]
        ).isEmpty, prompt)
    }
    let anchor = note("Aurora migration blocked by [[Atlas auth]].", 10)
    let cleared = note("[[ATLAS auth]] passed. See [[Pilot rollout]].")
    let indirect = note("[[Pilot rollout]] starts tomorrow.")
    let collision = note("[[Atlas authentication]] postponed.")
    let privateLink = note("[[Atlas auth]] password: example")
    let linked = [indirect, collision, privateLink, cleared, anchor]
    precondition(contextualNotes(question, notes: linked) == [cleared, anchor])
    precondition(contextualNotes(question, notes: Array(linked.dropLast())).isEmpty)
    precondition(
      contextualNotes(question, notes: [cleared, anchor, second, third]) == [second, third, anchor])
    precondition(
      contextualNotes(
        question, notes: [cleared, note("Aurora migration [[Atlas auth]] private: example")]
      ).isEmpty)
    precondition(
      contextualNotes(question, notes: [anchor, note("[[Atlas auth]]", app: "password: example")])
        == [anchor])
    let generic = note("Aurora migration [[status]]")
    precondition(contextualNotes(question, notes: [generic, note("[[status]] done")]) == [generic])
    let both = note("Aurora migration [[Atlas auth]] [[Team updates]]", 20)
    let broad = (1...6).map { note("[[Team updates]] item \($0)", $0) }
    let specific = note("[[Atlas auth]] approved", 12)
    precondition(
      contextualNotes(question, notes: broad + [specific, both]) == [broad[0], specific, both])
    let unrelated = [
      note("Aurora is bright."), note("Database migration."), note("Auroral migrations."),
      note("Nothing relevant", app: "Aurora migration"),
    ]
    precondition(contextualNotes(question, notes: unrelated).isEmpty)
    precondition(contextualNotes(question, notes: []).isEmpty)

    let sensitive = [
      "Password: example", "API_KEY = example", "client-secret: example", "Bearer EXAMPLE",
      "-----BEGIN OPENSSH PRIVATE KEY-----", "https://example:pass@example.invalid/",
      "eyJhbGciOiJub25lIn0.eyJzdWIiOiJleGFtcGxlIn0.example",
      "sk-example1234567890", "Recovery codes: 123456", "PRIVATE: do not share",
      "1111 2222 3333 4444", "a1b2c3d4e5f6g7h8i9j0k1l2", "seed phrase: example",
      "Do not share with anyone.", "connectionString: example", "session cookie: example",
    ].map { note("Aurora migration: \($0)") }
    for candidate in sensitive {
      precondition(
        contextualNotes(question, notes: [candidate, newest]) == [newest], candidate.text)
    }
    precondition(
      contextualNotes(question, notes: [note("Aurora migration", app: "Password: example")]).isEmpty
    )
    precondition(contextualNotes("What is the Aurora migration password?", notes: notes).isEmpty)
    precondition(
      contextualNotes(
        question,
        notes: [
          note("Aurora migration " + String(repeating: "🙂", count: 10_000) + " password: example")
        ]
      ).isEmpty)
    precondition(
      contextualNotes(question + String(repeating: " ", count: 10_000), notes: notes).isEmpty)
    let atByteLimit = "Aurora migration" + String(repeating: " ", count: 2_032)
    let fitting = note(atByteLimit)
    precondition(contextualNotes(question, notes: [note(atByteLimit + "!"), fitting]) == [fitting])

    // Force a full scan: every candidate shares one term but fails the second. The match beyond
    // the 250-note window must not be considered, even in a much larger synthetic vault.
    let decoy = note("Aurora " + String(repeating: "orchard ", count: 240))
    let window = Array(repeating: decoy, count: 250)
    let largeVault = window + [newest] + Array(repeating: decoy, count: 100_000)
    precondition(contextualNotes(question, notes: window.dropLast() + [newest]) == [newest])
    // Exercise full-body screening too, with the marker at the end of a near-limit match.
    let blocked = note("Aurora migration " + String(repeating: "orchard ", count: 250) + "password")
    let blockedWindow = Array(repeating: blocked, count: 250)
    let start = ContinuousClock.now
    for _ in 0..<10 {
      precondition(contextualNotes(question, notes: largeVault).isEmpty)
      precondition(contextualNotes(question, notes: blockedWindow).isEmpty)
    }
    let elapsed = start.duration(to: .now)
    precondition(elapsed < .seconds(5), "20 bounded scans took \(elapsed)")
    print(
      "PASS: contextual note selection, privacy heuristics, limits; 20 full scans in \(elapsed)")
  }
}
