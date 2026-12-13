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
    print("PASS: LM Studio catalog, reasoning policy and visible reply")
  }
}
