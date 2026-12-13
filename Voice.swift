import AVFoundation
import SoundAnalysis
import Speech
import os

enum WakeSpeechStatus: Equatable, Sendable {
  case waiting, detected, notDetected, unavailable

  init(confidence: Double?) {
    self = (confidence ?? 0) >= 0.5 ? .detected : .notDetected
  }

  var detail: String {
    switch self {
    case .waiting: "Speech detection: waiting for audio"
    case .detected: "Speech detected"
    case .notDetected: "No speech detected"
    case .unavailable: "Speech detection unavailable"
    }
  }

  func appending(to transcript: String) -> String { transcript + " · " + detail }
}

struct WakeSpeechAdmission: Sendable {
  var stopped = false
  private var position: AVAudioFramePosition = 0
  private var pending = 0

  mutating func reserve(frames: AVAudioFrameCount) -> AVAudioFramePosition? {
    guard !stopped, frames > 0 else { return nil }
    let start = position
    // Preserve real sample gaps when dropping input under backpressure.
    position += AVAudioFramePosition(frames)
    guard pending < 4, frames <= 8_192 else { return nil }
    pending += 1
    return start
  }

  mutating func release() { pending -= 1 }
}

// Only freshly allocated copies cross queues, never borrowed tap/synth buffers.
// Finish all writes before dispatch; only the receiving queue reads the copy.
private struct OwnedPCM: @unchecked Sendable {
  let buffer: AVAudioPCMBuffer
}

/// On-device only. The tap never waits for inference or lends out its buffer.
final class WakeSpeechStream: NSObject, SNResultsObserving, @unchecked Sendable {
  private static let speech = "speech"
  private let analyzer: SNAudioStreamAnalyzer
  private let queue = DispatchQueue(label: "evie.wake-speech-check", qos: .utility)
  private let admission = OSAllocatedUnfairLock(initialState: WakeSpeechAdmission())
  private let report: @Sendable (WakeSpeechStatus) -> Void

  private enum SetupError: Error { case missingSpeechLabel }

  init(format: AVAudioFormat, report: @escaping @Sendable (WakeSpeechStatus) -> Void) throws {
    let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
    request.windowDuration = CMTime(value: 1, timescale: 1)
    guard request.knownClassifications.contains(Self.speech) else {
      throw SetupError.missingSpeechLabel
    }
    analyzer = SNAudioStreamAnalyzer(format: format)
    self.report = report
    super.init()
    try analyzer.add(request, withObserver: self)
  }

  @discardableResult func append(_ buffer: AVAudioPCMBuffer) -> Bool {
    guard let position = admission.withLock({ $0.reserve(frames: buffer.frameLength) }) else {
      return false
    }
    guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength)
    else {
      admission.withLock { $0.release() }
      return false
    }
    copy.frameLength = buffer.frameLength
    let source = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
    let destination = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
    for (from, to) in zip(source, destination) {
      if let bytes = from.mData, let target = to.mData {
        memcpy(target, bytes, Int(min(from.mDataByteSize, to.mDataByteSize)))
      }
    }
    let owned = OwnedPCM(buffer: copy)
    queue.async { [self] in
      defer { admission.withLock { $0.release() } }
      guard !admission.withLock({ $0.stopped }) else { return }
      analyzer.analyze(owned.buffer, atAudioFramePosition: position)
    }
    return true
  }

  func stop() { close() }

  private func close(unavailable: Bool = false) {
    let closed = admission.withLock { state in
      guard !state.stopped else { return false }
      state.stopped = true
      return true
    }
    guard closed else { return }
    // Cancel rather than flush; no need to classify trailing audio after the check.
    queue.async { [self] in analyzer.removeAllRequests() }
    if unavailable { report(.unavailable) }
  }

  func request(_ request: SNRequest, didProduce result: SNResult) {
    guard let result = result as? SNClassificationResult, !admission.withLock({ $0.stopped }) else {
      return
    }
    report(
      WakeSpeechStatus(confidence: result.classification(forIdentifier: Self.speech)?.confidence))
  }

  func request(_ request: SNRequest, didFailWithError error: Error) { close(unavailable: true) }
  func requestDidComplete(_ request: SNRequest) { close(unavailable: true) }
}

/// Only the waveform subscribes. Audio processing still receives every buffer.
@MainActor final class VoiceMeter: ObservableObject {
  @Published private(set) var level = 0.0
  private var next = ContinuousClock.now

  func update(_ value: Double, now: ContinuousClock.Instant = .now) {
    if value == 0 {
      if level != 0 { level = 0 }
      next = now
      return
    }
    guard now >= next, abs(level - value) > 0.025 else { return }
    level = value
    next = now.advanced(by: .milliseconds(33))
  }
}

@MainActor struct VoiceChoice {
  var identifier: String? {
    didSet { cached = nil }
  }

  private var cached: (voice: AVSpeechSynthesisVoice?, expiry: ContinuousClock.Instant)?

  nonisolated static func isEnglish(_ voice: AVSpeechSynthesisVoice) -> Bool {
    voice.language.hasPrefix("en-") && !voice.voiceTraits.contains(.isPersonalVoice)
  }

  mutating func selected(
    at now: ContinuousClock.Instant = .now,
    available: () -> [AVSpeechSynthesisVoice] = { AVSpeechSynthesisVoice.speechVoices() }
  ) -> AVSpeechSynthesisVoice? {
    if let cached, now < cached.expiry { return cached.voice }
    let voices = available().filter(Self.isEnglish)
    let female = voices.filter { $0.gender == .female }
    let selected =
      voices.first { $0.identifier == identifier }
      ?? female.first { $0.name == "Samantha" && $0.language == "en-US" }
      ?? female.first { $0.language == "en-US" } ?? female.first
    cached = (selected, now.advanced(by: .seconds(60)))
    return selected
  }
}

enum VoiceTrial: String, CaseIterable {
  case hey = "Hey Evie"
  case hello = "Hello Evie"
  case name = "Evie"
  case question = "How does rain form?"

  func matches(_ words: [String]) -> Bool {
    guard let first = words.first else { return false }
    func tokens(_ text: String) -> [Substring] {
      text.lowercased().split { !$0.isLetter && !$0.isNumber }
    }
    return tokens(first) == tokens(rawValue) && (self == .question || wakeCommand(words) == "")
  }
}

@MainActor final class Voice: ObservableObject {
  private var trial: VoiceTrial?
  private var trialReady: ((String) -> Void)?
  private var trialFinal = false
  @Published var preferHey: Bool {
    didSet { defaults.set(preferHey, forKey: "preferHey") }
  }
  private var choice = VoiceChoice()
  @Published var state = "Mic off"
  let waveform = VoiceMeter()
  var level: Double { waveform.level }
  @Published var enabled = false
  private let defaults: UserDefaults
  @Published var speed: Double {
    didSet { defaults.set(speed, forKey: "speechSpeed") }
  }
  @Published var extraEndOfSpeechPause: Double {
    didSet { defaults.set(extraEndOfSpeechPause, forKey: "extraEndOfSpeechPause") }
  }

  typealias SpeechBufferCallback = @Sendable (AVAudioBuffer) -> Void
  private let writeSpeech: ((AVSpeechUtterance, @escaping SpeechBufferCallback) -> Void)?
  private let onPlaybackFinished: ((Bool) -> Void)?

  init(
    defaults: UserDefaults = .standard,
    writeSpeech: ((AVSpeechUtterance, @escaping SpeechBufferCallback) -> Void)? = nil,
    onPlaybackFinished: ((Bool) -> Void)? = nil
  ) {
    self.defaults = defaults
    choice.identifier = defaults.string(forKey: "speechVoiceIdentifier")
    preferHey = defaults.bool(forKey: "preferHey")
    self.writeSpeech = writeSpeech
    self.onPlaybackFinished = onPlaybackFinished
    let saved = defaults.double(forKey: "speechSpeed")
    speed = (0.5...1.5).contains(saved) ? saved : 1
    let savedPause = defaults.double(forKey: "extraEndOfSpeechPause")
    extraEndOfSpeechPause = (0...1.5).contains(savedPause) ? savedPause : 0
  }

  private let synth = AVSpeechSynthesizer()
  private var preparedSpeech = false

  // Called only after the first successful, explicitly requested listening start.
  // The synthesizer may keep producing buffers after cancellation. This closure
  // has no path to the playback queue, meter, follow-up handler or user text.
  func prepareSpeechIfNeeded(draft: Bool) {
    guard enabled, !draft, !preparedSpeech, shouldAcknowledge(), !isSpeaking else { return }
    preparedSpeech = true
    let warmup = utterance("Ready.")
    if let writeSpeech {
      writeSpeech(warmup, { _ in })
    } else {
      synth.write(warmup, toBufferCallback: { _ in })
    }
  }
  private var playback: AVAudioEngine?
  private var player: AVAudioPlayerNode?
  private var pending = 0
  private var playedAudio = false
  private var synthesisEnded = false
  private var chunks: [String] = []
  private var waitingForText = false
  private var rendering = false
  private var sentences = SentenceQueue()
  private var replyID: UUID?
  private var activity = SpeechActivity(trailingSilence: .milliseconds(260))
  private var activeEnergy = false
  private var silence = TurnSilence()
  // nil until a measured endpoint; any renewed energy invalidates it immediately.
  private var quietAfterEndpoint: Duration?
  private var optionalFollowUp = false
  @Published var followUp = false

  func cancelReply() {
    replyID = nil
    if rendering {
      if enabled && authorized { listen() } else { stop() }
    }
  }

  func prepareReply() -> UUID {
    cancelReply()
    let id = UUID()
    replyID = id
    sentences = SentenceQueue()
    return id
  }

  func updateReply(_ id: UUID?, text: String, final: Bool, spoken: Bool) {
    guard let id, id == replyID else { return }
    let updates = sentences.consume(text, final: final)
    if !rendering && !updates.isEmpty {
      beginPlayback(armAfter: false)
    }
    chunks.append(contentsOf: updates)
    waitingForText = !final
    if final {
      replyID = nil
      optionalFollowUp = spoken && followUp
    }
    if rendering && synthesisEnded { finishIfDrained() }
  }
  private let engine = AVAudioEngine()
  private var recognition: SFSpeechRecognitionTask?
  private var pendingStart: Task<Void, Never>?
  private var nextStart = ContinuousClock.now
  private var generation = 0
  private var timer: Task<Void, Never>?
  private var turn: Task<Void, Never>?
  private var authorized = false
  private var followUpInProgress = false
  private var previousGreeting = false
  private var pendingDirectGreeting: String?
  private var focusHey = false
  private var installed = false
  var shouldAcknowledge: () -> Bool = { false }
  private var resumeArmed = false
  @Published private(set) var caption = ""
  @Published private(set) var wakeCheck: String?
  private var checkTimeout: Task<Void, Never>?
  private var wakeCheckTranscript: String?
  private var wakeSpeechStatus = WakeSpeechStatus.waiting
  private var wakeSpeechStream: WakeSpeechStream?

  private func publishWakeCheck() {
    let text = wakeCheckTranscript.map { wakeSpeechStatus.appending(to: $0) }
    if wakeCheck != text { wakeCheck = text }
  }

  private func stopWakeSpeech() {
    wakeSpeechStream?.stop()
    wakeSpeechStream = nil
  }

  func endCheck(restart: Bool = true) {
    stopWakeSpeech()
    wakeCheckTranscript = nil
    if wakeCheck != nil {
      // Never deliver a partial diagnostic transcript after closing the check.
      turn?.cancel()
      turn = nil
      wakeCheck = nil
      if restart && enabled && authorized { listen() }
    }
    checkTimeout?.cancel()
    checkTimeout = nil
    wakeCheck = nil
  }
  func checkWake() {
    guard enabled, authorized else { return }
    endCheck(restart: false)
    wakeCheckTranscript = "Say “Hey Evie”. Local transcript visible for 12 seconds."
    wakeSpeechStatus = .waiting
    listen()
    guard enabled else { return }
    publishWakeCheck()
    checkTimeout = Task {
      try? await Task.sleep(for: .seconds(12))
      if !Task.isCancelled { endCheck() }
    }
  }
  func askNow() {
    guard enabled, authorized else { return }
    endCheck(restart: false)
    listen(armed: true)
  }
  var receive: ((String) -> Void)?
  // A continuation is valid only for the optional window after audible playback.
  var receiveNext: ((String) -> Void)?
  var draftReady: ((String) -> Void)?
  @Published private(set) var dictating = false
  private var draftRequest: SFSpeechAudioBufferRecognitionRequest?
  private var draftText = ""

  var isSpeaking: Bool { state.hasPrefix("Speaking") }
  var canDictate: Bool {
    !isSpeaking && !dictating && state != "Requesting access…" && (!enabled || authorized)
  }

  #if DRAFT_REPLAY
    // Synthetic turn tests bypass recognition, listening and playback entirely.
    var replayDecision: ((String?) -> Void)?
    func replayPartial(_ candidates: [String]) {
      let match = wakeCommand(candidates, previousGreeting: previousGreeting)
      previousGreeting = match == ""
      updateTurn(
        candidates.first ?? "", match: match, final: false,
        acceptsFollowUp: false, token: generation)
    }
    private(set) var replayRequest: SFSpeechAudioBufferRecognitionRequest?
    var replayOutput: SpeechBufferCallback?
    func beginReplay(
      draft: Bool, armed: Bool = false, trial: VoiceTrial? = nil,
      result: ((String) -> Void)? = nil
    ) {
      self.trial = trial
      trialReady = result
      enabled = true
      authorized = true
      listen(armed: armed, draft: draft)
      prepareSpeechIfNeeded(draft: draft)
    }
    func appendReplay(_ buffer: AVAudioPCMBuffer) {
      replayRequest?.append(buffer)
      meter(buffer, token: generation)
    }
  #endif

  func dictate() {
    guard canDictate else { return }
    guard enabled else {
      start(draft: true)
      return
    }
    endCheck(restart: false)
    listen(draft: true)
  }

  func finishDraft() {
    guard dictating, let request = draftRequest else { return }
    draftRequest = nil
    state = "Finishing dictation…"
    engine.stop()
    if installed {
      engine.inputNode.removeTap(onBus: 0)
      installed = false
    }
    timer?.cancel()
    request.endAudio()
    let token = generation
    timer = Task {
      try? await Task.sleep(for: .seconds(2))
      guard !Task.isCancelled, generation == token else { return }
      closeDraft()
    }
  }

  private func closeDraft() {
    guard dictating else { return }
    let text = draftText
    if trial != nil {
      let deliver = trialReady
      let complete = trialFinal && !text.isEmpty
      stop(complete ? "Mic off" : "No final transcript · try again")
      deliver?(complete ? text : "")
      return
    }
    stop(text.isEmpty ? "No words heard · mic off" : "Draft ready · mic off")
    if !text.isEmpty { draftReady?(text) }
  }

  func stop(_ message: String = "Mic off") {
    trial = nil
    trialReady = nil
    trialFinal = false
    pause()
    endCheck(restart: false)
    replyID = nil
    followUp = false
    focusHey = false
    authorized = false
    enabled = false
    state = message
  }
  private func pause() {
    if rendering { replyID = nil }
    rendering = false
    waitingForText = false
    chunks.removeAll()
    generation += 1
    stopWakeSpeech()
    synth.stopSpeaking(at: .immediate)
    player?.removeTap(onBus: 0)
    player?.stop()
    playback?.stop()
    player = nil
    playback = nil
    pending = 0
    playedAudio = false
    resumeArmed = false
    optionalFollowUp = false
    receiveNext = nil
    activeEnergy = false
    silence = TurnSilence()
    quietAfterEndpoint = nil
    activity = SpeechActivity(trailingSilence: .milliseconds(260))
    synthesisEnded = false
    waveform.update(0)
    timer?.cancel()
    timer = nil
    turn?.cancel()
    turn = nil
    followUpInProgress = false
    previousGreeting = false
    pendingDirectGreeting = nil
    caption = ""
    dictating = false
    draftRequest = nil
    draftText = ""
    engine.stop()
    if installed {
      engine.inputNode.removeTap(onBus: 0)
      installed = false
    }
    pendingStart?.cancel()
    pendingStart = nil
    if let recognition {
      recognition.cancel()
      nextStart = .now.advanced(by: .milliseconds(150))
    }
    recognition = nil
  }
  func calibrate(_ prompt: VoiceTrial, result: @escaping (String) -> Void) {
    guard !enabled, canDictate else { return }
    start(draft: true, testing: prompt, completion: result)
  }
  func start(draft: Bool = false) {
    start(draft: draft, testing: nil, completion: nil)
  }
  private func start(draft: Bool, testing: VoiceTrial?, completion: ((String) -> Void)?) {
    stop()
    trial = testing
    trialReady = completion
    enabled = true
    dictating = draft
    state = "Requesting access…"
    let token = generation
    Task {
      let access = await withCheckedContinuation { continuation in
        SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
      }
      guard token == generation else { return }
      guard access == .authorized, await AVCaptureDevice.requestAccess(for: .audio) else {
        if token == generation { stop("Access denied · type instead") }
        return
      }
      guard token == generation, enabled else { return }
      authorized = true
      listen(draft: draft)
      prepareSpeechIfNeeded(draft: draft)
    }
  }
  private func listen(armed: Bool = false, draft: Bool = false) {
    pause()
    guard enabled, authorized else { return }
    guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
      recognizer.supportsOnDeviceRecognition, recognizer.isAvailable
    else {
      stop("Offline English speech unavailable")
      return
    }
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.requiresOnDeviceRecognition = true
    // Short query bias for the greeting, normal dictation for a follow-up.
    if draft {
      dictating = true
      draftRequest = request
      request.taskHint = .dictation
    }
    if !armed && (!draft || (trial != nil && trial != .question)) {
      request.taskHint = .search
      request.contextualStrings = wakeHints(focused: focusHey || preferHey)
    }
    request.shouldReportPartialResults = true
    let token = generation
    #if DRAFT_REPLAY
      replayRequest = request
    #else
      let input = engine.inputNode
      let format = input.outputFormat(forBus: 0)
      guard format.channelCount > 0, format.sampleRate > 0 else {
        stop("No microphone")
        return
      }
      // Check wake alone opts in. Classifier output never feeds recognition or activation.
      if !armed, !draft, wakeCheckTranscript != nil, wakeSpeechStatus != .unavailable {
        do {
          wakeSpeechStream = try WakeSpeechStream(format: format) { [weak self] status in
            DispatchQueue.main.async { [weak self] in
              guard let self, self.generation == token, self.wakeCheckTranscript != nil,
                self.wakeSpeechStatus != .unavailable
              else { return }
              self.wakeSpeechStatus = status
              self.publishWakeCheck()
            }
          }
        } catch {
          wakeSpeechStatus = .unavailable
          if wakeCheck != nil { publishWakeCheck() }
        }
      }
      input.installTap(onBus: 0, bufferSize: 1024, format: format) {
        [weak self, weak diagnostic = wakeSpeechStream] buffer, _ in
        request.append(buffer)
        self?.meter(buffer, token: token)
        diagnostic?.append(buffer)
      }
      installed = true
      do { try engine.start() } catch {
        stop("Microphone unavailable")
        return
      }
    #endif
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: armed ? .seconds(7) : .seconds(45))
    recognizer.queue = .main
    func attach() {
      recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
        // Speech delivers these callbacks on the main operation queue. Handle them in order
        // rather than scheduling a separate task for each transcription revision.
        MainActor.assumeIsolated {
          guard let self, self.generation == token, self.enabled else { return }
          if draft {
            if let result {
              let words = result.bestTranscription.formattedString
              if !words.isEmpty {
                self.draftText = words
                self.caption = String(words.suffix(100))
              }
            }
            if error != nil || result?.isFinal == true {
              self.trialFinal =
                error == nil && result?.isFinal == true
                && !(result?.bestTranscription.formattedString.isEmpty ?? true)
              self.closeDraft()
            }
            return
          }
          if error != nil {
            self.stop("Speech ended · tap to retry")
          } else if let result {
            let transcripts = result.transcriptions.prefix(3).map {
              $0.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let match = wakeCommand(transcripts, previousGreeting: self.previousGreeting)
            self.previousGreeting = match == ""
            if self.wakeCheck != nil, let first = transcripts.first, !first.isEmpty {
              if addressedToSiri(first) {
                // Only adapt during an explicit test. Never reinterpret this turn.
                self.focusHey = true
                self.wakeCheckTranscript =
                  "Apple heard Siri. Next try focuses on “Hey Evie”. Or say “Hello Evie”."
              } else {
                self.wakeCheckTranscript =
                  (match == nil ? "No match: " : "Matched: ") + String(first.prefix(64))
              }
              self.publishWakeCheck()
            }
            self.updateTurn(
              result.bestTranscription.formattedString, match: match, final: result.isFinal,
              acceptsFollowUp: armed && clock.now < deadline, token: token)
          }
        }
      }
    }
    // Keep capturing immediately. Apple can return an empty draft when a new
    // task attaches in the same turn as cancellation of the previous one.
    if clock.now < nextStart {
      let earliest = nextStart
      pendingStart = Task {
        try? await clock.sleep(until: earliest)
        guard !Task.isCancelled, generation == token, enabled, authorized else { return }
        pendingStart = nil
        attach()
      }
    } else {
      attach()
    }
    if draft {
      state = trial == nil ? "Dictating · tap Finish" : "Listening for the test phrase…"
      let seconds = trial == nil ? 30 : 6
      timer = Task {
        try? await Task.sleep(for: .seconds(seconds))
        guard !Task.isCancelled, generation == token else { return }
        finishDraft()
      }
      return
    }
    timer = Task {
      try? await clock.sleep(until: deadline)
      guard !Task.isCancelled, generation == token, turn == nil else { return }
      listen()
    }
    state = armed ? "Listening for your question…" : "Listening locally"
  }

  private func updateTurn(
    _ transcript: String, match: String?, final: Bool, acceptsFollowUp: Bool, token: Int
  ) {
    let phrase = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    if turn == nil, !phrase.isEmpty {
      // The wake window applies to the start of the recognized phrase, not its final revision.
      followUpInProgress = acceptsFollowUp
    }
    if phrase.isEmpty, turn == nil, !final { return }
    let command = voiceTurn(phrase, match: match, armed: followUpInProgress)
    let directGreeting = command == "" && !followUpInProgress && address(phrase) == ""
    // An identical partial during measured trailing quiet is not a revision.
    // Keep the original deadline. Finals, resumed speech and changes still win.
    if !final, directGreeting, pendingDirectGreeting == phrase, turn != nil,
      quietAfterEndpoint != nil, !activeEnergy, wakeCheck == nil, extraEndOfSpeechPause == 0
    {
      return
    }
    pendingDirectGreeting = directGreeting && !final ? phrase : nil
    // Show revisions immediately, but never surface passive room transcription.
    let preview = wakeCheck == nil ? String((command ?? "").suffix(100)) : ""
    if caption != preview { caption = preview }
    turn?.cancel()
    if final {
      finishTurn(command, token: token)
    } else {
      // A pending turn owns rollover until it settles, even if the session timer fires.
      // Require fresh quiet after this revision, not just a prior gap in the stream.
      if quietAfterEndpoint != nil { quietAfterEndpoint = .zero }
      turn = Task {
        let quietMillis = endOfSpeechPauseMilliseconds(for: command)
        let armedQuestion = self.followUpInProgress && command?.isEmpty == false
        if directGreeting || armedQuestion, self.wakeCheck == nil, self.extraEndOfSpeechPause == 0 {
          try? await Task.sleep(for: .milliseconds(525))
          guard !Task.isCancelled, generation == token else { return }
          // The 260 ms endpoint plus another 240 ms gives at least 500 ms of quiet.
          let ready =
            directGreeting
            ? (quietAfterEndpoint ?? .zero) >= .milliseconds(240)
            : silence.ready(command ?? "")
          if !activeEnergy && ready {
            finishTurn(command, token: token)
            return
          }
          try? await Task.sleep(for: .milliseconds(quietMillis - 525))
        } else {
          try? await Task.sleep(for: .milliseconds(quietMillis))
        }
        // Energy may delay an addressed turn, never create or suppress one.
        // Bound the delay for fans, music, or a missing audio callback.
        if command != nil {
          for _ in 0..<4 {
            guard !Task.isCancelled, generation == token else { return }
            if !activeEnergy { break }
            try? await Task.sleep(for: .milliseconds(100))
          }
        }
        guard !Task.isCancelled else { return }
        finishTurn(command, token: token)
      }
    }
  }

  func endOfSpeechPauseMilliseconds(for command: String?) -> Int {
    let base = command == nil ? 1250 : (command == "" ? 700 : 800)
    return base + Int((extraEndOfSpeechPause * 1000).rounded())
  }

  private func finishTurn(_ command: String?, token: Int) {
    #if DRAFT_REPLAY
      if let replayDecision, generation == token {
        replayDecision(command)
        return
      }
    #endif
    guard generation == token, enabled else { return }
    if wakeCheck != nil {
      if command != nil && shouldAcknowledge() { speak("I'm here.") } else { listen() }
      return
    }
    if command == "", shouldAcknowledge() {
      speak("I'm here.", armAfter: true)
      return
    }
    let handler = followUp && followUpInProgress ? (receiveNext ?? receive) : receive
    listen(armed: command == "")
    guard generation == token + 1, enabled, let command, !command.isEmpty else { return }
    handler?(command)
  }

  private func label(_ voice: AVSpeechSynthesisVoice) -> String {
    "\(voice.name) (\(voice.language))"
  }
  var voiceLabels: [String] {
    Set(AVSpeechSynthesisVoice.speechVoices().filter(VoiceChoice.isEnglish).map(label)).sorted()
  }
  var currentVoiceLabel: String {
    guard choice.identifier != nil, let voice = choice.selected(),
      voice.identifier == choice.identifier
    else { return "" }
    return label(voice)
  }
  func voiceCommand(_ line: String, typed: Bool) -> String? {
    guard typed else { return nil }
    let words = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
    let list = line.lowercased() == "voices"
    guard list || words.first?.lowercased() == "voice" else { return nil }
    let name = words.count == 2 ? words[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
    guard list || !name.isEmpty else { return "Type voices, voice <name>, or voice default." }

    let selection: AVSpeechSynthesisVoice?
    if name.lowercased() == "default" {
      selection = nil
    } else {
      let voices = AVSpeechSynthesisVoice.speechVoices().filter(VoiceChoice.isEnglish)
        .sorted { $0.quality.rawValue > $1.quality.rawValue }
      let labels = Set(voices.map(label))
      if list {
        guard !labels.isEmpty else { return "No English voices installed." }
        return "Type voice <name> or voice default.\n" + labels.sorted().joined(separator: "\n")
      }
      let matches = voices.filter {
        $0.name.caseInsensitiveCompare(name) == .orderedSame
          || label($0).caseInsensitiveCompare(name) == .orderedSame
      }
      guard let match = matches.first else {
        return "Voice not found. Type voices to list installed English voices."
      }
      guard Set(matches.map(label)).count == 1 else {
        return "Include the locale: voice " + label(match)
      }
      selection = match
    }
    objectWillChange.send()
    choice.identifier = selection?.identifier
    defaults.set(choice.identifier, forKey: "speechVoiceIdentifier")
    preparedSpeech = false
    if let selection { return "Voice: \(selection.name) (\(selection.language))" }
    return "Default voice restored (Samantha when available)."
  }

  func utterance(_ text: String) -> AVSpeechUtterance {
    let line = AVSpeechUtterance(string: text)
    line.rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
    line.voice = choice.selected()
    return line
  }

  func speak(_ text: String, armAfter: Bool = false) {
    replyID = nil
    beginPlayback(armAfter: armAfter)
    render(text)
  }

  private func beginPlayback(armAfter: Bool) {
    pause()
    rendering = true
    synthesisEnded = true
    resumeArmed = armAfter
    // A cancelled permission request must not turn into a restart after playback.
    if !authorized { enabled = false }
    state = "Speaking · mic paused"
  }

  private func render(_ text: String) {
    synthesisEnded = false
    let token = generation
    let callback: SpeechBufferCallback = { [weak self] audio in
      let pcm = audio as? AVAudioPCMBuffer
      // Some voices terminate with a single silent frame instead of an empty buffer.
      let end = (pcm?.frameLength ?? 0) <= 1
      // Own the samples before returning to the synthesizer.
      let samples = end ? nil : pcm.flatMap(Voice.playable).map(OwnedPCM.init)
      DispatchQueue.main.async {
        guard let self, self.generation == token, !self.synthesisEnded else { return }
        if end {
          self.synthesisEnded = true
          self.finishIfDrained()
        } else {
          guard let samples, self.enqueue(samples.buffer, token: token) else {
            self.finishSpeech()
            return
          }
        }
      }
    }
    let line = utterance(text)
    if let writeSpeech {
      writeSpeech(line, callback)
    } else {
      #if DRAFT_REPLAY
        // Never forward replay synthesis to the player.
        if let replayOutput { synth.write(line, toBufferCallback: replayOutput) }
      #else
        synth.write(line, toBufferCallback: callback)
      #endif
    }
  }

  nonisolated static func playable(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    let source = buffer.format
    guard buffer.frameLength > 0, source.channelCount > 0, source.sampleRate > 0,
      let format = AVAudioFormat(
        standardFormatWithSampleRate: source.sampleRate, channels: source.channelCount),
      let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
      let converter = AVAudioConverter(from: source, to: format)
    else { return nil }
    do {
      try converter.convert(to: output, from: buffer)
      return output.frameLength > 0 ? output : nil
    } catch {
      return nil
    }
  }

  private func enqueue(_ buffer: AVAudioPCMBuffer, token: Int) -> Bool {
    if player == nil {
      let output = AVAudioEngine()
      let node = AVAudioPlayerNode()
      output.attach(node)
      output.connect(node, to: output.mainMixerNode, format: buffer.format)
      node.installTap(onBus: 0, bufferSize: 1024, format: nil) { @Sendable [weak self] buffer, _ in
        self?.meter(buffer, token: token)
      }
      playback = output
      player = node
      do { try output.start() } catch { return false }
    }
    guard let player, playback?.isRunning == true,
      player.outputFormat(forBus: 0) == buffer.format
    else { return false }
    pending += 1
    player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) {
      @Sendable [weak self] _ in
      DispatchQueue.main.async {
        guard let self, self.generation == token else { return }
        self.pending -= 1
        self.playedAudio = true
        self.finishIfDrained()
      }
    }
    if !player.isPlaying { player.play() }
    return true
  }

  private func finishIfDrained() {
    guard synthesisEnded && pending == 0 else { return }
    if !chunks.isEmpty { render(chunks.removeFirst()) } else if !waitingForText { finishSpeech() }
  }

  private func finishSpeech() {
    // A terminal synthesis callback can arrive without any audio being played.
    let armed = playedAudio && (resumeArmed || (optionalFollowUp && followUp))
    onPlaybackFinished?(armed)
    if enabled, authorized {
      let next = armed && optionalFollowUp && !resumeArmed ? receiveNext : nil
      listen(armed: armed)
      if enabled { receiveNext = next }
    } else {
      stop()
    }
  }

  // Measure rendered audio, not synthesis callbacks, which can run far ahead of playback.
  private nonisolated func meter(_ buffer: AVAudioPCMBuffer, token: Int) {
    let rms = Self.rms(buffer)
    let value = Self.displayLevel(rms)
    let duration = Double(buffer.frameLength) / buffer.format.sampleRate
    DispatchQueue.main.async { [weak self] in
      guard let self, self.generation == token else { return }
      #if DRAFT_REPLAY
        let monitoring = self.replayRequest != nil
      #else
        let monitoring = self.installed
      #endif
      if monitoring, duration.isFinite, duration > 0 {
        self.observeInput(rms: rms, duration: .seconds(duration))
      }
      self.waveform.update(value)
    }
  }

  func observeInput(rms: Double, duration: Duration) {
    let event = activity.observe(rms: rms, for: duration)
    silence.observe(rms: rms, duration: duration, event: event)
    if !(0...0.002).contains(rms) || event == .speechStarted {
      quietAfterEndpoint = nil
    } else if event == .endpoint {
      quietAfterEndpoint = .zero
    } else {
      quietAfterEndpoint? += duration
    }
    if let event {
      activeEnergy = event == .speechStarted
      if event == .endpoint { activity.reset() }
    }
  }

  nonisolated static func measure(_ buffer: AVAudioPCMBuffer) -> Double {
    displayLevel(rms(buffer))
  }
  private nonisolated static func displayLevel(_ rms: Double) -> Double {
    rms > 0 ? min(1, max(0, 1 + 20 * log10(rms) / 55)) : 0
  }
  private nonisolated static func rms(_ buffer: AVAudioPCMBuffer) -> Double {
    guard let samples = buffer.floatChannelData, buffer.frameLength > 0 else { return 0 }
    let stride = buffer.stride
    var power = 0.0
    for channel in 0..<Int(buffer.format.channelCount) {
      for frame in 0..<Int(buffer.frameLength) {
        let sample = Double(samples[channel][frame * stride])
        power += sample * sample
      }
    }
    // Map mean square power from -55 dBFS (room noise) to 0 dBFS.
    guard power.isFinite, power > 0 else { return 0 }
    let mean = power / (Double(buffer.frameLength) * Double(buffer.format.channelCount))
    return min(1, sqrt(mean))
  }
}
