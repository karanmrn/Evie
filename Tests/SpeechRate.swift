import AVFoundation
import Foundation

@main struct SpeechRateTests {
  @MainActor static func main() {
    let id = UUID().uuidString
    let store = UserDefaults(suiteName: id)!
    defer { store.removePersistentDomain(forName: id) }
    let voice = Voice(defaults: store)
    let normal = voice.utterance("Normal")
    precondition(normal.rate == AVSpeechUtteranceDefaultSpeechRate)
    voice.speed = 0.75
    precondition(voice.utterance("Slow").rate < normal.rate)
    voice.speed = 1.25
    let restored = Voice(defaults: store)
    let fast = restored.utterance("Fast")
    precondition(restored.speed == 1.25 && fast.rate > normal.rate)
    precondition(fast.voice?.identifier == normal.voice?.identifier)
    voice.speed = 1
    precondition(Voice(defaults: store).utterance("Reset").rate == normal.rate)
    print("PASS: speech rate, voice stability, persistence and reset")
  }
}
