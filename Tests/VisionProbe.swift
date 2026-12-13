import CoreGraphics
// Manual only: start LM Studio on port 1234 with google/gemma-4-e4b already loaded.
// swiftc Ollama.swift LMStudio.swift Tests/VisionProbe.swift -o /tmp/vision-probe && /tmp/vision-probe
import Foundation
import ImageIO

@main struct VisionProbe {
  private struct Inventory: Decodable {
    struct Entry: Decodable {
      struct Instance: Decodable { let id: String }
      let key: String
      let loadedInstances: [Instance]?
      enum CodingKeys: String, CodingKey {
        case key
        case loadedInstances = "loaded_instances"
      }
    }
    let models: [Entry]
  }

  static func shapes() -> Data {
    let canvas = CGContext(
      data: nil, width: 640, height: 320, bitsPerComponent: 8,
      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    canvas.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    canvas.fill(CGRect(x: 0, y: 0, width: 640, height: 320))
    canvas.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    canvas.fillEllipse(in: CGRect(x: 60, y: 60, width: 200, height: 200))
    canvas.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
    canvas.fill(CGRect(x: 380, y: 60, width: 200, height: 200))
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, canvas.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(destination))
    return data as Data
  }

  @MainActor static func main() async throws {
    let model = "google/gemma-4-e4b"
    let url = URL(string: "http://127.0.0.1:1234/api/v1/models")!
    let inventory: Inventory = try await LocalHTTP.send(URLRequest(url: url), timeout: 5)
    guard
      inventory.models.contains(where: { entry in
        entry.key == model && entry.loadedInstances?.contains(where: { $0.id == model }) == true
      })
    else { throw LMStudio.Problem.missing }
    var updates = 0
    let answer = try await LMStudio.askImage(
      "Name the color and shape of each object from left to right. Reply only as: color shape, color shape.",
      png: shapes(), model: model
    ) { _ in updates += 1 }
    print("\(model): \(answer) (\(updates) streaming updates)")
    let normalized = answer.lowercased()
    guard updates > 0, let left = normalized.range(of: "red circle"),
      normalized[left.upperBound...].contains("blue square")
    else { throw ProbeError.unexpectedAnswerOrMissingStream }
    print("PASS: generated shapes, left to right")
  }

  enum ProbeError: Error { case unexpectedAnswerOrMissingStream }
}
