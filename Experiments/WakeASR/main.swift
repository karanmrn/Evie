import AVFoundation
import Speech

let voices = ["Samantha", "Daniel", "Karen"]
let prompts = [
  ("bare", "Hey Evie"), ("question", "Hey Evie what time is it"),
  ("siri", "Hey Siri what time is it"), ("near", "Hey Stevie"), ("near", "Hey Eva"),
]
let levels = [6, -3]

func score(_ text: String) -> String {
  let tokens = text.lowercased().split { !$0.isLetter && !$0.isNumber }
  guard tokens.starts(with: ["hey", "evie"]) else { return "reject" }
  return tokens.dropFirst(2).elementsEqual(["what", "time", "is", "it"]) ? "full" : "wake"
}

if CommandLine.arguments.contains("--test") {
  precondition(score("Hey, Evie! What time is it?") == "full")
  precondition(score("Hey Evie what") == "wake")
  for negative in ["Hey Eve", "Hey E V", "Hey Siri Hey Evie", "Evie", "Hey Evies", "Hey Stevie"] {
    precondition(score(negative) == "reject")
  }
  let dc = [Float](repeating: 0.25, count: 16000)
  precondition(abs(highPass(dc).last!) < 0.00001)
  let mixed = mix(dc, db: -3, seed: 42)
  precondition(mixed == mix(dc, db: -3, seed: 42))
  precondition(abs(20 * log10(rms(dc) / rms(zip(mixed, dc).map(-))) + 3) < 0.01)
  print("Tests passed")
} else {
  do {
    let complete = try await run(reverse: CommandLine.arguments.contains("--reverse"))
    if !complete { exit(2) }
  } catch {
    FileHandle.standardError.write(Data("Replay failed: \(error)\n".utf8))
    exit(1)
  }
}
