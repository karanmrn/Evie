import SwiftUI

@main struct PanelLayoutTests {
  @MainActor static func main() {
    _ = NSApplication.shared
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let c = Companion(
      vault: Vault(root: root), defaults: UserDefaults(suiteName: UUID().uuidString)!)
    c.setup = false
    c.backend = "LM Studio · synthetic"
    func size() -> CGSize {
      NSHostingView(rootView: Panel(c: c, voice: c.voice)).fittingSize
    }
    let initial = size()
    c.voice.enabled = true
    c.voice.state = "Listening locally"
    let listening = size()
    c.job = Task { await Task.yield() }
    c.reply = "Thinking locally…"
    let thinking = size()
    c.reply = String(repeating: "Synthetic sentence. ", count: 40)
    let streaming = size()
    c.job = nil
    c.voice.state = "Speaking · mic paused"
    let speaking = size()
    let sizes = [initial, listening, thinking, streaming, speaking]
    print("Panel sizes:", sizes)
    guard Set(sizes.map(\.height)).count == 1 else { exit(1) }
    print("PASS: stable panel height across voice and answer states")
    var voiceUpdates = 0
    var meterUpdates = 0
    let parent = c.voice.objectWillChange.sink { voiceUpdates += 1 }
    let child = c.voice.waveform.objectWillChange.sink { meterUpdates += 1 }
    let start = ContinuousClock.now
    for i in 0..<100 {
      c.voice.waveform.update(
        i.isMultiple(of: 2) ? 0.25 : 0.75,
        now: start.advanced(by: .milliseconds(10 * i)))
    }
    guard voiceUpdates == 0, meterUpdates > 0, meterUpdates <= 31 else { exit(1) }
    print(
      "PASS: 100 synthetic levels; waveform updates:", meterUpdates, "parent updates:", voiceUpdates
    )
    c.voice.waveform.update(0)
    guard c.voice.level == 0 else { exit(1) }
    parent.cancel()
    child.cancel()
  }
}
