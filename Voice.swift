import AVFoundation
import Speech

@MainActor final class Voice: ObservableObject {
  @Published var state = "Mic off"
  @Published var enabled = false
  private let synth = AVSpeechSynthesizer()
  private let engine = AVAudioEngine()
  private var recognition: SFSpeechRecognitionTask?
  private var generation = 0
  private var timer: Task<Void, Never>?
  private var turn: Task<Void, Never>?
  private var armedUntil = Date.distantPast
  private var installed = false
  var receive: ((String) -> Void)?

  func stop(_ message: String = "Mic off") {
    enabled = false
    armedUntil = .distantPast
    pause()
    synth.stopSpeaking(at: .immediate)
    state = message
  }
  private func pause() {
    generation += 1
    timer?.cancel()
    turn?.cancel()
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
      if token == generation { listen() }
    }
  }
  private func listen() {
    pause()
    guard enabled else { return }
    guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
      recognizer.supportsOnDeviceRecognition, recognizer.isAvailable
    else {
      stop("Offline English speech unavailable")
      return
    }
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.requiresOnDeviceRecognition = true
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
    state =
      armedUntil > Date() ? "Listening for your question…" : "Listening locally · say Hey Evie"
    recognition = recognizer.recognitionTask(with: request) { result, error in
      let phrase = result?.bestTranscription.formattedString
      let failed = error != nil
      let final = result?.isFinal == true
      Task { @MainActor in
        guard self.generation == token else { return }
        if failed {
          self.stop("Speech ended · tap to retry")
          return
        }
        if let phrase, let command = address(phrase) ?? (self.armedUntil > Date() ? phrase : nil) {
          self.turn?.cancel()
          self.turn = Task {
            if !final { try? await Task.sleep(for: .milliseconds(950)) }
            guard !Task.isCancelled, self.generation == token else { return }
            self.armedUntil = command.isEmpty ? Date().addingTimeInterval(7) : .distantPast
            self.listen()
            if !command.isEmpty { self.receive?(command) }
          }
        } else {
          self.turn?.cancel()
          self.turn = Task {
            if !final { try? await Task.sleep(for: .milliseconds(1250)) }
            if !Task.isCancelled && self.generation == token { self.listen() }
          }
        }
      }
    }
    timer = Task {
      try? await Task.sleep(for: .seconds(armedUntil > Date() ? 7 : 45))
      if !Task.isCancelled && generation == token { listen() }
    }
  }
  func speak(_ text: String) {
    pause()
    armedUntil = .distantPast
    synth.stopSpeaking(at: .immediate)
    state = "Speaking · mic paused"
    synth.speak(AVSpeechUtterance(string: text))
    let token = generation
    timer = Task {
      repeat {
        try? await Task.sleep(for: .milliseconds(350))
      } while !Task.isCancelled && synth.isSpeaking
      if token == generation { if enabled { listen() } else { state = "Mic off" } }
    }
  }
}
