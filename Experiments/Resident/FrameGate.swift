import Foundation

/// Replay only: first 500 ms must be known ambient. 16 kHz mono, 20 ms frames.
struct FrameGate {
  let filtered: Bool
  private var low: Float = 0
  private var second: Float = 0
  private var floor = [Double]()
  private var activity: SpeechActivity?
  private var recent = [[Float]]()
  private var utterance = [Float]()
  private var discarding = false
  private(set) var dropped = 0

  let silence: Int
  init(filtered: Bool, silence: Int = 400) {
    self.filtered = filtered
    self.silence = silence
  }

  mutating func push(_ frame: [Float]) -> [Float]? {
    precondition(frame.count == 320)
    var energy: Float = 0
    for sample in frame {
      var value = sample
      if filtered {
        low += 0.057 * (value - low)
        value -= low
        second += 0.057 * (value - second)
        value -= second
      }
      energy += value * value
    }
    let level = sqrt(Double(energy) / 320)
    if activity == nil {
      floor.append(level)
      if floor.count == 25 {
        activity = SpeechActivity(ambientRMS: floor, trailingSilence: .milliseconds(silence))
      }
      return nil
    }
    let event = activity?.observe(rms: level, for: .milliseconds(20))
    if discarding {
      if event == .endpoint {
        discarding = false
        activity?.reset()
      }
      return nil
    }
    if utterance.isEmpty {
      recent.append(frame)
      if recent.count > 20 { recent.removeFirst() }
      if event == .speechStarted {
        utterance = recent.flatMap { $0 }
        recent.removeAll()
      }
      return nil
    }
    if utterance.count >= 160000 {
      dropped += 1
      utterance = []
      discarding = event != .endpoint
      if !discarding { activity?.reset() }
      return nil
    }
    utterance += frame
    guard event == .endpoint else { return nil }
    defer {
      utterance = []
      activity?.reset()
    }
    return utterance
  }
}
