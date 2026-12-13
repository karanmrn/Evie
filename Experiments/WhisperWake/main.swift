import AVFoundation
import Speech

let voices = ["Samantha", "Daniel", "Karen"]
let prompts = [
  ("bare", "Hey Evie"), ("question", "Hey Evie what time is it"),
  ("siri", "Hey Siri what time is it"), ("near", "Hey Eva"),
]
let levels = [6]

if CommandLine.arguments.contains("--test") {
  precondition(score(" Hey E.V.! ") == "wake")
  precondition(score("Hey, Evie! What time is it?") == "full")
  precondition(score("Evie what time") == "wake")
  for negative in ["Hey Siri what time is it", "Hey Eva", "", "Hey Eve"] {
    precondition(score(negative) == "reject")
  }
  print("Wake scoring tests passed")
} else {
  try await compare()
}
