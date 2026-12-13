import Foundation
import Speech

// Offline only. No input device, playback, model, or live cancellation path.
private enum Policy: String, CaseIterable {
  case twoWords, immediate, exactFinal

  func triggers(_ words: [String], final: Bool) -> Bool {
    let explicit = [["stop"], ["cancel"], ["please", "stop"], ["stop", "talking"]].contains(words)
    switch self {
    case .twoWords: return words.count >= 2
    case .immediate: return explicit
    case .exactFinal: return final && explicit
    }
  }
}

@main struct TranscriptProbe {
  @MainActor static func main() async {
    guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
      recognizer.supportsOnDeviceRecognition, recognizer.isAvailable
    else { fatalError("On-device US English speech is unavailable") }
    recognizer.queue = .main
    for file in CommandLine.arguments.dropFirst() {
      let url = URL(fileURLWithPath: file)
      let request = SFSpeechURLRecognitionRequest(url: url)
      request.requiresOnDeviceRecognition = true
      request.shouldReportPartialResults = true
      var triggered = Set<Policy>()
      var done = false
      var scored = false
      let task = recognizer.recognitionTask(with: request) { result, error in
        guard !done else { return }
        if let result {
          let words = result.bestTranscription.formattedString.lowercased()
            .split(whereSeparator: { !$0.isLetter }).map(String.init)
          for policy in Policy.allCases where policy.triggers(words, final: result.isFinal) {
            triggered.insert(policy)
          }
          scored = result.isFinal && !words.isEmpty
          done = result.isFinal
        }
        if error != nil { done = true }
      }
      for _ in 0..<100 {
        if done { break }
        try? await Task.sleep(for: .milliseconds(50))
      }
      done = true
      task.cancel()
      let flags = Policy.allCases.map { triggered.contains($0) ? "1" : "0" }.joined(separator: " ")
      print(url.lastPathComponent, scored ? flags : "incomplete")
    }
  }
}
