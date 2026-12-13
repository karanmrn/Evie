// Synthetic six-file groups only. See research/voice/tuning.md for order.
import Speech

@main
struct WakeTuning {
  @MainActor static func main() async throws {
    guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
      recognizer.isAvailable, recognizer.supportsOnDeviceRecognition
    else {
      print("On-device speech unavailable")
      exit(2)
    }
    recognizer.queue = .main
    let files = CommandLine.arguments.dropFirst()
    guard !files.isEmpty, files.count.isMultiple(of: 6) else {
      print("Expected groups of six synthetic samples")
      exit(2)
    }
    let variants = [
      ("current", ["Evie", "Hey Evie", "Hey Evie how are you", "Okay Evie"]),
      ("phrase", ["Hey Evie"]),
      ("name", ["Evie"]),
      ("none", []),
    ]
    print("sample variant finalMatch anyMatch finalHeySiri")
    for (index, path) in files.enumerated() {
      for (name, hints) in variants {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.taskHint = .search
        request.contextualStrings = hints
        request.shouldReportPartialResults = true
        var finalMatch: Bool?
        var siri = false
        var anyMatch = false
        var previous = false
        var failed = false
        let task = recognizer.recognitionTask(with: request) { result, error in
          guard let result else {
            failed = error != nil
            return
          }
          let candidates = result.transcriptions.prefix(3).map {
            $0.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
          }
          let match = wakeCommand(candidates, previousGreeting: previous)
          anyMatch = anyMatch || match != nil
          previous = match == ""
          if result.isFinal {
            siri = candidates.first?.lowercased().split { !$0.isLetter } == ["hey", "siri"]
            finalMatch = match != nil
          }
        }
        while file.framePosition < file.length {
          let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024)!
          try file.read(into: b)
          if b.frameLength == 0 { break }
          request.append(b)
        }
        request.endAudio()
        for _ in 0..<100 {
          if finalMatch != nil || failed { break }
          try await Task.sleep(for: .milliseconds(100))
        }
        task.cancel()
        guard let matched = finalMatch else {
          print("Recognition incomplete for sample", path)
          exit(2)
        }
        print(index + 1, name, matched, anyMatch, siri)
      }
    }
  }
}
