// swiftc -D DRAFT_REPLAY Core.swift SpeechActivity.swift Voice.swift Tests/GreetingReplay.swift
#if DRAFT_REPLAY
  import Foundation

  @main struct GreetingReplay {
    @MainActor static func main() async throws {
      let id = UUID().uuidString
      let defaults = UserDefaults(suiteName: id)!
      defer { defaults.removePersistentDomain(forName: id) }
      let names = [
        "quiet", "continuous", "Siri revision", "alternate", "no frames", "resumed",
        "extra pause", "no onset", "brief interruption", "duplicate greeting",
        "revised after duplicate",
      ]
      let voices = names.map { _ in Voice(defaults: defaults) }
      voices[6].extraEndOfSpeechPause = 0.2
      var decisions = Array(repeating: [String?](), count: voices.count)
      var times = Array(repeating: 0.0, count: voices.count)
      let start = ContinuousClock.now
      for (i, voice) in voices.enumerated() {
        voice.replayDecision = { command in
          decisions[i].append(command)
          times[i] = start.duration(to: .now) / .milliseconds(1)
        }
        if i != 4 && i != 7 {
          for _ in 0..<10 { voice.observeInput(rms: 0.03, duration: .milliseconds(20)) }
        }
        voice.replayPartial(i == 3 ? ["Hey Ivy", "Hey Evie"] : ["Hey Evie"])
      }
      for tick in 1...42 {
        try await Task.sleep(
          until: start.advanced(by: .milliseconds(tick * 20)), clock: .continuous)
        for (i, voice) in voices.enumerated() where i != 4 {
          let talking = i == 1 || (i == 5 && tick >= 22) || (i == 8 && tick == 23)
          voice.observeInput(rms: talking ? 0.03 : 0, duration: .milliseconds(20))
        }
        if tick == 18 { voices[2].replayPartial(["Hey Siri", "Hey Evie"]) }
        if [16, 20, 24].contains(tick) {
          voices[9].replayPartial(["Hey Evie"])
          if tick < 22 { voices[10].replayPartial(["Hey Evie"]) }
        }
        if tick == 22 { voices[10].replayPartial(["Hey Siri", "Hey Evie"]) }
      }
      for i in [1, 5] {
        voices[i].replayPartial(["Hey Evie how does rain form"])
        for _ in 0..<30 { voices[i].observeInput(rms: 0, duration: .milliseconds(20)) }
      }
      try await Task.sleep(for: .milliseconds(950))
      for i in names.indices { print(names[i], Int(times[i]), "ms", decisions[i]) }
      guard decisions[0] == [""], (500..<650).contains(times[0]),
        decisions[1] == ["how does rain form"], decisions[5] == decisions[1],
        decisions[2] == [nil], decisions[10] == [nil],
        decisions[9] == [""], (500..<650).contains(times[9]),
        [3, 4, 7, 8].allSatisfy({ decisions[$0] == [""] && times[$0] >= 700 }),
        decisions[6] == [""], times[6] >= 900
      else { exit(1) }
    }
  }
#endif
