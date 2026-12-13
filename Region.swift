import Darwin
import Foundation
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
    try Task.checkCancellation()
    let files = FileManager.default
    let directory = files.temporaryDirectory.appending(path: UUID().uuidString)
    try files.createDirectory(
      at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? files.removeItem(at: directory) }

    let image = directory.appending(path: "region.png")
    try await capture(to: image)
    guard files.fileExists(atPath: image.path) else { throw Failure.cancelled }

    return try await recognize(image)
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

  private static func capture(to image: URL) async throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    process.arguments = ["-i", "-x", image.path]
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
