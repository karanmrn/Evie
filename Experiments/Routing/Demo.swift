@main
struct Demo {
  static func main() {
    let ready = Candidate(local: true, approved: true, loaded: true)
    let both = Inventory(compact: ready, capable: ready)
    let short = Request(.question(words: 5), optedIn: true)
    let examples: [(String, Request, Inventory)] = [
      ("Default", Request(.question(words: 5)), both),
      ("Short", short, both),
      ("Complex", Request(.complex, optedIn: true), both),
      ("Unsafe", Request(.unsafe, optedIn: true), both),
      ("Private", Request(.complex, optedIn: true, privateContext: true), both),
      ("Follow-up", Request(.complex, optedIn: true, existingChat: true), both),
      ("Unavailable", short, Inventory(capable: ready)),
    ]
    for (label, request, inventory) in examples {
      let decision = decide(request, inventory)
      print("\(label) -> \(decision.destination?.rawValue ?? "no route"): \(decision.reason)")
    }
  }
}
