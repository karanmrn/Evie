import SwiftUI

// Headless geometry-only checks; no application, preferences, audio, or recordings:
// swiftc -O -D RIBBON_GEOMETRY_TEST Panel.swift Tests/PanelLayout.swift -o /tmp/evie-ribbon-tests
// /tmp/evie-ribbon-tests
// Apple Silicon, Swift 6.4.2, -O; five alternating 200-frame batches:
// geometry median 14.96 -> 8.70 ms; geometry + Path median 45.12 -> 38.19 ms.
// Without -O: 200.85 -> 191.40 ms; with Path 160.67 -> 154.22 ms (small/noisy).
// An indexed/enumerated lookup was rejected: it regressed unoptimized geometry.
// Original formula stays below as the reproducible baseline, not a timing gate.
#if RIBBON_GEOMETRY_TEST
@main struct RibbonGeometryTests {
  // Frozen original Canvas geometry, including operation order.
  static let contour = (0...160).map { j in
    let u = Double(j) / 160
    let sine = sin(u * .pi)
    return (u, sine * sine)
  }

  static func reference(
    size: CGSize, active: Bool, level: Double, reduceMotion: Bool,
    draw: ([CGPoint], Double) -> Void
  ) {
    let pulse = reduceMotion ? 0 : level
    let mid = size.height / 2
    var points = [CGPoint]()
    points.reserveCapacity(contour.count)
    let amplitude = active ? 18 + 16 * pulse : 24
    for i in 0..<55 {
      let t = Double(i) / 54
      points.removeAll(keepingCapacity: true)
      let phase = t * 3.5 + pulse * 1.6
      for (u, envelope) in contour {
        let wave = sin(u * 9 + phase) + 0.45 * cos(u * 16 - t * 2)
        let y = mid + envelope * (wave * amplitude + (t - 0.5) * 26)
        points.append(CGPoint(x: u * size.width, y: y))
      }
      draw(points, t)
    }
  }

  static func main() {
    for size in [CGSize.zero, CGSize(width: 406, height: 114), CGSize(width: 900, height: 227)] {
      for active in [false, true] {
        for reduced in [false, true] {
          for level in [-0.25, 0, 0.001, 0.25, 0.75, 1, 1.25] {
            var expected = [[CGPoint]]()
            reference(size: size, active: active, level: level, reduceMotion: reduced) {
              points, _ in expected.append(points)
            }
            var layer = 0
            RibbonGeometry.contours(size: size, active: active, level: level, reduceMotion: reduced) {
              points, t in
              precondition(t == Double(layer) / 54)
              precondition(points == expected[layer], "Geometry changed at layer \(layer)")
              layer += 1
            }
            precondition(layer == 55)
          }
        }
      }
    }
    print("PASS: all 8,855 points/frame exactly match the original across 84 synthetic states")

    typealias Geometry = (CGSize, Bool, Double, Bool, ([CGPoint], Double) -> Void) -> Void
    func measure(_ geometry: Geometry, paths: Bool) -> (Double, Double) {
      var checksum = 0.0
      let start = ContinuousClock.now
      for frame in 0..<200 {
        geometry(CGSize(width: 406, height: 114), frame % 3 != 0,
                 Double(frame % 101) / 100, frame % 7 == 0) { points, t in
          if paths {
            var path = Path()
            path.addLines(points)
            checksum += path.boundingRect.height + t
          } else {
            for point in points { checksum += point.x + point.y + t }
          }
        }
      }
      let elapsed = start.duration(to: .now).components
      return (Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15, checksum)
    }
    // Warm lazy tables and both paths; alternate order to reduce thermal/order bias.
    _ = measure(reference, paths: false)
    _ = measure(RibbonGeometry.contours, paths: false)
    for paths in [false, true] {
      var before = [Double]()
      var after = [Double]()
      for trial in 0..<5 {
        let baseline: (Double, Double)
        let optimized: (Double, Double)
        if trial.isMultiple(of: 2) {
          baseline = measure(reference, paths: paths)
          optimized = measure(RibbonGeometry.contours, paths: paths)
        } else {
          optimized = measure(RibbonGeometry.contours, paths: paths)
          baseline = measure(reference, paths: paths)
        }
        precondition(baseline.1 == optimized.1)
        before.append(baseline.0)
        after.append(optimized.0)
      }
      print("200 frames, paths=\(paths), original ms: \(before), current ms: \(after)")
      print("Median ms: \(before.sorted()[2]) -> \(after.sorted()[2])")
    }
  }
}
#else
@main struct PanelLayoutTests {
  @MainActor static func main() {
    _ = NSApplication.shared
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let c = Companion(
      vault: Vault(root: root), defaults: UserDefaults(suiteName: UUID().uuidString)!)
    c.setup = false
    c.backend = "LM Studio · synthetic"
    func size() -> CGSize {
      NSHostingView(rootView: Panel(c: c, voice: c.voice)).fittingSize
    }
    let initial = size()
    c.voice.enabled = true
    c.voice.state = "Listening locally"
    let listening = size()
    c.job = Task { await Task.yield() }
    c.reply = "Thinking locally…"
    let thinking = size()
    c.reply = String(repeating: "Synthetic sentence. ", count: 40)
    let streaming = size()
    c.job = nil
    c.voice.state = "Speaking · mic paused"
    let speaking = size()
    let sizes = [initial, listening, thinking, streaming, speaking]
    print("Panel sizes:", sizes)
    guard Set(sizes.map(\.height)).count == 1 else { exit(1) }
    print("PASS: stable panel height across voice and answer states")
    var voiceUpdates = 0
    var meterUpdates = 0
    let parent = c.voice.objectWillChange.sink { voiceUpdates += 1 }
    let child = c.voice.waveform.objectWillChange.sink { meterUpdates += 1 }
    let start = ContinuousClock.now
    for i in 0..<100 {
      c.voice.waveform.update(
        i.isMultiple(of: 2) ? 0.25 : 0.75,
        now: start.advanced(by: .milliseconds(10 * i)))
    }
    guard voiceUpdates == 0, meterUpdates > 0, meterUpdates <= 31 else { exit(1) }
    print(
      "PASS: 100 synthetic levels; waveform updates:", meterUpdates, "parent updates:", voiceUpdates
    )
    c.voice.waveform.update(0)
    guard c.voice.level == 0 else { exit(1) }
    parent.cancel()
    child.cancel()
  }
}

#endif
