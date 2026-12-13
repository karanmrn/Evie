import Foundation

ggml_backend_load_all_from_path("/opt/homebrew/opt/ggml/libexec")
guard ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU) != nil,
  ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_GPU) != nil
else { exit(4) }
let challenge = true
let voices = ["Samantha", "Daniel", "Karen", "Moira"]
let prompts = [
  ("bare", "Hey Evie"), ("question", "Hey Evie what time is it"),
  ("siri", "Hey Siri what time is it"), ("near", "Hey Eva"),
  ("hello", "Hello Evie"), ("ivy", "Hey Ivy"), ("mention", "I spoke to Evie yesterday"),
  ("vehicle", "Hey EV chargers are expensive"),
]
let levels = [6]
let directory = URL(fileURLWithPath: CommandLine.arguments[2])
let frames = CommandLine.arguments[3] == "frames"
var streams = [String: Stream]()
var clips = [(String, [Float])]()
for (v, voice) in voices.enumerated() {
  if frames {
    let greeting = try render(voice, "Hey Evie", directory.appendingPathComponent("start-\(v).wav"))
    let rest = try render(
      voice, "what time is it", directory.appendingPathComponent("end-\(v).wav"))
    let start = Array(greeting[...greeting.lastIndex(where: { abs($0) > 0.005 })!])
    let tail = Array(rest[rest.firstIndex(where: { abs($0) > 0.005 })!...])
    for pause in [200, 450] {
      let sequence = start + [Float](repeating: 0, count: pause * 16) + tail
      for level in ["clean", "6"] {
        streams[voice + "," + level, default: Stream()].append("pause\(pause)", sequence)
      }
    }
  }
  for (p, prompt) in prompts.enumerated() {
    let clean = try render(voice, prompt.1, directory.appendingPathComponent("\(v)-\(p).wav"))
    if frames {
      for level in ["clean", "6"] {
        streams[voice + "," + level, default: Stream()].append(prompt.0, clean)
      }
      continue
    }
    for level in [nil] + levels.map(Optional.some) {
      let seed = UInt64(42 + v * prompts.count + p)
      let audio = level.map { mix(clean, db: $0, seed: seed) } ?? clean
      let gain = 0.95 / audio.map(abs).max()!
      let pcm = audio.map { Float(Int16(($0 * gain * 32768).rounded())) / 32768 }
      clips.append(("\(voice),\(prompt.0),\(level.map(String.init) ?? "clean")", pcm))
    }
  }
}
print(
  frames
    ? "gate,voice,snr,kind,segments,result,delay_ms,decode_ms"
    : "mode,context,voice,kind,snr,result,ms")
for gpu in [true, false] {
  if frames && !gpu { break }
  var config = whisper_context_default_params()
  config.use_gpu = gpu
  let start = ContinuousClock.now
  guard let ctx = whisper_init_from_file_with_params(CommandLine.arguments[1], config) else {
    exit(2)
  }
  defer { whisper_free(ctx) }
  let mode = gpu ? "gpu" : "cpu"
  fputs("\(mode) init ms: \(start.duration(to:.now) / .milliseconds(1))\n", stderr)
  for context: Int32 in [0, 256] {
    var options = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
    options.print_progress = false
    options.print_realtime = false
    options.print_timestamps = false
    options.no_context = true
    options.temperature_inc = 0
    options.n_threads = 4
    options.audio_ctx = context
    if frames {
      func decode(_ pcm: [Float]) -> String {
        let rc = pcm.withUnsafeBufferPointer {
          whisper_full(ctx, options, $0.baseAddress, Int32($0.count))
        }
        guard rc == 0 else { exit(3) }
        return (0..<whisper_full_n_segments(ctx)).map {
          String(cString: whisper_full_get_segment_text(ctx, $0))
        }.joined()
      }
      _ = decode([Float](repeating: 0, count: 16000))
      for (i, key) in streams.keys.sorted().enumerated() {
        streams[key]!.replay(key, seed: UInt64(123 + i), decode: decode)
      }
      break
    }
    for i in -1..<clips.count {
      let (label, pcm) = clips[max(0, i)]
      precondition(context == 0 || pcm.count < Int(context) * 320)
      let t = ContinuousClock.now
      let rc = pcm.withUnsafeBufferPointer {
        whisper_full(ctx, options, $0.baseAddress, Int32($0.count))
      }
      guard rc == 0 else { exit(3) }
      let text = (0..<whisper_full_n_segments(ctx)).map {
        String(cString: whisper_full_get_segment_text(ctx, $0))
      }.joined()
      let ms = t.duration(to: .now) / .milliseconds(1)
      if i < 0 {
        fputs("\(mode) ctx \(context) warmup ms: \(ms)\n", stderr)
        continue
      }
      print("\(mode),\(context),\(label),\(score(text)),\(ms)")
      fflush(stdout)
    }
  }
}
