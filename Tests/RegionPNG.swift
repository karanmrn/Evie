import Foundation
import ImageIO

@main enum RegionPNGTests {
  static func fixture(_ url: URL, width: Int, height: Int) -> Data {
    var seed: UInt32 = 12345
    var pixels = [UInt32](repeating: 0, count: width * height)
    for index in pixels.indices {
      seed ^= seed << 13
      seed ^= seed >> 17
      seed ^= seed << 5
      pixels[index] = seed | 0xff00_0000
    }
    let data = pixels.withUnsafeBytes { Data($0) }
    let image = CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: false,
      intent: .defaultIntent)!
    let destination = CGImageDestinationCreateWithURL(
      url as CFURL, "public.png" as CFString, 1, nil)!
    let metadata = [
      kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGDescription: "synthetic-marker"]
    ]
    CGImageDestinationAddImage(destination, image, metadata as CFDictionary)
    precondition(CGImageDestinationFinalize(destination))
    return try! Data(contentsOf: url)
  }

  static func main() async throws {
    let mark = Region.highlight(
      CGRect(x: 0.25, y: 0.75, width: 0.5, height: 0.125), in: CGSize(width: 400, height: 160))
    precondition(mark == CGRect(x: 100, y: 20, width: 200, height: 20))
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".png")
    defer { try? FileManager.default.removeItem(at: url) }
    let marker = Data("synthetic-marker".utf8)
    for (w, h) in [(64, 32), (960, 1920), (1440, 1440)] {
      let original = fixture(url, width: w, height: h)
      precondition(original.range(of: marker) != nil)
      let png = try await Region.preparePNG(url)
      precondition(png.count <= 4 * 1024 * 1024 && png.range(of: marker) == nil)
      let source = CGImageSourceCreateWithData(png as CFData, nil)!
      precondition(CGImageSourceGetType(source) == "public.png" as CFString)
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
      precondition(image.width * h == image.height * w)
      if w == h {
        precondition(original.count > 4 * 1024 * 1024 && image.width < 1440)
      } else {
        precondition(max(image.width, image.height) == min(1440, max(w, h)))
      }
      print("\(w)x\(h) -> \(image.width)x\(image.height), \(png.count) bytes")
    }
    try Data("invalid".utf8).write(to: url)
    do {
      _ = try await Region.preparePNG(url)
      fatalError("Accepted invalid input")
    } catch {}
    let cancelled = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await Region.preparePNG(url)
    }
    do {
      _ = try await cancelled.value
      fatalError("Ignored cancellation")
    } catch is CancellationError {}
    print("Region PNG checks passed")
  }
}
