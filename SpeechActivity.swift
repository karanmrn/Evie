/// Shorten an armed question only after measured speech followed by a real
/// endpoint and sustained quiet. Each frame still reaches recognition.
struct TurnSilence {
  private var ended = false
  private var quiet: Duration = .zero

  mutating func observe(rms: Double, duration: Duration, event: SpeechActivity.Event?) {
    guard (0...0.002).contains(rms), duration > .zero, event != .speechStarted else {
      ended = false
      quiet = .zero
      return
    }
    if event == .endpoint { ended = true }
    quiet += duration
  }

  func ready(_ command: String) -> Bool {
    guard ended, quiet >= .milliseconds(500) else { return false }
    let words = command.lowercased().split { !$0.isLetter && !$0.isNumber }
    guard words.count >= 5, let last = words.last else { return false }
    return ![
      "a", "an", "the", "and", "or", "but", "to", "for", "of", "from", "in", "with", "at", "on",
      "by", "my", "your", "is", "are", "if", "then", "about", "that", "um", "uh",
    ].contains(last)
  }
}

/// Energy-based endpoint hints for one audio stream. Feed consecutive frame levels while
/// continuing to deliver all audio to the recognizer. Energy alone cannot distinguish
/// speech from sustained loud noise.
struct SpeechActivity {
  enum Event: Equatable {
    case speechStarted
    case endpoint
  }

  private enum Phase {
    case waiting, speaking, ended
  }

  private static let minimumFloor = 0.0005
  private let onset: Duration
  private let trailingSilence: Duration
  private var phase = Phase.waiting
  private var elapsed: Duration = .zero
  private(set) var noiseFloorRMS: Double

  /// Pass RMS levels from known ambient-only frames when available, particularly in
  /// noisy rooms. Their median seeds the floor without letting a brief spike set it.
  /// Without calibration, start with a quiet-room floor and allow immediate onset.
  init(
    ambientRMS: [Double] = [],
    onset: Duration = .milliseconds(60),
    trailingSilence: Duration = .milliseconds(600)
  ) {
    precondition(onset > .zero && trailingSilence > .zero)
    self.onset = onset
    self.trailingSilence = trailingSilence
    let levels = ambientRMS.filter(Self.validRMS).sorted()
    let middle = levels.count / 2
    let seed = levels.isEmpty ? 0.001 : (levels[(levels.count - 1) / 2] + levels[middle]) / 2
    noiseFloorRMS = max(Self.minimumFloor, seed)
  }

  /// `rms` is linear, full-scale-normalized PCM RMS (0...1), not dB or peak.
  /// `duration` is the audio represented by this frame, not callback wall time.
  /// Invalid frames do not advance either timer. After an endpoint, call `reset()`
  /// before tracking another utterance on the same input.
  mutating func observe(rms: Double, for duration: Duration) -> Event? {
    guard Self.validRMS(rms), duration > .zero else { return nil }
    let releaseLevel = max(0.002, noiseFloorRMS * 1.6)

    switch phase {
    case .waiting:
      let onsetLevel = max(0.003, noiseFloorRMS * 2.5)
      guard rms >= onsetLevel else {
        elapsed = .zero
        // Follow gradual changes only in confidently quiet frames. Do not train
        // on onset candidates or move the thresholds during an utterance.
        if rms < releaseLevel {
          let window: Duration = .seconds(1)
          let weight = min(duration, window) / window
          noiseFloorRMS += (max(Self.minimumFloor, rms) - noiseFloorRMS) * weight
        }
        return nil
      }
      guard duration >= onset - elapsed else {
        elapsed += duration
        return nil
      }
      phase = .speaking
      elapsed = .zero
      return .speechStarted

    case .speaking:
      guard rms < releaseLevel else {
        elapsed = .zero
        return nil
      }
      guard duration >= trailingSilence - elapsed else {
        elapsed += duration
        return nil
      }
      phase = .ended
      return .endpoint

    case .ended:
      return nil
    }
  }

  /// Clear the turn timers but retain the noise floor for the same environment.
  mutating func reset() {
    phase = .waiting
    elapsed = .zero
  }

  private static func validRMS(_ rms: Double) -> Bool {
    (0...1).contains(rms)
  }
}
