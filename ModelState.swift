import Foundation

struct ModelConversationState {
  struct Request {
    let id: UUID
    let resetSession: Bool
  }

  private let maximumTurns: Int
  private(set) var turns = 0
  private var currentRequestID: UUID?

  init(maximumTurns: Int = 5) {
    self.maximumTurns = max(1, maximumTurns)
  }

  mutating func beginRequest() -> Request {
    let resetSession = turns >= maximumTurns
    if resetSession { turns = 0 }
    turns += 1

    let id = UUID()
    currentRequestID = id
    return Request(id: id, resetSession: resetSession)
  }

  func isCurrent(_ id: UUID) -> Bool {
    currentRequestID == id
  }

  mutating func invalidateCurrentRequest() {
    currentRequestID = nil
  }

  mutating func clear() {
    turns = 0
    currentRequestID = nil
  }
}
