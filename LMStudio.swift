import Foundation

enum LMStudio {
  static let prefix = "LM Studio · "
  struct Catalog: Decodable, Sendable {
    struct Model: Decodable, Sendable {
      struct Capabilities: Decodable {
        struct Reasoning: Decodable {
          let allowedOptions: [String]?
          enum CodingKeys: String, CodingKey { case allowedOptions = "allowed_options" }
        }
        let reasoning: Reasoning?
      }
      let type: String
      let key: String
      let capabilities: Capabilities?
      var reasoning: String? {
        capabilities?.reasoning?.allowedOptions?.contains("off") == true ? "off" : nil
      }
    }
    let models: [Model]
    var available: [Model] { models.filter { $0.type == "llm" && !$0.key.isEmpty } }
  }
  actor CatalogCache {
    private let ttl: Duration
    private let load: @Sendable () async throws -> Catalog
    private var snapshot: (models: [Catalog.Model], expiresAt: ContinuousClock.Instant)?

    init(ttl: Duration = .seconds(15), load: @escaping @Sendable () async throws -> Catalog) {
      self.ttl = ttl
      self.load = load
    }

    // Discovery always hits the server, but its successful result can prime chat turns.
    func discover() async throws -> Catalog {
      try Task.checkCancellation()
      let expiresAt = ContinuousClock.now.advanced(by: ttl)
      let catalog: Catalog
      do {
        catalog = try await load()
      } catch {
        try Task.checkCancellation()
        throw error
      }
      try Task.checkCancellation()
      // A late response must not replace metadata from a newer request.
      if snapshot.map({ $0.expiresAt <= expiresAt }) ?? true {
        snapshot = (catalog.available, expiresAt)
      }
      return catalog
    }

    func model(_ key: String) async throws -> Catalog.Model {
      try Task.checkCancellation()
      if let snapshot, ContinuousClock.now < snapshot.expiresAt,
        let match = snapshot.models.first(where: { $0.key == key })
      {
        return match
      }
      // Refresh once for expired metadata or a model absent from a fresh snapshot.
      let catalog = try await discover()
      guard let match = catalog.available.first(where: { $0.key == key }) else {
        throw Problem.missing
      }
      return match
    }
  }

  struct Reply: Decodable {
    struct Item: Decodable {
      let type: String
      let content: String?
    }
    let output: [Item]
    var text: String {
      output.filter { $0.type == "message" }.compactMap(\.content).joined(separator: "\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
  }
  private struct Prompt: Encodable {
    let model: String
    let input: String
    let reasoning: String?
    let store = false
    let stream = true
    enum CodingKeys: String, CodingKey {
      case model, input, reasoning, store, stream
      case maxOutputTokens = "max_output_tokens"
      case systemPrompt = "system_prompt"
    }
    let maxOutputTokens = 512
    let systemPrompt =
      "You are Evie. Reply briefly in plain spoken language. You do not have direct screen, file or tool access."
  }
  enum Problem: LocalizedError {
    case offline, missing, empty, unavailable
    case server(Int)
    var errorDescription: String? {
      switch self {
      case .offline: "Start LM Studio’s local server on port 1234, then try again."
      case .missing: "Choose an installed LM Studio model in Settings."
      case .empty: "No spoken answer. Try a shorter question or a non-reasoning model."
      case .server(let status): "LM Studio HTTP \(status). Check the server and model settings."
      case .unavailable: "LM Studio request failed. Check the server or load the model first."
      }
    }
  }
  private static func send<T: Decodable>(_ request: URLRequest, timeout: TimeInterval) async throws
    -> T
  {
    do { return try await LocalHTTP.send(request, timeout: timeout) } catch LocalHTTP.Failure
      .connection
    { throw Problem.offline } catch LocalHTTP.Failure.httpStatus(let status) {
      throw Problem.server(status)
    } catch is CancellationError { throw CancellationError() } catch { throw Problem.unavailable }
  }
  private static let catalogCache = CatalogCache { try await fetchCatalog() }

  static func catalog() async throws -> Catalog {
    try await catalogCache.discover()
  }

  private static func fetchCatalog() async throws -> Catalog {
    try await send(URLRequest(url: URL(string: "http://127.0.0.1:1234/api/v1/models")!), timeout: 5)
  }
  static func event(_ line: String) throws -> LocalHTTP.Event {
    struct Event: Decodable {
      let type: String
      let content: String?
      let result: Reply?
      let error: String?
    }
    guard line.hasPrefix("data:") else { return .skip }
    let payload = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !payload.isEmpty else { return .skip }
    let item: Event
    do {
      item = try JSONDecoder().decode(Event.self, from: Data(payload.utf8))
    } catch {
      // Do not expose provider payloads or decoder diagnostics to the user.
      throw Problem.unavailable
    }
    guard item.error == nil else { throw Problem.unavailable }
    switch item.type {
    case "message.delta": return .append(item.content ?? "")
    case "chat.end":
      guard let text = item.result?.text, !text.isEmpty else { throw Problem.empty }
      return .finish(text)
    case "error", "chat.error": throw Problem.unavailable
    default: return .skip
    }
  }
  static func ask(_ line: String, model: String, onText: @MainActor (String) -> Void = { _ in })
    async throws -> String
  {
    let entry = try await catalogCache.model(model)
    try Task.checkCancellation()
    var request = URLRequest(url: URL(string: "http://127.0.0.1:1234/api/v1/chat")!)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(
      Prompt(model: model, input: line, reasoning: entry.reasoning))
    do {
      return try await LocalHTTP.stream(request, timeout: 120, parse: event, onText: onText)
    } catch LocalHTTP.Failure.httpStatus(let status) {
      throw Problem.server(status)
    } catch is LocalHTTP.Failure { throw Problem.unavailable }
  }
}
