import Darwin
import Foundation
import ImageIO
import Vision

@MainActor enum Region {
  private enum Failure: LocalizedError {
    case timedOut, capture, cancelled, noText

    var errorDescription: String? {
      switch self {
      case .timedOut: String(localized: "Region selection timed out. Try again.")
      case .capture: String(localized: "Could not capture the selected region.")
      case .cancelled: String(localized: "Region selection was cancelled.")
      case .noText: String(localized: "No readable text found in the selected region.")
      }
    }
  }

  static func read() async throws -> String {
    try await withCapture(selectionOnly: false) { try await recognize($0) }
  }

  static func selectedPNG() async throws -> Data {
    try await withCapture(selectionOnly: true) { try await preparePNG($0) }
  }

  private static func withCapture<Result>(
    selectionOnly: Bool, process: @MainActor (URL) async throws -> Result
  ) async throws -> Result {
    try Task.checkCancellation()
    let files = FileManager.default
    let directory = files.temporaryDirectory.appending(path: UUID().uuidString)
    try files.createDirectory(
      at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? files.removeItem(at: directory) }

    let image = directory.appending(path: "region.png")
    try await capture(to: image, selectionOnly: selectionOnly)
    guard files.fileExists(atPath: image.path) else { throw Failure.cancelled }

    return try await process(image)
  }

  @concurrent nonisolated static func preparePNG(_ url: URL) async throws -> Data {
    try Task.checkCancellation()
    guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      CGImageSourceGetType(source) == "public.png" as CFString,
      CGImageSourceGetCount(source) == 1
    else { throw Failure.capture }

    var edge = 1440
    while edge > 0 {
      try Task.checkCancellation()
      let png = try autoreleasepool { () throws -> Data in
        let options: [CFString: Any] = [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: edge,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
          CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
            data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Failure.capture }
        try Task.checkCancellation()
        // Copy only pixels into a standard color space, never source properties or profiles.
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let output = NSMutableData()
        guard let pixels = context.makeImage(),
          let destination = CGImageDestinationCreateWithData(
            output, "public.png" as CFString, 1, nil)
        else { throw Failure.capture }
        CGImageDestinationAddImage(destination, pixels, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.capture }
        return output as Data
      }
      try Task.checkCancellation()
      if png.count <= 4 * 1024 * 1024 { return png }
      edge = edge * 4 / 5
    }
    throw Failure.capture
  }

  static func highlight(_ box: CGRect, in size: CGSize) -> CGRect {
    CGRect(
      x: box.minX * size.width, y: (1 - box.maxY) * size.height, width: box.width * size.width,
      height: box.height * size.height)
  }
  static func locate(_ query: String, in data: Data) async throws -> [CGRect] {
    guard !query.isEmpty else { return [] }
    var request = RecognizeTextRequest()
    request.recognitionLevel = .accurate
    let lines = try await request.perform(on: data)
    try Task.checkCancellation()
    return lines.compactMap { line in
      guard let best = line.topCandidates(1).first,
        best.string.localizedCaseInsensitiveContains(query)
      else { return nil }
      return line.boundingBox.cgRect
    }
  }

  static func recognize(_ image: URL) async throws -> String {
    var request = RecognizeTextRequest()
    request.recognitionLevel = .accurate
    let observations = try await request.perform(on: image)
    try Task.checkCancellation()
    let text = observations.compactMap { $0.topCandidates(1).first?.string }
      .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { throw Failure.noText }
    return text
  }

  private static func capture(to image: URL, selectionOnly: Bool) async throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    process.arguments =
      selectionOnly
      ? ["-i", "-s", "-x", "-t", "png", image.path]
      : ["-i", "-x", image.path]
    try Task.checkCancellation()
    try process.run()
    let deadline = ContinuousClock.now + .seconds(60)
    do {
      while process.isRunning {
        guard ContinuousClock.now < deadline else { throw Failure.timedOut }
        try await Task.sleep(for: .milliseconds(50))
      }
      try Task.checkCancellation()
    } catch {
      // Wait for the writer to exit before removing the private directory.
      await stop(process)
      throw error
    }
    guard process.terminationStatus == 0 else { throw Failure.capture }
  }

  private static func stop(_ process: Process) async {
    guard process.isRunning else { return }
    process.terminate()
    // Give SIGTERM a short grace period even when the caller is already cancelled.
    await Task.detached {
      for _ in 0..<10 where process.isRunning {
        try? await Task.sleep(for: .milliseconds(25))
      }
      if process.isRunning { kill(process.processIdentifier, SIGKILL) }
      process.waitUntilExit()
    }.value
  }
}
