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
    if CommandLine.arguments.contains("--facts") {
      let vault = Vault(root: root)
      defaults.set("fake", forKey: "model")
      let c = Companion(vault: vault, defaults: defaults, askLocal: { _, _, _ in fatalError() })
      c.revealed = true
      c.submit("evie help")
      precondition(!c.revealed && c.reply.contains("set fact") && c.reply.contains("voices"))
      c.submit("style brief")
      precondition(c.reply.contains("brief") && c.job == nil)
      c.submit("set fact Project / owner = Ada")
      guard c.job == nil, c.notes.count == 1 else {
        print("FAIL local fact")
        exit(1)
      }
      let first = c.notes[0]
      c.submit("set fact Project / owner = Grace")
      c.submit("fact project/OWNER")
      precondition(c.reply.contains("Grace") && !c.reply.contains("Ada"))
      c.submit("fact history Project / owner")
      precondition(c.reply.contains("Ada") && c.reply.contains("Grace") && c.reply.contains("T"))
      precondition(contextualNotes("Project owner?", notes: c.notes).isEmpty)
      c.revealed = true
      c.openInquiry()
      precondition(c.inquiry == nil && c.reply.contains("ordinary note"))
      let latest = c.notes.first { $0.id != first.id }!
      try vault.delete(latest)
      _ = try vault.save(first.text.replacingOccurrences(of: "Ada", with: "Fake"), app: nil)
      c.submit("fact Project / owner")
      precondition(c.reply.contains("Ada") && !c.reply.contains("Fake"))
      for command in ["fact Project / owner", "set fact Project / owner = Secret"] {
        c.acceptDraft(command)
        c.submit(c.input)
        c.submit(command, isolated: true)
        c.voice.enabled = true  // State only; no audio.
        c.submit(command, spoken: true)
        c.voice.enabled = false
        precondition(!c.reply.contains("Ada") && c.job == nil)
      }
      c.submit("set fact Project / = Secret")
      let stored = try vault.load()
      precondition(stored.count == 2 && c.job == nil && !c.reply.contains("Secret"))
      c.submit("set fact Project / phase = alpha")
      c.submit("set fact Project / phase = beta")
      c.submit("set fact Project 2 / owner = Lin")
      c.submit("facts about project")
      precondition(c.reply.contains("beta") && c.reply.contains("Ada"))
      precondition(!c.reply.contains("alpha") && !c.reply.contains("Lin"))
      c.submit("facts about Project", isolated: true)
      precondition(!c.reply.contains("beta") && c.job == nil)
      c.submit("Ada owns Atlas.")
      let create = c.factProposal!
      precondition(create.previous == nil && c.job == nil)
      c.finishFact(create, save: false)
      c.submit("Who owns Atlas?")
      precondition(!c.reply.contains("Ada"))
      c.submit("Atlas’s owner is Grace.")
      let firstOwner = c.factProposal!
      c.finishFact(create, save: true)
      precondition(c.factProposal?.id == firstOwner.id)
      c.finishFact(firstOwner, save: true)
      c.finishFact(firstOwner, save: true)
      c.submit("Who owns Atlas?")
      precondition(c.reply.contains("Grace"))
      c.submit("Change Atlas's owner to Ada")
      let stale = c.factProposal!
      precondition(stale.previous?.text == "Atlas / owner = Grace")
      _ = try vault.save("Atlas / owner = Lee", app: nil, factRevision: 200)
      c.finishFact(stale, save: true)
      c.submit("Who owns Atlas?")
      precondition(c.reply.contains("Lee"))
      c.submit("Let's focus on voice recognition for Evie.")
      let priority = c.factProposal!
      c.finishFact(priority, save: true)
      c.submit("What’s Evie’s priority?")
      precondition(c.reply.contains("voice recognition"))
      c.acceptDraft("Evie's priority is speed.")
      c.submit(c.input)
      precondition(c.factProposal == nil && c.job == nil)
      c.voice.enabled = true
      c.submit("Who owns Atlas?", spoken: true)
      precondition(!c.reply.contains("Lee") && c.job == nil)
      c.submit("Evie's priority is a better microphone.", spoken: true)
      precondition(c.factProposal == nil && !c.voice.enabled && !c.input.isEmpty)
      precondition(!c.reply.contains("voice recognition"))
      c.submit(c.input)
      precondition(c.factProposal?.value == "a better microphone")
      c.finishFact(c.factProposal!, save: false)
      c.voice.enabled = true
      c.submit("Evie's priority is speed.", spoken: true)
      c.input = "set fact Evie / priority = bypass"
      c.submit(c.input)
      precondition(c.job == nil && c.factProposal == nil && c.reply.contains("Not saved"))
      c.submit("Evie's priority is speed.")
      let abandoned = c.factProposal!
      c.interruptVoice(.systemSleep)
      c.finishFact(abandoned, save: true)
      c.submit("What's Evie's priority?")
      precondition(c.reply.contains("voice recognition"))
      precondition(c.turns.isEmpty && c.job == nil)
      print("Local facts passed")
      return
    }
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
    precondition(c.matchingNotes.count == 1)
    c.topic = "missing"
    precondition(c.matchingNotes.isEmpty)
    c.topic = "cobalt"
    let originalNotes = c.notes
    precondition(c.matchingNotes.count == 1)
    c.notes = []
    precondition(c.matchingNotes.isEmpty)
    c.notes = originalNotes
    precondition(c.matchingNotes.count == 1)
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
    let archiveRoot = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: archiveRoot) }
    var inputs: [String] = []
    func fresh() -> Companion {
      let app = Companion(
        vault: Vault(root: archiveRoot), defaults: MemoryDefaults(),
        askLocal: { text, _, _ in
          inputs.append(text)
          return "Local answer"
        })
      app.backend = LMStudio.prefix + "test"
      return app
    }
    let separate = fresh()
    separate.choose("test-ollama")
    separate.submit("private typed context")
    await separate.job?.value
    separate.acceptDraft("dictated draft")
    separate.submit(separate.input)
    await separate.job?.value
    precondition(inputs.last == "dictated draft", "draft inherited typed history")
    separate.submit("next typed")
    await separate.job?.value
    precondition(inputs.last == "next typed", "typed turn inherited dictation")
    separate.acceptDraft("7 + 11")
    separate.submit(separate.input)
    precondition(separate.reply.contains("18"))
    separate.submit("after calculation")
    await separate.job?.value
    precondition(inputs.last == "after calculation")
    separate.halt()
    inputs.removeAll()
    let conversation = fresh()
    conversation.submit("not saved")
    await conversation.job?.value
    precondition(fresh().turns.isEmpty)
    conversation.startHistory()
    for line in ["Project color is blue", "Second turn", "Third turn"] {
      conversation.submit(line)
      await conversation.job?.value
    }
    precondition(
      inputs.last!.contains("Project color is blue") && !inputs.last!.contains("not saved"))
    let restored = fresh()
    precondition(restored.turns.isEmpty)
    restored.startHistory()
    precondition(restored.turns.count == 3)
    restored.acceptDraft("dictation only")
    restored.submit(restored.input)
    await restored.job?.value
    precondition(inputs.last == "dictation only" && restored.turns.count == 3)
    restored.submit("cancel this")
    restored.interrupt()
    await Task.yield()
    precondition(restored.turns.count == 3)
    restored.submit("screen only", isolated: true)
    await restored.job?.value
    precondition(inputs.last == "screen only")
    restored.voice.enabled = true
    restored.submit("spoken only", spoken: true)
    await restored.job?.value
    precondition(inputs.last == "spoken only")
    restored.halt()
    precondition(restored.turns.isEmpty && !restored.savingChat)
    restored.choose(LMStudio.prefix + "other")
    restored.startHistory()
    precondition(restored.turns.isEmpty)
    restored.choose(LMStudio.prefix + "test")
    restored.startHistory()
    precondition(restored.turns.count == 3)
    restored.deleteHistory()
    let erased = fresh()
    erased.startHistory()
    precondition(erased.turns.isEmpty)
    let reminders = fresh()
    let fixture = "fixture.editor"
    _ = try reminders.vault.save(
      "Checkpoint: local only", app: fixture, date: Date().addingTimeInterval(-3600))
    reminders.refresh()
    reminders.watching = true
    reminders.currentApp = fixture
    reminders.companionVisible = true
    reminders.offerIfIdle(frontmost: fixture)
    precondition(reminders.offeredCheckpoint == nil)
    reminders.checkpointPrompts = true
    reminders.offerIfIdle(frontmost: "other")
    precondition(reminders.offeredCheckpoint == nil)
    reminders.input = "unsent"
    reminders.offerIfIdle(frontmost: fixture)
    precondition(reminders.offeredCheckpoint == nil)
    reminders.input = ""
    reminders.offerIfIdle(frontmost: fixture)
    let offered = reminders.offeredCheckpoint!
    let previous = reminders.reply
    precondition(reminders.beginQuick(frontmost: { fixture }) && reminders.checkedCheckpoint == nil)
    reminders.readOffer(frontmost: fixture)
    precondition(reminders.checkedCheckpoint == offered && reminders.job == nil)
    precondition(reminders.reply == previous && reminders.turns.isEmpty)
    reminders.dismissOffer()  // Closing a read checkpoint is not a negative signal.
    reminders.endQuick(expand: false)
    reminders.offerIfIdle(frontmost: fixture)
    precondition(reminders.offeredCheckpoint == nil && reminders.checkedCheckpoint == nil)
    reminders.offerIfIdle(frontmost: fixture, now: Date().addingTimeInterval(3700))
    precondition(reminders.offeredCheckpoint != nil && reminders.beginQuick(frontmost: { fixture }))
    reminders.dismissOffer()
    reminders.endQuick(expand: false)
    reminders.offerIfIdle(frontmost: fixture, now: Date().addingTimeInterval(7400))
    precondition(reminders.offeredCheckpoint == nil)
    reminders.offerIfIdle(frontmost: fixture, now: Date().addingTimeInterval(15000))
    precondition(
      reminders.offeredCheckpoint == offered && reminders.beginQuick(frontmost: { fixture }))
    try reminders.vault.delete(offered)
    reminders.readOffer(frontmost: fixture)
    precondition(reminders.checkedCheckpoint == nil && reminders.offeredCheckpoint == nil)
    reminders.halt()
    precondition(!reminders.checkpointPrompts)
    let quick = fresh()
    quick.input = "Keep this draft"
    quick.audible = true
    quick.voice.enabled = true
    precondition(quick.beginQuick() && !quick.audible && !quick.voice.enabled)
    precondition(quick.quickQuestion == "" && quick.input == "Keep this draft")
    quick.sendQuick()
    await quick.job?.value
    precondition(quick.turns.last?.question == "Keep this draft" && quick.reply == "Local answer")
    quick.input = "Follow-up"
    quick.sendQuick()
    let pendingQuick = quick.job!
    quick.endQuick(expand: true)
    await pendingQuick.value
    precondition(!pendingQuick.isCancelled && quick.turns.count == 2 && quick.quickQuestion == nil)
    precondition(quick.beginQuick())
    quick.input = "Cancel me"
    quick.sendQuick()
    let abandoned = quick.job!
    quick.endQuick(expand: false)
    await abandoned.value
    precondition(abandoned.isCancelled && quick.turns.count == 2 && quick.job == nil)
    quick.review = true
    precondition(!quick.beginQuick())
    quick.halt()
    precondition(quick.quickQuestion == nil)
    let visual = fresh()
    visual.input = "private unsent text"
    visual.audible = true
    visual.voice.enabled = true
    visual.openVisual()
    precondition(visual.visual != nil && !visual.audible && !visual.voice.enabled)
    precondition(!visual.beginQuick())
    visual.submit("must not send")
    precondition(visual.job == nil && visual.input == "private unsent text")
    let pixels = Data([1, 2, 3])
    var sent = 0
    let session = VisualInquiry(
      model: "synthetic", capture: { pixels },
      ask: { question, image, model, publish in
        precondition(question == "Which shape?" && image == pixels && model == "synthetic")
        sent += 1
        publish("partial")
        return "circle"
      })
    visual.visual = session
    session.question = "Which shape?"
    session.send()
    precondition(sent == 0 && session.task == nil)
    session.select()
    await session.task?.value
    precondition(sent == 0 && session.png == pixels)
    session.send()
    session.send()
    await session.task?.value
    precondition(sent == 1 && session.answer == "circle" && session.png == nil)
    session.send()
    precondition(session.task == nil && sent == 1)
    precondition(visual.turns.isEmpty && visual.input == "private unsent text")
    visual.interruptVoice(.systemSleep)
    precondition(visual.visual == nil && session.answer.isEmpty && session.question.isEmpty)
    let late = VisualInquiry(
      model: "test", capture: { pixels },
      ask: { _, _, _, partial in
        try? await Task.sleep(for: .milliseconds(100))
        partial("late")
        return "late"
      })
    visual.visual = late
    late.select()
    await late.task?.value
    late.question = "Late?"
    late.send()
    let sending = late.task!
    await Task.yield()
    visual.halt()
    await sending.value
    precondition(
      sending.isCancelled && late.answer.isEmpty && late.png == nil && visual.visual == nil)
    let capturing = VisualInquiry(model: "test", capture: { pixels })
    visual.visual = capturing
    capturing.select()
    let pendingCapture = capturing.task!
    visual.choose("other")
    await pendingCapture.value
    precondition(capturing.png == nil && capturing.task == nil && visual.visual == nil)
    var prompts: [String] = []
    let chat = Companion(
      vault: Vault(root: root), defaults: defaults,
      askLocal: { prompt, _, _ in
        prompts.append(prompt)
        return "answer-\(prompts.count)"
      })
    for question in ["typed-private", "second", "third"] {
      chat.submit(question)
      await chat.job?.value
    }
    guard prompts[1].contains("typed-private"), prompts[1].contains("answer-1"),
      !prompts[2].contains("typed-private"), prompts[2].contains("second")
    else {
      print("FAIL: missing or unbounded typed context")
      exit(1)
    }
    chat.voice.enabled = true
    chat.submit("ambient", spoken: true)
    await chat.job?.value
    chat.submit("post-voice")
    await chat.job?.value
    chat.submit("screen-secret", isolated: true)
    await chat.job?.value
    chat.submit("post-screen")
    await chat.job?.value
    chat.halt()
    chat.submit("new start")
    await chat.job?.value
    precondition(
      Array(prompts.suffix(5)) == [
        "ambient", "post-voice", "screen-secret", "post-screen", "new start",
      ])
    chat.halt()
    chat.submit("What is 12 plus 34?")
    precondition(chat.reply == "46" && chat.job == nil && prompts.count == 8)
    chat.submit("Explain that result")
    await chat.job?.value
    precondition(prompts.last?.contains("Evie: 46") == true)
    chat.submit("2 + 3", isolated: true)
    await chat.job?.value
    precondition(prompts.last == "2 + 3")
    chat.voice.enabled = true
    chat.submit("14:35 plus 50 minutes", spoken: true)
    precondition(chat.reply == "15:25" && chat.job == nil && prompts.count == 10)
    chat.submit("typed after speech")
    await chat.job?.value
    precondition(prompts.last == "typed after speech")
    chat.halt()
    let question = "When does the Aurora migration begin?"
    let secret = "Aurora migration starts Monday. [[Atlas auth]]"
    let linkedUpdate = "[[Atlas auth]] has passed."
    chat.submit("remember " + linkedUpdate)
    chat.submit("remember " + secret)
    chat.submit(question)
    await chat.job?.value
    precondition(chat.questionMatches.isEmpty && !chat.suggestNotes)
    chat.suggestNotes = true
    chat.submit(question)
    await chat.job?.value
    await chat.matchTask?.value
    precondition(!chat.revealed && Set(chat.questionMatches.map(\.text)) == [secret, linkedUpdate])
    precondition(!prompts.last!.contains(secret) && !prompts.last!.contains(linkedUpdate))
    chat.acceptDraft(question)
    chat.submit(chat.input)
    await chat.job?.value
    await chat.matchTask?.value
    precondition(chat.questionMatches.isEmpty)
    chat.submit(question, isolated: true)
    await chat.job?.value
    precondition(chat.questionMatches.isEmpty && chat.matchTask == nil)
    chat.voice.enabled = true
    chat.submit(question, spoken: true)
    await chat.job?.value
    precondition(chat.questionMatches.isEmpty && chat.matchTask == nil)
    chat.submit(question)
    chat.halt()
    precondition(!chat.suggestNotes && chat.questionMatches.isEmpty)
    // Isolated answers never stream unverified text into chat or persist in history.
    var submitted: [String] = []
    let grounded = Companion(
      vault: Vault(root: root), defaults: defaults,
      askLocal: { prompt, _, partial in
        submitted.append(prompt)
        partial("Unverified fragment")
        return submitted.count == 1 ? "Monday [1]" : "Unsupported [9]"
      })
    grounded.submit("remember Orion goes live Monday.")
    grounded.revealed = true
    grounded.input = "private draft"
    grounded.voice.enabled = true
    grounded.openInquiry()
    guard let inquiry = grounded.inquiry,
      let orion = inquiry.notes.first(where: { $0.text.hasPrefix("Orion") })
    else { fatalError() }
    precondition(!grounded.voice.enabled && inquiry.selected.isEmpty && submitted.isEmpty)
    inquiry.question = "When does Orion go live?"
    inquiry.selected = [orion.id]
    inquiry.review()
    precondition(inquiry.request != nil && submitted.isEmpty)
    inquiry.send()
    await inquiry.task?.value
    precondition(
      submitted.count == 1 && submitted[0].contains("Orion goes live")
        && !submitted[0].contains(secret) && !submitted[0].contains("private draft"))
    precondition(
      inquiry.answer == "Monday [1]" && grounded.input == "private draft"
        && !grounded.reply.contains("Monday"))
    inquiry.edit()
    inquiry.review()
    inquiry.send()
    await inquiry.task?.value
    precondition(inquiry.answer == nil && !inquiry.error.isEmpty)
    inquiry.edit()
    inquiry.review()
    try grounded.vault.delete(orion)
    inquiry.send()
    await inquiry.task?.value
    precondition(submitted.count == 2 && inquiry.answer == nil && !inquiry.error.isEmpty)
    grounded.halt()
    precondition(grounded.inquiry == nil)
    var release: CheckedContinuation<Void, Never>?
    let slow = Companion(
      vault: Vault(root: root), defaults: defaults,
      askLocal: { _, _, partial in
        await withCheckedContinuation { release = $0 }
        partial("Late text")
        return "Private stale answer [1]"
      })
    slow.revealed = true
    slow.openInquiry()
    let pending = slow.inquiry!
    pending.question = question
    pending.selected = [pending.notes.first!.id]
    pending.review()
    pending.send()
    let old = pending.task!
    while release == nil && pending.error.isEmpty { await Task.yield() }
    slow.choose("another-model")
    precondition(old.isCancelled && slow.inquiry == nil)
    release!.resume()
    await old.value
    precondition(pending.answer == nil && pending.request == nil && !slow.reply.contains("stale"))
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
