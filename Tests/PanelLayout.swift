import SwiftUI

@main struct PanelLayoutTests {
  @MainActor static func main() async {
    _ = NSApplication.shared
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let c = Companion(
      vault: Vault(root: root), defaults: UserDefaults(suiteName: UUID().uuidString)!)
    precondition(InputSource.label(nil) == "Input unavailable")
    precondition(InputSource.label(" \n ") == "Input unavailable")
    precondition(InputSource.label("  Synthetic USB\nMicrophone  ") == "Synthetic USB Microphone")
    let original = c.inputRevision
    c.interruptVoice(.microphoneChanged)
    precondition(c.inputRevision != original && !c.voice.enabled)
    c.setup = false
    c.backend = "LM Studio · synthetic"
    func size() -> CGSize {
      NSHostingView(rootView: Panel(c: c, voice: c.voice)).fittingSize
    }
    let earlier = ChatTurn(question: "How did we travel yesterday?", answer: "We used a car.")
    let later = ChatTurn(question: "Train or bus?", answer: "Train.")
    let results = ThreadSearch.search("automobile", turns: [earlier, later]) { key, word in
      key == "automobile" && word == "car" ? 0.1 : 2
    }
    precondition(results.exact.isEmpty && results.related == [earlier.id])
    let exact = ThreadSearch.search("YESTERDAY", turns: [earlier, later]) { _, _ in 2 }
    precondition(exact.exact == [earlier.id] && exact.related.isEmpty)
    let initial = size()
    c.setup = true
    for section in Panel.Section.allCases {
      let frame = NSHostingView(rootView: Panel(section: section, c: c, voice: c.voice)).fittingSize
      precondition(frame.width == initial.width && abs(frame.height - initial.height) < 12)
    }
    c.setStyle(.detailed)
    precondition(c.responseStyle == .detailed && c.turns.isEmpty)
    c.setup = false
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
    await checkReplyInterruption()
  }

  @MainActor static func checkReplyInterruption() async {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var finish: CheckedContinuation<Void, Never>?
    let c = Companion(
      vault: Vault(root: root), defaults: UserDefaults(suiteName: UUID().uuidString)!,
      askLocal: { _, _, partial in
        await withCheckedContinuation { finish = $0 }
        partial("Late synthetic partial.")
        return "Late synthetic answer."
      })
    let voice = c.voice
    let panel = Panel(c: c, voice: voice)
    c.reply = "Idle"
    voice.enabled = true  // Simulated, never start the microphone.
    panel.stopReply()
    precondition(c.reply == "Idle" && voice.enabled, "An idle shortcut must do nothing")

    c.backend = "synthetic-model"
    c.submit("Synthetic typed question")  // No speech is queued: audible is off at submit.
    guard let job = c.job else { fatalError("Expected a pending reply") }
    while finish == nil { await Task.yield() }
    c.audible = true
    c.input = "Unsent synthetic draft"
    c.topic = "Synthetic search"
    c.review = true
    panel.stopReply()
    precondition(job.isCancelled && c.job == nil, "Stop must cancel a generating reply")
    precondition(!voice.enabled && !voice.isSpeaking, "Stop must not restart listening")
    precondition(c.input == "Unsent synthetic draft" && c.topic == "Synthetic search" && c.review)
    precondition(c.audible, "Stop reply must preserve the Speak replies preference")
    finish?.resume()
    await job.value
    precondition(c.reply == "Interrupted.", "Late model updates must not replace the stop message")

    // A reply can still be speaking after its generation task has ended. Do not play audio.
    voice.enabled = true
    voice.state = "Speaking · mic paused"
    panel.stopReply()
    precondition(!voice.isSpeaking && !voice.enabled)
    precondition(c.reply == "Interrupted.")

    // The job slot is also used by region capture, which is not reply generation.
    c.scanning = true
    let unrelatedJob = Task { await Task.yield() }
    c.job = unrelatedJob
    panel.stopReply()
    precondition(!unrelatedJob.isCancelled && c.scanning)
    unrelatedJob.cancel()
    print(
      "PASS: reply interruption cancels generation or playback without listening or clearing drafts"
    )
  }
}
