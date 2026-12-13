import Foundation

@main struct LMTests {
  static func main() throws {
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
    precondition(token == .append("Hi") && end == .finish(nil))
    precondition((try? LMStudio.event(#"data: {"type":"error"}"#)) == nil)
    precondition((try? Ollama.event(#"{"error":"unavailable"}"#)) == nil)
    print("PASS: LM Studio catalog, visible streaming, reasoning exclusion and Ollama events")
  }
}
