import AVFoundation
import Speech

let challenge = CommandLine.arguments.contains("--challenge")
let voices = ["Samantha", "Daniel", "Karen"] + (challenge ? ["Moira"] : [])
let prompts =
  [
    ("bare", "Hey Evie"), ("question", "Hey Evie what time is it"),
    ("siri", "Hey Siri what time is it"), ("near", "Hey Eva"),
  ]
  + (challenge
    ? [
      ("hello", "Hello Evie"), ("ivy", "Hey Ivy"), ("mention", "I spoke to Evie yesterday"),
      ("vehicle", "Hey EV chargers are expensive"),
    ] : [])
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
