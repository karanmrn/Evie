import Foundation

@main struct LMTests {
  static func collect(_ lines: [String], parse: (String) throws -> LocalHTTP.Event) async throws
    -> String
  {
    let source = AsyncStream<String> { continuation in
      for line in lines { continuation.yield(line) }
      continuation.finish()
    }
    return try await LocalHTTP.stream(lines: source, parse: parse, onText: { _ in })
  }

  static func rejects(_ lines: [String], parse: (String) throws -> LocalHTTP.Event) async {
    do {
      _ = try await collect(lines, parse: parse)
      preconditionFailure("Accepted an incomplete, empty or failed stream")
    } catch is LocalHTTP.Failure {
      // Safe local errors, never raw provider messages or decoding diagnostics.
    } catch is LMStudio.Problem {
    } catch {
      preconditionFailure("Unexpected error type: \(type(of: error))")
    }
  }

  actor FakeCatalog {
    private var results: [Result<LMStudio.Catalog, LMStudio.Problem>]
    private(set) var calls = 0

    init(_ results: [Result<LMStudio.Catalog, LMStudio.Problem>]) { self.results = results }

    func load() throws -> LMStudio.Catalog {
      calls += 1
      return try results.removeFirst().get()
    }
  }

  static func testCatalogCache(_ original: LMStudio.Catalog) async throws {
    let updated = LMStudio.Catalog(models: [
      .init(type: "llm", key: "gemma", capabilities: nil),
      .init(type: "llm", key: "new", capabilities: nil),
    ])
    let fake = FakeCatalog([
      .success(original), .success(updated), .success(original), .failure(.offline),
    ])
    let cache = LMStudio.CatalogCache(load: { try await fake.load() })
    let first = try await cache.model("gemma")
    let repeated = try await cache.model("gemma")
    let warmCalls = await fake.calls
    precondition(first.reasoning == "off" && repeated.reasoning == "off" && warmCalls == 1)

    let added = try await cache.model("new")
    let updatedModel = try await cache.model("gemma")
    let refreshedCalls = await fake.calls
    precondition(added.key == "new" && updatedModel.reasoning == nil && refreshedCalls == 2)

    let discovery = try await cache.discover()
    let afterDiscovery = try await cache.model("gemma")
    let discoveryCalls = await fake.calls
    precondition(discovery.available.map(\.key) == ["gemma"])
    precondition(afterDiscovery.reasoning == "off" && discoveryCalls == 3)
    do {
      _ = try await cache.discover()
      preconditionFailure("Discovery hid an offline server behind a fresh cache")
    } catch LMStudio.Problem.offline {}

    let empty = LMStudio.Catalog(models: [])
    let missing = FakeCatalog([.success(empty), .success(updated)])
    let missingCache = LMStudio.CatalogCache(load: { try await missing.load() })
    do {
      _ = try await missingCache.model("new")
      preconditionFailure("Accepted a missing model")
    } catch LMStudio.Problem.missing {}
    let installed = try await missingCache.model("new")
    precondition(installed.key == "new")

    let expired = FakeCatalog([.success(original), .failure(.offline), .success(updated)])
    let expiringCache = LMStudio.CatalogCache(ttl: .zero, load: { try await expired.load() })
    _ = try await expiringCache.model("gemma")
    do {
      _ = try await expiringCache.model("gemma")
      preconditionFailure("Used stale metadata after a failed refresh")
    } catch LMStudio.Problem.offline {}
    let recovered = try await expiringCache.model("gemma")
    precondition(recovered.reasoning == nil)
  }

  static func testCatalogCancellation(_ original: LMStudio.Catalog) async throws {
    let fake = FakeCatalog([.success(original), .success(original)])
    let cache = LMStudio.CatalogCache {
      let list = try await fake.load()
      if await fake.calls == 1 { withUnsafeCurrentTask { $0?.cancel() } }
      return list
    }
    let cancelledLoad = Task { try await cache.model("gemma") }
    do {
      _ = try await cancelledLoad.value
      preconditionFailure("Accepted a cancelled load")
    } catch is CancellationError {}
    _ = try await cache.model("gemma")
    let loads = await fake.calls
    precondition(loads == 2, "Published metadata from a cancelled load")

    let cancelledHit = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await cache.model("gemma")
    }
    do {
      _ = try await cancelledHit.value
      preconditionFailure("Accepted a cancelled cache hit")
    } catch is CancellationError {}
  }

  static func main() async throws {
    let sample =
      #"{"models":[{"type":"embedding","key":"embed"},{"type":"llm","key":"gemma","capabilities":{"reasoning":{"allowed_options":["off","on"]}}}]}"#
    let list = try JSONDecoder().decode(LMStudio.Catalog.self, from: Data(sample.utf8))
    precondition(list.available.map(\.key) == ["gemma"])
    precondition(list.available.first?.reasoning == "off")
    try await testCatalogCache(list)
    try await testCatalogCancellation(list)
    let reply =
      #"{"output":[{"type":"reasoning","content":"private"},{"type":"message","content":"Hello"}]}"#
    let answer = try JSONDecoder().decode(LMStudio.Reply.self, from: Data(reply.utf8))
    precondition(answer.text == "Hello")
    let hidden = try LMStudio.event(#"data: {"type":"reasoning.delta","content":"hidden"}"#)
    let first = try LMStudio.event(#"data: {"type":"message.delta","content":"Hello"}"#)
    let last = try LMStudio.event(
      #"data: {"type":"chat.end","result":{"output":[{"type":"message","content":"Hello"}]}}"#)
    precondition(hidden == .skip && first == .append("Hello") && last == .finish("Hello"))
    let token = try Ollama.event(#"{"response":"Hi","thinking":"private","done":false}"#)
    let end = try Ollama.event(#"{"response":"","done":true}"#)
    precondition(token == .append("Hi") && end == .tail(""))
    precondition((try? LMStudio.event(#"data: {"type":"error"}"#)) == nil)
    precondition((try? Ollama.event(#"{"error":"unavailable"}"#)) == nil)
    let heartbeat = try LMStudio.event("data:   ")
    precondition(heartbeat == .skip)
    let lmDelta = #"data: {"type":"message.delta","content":"Hello"}"#
    let lmEnd =
      #"data: {"type":"chat.end","result":{"output":[{"type":"message","content":"Hello"}]}}"#
    let ollamaDelta = #"{"response":"Hello","done":false}"#
    let ollamaEnd = #"{"response":"!","done":true}"#
    let lmText = try await collect(
      [": heartbeat", "event: message.delta", "data:   ", lmDelta, "", lmEnd],
      parse: LMStudio.event)
    precondition(lmText == "Hello")
    let ollamaText = try await collect(["  ", ollamaDelta, ollamaEnd], parse: Ollama.event)
    precondition(ollamaText == "Hello!")
    let emptyTail = try await collect(
      [ollamaDelta, #"{"response":"","done":true}"#], parse: Ollama.event)
    precondition(emptyTail == "Hello")
    let whitespaceToken = try await collect(
      [#"{"response":" ","done":false}"#, ollamaEnd], parse: Ollama.event)
    precondition(whitespaceToken == " !")
    // A complete terminal JSON line does not need a trailing newline or prior deltas.
    let finalOnly = try await collect([lmEnd], parse: LMStudio.event)
    precondition(finalOnly == "Hello")
    let tailOnly = try await collect([ollamaEnd], parse: Ollama.event)
    precondition(tailOnly == "!")
    for lines in [
      [], [lmDelta], [lmDelta, #"data: {"type":"chat.end""#],
      [lmDelta, #"data: {"type":"chat.error","error":"synthetic detail"}"#],
      [#"data: {"type":"chat.end","result":{"output":[]}}"#],
      [#"data: {"type":"chat.end","result":{"output":[{"type":"message","content":"  "}]}}"#],
      [lmDelta, #"data: {"type":"message.delta","error":"synthetic detail"}"#],
      [#"data: {"type":"chat.end","result":{"output":[{"type":"reasoning","content":"hidden"}]}}"#],
    ] {
      await rejects(lines, parse: LMStudio.event)
    }
    for lines in [
      [], [ollamaDelta], [ollamaDelta, #"{"response":"!","done":tru"#],
      [ollamaDelta, #"{"error":"synthetic detail"}"#],
      [#"{"response":"","done":true}"#], [#"{"response":"  ","done":true}"#],
      [#"{"response":"Hi","done":true,"error":"synthetic detail"}"#],
    ] {
      await rejects(lines, parse: Ollama.event)
    }
    print("PASS: LM Studio catalog caching and local provider streaming")
  }
}
