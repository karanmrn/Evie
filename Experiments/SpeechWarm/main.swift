import AVFoundation
import Foundation
import Synchronization

enum PCM {
  case terminal, quiet, meaningful, unsupported
}

func classify(_ buffer: AVAudioPCMBuffer) -> PCM {
  // AVSpeechSynthesizer can signal end with an empty or one-frame buffer.
  guard buffer.frameLength > 1 else { return .terminal }
  func hasSignal<T>(_ data: UnsafePointer<UnsafeMutablePointer<T>>, threshold: T) -> Bool
  where T: SignedNumeric & Comparable {
    for channel in 0..<Int(buffer.format.channelCount) {
      var hits = 0
      for frame in 0..<Int(buffer.frameLength) {
        let value = data[channel][frame * buffer.stride]
        if value > threshold || value < -threshold { hits += 1 }
        if hits >= 8 { return true }
      }
    }
    return false
  }
  if let samples = buffer.floatChannelData {
    return hasSignal(samples, threshold: 0.001) ? .meaningful : .quiet
  }
  if let samples = buffer.int16ChannelData {
    return hasSignal(samples, threshold: 32) ? .meaningful : .quiet
  }
  if let samples = buffer.int32ChannelData {
    return hasSignal(samples, threshold: 2_147_483) ? .meaningful : .quiet
  }
  return .unsupported
}

func testPCM() {
  let format = AVAudioFormat(standardFormatWithSampleRate: 22_050, channels: 1)!
  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32)!
  let samples = buffer.floatChannelData![0]
  precondition(classify(buffer) == .terminal)
  buffer.frameLength = 1
  samples[0] = 0
  precondition(classify(buffer) == .terminal)
  buffer.frameLength = 32
  for index in 0..<32 { samples[index] = 0 }
  precondition(classify(buffer) == .quiet)
  for index in 0..<32 { samples[index] = 0.00001 }
  precondition(classify(buffer) == .quiet)
  samples[0] = 0.5
  precondition(classify(buffer) == .quiet)
  for index in 0..<8 { samples[index] = -0.02 }
  precondition(classify(buffer) == .meaningful)
}

struct Observation {
  var first: ContinuousClock.Instant?
  var terminal: ContinuousClock.Instant?
  var terminalCount = 0
  var quietBeforeFirst = 0
  var dataBuffers = 0
  var unsupported = false
}

final class Probe: Sendable {
  private let state = Mutex(Observation())
  var snapshot: Observation { state.withLock { $0 } }

  func receive(_ buffer: AVAudioBuffer) {
    let arrival = ContinuousClock.now
    let kind = (buffer as? AVAudioPCMBuffer).map(classify) ?? .unsupported
    state.withLock { observation in
      switch kind {
      case .terminal:
        if observation.terminal == nil { observation.terminal = arrival }
        observation.terminalCount += 1
      case .quiet:
        observation.dataBuffers += 1
        if observation.first == nil { observation.quietBeforeFirst += 1 }
      case .meaningful:
        observation.dataBuffers += 1
        if observation.first == nil { observation.first = arrival }
      case .unsupported:
        observation.unsupported = true
      }
    }
  }
}

func millis(_ duration: Duration) -> String {
  let parts = duration.components
  return String(format: "%.2f", Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15)
}

let longPhrase = String(repeating: "This is a neutral sentence for the test. ", count: 40)

@MainActor struct Trial {
  let synth = AVSpeechSynthesizer()
  let voice: AVSpeechSynthesisVoice

  func start(_ phrase: String) -> (ContinuousClock.Instant, Probe) {
    let line = AVSpeechUtterance(string: phrase)
    line.voice = voice
    let probe = Probe()
    let start = ContinuousClock.now
    synth.write(line, toBufferCallback: probe.receive)
    return (start, probe)
  }

  func wait(_ condition: () -> Bool) throws {
    let deadline = ContinuousClock.now + .seconds(8)
    while !condition() {
      guard ContinuousClock.now < deadline else { throw Failure.timeout }
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.001))
    }
  }

  func measure(_ phrase: String) throws -> (first: String, total: String, quiet: Int, buffers: Int)
  {
    let (start, probe) = start(phrase)
    try wait { probe.snapshot.unsupported || (probe.snapshot.terminal != nil && !synth.isSpeaking) }
    let result = probe.snapshot
    guard !result.unsupported, let first = result.first, let end = result.terminal, first < end
    else { throw Failure.invalidPCM }
    return (millis(first - start), millis(end - start), result.quietBeforeFirst, result.dataBuffers)
  }

  func cancel() throws -> (
    requested: ContinuousClock.Instant, stopCall: String, accepted: Bool, probe: Probe,
    buffersAtStop: Int
  ) {
    let (_, probe) = start(longPhrase)
    try wait {
      probe.snapshot.first != nil || probe.snapshot.terminal != nil || probe.snapshot.unsupported
    }
    let before = probe.snapshot
    guard before.first != nil, before.terminal == nil, !before.unsupported
    else { throw Failure.notInFlight }
    let requested = ContinuousClock.now
    let accepted = synth.stopSpeaking(at: .immediate)
    return (requested, millis(.now - requested), accepted, probe, before.dataBuffers)
  }
}

enum Failure: Error {
  case timeout, invalidPCM, notInFlight, voiceUnavailable, usage
}

let mode = CommandLine.arguments.dropFirst().first
if mode == "self-test" {
  testPCM()
  print("PCM classifier checks passed")
} else {
  do {
    guard let mode, mode == "cold" || mode == "warm" else { throw Failure.usage }
    guard let voice = AVSpeechSynthesisVoice(identifier: "com.apple.voice.compact.en-US.Samantha")
    else { throw Failure.voiceUnavailable }
    let trial = Trial(voice: voice)
    let prewarm = mode == "warm" ? try trial.measure("Ready.") : nil
    let first = try trial.measure("The library opens at nine.")
    Thread.sleep(forTimeInterval: 0.5)
    let reuse = try trial.measure("A notebook is on the desk.")
    let cancel = try trial.cancel()
    let recovery = try trial.measure("The next turn is ready.")
    let cancelled = cancel.probe.snapshot
    let control = try trial.measure(longPhrase)
    let fields = [
      mode, String(ProcessInfo.processInfo.processIdentifier), prewarm?.first ?? "",
      prewarm?.total ?? "", first.first, String(first.quiet), reuse.first,
      String(reuse.quiet), cancel.stopCall, cancel.accepted ? "yes" : "no",
      String(cancel.buffersAtStop), String(cancelled.dataBuffers - cancel.buffersAtStop),
      cancelled.terminal.map { millis($0 - cancel.requested) } ?? "",
      String(cancelled.terminalCount), recovery.first, String(control.buffers),
    ]
    print(fields.joined(separator: ","))
  } catch {
    FileHandle.standardError.write(Data("SpeechWarm (\(mode ?? "no mode")): \(error)\n".utf8))
    exit(1)
  }
}
