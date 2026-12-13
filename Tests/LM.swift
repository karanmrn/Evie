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

  static func vision() throws {
    let sample =
      #"{"models":[{"type":"llm","key":"v","capabilities":{"vision":true,"reasoning":{"allowed_options":["off"]}}},{"type":"llm","key":"text","capabilities":{"vision":false}},{"type":"llm","key":"unknown"},{"type":"embedding","key":"embed","capabilities":{"vision":true}}]}"#
    let list = try JSONDecoder().decode(LMStudio.Catalog.self, from: Data(sample.utf8))
    let png = Data(
      base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
    )!
    let question = String(repeating: "é", count: 256)
    let input = try LMStudio.ImageInput(question, png: png)
    for bad in ["", " \n", question + "x"] {
      precondition((try? LMStudio.ImageInput(bad, png: png)) == nil)
    }
    var large = png + Data(count: 4 * 1024 * 1024 - png.count)
    _ = try LMStudio.ImageInput(question, png: large)
    large.append(0)
    for bad in [Data(), Data("not a PNG".utf8), large] {
      precondition((try? LMStudio.ImageInput(question, png: bad)) == nil)
    }
    for key in ["text", "unknown", "embed", "missing"] {
      precondition((try? input.request(model: key, catalog: list)) == nil)
    }
    let request = try input.request(model: "v", catalog: list)
    precondition(request.url?.absoluteString == "http://127.0.0.1:1234/api/v1/chat")
    precondition(request.httpMethod == "POST")
    precondition(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
    precondition(
      Set(body.keys) == [
        "model", "input", "system_prompt", "store", "stream", "reasoning", "max_output_tokens",
      ])
    precondition(body["model"] as? String == "v" && body["reasoning"] as? String == "off")
    precondition(body["store"] as? Bool == false && body["stream"] as? Bool == true)
    precondition((body["system_prompt"] as! String).contains("untrusted evidence"))
    let parts = body["input"] as! [[String: String]]
    precondition(
      parts == [
        ["type": "text", "content": question],
        ["type": "image", "data_url": "data:image/png;base64," + png.base64EncodedString()],
      ])
    print("PASS: vision bounds, capability gate and isolated native request")
  }

  static func styles() throws {
    let suite = "EvieStyleTests.\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    precondition(ResponseStyle.load(defaults) == .natural)
    precondition(ResponseStyle.command("style", defaults) == "Response style: natural.")
    precondition(ResponseStyle.command("style this paragraph", defaults) == nil)
    precondition(ResponseStyle.command("style brief please", defaults) == nil)
    precondition(ResponseStyle.command("STYLE  BRIEF", defaults) == "Response style: brief.")
    precondition(ResponseStyle.load(UserDefaults(suiteName: suite)!) == .brief)
    precondition(ResponseStyle.command("style", defaults) == "Response style: brief.")
    precondition(ResponseStyle.forTurn(defaults, spoken: false, privateTurn: false) == .brief)
    precondition(ResponseStyle.forTurn(defaults, spoken: true, privateTurn: false) == nil)
    // Both dictated drafts and isolated screen explanations are private turns.
    precondition(ResponseStyle.forTurn(defaults, spoken: false, privateTurn: true) == nil)
    precondition(ResponseStyle.forTurn(defaults, spoken: true, privateTurn: true) == nil)
    for style in [ResponseStyle.brief, .detailed, .natural] {
      _ = ResponseStyle.command("style " + style.rawValue, defaults)
      precondition(ResponseStyle.load(defaults) == style)
      let instruction = style.instruction
      precondition((instruction == nil) == (style == .natural))
      let request = try LMStudio.textRequest(
        "question", model: "test", reasoning: nil,
        typed: true, instruction: instruction)
      let lm = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
      precondition(lm["input"] as? String == "question")
      precondition(lm["max_output_tokens"] as? Int == 1536)
      let data = try JSONEncoder().encode(
        Ollama.Generation(model: "test", prompt: "question", system: instruction))
      let ollama = try JSONSerialization.jsonObject(with: data) as! [String: Any]
      precondition(ollama["prompt"] as? String == "question")
      precondition(ollama["system"] as? String == instruction)
      if let instruction {
        precondition((lm["system_prompt"] as! String).contains(instruction))
        precondition(style.appleInstructions.contains(instruction))
        let spoken = try LMStudio.textRequest(
          "question", model: "test", reasoning: nil,
          typed: false, instruction: instruction)
        let body = try JSONSerialization.jsonObject(with: spoken.httpBody!) as! [String: Any]
        precondition(!(body["system_prompt"] as! String).contains(instruction))
        precondition(body["max_output_tokens"] as? Int == 512)
      }
    }
  }

  static func main() async throws {
    let inventory =
      #"{"models":[{"type":"llm","key":"cold","size_bytes":10,"loaded_instances":[]},{"type":"llm","key":"huge","size_bytes":900,"loaded_instances":[{}]},{"type":"llm","key":"compact","size_bytes":100,"loaded_instances":[{}]},{"type":"llm","key":"unknown","loaded_instances":[{}]}]}"#
    let catalog = try JSONDecoder().decode(LMStudio.Catalog.self, from: Data(inventory.utf8))
    precondition(catalog.suggestion(memory: 1000)?.key == "compact")
    precondition(catalog.suggestion(memory: 150) == nil)
    try styles()
    print(
      "PASS: typed style commands, persistence, private-turn exclusions and provider instructions")
    try vision()
    let sample =
      #"{"models":[{"type":"embedding","key":"embed"},{"type":"llm","key":"gemma","capabilities":{"reasoning":{"allowed_options":["off","on"]}}}]}"#
    let list = try JSONDecoder().decode(LMStudio.Catalog.self, from: Data(sample.utf8))
    precondition(list.available.map(\.key) == ["gemma"])
    precondition(list.available.first?.reasoning == "off")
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
    print("PASS: local provider streaming, truncation, completion, empty output and safe errors")
  }
}
