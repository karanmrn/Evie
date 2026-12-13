// swiftc SpeechActivity.swift Tests/Activity.swift -o .build/activity-tests
@main struct ActivityTests {
  static func main() {
    quietSpeechAndPauses()
    calibratedNoiseAndTransients()
    driftingNoise()
    invalidFrames()
    var quiet = TurnSilence()
    let complete = "Explain how rain forms in one sentence"
    quiet.observe(rms: 0, duration: .seconds(1), event: nil)
    precondition(!quiet.ready(complete))
    quiet.observe(rms: 0.1, duration: .milliseconds(70), event: .speechStarted)
    quiet.observe(rms: 0, duration: .milliseconds(260), event: .endpoint)
    precondition(!quiet.ready(complete))
    quiet.observe(rms: 0, duration: .milliseconds(250), event: nil)
    precondition(quiet.ready(complete))
    for partial in [
      "", "hello", "Explain how rain forms in", "What is the weather like around the",
      "How long is the trip and",
    ] {
      precondition(!quiet.ready(partial))
    }
    quiet.observe(rms: 0.01, duration: .milliseconds(15), event: nil)
    precondition(!quiet.ready(complete))
    print(
      "PASS: speech activity in quiet, calibrated and drifting noise; pauses, reset and invalid frames"
    )
  }

  static func quietSpeechAndPauses() {
    var activity = SpeechActivity()
    precondition(
      activity.observe(rms: 0, for: .seconds(2)) == nil, "Silence alone cannot end a turn")
    precondition(activity.observe(rms: 0.004, for: .milliseconds(40)) == nil)
    precondition(activity.observe(rms: 0.004, for: .milliseconds(20)) == .speechStarted)
    precondition(activity.observe(rms: 0, for: .milliseconds(500)) == nil, "Keep a short pause")
    precondition(
      activity.observe(rms: 0.0025, for: .milliseconds(20)) == nil, "A soft tail resets silence")
    precondition(activity.observe(rms: 0, for: .milliseconds(599)) == nil)
    precondition(activity.observe(rms: 0, for: .milliseconds(1)) == .endpoint)
    precondition(activity.observe(rms: 0, for: .seconds(1)) == nil, "Endpoint fires once")
    precondition(activity.observe(rms: 0.004, for: .milliseconds(60)) == nil, "Wait for reset")
    activity.reset()
    precondition(activity.observe(rms: 0.004, for: .milliseconds(60)) == .speechStarted)
  }

  static func calibratedNoiseAndTransients() {
    var activity = SpeechActivity(ambientRMS: [0.019, 0.02, 0.021, 0.3, .nan])
    precondition((0.019...0.022).contains(activity.noiseFloorRMS), "Ignore a calibration spike")
    for _ in 0..<50 {
      precondition(activity.observe(rms: 0.025, for: .milliseconds(20)) == nil)
    }
    precondition(activity.observe(rms: 0.4, for: .milliseconds(20)) == nil)
    precondition(activity.observe(rms: 0.024, for: .milliseconds(20)) == nil)
    precondition(
      activity.observe(rms: 0.08, for: .milliseconds(40)) == nil, "Spike cannot count toward onset")
    precondition(activity.observe(rms: 0.08, for: .milliseconds(20)) == .speechStarted)
    precondition(activity.observe(rms: 0.024, for: .milliseconds(600)) == .endpoint)
    let floor = activity.noiseFloorRMS
    activity.reset()
    precondition(activity.noiseFloorRMS == floor)
    precondition(activity.observe(rms: 0.024, for: .seconds(1)) == nil)
  }

  static func driftingNoise() {
    var activity = SpeechActivity(ambientRMS: [0.008])
    for rms in [0.011, 0.015, 0.020, 0.027] {
      for _ in 0..<100 {
        precondition(activity.observe(rms: rms, for: .milliseconds(20)) == nil)
      }
    }
    precondition(activity.noiseFloorRMS > 0.022)
    let floor = activity.noiseFloorRMS
    precondition(activity.observe(rms: 0.09, for: .milliseconds(60)) == .speechStarted)
    precondition(activity.noiseFloorRMS == floor, "Speech cannot train the noise floor")
    precondition(activity.observe(rms: 0.027, for: .milliseconds(600)) == .endpoint)
  }

  static func invalidFrames() {
    var activity = SpeechActivity(ambientRMS: [.nan, .infinity, -1])
    precondition(activity.noiseFloorRMS.isFinite)
    precondition(activity.observe(rms: 0.01, for: .milliseconds(60)) == .speechStarted)
    precondition(activity.observe(rms: .nan, for: .seconds(1)) == nil)
    precondition(activity.observe(rms: 0, for: .seconds(-1)) == nil)
    precondition(activity.observe(rms: 0, for: .milliseconds(599)) == nil)
    precondition(activity.observe(rms: 0, for: .milliseconds(1)) == .endpoint)
  }
}
