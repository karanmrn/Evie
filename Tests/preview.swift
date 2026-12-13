import Foundation

@main struct PreviewChecks {
  static func main() {
    let original = Note(
      id: UUID(), date: .distantPast, app: nil, text: "Checkpoint: Atlas: old plan")
    let recent = Note(
      id: UUID(), date: Date(), app: nil, text: "Checkpoint: Atlas: measure latency")
    let other = Note(id: UUID(), date: Date(), app: nil, text: "Do not surface in a checkpoint")
    let all = [original, recent, other]
    let answer = Checkpoint.resume("atlas", notes: all)
    precondition(answer.contains("measure latency") && !answer.contains("Do not surface"))
    precondition(!Checkpoint.resume("orion", notes: all).contains("Atlas"))
    precondition(Checkpoint.resume("", notes: all).contains("measure latency"))
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    func linked(_ age: TimeInterval, _ app: String? = "editor") -> Note {
      Note(id: UUID(), date: now.addingTimeInterval(-age), app: app, text: "Checkpoint: test")
    }
    let candidate = linked(1800)
    let policy = CheckpointOffers()
    func pick(_ notes: [Note]) -> Note? {
      policy.candidate(app: "editor", notes: notes, now: now)
    }
    precondition(pick([linked(1800, nil), linked(3600, "chat"), other]) == nil)
    precondition(pick([linked(1799), candidate]) == nil, "never fall back past new work")
    precondition(pick([linked(-1), candidate]) == nil)
    precondition(pick([linked(31 * 86400)]) == nil)
    precondition(pick([linked(7200), candidate]) == candidate)
    var quiet = policy
    let later = now.addingTimeInterval(4 * 3600)
    quiet.deferCheckpoint(candidate.id, now: now)
    precondition(
      quiet.candidate(
        app: "editor", notes: [linked(7200), candidate], now: later.addingTimeInterval(-1)) == nil)
    precondition(quiet.candidate(app: "editor", notes: [candidate], now: later) == candidate)
    quiet.deferCheckpoint(candidate.id, now: later)
    let nextDay = later.addingTimeInterval(86400)
    precondition(quiet.candidate(app: "editor", notes: [candidate], now: nextDay) == nil)
    let newer = linked(60)
    precondition(quiet.candidate(app: "editor", notes: [candidate, newer], now: nextDay) == newer)
    precondition(policy.candidate(app: "editor", notes: [candidate], now: nextDay) == candidate)
    var muted = policy
    muted.mute("editor")
    precondition(muted.candidate(app: "editor", notes: [candidate], now: now) == nil)
    let chat = linked(3600, "chat")
    precondition(muted.candidate(app: "chat", notes: [chat], now: now) == chat)
    print("PASS: checkpoint topic, resume latest and scope")
  }
}
