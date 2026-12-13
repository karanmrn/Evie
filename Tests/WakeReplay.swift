// Optional on-device integration probe. Supply synthetic speech files only.
// Reports matches by input position; never prints recognized speech.
import Speech

@main
struct WakeReplay {
  @MainActor static func main() async throws {
    guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
      recognizer.isAvailable, recognizer.supportsOnDeviceRecognition
    else {
      print("On-device speech unavailable")
      exit(2)
    }
    recognizer.queue = .main
    let files = CommandLine.arguments.dropFirst()
    guard !files.isEmpty else {
      print("Provide synthetic audio samples")
      exit(2)
    }
    for (index, path) in files.enumerated() {
      let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
      let request = SFSpeechAudioBufferRecognitionRequest()
      request.requiresOnDeviceRecognition = true
      request.taskHint = .search
      request.contextualStrings = wakeHints(
        focused: ProcessInfo.processInfo.environment["FOCUS_HEY"] == "1")
      request.shouldReportPartialResults = true
      var finalMatch: Bool?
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
        previous = match == ""
        if result.isFinal { finalMatch = match != nil }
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
        print("Recognition incomplete for sample", index + 1)
        exit(2)
      }
      print(index + 1, matched ? "match" : "no match")
    }
  }
}
