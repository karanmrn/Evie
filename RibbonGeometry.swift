import SwiftUI

// Shared by Canvas and the headless synthetic geometry benchmark.
enum RibbonGeometry {
  private static let contour = (0...160).map { j in
    let u = Double(j) / 160
    let sine = sin(u * .pi)
    return (u, sine * sine)
  }

  // These 55 × 161 cosine terms never depend on meter level or canvas size.
  // Keep the original expression/order so coordinates remain bit-for-bit identical.
  private static let layers = (0..<55).map { i in
    let t = Double(i) / 54
    return (
      t: t,
      samples: contour.map { u, envelope in
        (u, envelope, 0.45 * cos(u * 16 - t * 2))
      }
    )
  }

  static func contours(
    size: CGSize, active: Bool, level: Double, reduceMotion: Bool,
    draw: ([CGPoint], Double) -> Void
  ) {
    let pulse = reduceMotion ? 0 : level
    let mid = size.height / 2
    var points = [CGPoint]()
    points.reserveCapacity(contour.count)
    let amplitude = active ? 18 + 16 * pulse : 24
    for layer in layers {
      let t = layer.t
      points.removeAll(keepingCapacity: true)
      let phase = t * 3.5 + pulse * 1.6
      for (u, envelope, cosine) in layer.samples {
        let wave = sin(u * 9 + phase) + cosine
        let y = mid + envelope * (wave * amplitude + (t - 0.5) * 26)
        points.append(CGPoint(x: u * size.width, y: y))
      }
      draw(points, t)
    }
  }
}
