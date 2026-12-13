import Foundation

@main struct SentenceTests {
  static func main() {
    var queue = SentenceQueue()
    precondition(queue.consume("Hello", final: false).isEmpty)
    precondition(queue.consume("Hello.", final: false).isEmpty)
    precondition(queue.consume("Hello. How", final: false) == ["Hello."])
    precondition(queue.consume("Hello. How are", final: false).isEmpty)
    precondition(queue.consume("Hello. How are you? Good", final: false) == ["How are you?"])
    precondition(queue.consume("Hello. How are you? Goodbye", final: true) == ["Goodbye"])
    var other = SentenceQueue()
    precondition(
      other.consume("1. Try 1.25 with Dr. Jones. Next", final: false) == [
        "1. Try 1.25 with Dr. Jones."
      ])
    precondition(other.consume("Rewritten result.", final: true).isEmpty)
    var last = SentenceQueue()
    precondition(last.consume("One short answer", final: true) == ["One short answer"])
    print("PASS: sentence boundaries, duplicate snapshots, revisions and final drain")
  }
}
