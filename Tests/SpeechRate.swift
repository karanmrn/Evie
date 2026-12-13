import AVFoundation
import Foundation

@main struct SpeechRateTests {
  @MainActor static func main() {
    let id = UUID().uuidString
    let store = UserDefaults(suiteName: id)!
    defer { store.removePersistentDomain(forName: id) }
    let voice = Voice(defaults: store)
    precondition(voice.endOfSpeechPauseMilliseconds(for: nil) == 1250)
    precondition(voice.endOfSpeechPauseMilliseconds(for: "") == 700)
    precondition(voice.endOfSpeechPauseMilliseconds(for: "hello") == 800)
    precondition(!voice.followUp)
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
    print("PASS: speech rate, voice stability, pause timing, persistence and reset")
  }
}
