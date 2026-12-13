import FoundationModels
import SwiftUI

/// One explicitly reviewed request. No transcript, partial publication, speech or fallback.
@MainActor final class NoteInquiry: ObservableObject, Identifiable {
  let notes: [Note]
  let model: String
  let vault: Vault
  private let ask: Companion.LocalAnswer
  @Published var question: String
  @Published var selected = Set<UUID>()
  @Published private(set) var request: Grounding?
  @Published private(set) var answer: String?
  @Published private(set) var error = ""
  @Published private(set) var task: Task<Void, Never>?
  private var closed = false

  init(
    notes: [Note], question: String, model: String, vault: Vault,
    ask: @escaping Companion.LocalAnswer
  ) {
    self.notes = notes
    self.question = question
    self.model = model
    self.vault = vault
    self.ask = ask
  }

  func review() {
    guard !closed, request == nil else { return }
    let sources = notes.filter { selected.contains($0.id) }
    guard sources.count == selected.count, let draft = Grounding(question: question, notes: sources)
    else {
      error = "Use a short question and 1–3 distinct notes of at most 2 KB each."
      return
    }
    error = ""
    request = draft
  }

  func edit() {
    task?.cancel()
    task = nil
    request = nil
    answer = nil
    error = ""
  }

  func close() {
    closed = true
    edit()
    selected = []
    question = ""
  }

  @concurrent private static func unchanged(_ sources: [Note], in vault: Vault) async throws -> Bool
  {
    let current = try vault.load()
    return sources.allSatisfy { note in
      let found = current.filter { $0.id == note.id }
      return found.count == 1 && found[0] == note
        && found[0].text.utf8.elementsEqual(note.text.utf8)
    }
  }

  func send() {
    guard !closed, task == nil, answer == nil, error.isEmpty, let request,
      question.utf8.elementsEqual(request.question.utf8), selected == Set(request.sources.map(\.id))
    else { return }
    task = Task { [weak self, vault, model, ask] in
      defer { if !Task.isCancelled { self?.task = nil } }
      do {
        guard try await Self.unchanged(request.sources, in: vault) else {
          if !Task.isCancelled {
            self?.error = "A note changed or disappeared. Close and refresh Notes."
          }
          return
        }
        try Task.checkCancellation()
        let text: String
        if model.isEmpty {
          let session = LanguageModelSession()
          text = try await session.respond(to: request.prompt).content
        } else {
          text = try await ask(request.prompt, model, { _ in })
        }
        try Task.checkCancellation()
        if let valid = request.validated(text) {
          self?.answer = valid
        } else {
          self?.error =
            "The answer didn’t pass the source check. Review the notes or revise your question."
        }
      } catch {
        if !Task.isCancelled {
          self?.error = "Couldn’t check the notes or get an answer. Close and try again."
        }
      }
    }
  }
}
