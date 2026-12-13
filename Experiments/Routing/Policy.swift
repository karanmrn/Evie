// Synthetic metadata only. No prompt, chat identifier, endpoint or model handle.
enum TaskKind {
  case question(words: Int)
  case complex, unsafe, unknown
}

struct Request {
  let task: TaskKind
  let optedIn: Bool
  let privateContext: Bool
  let existingChat: Bool

  init(
    _ task: TaskKind, optedIn: Bool = false, privateContext: Bool = false,
    existingChat: Bool = false
  ) {
    self.task = task
    self.optedIn = optedIn
    self.privateContext = privateContext
    self.existingChat = existingChat
  }
}

struct Candidate {
  let local: Bool
  let approved: Bool
  let loaded: Bool
}

struct Inventory {
  var compact: Candidate? = nil
  var capable: Candidate? = nil
}

enum Destination: String { case compact, capable }

enum Failure: String {
  case missing = "no candidate"
  case remote = "not local"
  case unapproved = "not approved"
  case unloaded = "not already loaded"
}

enum Decision: Equatable {
  case disabled, privateContext, existingChat, unsafe, unknown
  case blocked(Destination, Failure)
  case shortQuestion, longQuestion, complex

  var destination: Destination? {
    switch self {
    case .shortQuestion: .compact
    case .longQuestion, .complex: .capable
    case .disabled, .privateContext, .existingChat, .unsafe, .unknown, .blocked: nil
    }
  }

  var reason: String {
    switch self {
    case .disabled: "No explicit opt-in"
    case .privateContext: "Private context excluded"
    case .existingChat: "Existing chats stay on their current model"
    case .unsafe: "Marked unsafe"
    case .unknown: "Unknown task or invalid question length"
    case .blocked(let target, let failure): "\(target.rawValue): \(failure.rawValue); no fallback"
    case .shortQuestion: "Simple question within \(shortLimit) words"
    case .longQuestion: "Question exceeds \(shortLimit) words"
    case .complex: "Marked complex regardless of length"
    }
  }
}

private let shortLimit = 12

func decide(_ request: Request, _ inventory: Inventory) -> Decision {
  guard request.optedIn else { return .disabled }
  guard !request.privateContext else { return .privateContext }
  guard !request.existingChat else { return .existingChat }

  let proposal: Decision
  switch request.task {
  case .unsafe: return .unsafe
  case .unknown: return .unknown
  case .complex: proposal = .complex
  case .question(let words):
    guard words > 0 else { return .unknown }
    proposal = words <= shortLimit ? .shortQuestion : .longQuestion
  }

  guard let target = proposal.destination else { return proposal }
  let candidate = target == .compact ? inventory.compact : inventory.capable
  guard let candidate else { return .blocked(target, .missing) }
  guard candidate.local else { return .blocked(target, .remote) }
  guard candidate.approved else { return .blocked(target, .unapproved) }
  guard candidate.loaded else { return .blocked(target, .unloaded) }
  return proposal
}
