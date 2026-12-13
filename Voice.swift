import AVFoundation
import Speech

@MainActor final class Voice: ObservableObject {
  @Published var state = "Mic off"
  @Published var enabled = false
  private let defaults: UserDefaults
  @Published var speed: Double {
    didSet { defaults.set(speed, forKey: "speechSpeed") }
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    let saved = defaults.double(forKey: "speechSpeed")
    speed = (0.5...1.5).contains(saved) ? saved : 1
  }

  private let synth = AVSpeechSynthesizer()
  private let engine = AVAudioEngine()
  private var recognition: SFSpeechRecognitionTask?
  private var generation = 0
  private var timer: Task<Void, Never>?
  private var turn: Task<Void, Never>?
  private var authorized = false
  private var followUpInProgress = false
  private var installed = false
  var receive: ((String) -> Void)?

  func stop(_ message: String = "Mic off") {
    pause()
    authorized = false
    enabled = false
    synth.stopSpeaking(at: .immediate)
    state = message
  }
  private func pause() {
    generation += 1
    timer?.cancel()
    timer = nil
    turn?.cancel()
    turn = nil
    followUpInProgress = false
    engine.stop()
    if installed {
      engine.inputNode.removeTap(onBus: 0)
      installed = false
    }
    recognition?.cancel()
    recognition = nil
  }
  func start() {
    stop()
    enabled = true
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
      listen()
    }
  }
  private func listen(armed: Bool = false) {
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
    request.shouldReportPartialResults = true
    request.contextualStrings = ["Evie", "Hey Evie"]
    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    guard format.channelCount > 0, format.sampleRate > 0 else {
      stop("No microphone")
      return
    }
    input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
      request.append(buffer)
    }
    installed = true
    do { try engine.start() } catch {
      stop("Microphone unavailable")
      return
    }
    let token = generation
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: armed ? .seconds(7) : .seconds(45))
    recognizer.queue = .main
    recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
      // Speech delivers these callbacks on the main operation queue. Handle them in order
      // rather than scheduling a separate task for each transcription revision.
      MainActor.assumeIsolated {
        guard let self, self.generation == token, self.enabled else { return }
        if error != nil {
          self.stop("Speech ended · tap to retry")
        } else if let result {
          self.updateTurn(
            result.bestTranscription.formattedString, final: result.isFinal,
            acceptsFollowUp: armed && clock.now < deadline, token: token)
        }
      }
    }
    timer = Task {
      try? await clock.sleep(until: deadline)
      guard !Task.isCancelled, generation == token, turn == nil else { return }
      listen()
    }
    state = armed ? "Listening for your question…" : "Listening locally · say Hey Evie"
  }

  private func updateTurn(_ transcript: String, final: Bool, acceptsFollowUp: Bool, token: Int) {
    let phrase = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    if turn == nil, !phrase.isEmpty {
      // The wake window applies to the start of the recognized phrase, not its final revision.
      followUpInProgress = acceptsFollowUp
    }
    if phrase.isEmpty, turn == nil, !final { return }
    let command = phrase.isEmpty ? nil : address(phrase) ?? (followUpInProgress ? phrase : nil)
    turn?.cancel()
    if final {
      finishTurn(command, token: token)
    } else {
      // A pending turn owns rollover until it settles, even if the session timer fires.
      turn = Task {
        try? await Task.sleep(for: .milliseconds(command == nil ? 1250 : 950))
        guard !Task.isCancelled else { return }
        finishTurn(command, token: token)
      }
    }
  }

  private func finishTurn(_ command: String?, token: Int) {
    guard generation == token, enabled else { return }
    listen(armed: command == "")
    guard generation == token + 1, enabled, let command, !command.isEmpty else { return }
    receive?(command)
  }

  func utterance(_ text: String) -> AVSpeechUtterance {
    let line = AVSpeechUtterance(string: text)
    line.rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
    let voices = AVSpeechSynthesisVoice.speechVoices().filter {
      $0.gender == .female && $0.language.hasPrefix("en-")
    }
    line.voice =
      voices.first { $0.name == "Samantha" && $0.language == "en-US" }
      ?? voices.first { $0.language == "en-US" } ?? voices.first
    return line
  }

  func speak(_ text: String) {
    pause()
    // A cancelled permission request must not turn into a restart after playback.
    if !authorized { enabled = false }
    synth.stopSpeaking(at: .immediate)
    state = "Speaking · mic paused"
    synth.speak(utterance(text))
    let token = generation
    timer = Task {
      repeat {
        try? await Task.sleep(for: .milliseconds(350))
      } while !Task.isCancelled && synth.isSpeaking
      guard !Task.isCancelled, token == generation else { return }
      if enabled, authorized { listen() } else { state = "Mic off" }
    }
  }
}
