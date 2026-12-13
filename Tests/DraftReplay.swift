// Optional Apple Speech integration test. Compile with -D DRAFT_REPLAY.
// Provide a synthetic English speech file only. Never opens the microphone.
import Speech

@main struct DraftReplay {
  @MainActor static func main() async throws {
    guard CommandLine.arguments.count == 2 else { exit(2) }
    let voice = Voice(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    var deliveries: [String] = []
    voice.draftReady = { deliveries.append($0) }
    voice.receive = { _ in fatalError("Draft dispatched a command") }
    var failed = false
    for mode in ["direct", "switch", "settled", "cancel", "switch", "cancel", "switch", "switch"] {
      voice.stop()
      deliveries.removeAll()
      voice.beginReplay(draft: mode == "direct")
      if mode != "direct" {
        if mode == "settled" { try await Task.sleep(for: .milliseconds(350)) }
        voice.dictate()
      }
      guard let request = voice.replayRequest, voice.dictating else { exit(2) }
      let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
      while file.framePosition < file.length {
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024)!
        try file.read(into: buffer)
        if buffer.frameLength == 0 { break }
        request.append(buffer)
      }
      voice.finishDraft()
      if mode == "cancel" {
        voice.stop()
        try await Task.sleep(for: .milliseconds(500))
      } else {
        for _ in 0..<80 {
          if !voice.dictating { break }
          try await Task.sleep(for: .milliseconds(40))
        }
      }
      let correct =
        mode == "cancel" ? deliveries.isEmpty : deliveries.count == 1 && !deliveries[0].isEmpty
      let passed = correct && !voice.enabled && !voice.dictating
      print(mode, passed ? "PASS" : "FAIL")
      if !passed { failed = true }
      try await Task.sleep(for: .milliseconds(200))
    }
    for cancel in [false, true] {
      deliveries.removeAll()
      var trials: [String] = []
      voice.beginReplay(draft: true, trial: .hello) { words in trials.append(words) }
      let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
      let buffer = AVAudioPCMBuffer(
        pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
      try file.read(into: buffer)
      voice.appendReplay(buffer)
      voice.finishDraft()
      if cancel { voice.stop() }
      for _ in 0..<80 {
        if !voice.enabled { break }
        try await Task.sleep(for: .milliseconds(40))
      }
      try await Task.sleep(for: .milliseconds(300))
      let ok =
        !voice.enabled && deliveries.isEmpty
        && (cancel ? trials.isEmpty : trials.count == 1 && !trials[0].isEmpty)
      print("trial cancel=\(cancel)", ok ? "PASS" : "FAIL")
      if !ok { failed = true }
    }
    if failed { exit(1) }
  }
}
