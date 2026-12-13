import CFNetwork
import Foundation

enum Ollama {
  static func models() async throws -> [String] {
    let request = URLRequest(url: endpoint.appendingPathComponent("api/tags"))
    let result: Tags = try await LocalHTTP.send(request, timeout: 5)
    return result.models.compactMap { model in
      guard !model.name.isEmpty, !isCloud(model.name),
        model.remoteHost?.isEmpty != false, model.remoteModel?.isEmpty != false
      else { return nil }
      return model.name
    }
  }

  static func ask(
    _ prompt: String, model: String, instruction: String? = nil,
    onText: @MainActor (String) -> Void = { _ in }
  )
    async throws -> String
  {
    try Task.checkCancellation()
    let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { throw Failure.missingModel }
    guard !isCloud(name) else { throw Failure.cloudModel }
    let installed = try await models()
    guard installed.contains(name) else { throw Failure.missingModel }

    var request = URLRequest(url: endpoint.appendingPathComponent("api/generate"))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(
      Generation(model: name, prompt: prompt, system: instruction))
    return try await LocalHTTP.stream(request, timeout: 60, parse: event, onText: onText)
  }

  private static let endpoint = URL(string: "http://127.0.0.1:11434")!

  private static func isCloud(_ model: String) -> Bool {
    // A registry prefix may contain a port; only inspect the final name and tag.
    let nameAndTag = model.lowercased().split(separator: "/").last ?? ""
    let parts = nameAndTag.split(separator: ":", maxSplits: 1)
    return parts.first?.hasSuffix("-cloud") == true
      || parts.last?.hasSuffix("-cloud") == true
      || (parts.count == 2 && parts.last == "cloud")
  }

  private struct Tags: Decodable {
    struct Model: Decodable {
      let name: String
      let remoteHost: String?
      let remoteModel: String?

      enum CodingKeys: String, CodingKey {
        case name
        case remoteHost = "remote_host"
        case remoteModel = "remote_model"
      }
    }

    let models: [Model]
  }

  struct Generation: Encodable {
    let model: String
    let prompt: String
    let system: String?
    let stream = true
  }

  static func event(_ line: String) throws -> LocalHTTP.Event {
    struct Answer: Decodable {
      let response: String
      let done: Bool
      let error: String?
    }
    if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .skip }
    let value: Answer
    do {
      value = try JSONDecoder().decode(Answer.self, from: Data(line.utf8))
    } catch {
      throw Failure.invalidResponse
    }
    guard value.error == nil else { throw Failure.invalidResponse }
    if value.done { return .tail(value.response) }
    return .append(value.response)
  }

  typealias Failure = LocalHTTP.Failure
}

enum LocalHTTP {
  enum Event: Equatable {
    case skip
    case append(String)
    case finish(String)
    case tail(String)
  }

  static func stream(
    _ request: URLRequest, timeout: TimeInterval, parse: (String) throws -> Event,
    onText: @MainActor (String) -> Void
  ) async throws -> String {
    try Task.checkCancellation()
    let client = session(timeout)
    defer { client.invalidateAndCancel() }
    let (bytes, response) = try await client.bytes(for: request)
    guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
    guard (200..<300).contains(http.statusCode) else { throw Failure.httpStatus(http.statusCode) }
    return try await stream(lines: bytes.lines, parse: parse, onText: onText)
  }

  // Share the completion checks with synthetic, network-free regression tests.
  static func stream<Lines: AsyncSequence>(
    lines: Lines, parse: (String) throws -> Event,
    onText: @MainActor (String) -> Void
  ) async throws -> String where Lines.Element == String {
    try Task.checkCancellation()
    var text = ""
    var next = ContinuousClock.now
    for try await line in lines {
      try Task.checkCancellation()
      switch try parse(line) {
      case .skip: continue
      case .append(let delta):
        text += delta
        if !text.isEmpty && ContinuousClock.now >= next {
          await onText(text)
          next = .now.advanced(by: .milliseconds(40))
        }
      case .finish(let final):
        guard !final.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
          throw Failure.invalidResponse
        }
        return final
      case .tail(let last):
        text += last
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
          throw Failure.invalidResponse
        }
        return text
      }
    }
    // A partial response must not be spoken as a complete one.
    throw Failure.invalidResponse
  }

  private static func session(_ timeout: TimeInterval) -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = timeout
    configuration.timeoutIntervalForResource = timeout
    configuration.connectionProxyDictionary = [
      kCFNetworkProxiesHTTPEnable as String: 0,
      kCFNetworkProxiesHTTPSEnable as String: 0,
      kCFNetworkProxiesSOCKSEnable as String: 0,
      kCFNetworkProxiesProxyAutoConfigEnable as String: 0,
      kCFNetworkProxiesProxyAutoDiscoveryEnable as String: 0,
    ]
    configuration.httpShouldSetCookies = false
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    configuration.urlCache = nil
    return URLSession(
      configuration: configuration, delegate: DirectOnly(), delegateQueue: nil)
  }
  static func send<Response: Decodable>(
    _ request: URLRequest, timeout: TimeInterval
  ) async throws -> Response {
    try Task.checkCancellation()
    let session = session(timeout)
    defer { session.finishTasksAndInvalidate() }

    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request)
    } catch let error as URLError {
      try Task.checkCancellation()
      switch error.code {
      case .cancelled: throw CancellationError()
      case .timedOut: throw Failure.timeout
      default: throw Failure.connection(error.code)
      }
    }
    try Task.checkCancellation()
    guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
    if (300..<400).contains(http.statusCode) { throw Failure.redirect }
    guard (200..<300).contains(http.statusCode) else { throw Failure.httpStatus(http.statusCode) }
    do {
      return try JSONDecoder().decode(Response.self, from: data)
    } catch {
      throw Failure.invalidResponse
    }
  }

  private final class DirectOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
      completionHandler(nil)
    }
  }

  enum Failure: LocalizedError {
    case missingModel, cloudModel, timeout, redirect, invalidResponse
    case connection(URLError.Code)
    case httpStatus(Int)

    var errorDescription: String? {
      switch self {
      case .missingModel: "Choose a local Ollama model first."
      case .cloudModel: "Ollama cloud models are not supported."
      case .timeout: "The local Ollama request timed out."
      case .redirect: "The local Ollama server returned a redirect, which was blocked."
      case .invalidResponse: "The local Ollama server returned an invalid response."
      case .connection(let code):
        "Could not reach Ollama at 127.0.0.1:11434 (network error \(code.rawValue))."
      case .httpStatus(let status): "The local Ollama server returned HTTP \(status)."
      }
    }
  }
}
