import Speech

func score(_ raw: String) -> String {
  let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
  guard let tail = voiceTurn(text, match: wakeCommand([text]), armed: false) else {
    return "reject"
  }
  let words = tail.lowercased().split { !$0.isLetter && !$0.isNumber }
  return words.elementsEqual(["what", "time", "is", "it"]) ? "full" : "wake"
}

func execute(_ args: [String]) throws -> String {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
  process.arguments = args
  let pipe = Pipe()
  process.standardOutput = pipe
  try process.run()
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  guard process.terminationStatus == 0 else { throw CocoaError(.executableRuntimeMismatch) }
  return String(decoding: data, as: UTF8.self)
}

@MainActor
func compare() async throws {
  guard let apple = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
    apple.isAvailable, apple.supportsOnDeviceRecognition
  else { exit(2) }
  apple.queue = .main
  let model = CommandLine.arguments[1]
  let context = CommandLine.arguments.last == "--hint" ? ["--prompt", "Hey Evie"] : []
  let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
  let raw = dir.appendingPathComponent("input.pcm")
  let wav = dir.appendingPathComponent("input.wav")
  var incomplete = false
  print(
    challenge ? "voice,kind,snr,apple,base,small,base_ms,small_ms" : "voice,kind,snr,apple,whisper")
  for (v, voice) in voices.enumerated() {
    for (p, prompt) in prompts.enumerated() {
      let clean = try render(voice, prompt.1, dir.appendingPathComponent("\(v)-\(p).wav"))
      let seed = UInt64(42 + v * prompts.count + p)
      for level in [nil] + levels.map(Optional.some) {
        let audio = level.map { mix(clean, db: $0, seed: seed) } ?? clean
        let gain = 0.95 / audio.map(abs).max()!
        let pcm = audio.map { Int16(($0 * gain * 32768).rounded()) }
        try pcm.withUnsafeBytes { try Data($0).write(to: raw) }
        _ = try execute([
          "ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-f", "s16le",
          "-ar", "16000", "-ac", "1", "-i", raw.path, "-c:a", "copy", wav.path,
        ])
        let a = try await recognize(pcm.map { Float($0) / 32768 }, using: apple)
        func decode(_ path: String) throws -> (String, Int) {
          let start = DispatchTime.now().uptimeNanoseconds
          let result = score(
            try execute(
              [
                "whisper-cli", "-ng", "-np", "-nt", "-nf", "-l", "en",
                "-m", path, "-f", wav.path,
              ] + context))
          return (result, Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000))
        }
        var w: String
        if challenge {
          let small = CommandLine.arguments[3]
          let reverse = (v + p + (level == nil ? 0 : 1)) % 2 == 1
          let first = try decode(reverse ? small : model)
          let second = try decode(reverse ? model : small)
          let (b, s) = reverse ? (second, first) : (first, second)
          w = "\(b.0),\(s.0),\(b.1),\(s.1)"
        } else {
          w = try decode(model).0
        }
        if !["wake", "full", "reject"].contains(a) { incomplete = true }
        print("\(voice),\(prompt.0),\(level.map(String.init) ?? "clean"),\(a),\(w)")
        fflush(stdout)
      }
    }
  }
  if incomplete { exit(2) }
}
