import AVFoundation
import Foundation

@main struct SpeechRateTests {
  @MainActor static func main() async {
    let id = UUID().uuidString
    let store = UserDefaults(suiteName: id)!
    defer { store.removePersistentDomain(forName: id) }
    let voice = Voice(defaults: store)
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
    await checkPlayback(store)
    print("PASS: speech rate, pause timing, persistence, and synthetic playback lifecycle")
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

  private static func drainMainQueue() async {
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
    }
  }
}
