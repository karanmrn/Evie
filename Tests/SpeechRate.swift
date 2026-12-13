import AVFoundation
import Foundation
import SoundAnalysis
import os

@main struct SpeechRateTests {
  @MainActor static func main() async throws {
    let id = UUID().uuidString
    let store = UserDefaults(suiteName: id)!
    defer { store.removePersistentDomain(forName: id) }
    let voice = Voice(defaults: store)
    precondition(VoiceTrial.hey.matches(["Hey, Evie!"]))
    precondition(!VoiceTrial.hey.matches(["Hey Siri", "Hey Evie"]))
    precondition(!VoiceTrial.hey.matches(["Hey Evie delete everything"]))
    precondition(!VoiceTrial.hey.matches(["Hello Evie"]))
    precondition(VoiceTrial.hello.matches(["Hello Evie"]))
    precondition(VoiceTrial.name.matches(["Evie"]))
    precondition(VoiceTrial.question.matches(["How does rain form?"]))
    precondition(!VoiceTrial.question.matches(["How does rain fall?"]))
    precondition(!VoiceTrial.question.matches([]))
    precondition(!VoiceTrial.question.matches(["How does rain form 123"]))
    precondition(!voice.preferHey)
    voice.preferHey = true
    voice.stop()
    precondition(Voice(defaults: store).preferHey)
    voice.preferHey = false
    precondition(voice.endOfSpeechPauseMilliseconds(for: nil) == 1250)
    precondition(voice.endOfSpeechPauseMilliseconds(for: "") == 700)
    precondition(voice.endOfSpeechPauseMilliseconds(for: "hello") == 800)
    precondition(!voice.followUp)
    precondition(voice.canDictate)
    precondition(!voice.isSpeaking)
    voice.state = "Speaking · mic paused"
    precondition(!voice.canDictate && voice.isSpeaking)
    voice.state = "Requesting access…"
    precondition(!voice.canDictate)
    voice.stop()
    voice.followUp = true
    let cancelled = voice.prepareReply()
    voice.stop()
    voice.updateReply(cancelled, text: "Must not play.", final: true, spoken: true)
    precondition(!voice.followUp && voice.state == "Mic off" && !voice.enabled)
    let replaced = voice.prepareReply()
    let active = voice.prepareReply()
    voice.updateReply(replaced, text: "Must not play.", final: true, spoken: true)
    voice.updateReply(active, text: "Unfinished", final: false, spoken: true)
    precondition(voice.state == "Mic off")
    voice.cancelReply()
    var selections = 0
    var choice = VoiceChoice()
    let now = ContinuousClock.now
    for offset in [0, 1, 59, 60] {
      _ = choice.selected(at: now.advanced(by: .seconds(offset))) {
        selections += 1
        return []
      }
    }
    precondition(selections == 2)
    checkVoiceCommands(store)
    let normal = voice.utterance("Normal")
    precondition(normal.rate == AVSpeechUtteranceDefaultSpeechRate)
    voice.speed = 0.75
    precondition(voice.utterance("Slow").rate < normal.rate)
    voice.speed = 1.25
    voice.extraEndOfSpeechPause = 0.4
    precondition(voice.endOfSpeechPauseMilliseconds(for: nil) == 1650)
    precondition(voice.endOfSpeechPauseMilliseconds(for: "") == 1100)
    precondition(voice.endOfSpeechPauseMilliseconds(for: "hello") == 1200)
    let restored = Voice(defaults: store)
    let fast = restored.utterance("Fast")
    precondition(restored.speed == 1.25 && fast.rate > normal.rate)
    precondition(restored.extraEndOfSpeechPause == 0.4)
    precondition(fast.voice?.identifier == normal.voice?.identifier)
    voice.speed = 1
    voice.extraEndOfSpeechPause = 0
    let reset = Voice(defaults: store)
    precondition(reset.utterance("Reset").rate == normal.rate)
    precondition(reset.endOfSpeechPauseMilliseconds(for: "hello") == 800)
    store.set(9.0, forKey: "extraEndOfSpeechPause")
    precondition(Voice(defaults: store).extraEndOfSpeechPause == 0)
    var warmWrites: [String] = []
    var discarded: Voice.SpeechBufferCallback?
    let silent = Voice(
      defaults: store,
      writeSpeech: { utterance, callback in
        warmWrites.append(utterance.speechString)
        discarded = callback
      })
    silent.enabled = true
    silent.prepareSpeechIfNeeded(draft: false)
    silent.shouldAcknowledge = { true }
    silent.prepareSpeechIfNeeded(draft: true)
    precondition(warmWrites.isEmpty)
    silent.prepareSpeechIfNeeded(draft: false)
    silent.prepareSpeechIfNeeded(draft: false)
    precondition(warmWrites == ["Ready."] && !silent.isSpeaking)
    silent.stop()
    let frame = AVAudioPCMBuffer(
      pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!,
      frameCapacity: 256)!
    frame.frameLength = 256
    discarded?(frame)
    await drainMainQueue()
    precondition(!silent.enabled && !silent.isSpeaking && silent.level == 0)
    await checkPlayback(store)
    try await checkWakeSpeechDiagnostic()
    print("PASS: speech rate, pause timing, persistence, synthetic playback and wake diagnostic")
  }

  @MainActor private static func checkVoiceCommands(_ store: UserDefaults) {
    var rendered: [String?] = []
    let output = Voice(
      defaults: store, writeSpeech: { line, _ in rendered.append(line.voice?.identifier) })
    let fallback = output.utterance("Default").voice?.identifier
    let listing = output.voiceCommand("VOICES", typed: true)!
    precondition(output.voiceCommand("voices", typed: false) == nil)
    precondition(output.voiceCommand("voiceover", typed: true) == nil)
    let installed = AVSpeechSynthesisVoice.speechVoices().filter {
      !$0.voiceTraits.contains(.isPersonalVoice) && $0.language.hasPrefix("en-")
    }
    var missing = VoiceChoice()
    missing.identifier = "uninstalled-voice"
    precondition(missing.selected(available: { installed })?.identifier == fallback)
    if installed.contains(where: { $0.name == "Samantha" && $0.language == "en-US" }) {
      precondition(output.utterance("Fallback").voice?.name == "Samantha")
    }
    for item in installed {
      precondition(listing.contains("\(item.name) (\(item.language))"))
    }
    if let item = installed.first(where: { $0.identifier != fallback && $0.name != "Samantha" }) {
      let command = "voice \(item.name.lowercased()) (\(item.language))"
      precondition(output.voiceCommand(command, typed: false) == nil)
      precondition(output.utterance("Still default").voice?.identifier == fallback)
      let sameName = installed.filter { $0.name.caseInsensitiveCompare(item.name) == .orderedSame }
      if Set(sameName.map(\.language)).count == 1 {
        precondition(output.voiceCommand("voice " + item.name, typed: true) != nil)
        precondition(output.utterance("By name").voice?.name == item.name)
      }
      precondition(output.voiceCommand(command, typed: true) != nil)
      let selected = output.utterance("Changed").voice!
      precondition(selected.name == item.name && selected.language == item.language)
      precondition(output.voiceCommand("voice default", typed: false) == nil)
      precondition(output.voiceCommand("voice nonexistent-xyz", typed: true) != nil)
      precondition(
        Voice(defaults: store).utterance("Restored").voice?.identifier == selected.identifier)
      output.enabled = true
      output.shouldAcknowledge = { true }
      output.prepareSpeechIfNeeded(draft: false)
      output.enabled = false
      output.speak("Preview")
      output.stop()
      let reply = output.prepareReply()
      output.updateReply(reply, text: "First answer. Next", final: false, spoken: true)
      output.cancelReply()
      precondition(rendered == Array(repeating: selected.identifier, count: 3))
    }
    precondition(output.voiceCommand("voice default", typed: true) != nil)
    precondition(output.utterance("Reset").voice?.identifier == fallback)
    precondition(Voice(defaults: store).utterance("Restored default").voice?.identifier == fallback)
  }

  @MainActor private static func checkPlayback(_ store: UserDefaults) async {
    var callbacks: [Voice.SpeechBufferCallback] = []
    var resumeArmed: [Bool] = []
    let voice = Voice(
      defaults: store,
      writeSpeech: { _, callback in
        callbacks.append(callback)
      }, onPlaybackFinished: { resumeArmed.append($0) })
    let end = AVAudioPCMBuffer(
      pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)!,
      frameCapacity: 1)!

    let cancelled = voice.prepareReply()
    voice.updateReply(cancelled, text: "First answer. Next", final: false, spoken: true)
    precondition(callbacks.count == 1)
    voice.cancelReply()
    let active = voice.prepareReply()
    voice.followUp = true
    voice.updateReply(active, text: "Replacement answer.", final: true, spoken: true)
    precondition(callbacks.count == 2)
    callbacks[0](end)
    await drainMainQueue()
    precondition(
      resumeArmed.isEmpty && voice.state.hasPrefix("Speaking"),
      "A cancelled synthesis callback must not finish the replacement")

    callbacks[1](end)
    await drainMainQueue()
    guard resumeArmed == [false] else {
      print("FAIL: a reply that produced no playable audio requested a follow-up")
      exit(EXIT_FAILURE)
    }
    precondition(voice.state == "Mic off" && !voice.enabled)

    // A silent acknowledgement must not open an unexpected listening window.
    voice.speak("I'm here.", armAfter: true)
    precondition(callbacks.count == 3)
    callbacks[2](end)
    await drainMainQueue()
    precondition(resumeArmed == [false, false])

    voice.speak("Cancelled preview")
    precondition(callbacks.count == 4)
    voice.stop()
    callbacks[3](end)
    await drainMainQueue()
    precondition(resumeArmed == [false, false] && voice.state == "Mic off")
  }

  private final class SyntheticRequest: NSObject, SNRequest {}

  private static func checkWakeSpeechDiagnostic() async throws {
    let transcript = "Matched: Hey Evie"
    precondition(WakeSpeechStatus.waiting.detail == "Speech detection: waiting for audio")
    precondition(
      WakeSpeechStatus(confidence: 0.8).appending(to: transcript)
        == "Matched: Hey Evie · Speech detected")
    precondition(WakeSpeechStatus(confidence: 0.49).detail == "No speech detected")
    precondition(WakeSpeechStatus(confidence: nil).detail == "No speech detected")
    precondition(
      WakeSpeechStatus.unavailable.appending(to: transcript)
        == "Matched: Hey Evie · Speech detection unavailable")

    let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8_192)!
    pcm.frameLength = pcm.frameCapacity
    pcm.floatChannelData![0].update(repeating: 0, count: Int(pcm.frameLength))
    let result = OSAllocatedUnfairLock<WakeSpeechStatus?>(initialState: nil)
    let stream = try WakeSpeechStream(format: format) { status in
      result.withLock { if $0 != .unavailable { $0 = status } }
    }
    defer { stream.stop() }
    for _ in 0..<4 { precondition(stream.append(pcm)) }
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while result.withLock({ $0 == nil }), ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    let observed = result.withLock { $0 }
    precondition(
      observed == .notDetected, "Synthetic silence returned: \(String(describing: observed))")
    stream.request(SyntheticRequest(), didFailWithError: CancellationError())
    precondition(result.withLock { $0 } == .unavailable)
    precondition(!stream.append(pcm), "A failed stream must not accept more audio")
    stream.stop()
    stream.stop()

    var admission = WakeSpeechAdmission()
    let positions = (0..<4).map { _ in admission.reserve(frames: 1_024) }
    precondition(positions == [0, 1_024, 2_048, 3_072])
    precondition(admission.reserve(frames: 1_024) == nil, "The queue must be bounded")
    admission.release()
    precondition(admission.reserve(frames: 1_024) == 5_120, "Dropped audio leaves a timestamp gap")
    admission.stopped = true
    admission.release()
    precondition(admission.reserve(frames: 1_024) == nil)
    var fresh = WakeSpeechAdmission()
    precondition(fresh.reserve(frames: 8_193) == nil, "Oversized buffers must not be copied")
    precondition(fresh.reserve(frames: 1_024) == 8_193)
  }

  private static func drainMainQueue() async {
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
    }
  }
}
