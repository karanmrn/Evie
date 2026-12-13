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
    print("PASS: checkpoint topic, resume latest and scope")
  }
}
