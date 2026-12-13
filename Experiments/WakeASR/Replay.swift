import AVFoundation
import Speech

func rms(_ samples: [Float]) -> Float {
  sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count))
}

// Seeded low-frequency rumble with a broadband floor.
func mix(_ samples: [Float], db: Int, seed: UInt64) -> [Float] {
  var state = seed
  var low: Float = 0
  let noise = samples.map { _ -> Float in
    state = state &* 6_364_136_223_846_793_005 &+ 1
    let white = Float(state >> 40) / 8_388_608 - 1
    low += 0.03 * (white - low)
    return low + 0.035 * white
  }
  let gain = rms(samples) / (rms(noise) * pow(10, Float(db) / 20))
  return zip(samples, noise).map { $0 + gain * $1 }
}

// Two cascaded one-pole DC blockers, each approximately 150 Hz at 16 kHz.
func highPass(_ samples: [Float]) -> [Float] {
  var output = samples
  for _ in 0..<2 {
    var low: Float = 0
    for i in output.indices {
      low += 0.057 * (output[i] - low)
      output[i] -= low
    }
  }
  return output
}

func render(_ voice: String, _ prompt: String, _ url: URL) throws -> [Float] {
  let say = Process()
  say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
  say.arguments = ["-o", url.path, "--data-format=LEI16@16000", "-r", "175", "-v", voice, prompt]
  try say.run()
  say.waitUntilExit()
  guard say.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
  let file = try AVAudioFile(forReading: url)
  let format = file.processingFormat
  guard format.sampleRate == 16000, format.channelCount == 1,
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))
  else { throw CocoaError(.fileReadCorruptFile) }
  try file.read(into: buffer)
  let samples = Array(
    UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
  precondition(rms(samples) > 0)
  return samples
}

@MainActor
func recognize(_ samples: [Float], using recognizer: SFSpeechRecognizer) async throws -> String {
  guard recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else { return "unavailable" }
  let request = SFSpeechAudioBufferRecognitionRequest()
  request.requiresOnDeviceRecognition = true
  request.contextualStrings = ["Hey Evie"]
  request.taskHint = .search
  request.shouldReportPartialResults = false
  let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
  var decision: String?
  let task = recognizer.recognitionTask(with: request) { result, error in
    guard decision == nil else { return }
    if let result, result.isFinal {
      decision = score(result.bestTranscription.formattedString)
    } else if let error {
      decision = "error-\((error as NSError).code)"
    }
  }
  defer { task.cancel() }
  for start in stride(from: 0, to: samples.count, by: 1024) {
    let chunk = samples[start..<min(start + 1024, samples.count)]
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(chunk.count))!
    buffer.frameLength = buffer.frameCapacity
    chunk.withUnsafeBufferPointer { source in
      buffer.floatChannelData![0].update(from: source.baseAddress!, count: chunk.count)
    }
    request.append(buffer)
  }
  request.endAudio()
  for _ in 0..<100 {
    if let decision { return decision }
    try await Task.sleep(for: .milliseconds(50))
  }
  return decision ?? "timeout"
}

@MainActor
func run(reverse: Bool) async throws -> Bool {
  guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
    recognizer.isAvailable, recognizer.supportsOnDeviceRecognition
  else {
    FileHandle.standardError.write(Data("On-device Speech unavailable\n".utf8))
    return false
  }
  recognizer.queue = .main
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: directory) }
  var index = 0
  var incomplete = false
  print("voice,id,kind,dB,first,raw,filtered")
  for voice in voices {
    for (id, prompt) in prompts.enumerated() {
      let samples = try render(
        voice, prompt.1, directory.appendingPathComponent("\(voice)-\(id).wav"))
      for level in levels {
        let noisy = mix(samples, db: level, seed: UInt64(42 + index))
        let filtered = highPass(noisy)
        let gain = 0.95 / max(noisy.map(abs).max()!, filtered.map(abs).max()!)
        let first = (index + index / levels.count + (reverse ? 1 : 0)) % 2
        var results = ["", ""]
        for arm in [first, 1 - first] {
          let audio = (arm == 0 ? noisy : filtered).map { $0 * gain }
          let result = try await recognize(audio, using: recognizer)
          results[arm] = result
          if !["wake", "full", "reject"].contains(result) { incomplete = true }
        }
        print("\(voice),\(id),\(prompt.0),\(level),\(first),\(results[0]),\(results[1])")
        fflush(stdout)
        index += 1
      }
    }
  }
  return !incomplete
}
