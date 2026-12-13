import Foundation

// Never read or write the app's persistent preferences.
final class MemoryDefaults: UserDefaults, @unchecked Sendable {
  private var values: [String: Any] = [:]
  override func object(forKey key: String) -> Any? { values[key] }
  override func string(forKey key: String) -> String? { values[key] as? String }
  override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
  override func double(forKey key: String) -> Double { values[key] as? Double ?? 0 }
  override func set(_ value: Any?, forKey key: String) { values[key] = value }
}

// Run with the app sources and -D COMPANION_TEST (do not launch Evie.app).
@main struct CompanionTests {
  @MainActor static func main() async throws {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("evie-companion-synthetic-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let defaults = MemoryDefaults()
    let c = Companion(vault: Vault(root: root), defaults: defaults)
    c.acceptDraft("Hey Siri, remember this exactly")
    precondition(c.input == "Hey Siri, remember this exactly" && c.job == nil && c.notes.isEmpty)
    c.acceptDraft("do not overwrite")
    precondition(c.input == "Hey Siri, remember this exactly")
    c.input = ""
    c.acceptDraft("remember synthetic cobalt checkpoint")
    precondition(c.notes.isEmpty && c.job == nil)
    c.halt()
    precondition(c.input.isEmpty)
    c.submit("remember synthetic cobalt checkpoint")
    precondition(c.notes.count == 1 && c.reply == "Saved on this Mac.")
    c.submit("recall cobalt")
    precondition(c.revealed && c.topic == "recall cobalt")
    c.submit("resume")
    precondition(!c.reply.isEmpty)
    for command in ["recall cobalt", "resume", "remember synthetic amber checkpoint"] {
      let pending = Task<Void, Never> { await Task.yield() }
      c.job = pending
      c.submit(command)
      guard pending.isCancelled, c.job == nil else {
        print("FAIL: Local command retained cancelled job: \(command)")
        exit(1)
      }
      let reply = c.reply
      await pending.value
      precondition(c.reply == reply)
    }
    c.choose("synthetic-model")
    precondition(defaults.string(forKey: "model") == "synthetic-model")
    c.setSpeech(false)
    precondition(!c.audible && defaults.object(forKey: "voiceReplies") as? Bool == false)
    var resumeAnswer: CheckedContinuation<Void, Never>?
    let delayed = Companion(
      vault: Vault(root: root), defaults: defaults,
      askLocal: { _, _, partial in
        await withCheckedContinuation { resumeAnswer = $0 }
        partial("synthetic stale partial")
        return "synthetic stale answer"
      })
    delayed.submit("synthetic slow question")
    guard let oldJob = delayed.job else {
      print("FAIL: missing delayed job")
      exit(1)
    }
    while resumeAnswer == nil { await Task.yield() }
    delayed.submit("  \n  ")
    precondition(!oldJob.isCancelled)
    delayed.submit("recall cobalt")
    precondition(oldJob.isCancelled && delayed.job == nil)
    let latestReply = delayed.reply
    resumeAnswer?.resume()
    await oldJob.value
    precondition(delayed.reply == latestReply && delayed.job == nil)
    delayed.halt()
    let offline = Companion(
      vault: Vault(root: root), defaults: defaults,
      askLocal: { _, _, _ in throw URLError(.notConnectedToInternet) })
    offline.submit("synthetic offline question")
    guard let failedJob = offline.job else {
      print("FAIL: missing offline job")
      exit(1)
    }
    await failedJob.value
    precondition(offline.job == nil)
    precondition(offline.reply == URLError(.notConnectedToInternet).localizedDescription)
    offline.submit("recall cobalt")
    precondition(offline.revealed && offline.reply == "Saved notes · newest first")
    offline.halt()

    for interruption in [Companion.VoiceInterruption.systemSleep, .microphoneChanged] {
      let interrupted = Companion(
        vault: Vault(root: root), defaults: defaults,
        askLocal: { _, _, partial in
          await withCheckedContinuation { resumeAnswer = $0 }
          partial("synthetic interrupted partial")
          return "synthetic interrupted answer"
        })
      interrupted.interruptVoice(interruption)
      precondition(interrupted.voice.state == "Mic off")
      interrupted.voice.enabled = true  // Simulate an active mic without starting audio.
      interrupted.voice.receive?("synthetic spoken question")
      guard let spokenJob = interrupted.job else { fatalError("missing spoken job") }
      resumeAnswer = nil
      while resumeAnswer == nil { await Task.yield() }
      interrupted.input = "unsent typed draft"
      interrupted.interruptVoice(interruption)
      precondition(spokenJob.isCancelled && interrupted.job == nil)
      precondition(!interrupted.voice.enabled && interrupted.voice.state.contains("Talk to Evie"))
      precondition(interrupted.input == "unsent typed draft")
      let status = interrupted.voice.state
      let reply = interrupted.reply
      resumeAnswer?.resume()
      await spokenJob.value
      precondition(interrupted.reply == reply && interrupted.job == nil)
      interrupted.input = ""
      interrupted.voice.receive?("remember stale synthetic speech")
      precondition(interrupted.input.isEmpty && !interrupted.review && interrupted.job == nil)
      interrupted.interruptVoice(interruption)
      precondition(interrupted.voice.state == status && !interrupted.voice.enabled)

      interrupted.voice.enabled = true
      resumeAnswer = nil
      interrupted.submit("synthetic typed question")
      guard let typedJob = interrupted.job else { fatalError("missing typed job") }
      while resumeAnswer == nil { await Task.yield() }
      interrupted.interruptVoice(interruption)
      precondition(!typedJob.isCancelled && interrupted.job != nil)
      precondition(interrupted.voice.state == status && !interrupted.voice.enabled)
      resumeAnswer?.resume()
      await typedJob.value
      precondition(interrupted.reply == "synthetic interrupted answer" && interrupted.job == nil)
    }

    c.halt()
    precondition(c.job == nil && !c.review && c.topic.isEmpty && !c.revealed)
    print(
      "PASS: isolated synthetic save/recall/resume, cancelled-job replacement, offline recovery, settings, voice interruptions and halt"
    )
  }
}
