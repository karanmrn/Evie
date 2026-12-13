// Run via Tests/voice-latency.sh. All times are relative to the last clip frame,
// including any trailing silence in the generated file. PCM is not audible onset.
#if DRAFT_REPLAY && COMPANION_TEST
  import Speech

  @MainActor @main struct VoiceLatency {
    final class Marks {
      var decision: ContinuousClock.Instant?
      var transcriptMatches = false
      var text: ContinuousClock.Instant?
      var pcm: ContinuousClock.Instant?
    }

    static func fail(_ reason: String) -> Never {
      print("Voice latency probe failed: \(reason)")
      exit(1)
    }

    static func main() async throws {
      let args = Array(CommandLine.arguments.dropFirst())
      guard args.isEmpty || (args.count == 2 && args[0] == "--lm-studio" && !args[1].isEmpty)
      else { exit(2) }
      let model = args.last
      let suite = UUID().uuidString
      let defaults = UserDefaults(suiteName: suite)!
      defer { defaults.removePersistentDomain(forName: suite) }
      let marks = Marks()
      let companion = Companion(
        vault: Vault(root: URL(fileURLWithPath: "empty-vault")), defaults: defaults
      ) { prompt, _, partial in
        @MainActor func publish(_ value: String) {
          if marks.text == nil && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            marks.text = .now
          }
          partial(value)
        }
        if let model {
          let answer = try await LMStudio.ask(prompt, model: model, onText: publish)
          if marks.text == nil { publish(answer) }
          return answer
        }
        publish("Rain forms")
        let answer = "Rain forms when water droplets in clouds grow heavy enough to fall."
        publish(answer)
        return answer
      }
      companion.backend = model.map { LMStudio.prefix + $0 } ?? "fake"
      companion.audible = true
      let voice = companion.voice
      defer { voice.stop() }
      let receive = voice.receive
      voice.receive = { command in
        guard marks.decision == nil else { return }
        marks.decision = .now
        marks.transcriptMatches =
          command.lowercased().split(whereSeparator: { !$0.isLetter })
          == ["explain", "how", "rain", "forms", "in", "one", "sentence"]
        receive?(command)
      }
      voice.replayOutput = { @Sendable buffer in
        guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 1 else { return }
        let time = ContinuousClock.now
        DispatchQueue.main.async {
          if marks.pcm == nil { marks.pcm = time }
        }
      }

      let file = try AVAudioFile(forReading: URL(fileURLWithPath: "question.aiff"))
      let format = file.processingFormat
      guard file.length > 0 else { fail("empty synthetic clip") }
      voice.beginReplay(draft: false, armed: true)
      guard let request = voice.replayRequest else { fail("offline English speech unavailable") }
      let clock = ContinuousClock()
      let start = clock.now
      let frames: AVAudioFrameCount = 1024
      while file.framePosition < file.length {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        try file.read(into: buffer)
        guard buffer.frameLength > 0 else { fail("unexpected end of clip") }
        let elapsed = Double(file.framePosition) / format.sampleRate
        try await clock.sleep(until: start.advanced(by: .seconds(elapsed)))
        guard voice.replayRequest === request, voice.enabled else { fail("early turn end") }
        voice.appendReplay(buffer)
      }
      let end = clock.now
      // Do not call endAudio(): a forced final would bypass Voice's quiet timer.
      while marks.decision == nil {
        guard voice.enabled, voice.replayRequest === request, end.duration(to: .now) < .seconds(8)
        else { fail("no recognized command") }
        let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        silence.frameLength = frames
        for channel in 0..<Int(format.channelCount) {
          silence.floatChannelData![channel].update(repeating: 0, count: Int(frames))
        }
        voice.appendReplay(silence)
        try await Task.sleep(for: .seconds(Double(frames) / format.sampleRate))
      }
      while marks.pcm == nil && end.duration(to: .now) < .seconds(60) {
        try await Task.sleep(for: .milliseconds(10))
      }
      guard let decision = marks.decision, let text = marks.text, let pcm = marks.pcm,
        end <= decision, decision <= text, text <= pcm
      else { fail("missing or unordered answer text / synthesized PCM") }
      func ms(_ mark: ContinuousClock.Instant) -> Double {
        let parts = end.duration(to: mark).components
        return Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
      }
      print("backend=\(model == nil ? "fake" : "lm-studio") origin=clip_end")
      print("transcript_matches=\(marks.transcriptMatches)")
      print("decision_ms=\(ms(decision)) first_text_ms=\(ms(text)) first_pcm_ms=\(ms(pcm))")
    }
  }
#endif
