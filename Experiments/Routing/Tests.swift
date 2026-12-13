@main
struct RoutingTests {
  static func main() {
    let ready = Candidate(local: true, approved: true, loaded: true)
    let both = Inventory(compact: ready, capable: ready)
    var checks = 0
    func check(_ actual: Decision, _ expected: Decision) {
      precondition(actual == expected, "Expected \(expected), got \(actual)")
      precondition(!actual.reason.isEmpty)
      checks += 1
    }
    for task in [TaskKind.question(words: 1), .complex, .unsafe, .unknown] {
      check(decide(Request(task), both), .disabled)
      check(decide(Request(task, optedIn: true, privateContext: true), both), .privateContext)
      check(decide(Request(task, optedIn: true, existingChat: true), both), .existingChat)
    }
    func enabled(_ task: TaskKind) -> Request { Request(task, optedIn: true) }
    check(decide(enabled(.unsafe), both), .unsafe)
    check(decide(enabled(.unknown), both), .unknown)
    check(decide(enabled(.question(words: 0)), both), .unknown)
    check(decide(enabled(.question(words: -1)), both), .unknown)
    check(decide(enabled(.question(words: 13)), both), .longQuestion)
    let short = enabled(.question(words: 12))
    let complex = enabled(.complex)
    check(decide(short, Inventory()), .blocked(.compact, .missing))
    check(decide(complex, Inventory()), .blocked(.capable, .missing))
    for local in [false, true] {
      for approved in [false, true] {
        for loaded in [false, true] {
          let model = Candidate(local: local, approved: approved, loaded: loaded)
          let failure: Failure? =
            !local ? .remote : !approved ? .unapproved : !loaded ? .unloaded : nil
          check(
            decide(short, Inventory(compact: model, capable: ready)),
            failure.map { .blocked(.compact, $0) } ?? .shortQuestion)
          check(
            decide(complex, Inventory(compact: ready, capable: model)),
            failure.map { .blocked(.capable, $0) } ?? .complex)
        }
      }
    }
    check(decide(short, Inventory(capable: ready)), .blocked(.compact, .missing))
    check(decide(complex, Inventory(compact: ready)), .blocked(.capable, .missing))
    precondition(Decision.shortQuestion.destination == .compact)
    precondition(
      Decision.complex.destination == .capable && Decision.longQuestion.destination == .capable)
    for denial in [
      Decision.disabled, .privateContext, .existingChat, .unsafe, .unknown,
      .blocked(.compact, .unloaded),
    ] {
      precondition(denial.destination == nil)
    }
    print("Passed \(checks) policy cases and destination checks")
  }
}
