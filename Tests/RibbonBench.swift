import SwiftUI

// Compare the original and cached paths; exact coordinates, not timings, gate CI.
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
            RibbonGeometry.contours(size: size, active: active, level: level, reduceMotion: reduced)
            {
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
        geometry(
          CGSize(width: 406, height: 114), frame % 3 != 0,
          Double(frame % 101) / 100, frame % 7 == 0
        ) { points, t in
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
