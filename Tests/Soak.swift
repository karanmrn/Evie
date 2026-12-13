import Darwin
import Foundation

// Native Companion state probe, not an app launch. All inputs and storage are synthetic.
// UI coverage means published state transitions, not rendered windows or capture.
private final class SoakDefaults: UserDefaults, @unchecked Sendable {
  private var values: [String: Any] = ["model": "synthetic-soak", "voiceReplies": false]
  override func object(forKey key: String) -> Any? { values[key] }
  override func string(forKey key: String) -> String? { values[key] as? String }
  override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
  override func double(forKey key: String) -> Double { values[key] as? Double ?? 0 }
  override func set(_ value: Any?, forKey key: String) { values[key] = value }
}

// A cancellation-uncooperative provider deliberately emits late partials and answers.
// Explicit barriers make the interleaving reproducible without timing guesses.
@MainActor private final class ModelGate {
  var entered: CheckedContinuation<Void, Never>?
  var release: CheckedContinuation<Void, Never>?
  func answer(_ line: String, partial: @MainActor (String) -> Void) async -> String {
    await withCheckedContinuation { continuation in
      release = continuation
      entered?.resume()
      entered = nil
    }
    partial("late partial: " + line)
    return "answer: " + line
  }
  func begin(_ c: Companion, _ line: String, spoken: Bool = false) async -> Task<Void, Never> {
    await withCheckedContinuation { continuation in
      precondition(entered == nil && release == nil)
      entered = continuation
      c.submit(line, spoken: spoken)
      precondition(c.job != nil, "synthetic model request was rejected")
    }
    return c.job!
  }
  func finish() {
    let continuation = release
    release = nil
    precondition(continuation != nil)
    continuation?.resume()
  }
}

private func residentBytes() -> UInt64 {
  var info = mach_task_basic_info()
  var count = mach_msg_type_number_t(
    MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
  let result = withUnsafeMutablePointer(to: &info) {
    $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
    }
  }
  precondition(result == KERN_SUCCESS, "cannot sample resident memory")
  return UInt64(info.resident_size)
}

@main struct Soak {
  @MainActor static func main() async throws {
    let args = CommandLine.arguments
    guard args.count == 3, let cycles = Int(args[1]), (100...10000).contains(cycles),
      let pauseMS = Int(args[2]), (5...100).contains(pauseMS)
    else { fatalError("usage: soak CYCLES(100...10000) PAUSE_MS(5...100)") }
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("evie-soak-synthetic-" + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let start = ContinuousClock.now
    let initialRSS = residentBytes()
    var samples = [UInt64]()
    var assertions = 0
    func check(_ value: Bool, _ message: String) {
      assertions += 1
      precondition(value, message)
    }
    print(
      "soak configuration cycles=\(cycles) pause_ms=\(pauseMS) provider=synthetic network=denied audio=off"
    )
    // Recreate Companion each cycle and verify it releases after cancelled tasks drain.
    // Constant-size note corpus avoids confusing intentional retained data with growth.
    for cycle in 0..<cycles {
      let gate = ModelGate()
      let defaults = SoakDefaults()
      var companion: Companion? = Companion(
        vault: Vault(root: root), defaults: defaults, observeVoiceLifecycle: false,
        askLocal: { line, _, partial in await gate.answer(line, partial: partial) })
      weak var released = companion
      do {
        let c = companion!
        let draft = "synthetic draft \(cycle)"
        c.acceptDraft(draft)
        c.acceptDraft("must not replace")
        check(c.input == draft && c.job == nil && c.notes.isEmpty, "draft isolation")
        c.input = ""
        c.review = true
        c.acceptDraft("blocked review")
        check(c.input.isEmpty, "review draft guard")
        c.review = false
        c.scanning = true  // State only: never call scan(), Region.read(), or watch(true).
        c.acceptDraft("blocked scan")
        c.submit("remember forbidden")
        check(c.input.isEmpty && c.job == nil && c.notes.isEmpty, "scan guard")
        c.scanning = false
        c.screenText = "synthetic excerpt"
        c.acceptDraft("blocked excerpt")
        check(c.input.isEmpty, "excerpt draft guard")
        c.screenText = ""

        c.submit("checkpoint synthetic cobalt \(cycle)")
        check(c.notes.count == 1 && c.error.isEmpty, "save")
        c.submit("recall cobalt")
        check(c.revealed && c.topic == "recall cobalt", "recall UI state")
        c.submit("resume")
        check(c.reply.contains("cobalt"), "resume synthetic checkpoint")
        let note = c.notes[0]
        try c.vault.dismiss(note)
        c.refresh()
        check(c.notes.count == 1 && c.notes[0].app == nil, "dismiss")
        try c.vault.delete(note)
        c.refresh()
        check(c.notes.isEmpty, "delete")

        let cancelled = await gate.begin(c, "cancel \(cycle)")
        c.acceptDraft("blocked pending request")
        check(c.input.isEmpty, "pending draft guard")
        c.interrupt()
        let interruptedReply = c.reply
        gate.finish()
        await cancelled.value
        check(
          cancelled.isCancelled && c.job == nil && c.reply == interruptedReply,
          "late cancellation mutation")

        // Simulate only the enabled flag; never request permission or start capture.
        c.voice.enabled = true
        let spoken = await gate.begin(c, "spoken \(cycle)", spoken: true)
        c.input = draft
        c.interruptVoice(cycle.isMultiple(of: 2) ? .systemSleep : .microphoneChanged)
        let lifecycleReply = c.reply
        gate.finish()
        await spoken.value
        check(
          spoken.isCancelled && c.job == nil && !c.voice.enabled, "spoken lifecycle cancellation")
        check(
          c.input == draft && c.reply == lifecycleReply,
          "lifecycle preserves draft and rejects late reply")
        c.input = ""
        let typed = await gate.begin(c, "typed \(cycle)")
        c.interruptVoice(.systemSleep)
        gate.finish()
        await typed.value
        check(
          !typed.isCancelled && c.job == nil && c.reply == "answer: typed \(cycle)",
          "typed lifecycle completion")

        let pending = await gate.begin(c, "halt \(cycle)")
        c.halt()
        gate.finish()
        await pending.value
        check(
          pending.isCancelled && c.job == nil && c.input.isEmpty && !c.review
            && !c.revealed && c.topic.isEmpty && c.screenText.isEmpty && !c.audible, "halt reset")
        check(c.reply == "Paused. Type any time." && !c.voice.enabled, "halt late reply guard")
        c.choose("synthetic-soak")
        c.setSpeech(false)
        check(
          defaults.string(forKey: "model") == "synthetic-soak" && !c.audible, "settings isolation")
      }
      companion = nil
      // Allow completed task frames and autoreleased framework objects to drain.
      try await Task.sleep(for: .milliseconds(pauseMS))
      check(released == nil, "Companion retained after tasks drained")
      if cycle.isMultiple(of: 100) || cycle == cycles - 1 {
        let rss = residentBytes()
        samples.append(rss)
        print("sample cycle=\(cycle + 1) rss_bytes=\(rss)")
      }
      check(start.duration(to: .now) < .seconds(120), "120-second runtime budget exceeded")
    }
    let finalRSS = residentBytes()
    // Report post-warmup growth, not a claim that RSS alone proves absence of leaks.
    let warmRSS = samples[min(2, samples.count - 1)]
    let growth = Int64(finalRSS) - Int64(warmRSS)
    check(growth < 64 * 1024 * 1024, "post-warmup RSS grew by at least 64 MiB")
    check(
      try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty,
      "synthetic files remain")
    print(
      "PASS cycles=\(cycles) assertions=\(assertions) model_requests=\(cycles * 4) cancellations=\(cycles * 3)"
    )
    print(
      "memory initial_rss_bytes=\(initialRSS) warm_rss_bytes=\(warmRSS) final_rss_bytes=\(finalRSS) sampled_peak_rss_bytes=\(samples.max()!) post_warmup_growth_bytes=\(growth) growth_limit_bytes=67108864"
    )
    print(
      "runtime wall=\(start.duration(to: .now)) (compile excluded; /usr/bin/time reports process peak RSS)"
    )
  }
}
