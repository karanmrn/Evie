import FoundationModels
import SwiftUI

@MainActor final class Companion: ObservableObject {
  let vault = Vault(root: URL.applicationSupportDirectory.appendingPathComponent("Evie/Notes"))
  let voice = Voice()
  @Published var reply = "What do you want to pick up again?"
  @Published var input = ""
  @Published var topic = ""
  @Published var revealed = false
  @Published var notes = [Note]()
  @Published var suggestion: Note?
  @Published var watching = false
  @Published var audible = false
  @Published var bindApp = false
  @Published var currentApp: String?
  @Published var review = false
  @Published var error = ""
  var job: Task<Void, Never>?
  private var modelSession: LanguageModelSession?
  private var modelConversation = ModelConversationState()
  private var events: NSObjectProtocol?
  private var lastHint = Date.distantPast
  init() {
    refresh()
    voice.receive = { [weak self] command in self?.submit(command, spoken: true) }
  }
  func refresh() {
    updateAppContext()
    do {
      notes = try vault.load()
      error = ""
      if let id = suggestion?.id {
        suggestion = notes.first {
          watching && $0.id == id && $0.app != nil && $0.app == currentApp
        }
      }
    } catch {
      notes = []
      suggestion = nil
      self.error = "Cannot read notes: \(error.localizedDescription)"
    }
  }
  func watch(_ value: Bool) {
    watching = value
    let center = NSWorkspace.shared.notificationCenter
    if let events {
      center.removeObserver(events)
      self.events = nil
    }
    currentApp = nil
    bindApp = false
    suggestion = nil
    guard value else { return }
    activated()
    events = center.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] _ in Task { @MainActor in self?.activated() } }
  }
  private func updateAppContext() {
    guard watching else {
      currentApp = nil
      bindApp = false
      suggestion = nil
      return
    }
    let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    // Opening Evie's panel must retain the external app selected for the next save.
    if let id, id == Bundle.main.bundleIdentifier { return }
    if currentApp != id {
      currentApp = id
      bindApp = false
      suggestion = nil
    }
  }
  func activated() {
    updateAppContext()
    if let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
      id == Bundle.main.bundleIdentifier
    {
      return
    }
    guard watching, let id = currentApp,
      suggestion == nil, Date().timeIntervalSince(lastHint) > 3600
    else { return }
    refresh()
    if let note = hint(id, notes, Date()) {
      suggestion = note
      lastHint = Date()
    }
  }
  func submit(_ raw: String, spoken: Bool = false) {
    let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !line.isEmpty else { return }
    let previousJob = job
    previousJob?.cancel()
    // An ambient request must not inherit a private typed conversation.
    if previousJob != nil || spoken {
      modelSession = nil
      modelConversation.clear()
    } else {
      modelConversation.invalidateCurrentRequest()
    }
    review = false
    input = ""
    topic = ""
    let lower = line.lowercased()
    if lower.hasPrefix("remember ") {
      if spoken {
        input = line
        review = true
        reply = "Check the text, then press Save."
        return
      }
      do {
        refresh()  // Recheck the active app before using a pending link.
        _ = try vault.save(String(line.dropFirst(9)), app: bindApp ? currentApp : nil)
        bindApp = false
        refresh()
        reply = "Saved on this Mac."
      } catch {
        self.error = error.localizedDescription
        input = line
      }
      return
    }
    if lower.hasPrefix("recall ") || lower.contains("what did we decide") || lower == "recall" {
      refresh()
      topic = line
      revealed = !spoken
      reply = search(line, notes).isEmpty ? "No matching note." : "Saved notes · newest first"
      return
    }
    guard SystemLanguageModel.default.isAvailable else {
      reply = "Enable Apple Intelligence for local questions. Remember and recall work without it."
      return
    }
    reply = "Thinking locally…"
    let request = modelConversation.beginRequest()
    if request.resetSession { modelSession = nil }
    if modelSession == nil {
      modelSession = LanguageModelSession(
        instructions:
          "You are Evie. Give a concise spoken answer. You cannot see the screen, read memories, or take actions. Do not pretend otherwise."
      )
    }
    guard let session = modelSession else { return }
    job = Task {
      defer {
        if modelConversation.isCurrent(request.id) {
          job = nil
          if spoken {
            modelSession = nil
            modelConversation.clear()
          }
        }
      }
      do {
        let answer = try await session.respond(to: line).content
        guard !Task.isCancelled, modelConversation.isCurrent(request.id) else { return }
        reply = answer
        if audible { voice.speak(answer) }
      } catch {
        if !Task.isCancelled, modelConversation.isCurrent(request.id) {
          reply = "Could not answer locally. Try a shorter question."
        }
      }
    }
  }
  func halt() {
    job?.cancel()
    job = nil
    modelConversation.clear()
    modelSession = nil
    voice.stop()
    watch(false)
    audible = false
    input = ""
    topic = ""
    review = false
    revealed = false
    reply = "Paused. Type any time."
  }
}

struct Panel: View {
  @ObservedObject var c: Companion
  @ObservedObject var voice: Voice
  @State private var removing: Note?
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("Evie", systemImage: "waveform").font(.title2.bold())
        Spacer()
        Button("Stop all") { c.halt() }.keyboardShortcut(".")
      }
      HStack {
        Button(voice.enabled ? "Mute" : "Enable mic") {
          if voice.enabled { voice.stop() } else { voice.start() }
        }
        Text(voice.state).font(.callout)
      }
      Toggle("Speak answers aloud", isOn: $c.audible)
      Toggle(
        "App reminders · use active app ID",
        isOn: Binding(get: { c.watching }, set: { c.watch($0) }))
      if let app = c.currentApp { Toggle("Link next save to \(app)", isOn: $c.bindApp) }
      Divider()
      if let note = c.suggestion {
        Text(
          "A decision from \(note.date.formatted(date:.abbreviated,time:.omitted)) may be relevant."
        )
        HStack {
          Button("Read here") {
            c.reply = note.text
            c.suggestion = nil
          }
          Button("Don't suggest again") {
            do {
              try c.vault.dismiss(note)
              c.refresh()
            } catch { c.error = error.localizedDescription }
          }
        }
      }
      ScrollView {
        Text(c.reply).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
      }.frame(height: 80)
      HStack {
        TextField("Ask, remember … or recall …", text: $c.input).onSubmit { c.submit(c.input) }
        Button(c.review ? "Save" : "Go") { c.submit(c.input) }
      }
      if !c.error.isEmpty { Text(c.error).foregroundStyle(.red) }
      HStack {
        Button(c.revealed ? "Hide notes" : "Show notes") { c.revealed.toggle() }
        Spacer()
        TextField("Search notes", text: $c.topic).frame(width: 180)
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 10) {
          ForEach(c.revealed ? search(c.topic, c.notes) : []) { n in
            HStack {
              Button(n.date.formatted()) { NSWorkspace.shared.open(c.vault.path(n.id)) }
                .buttonStyle(.link)
              Spacer()
              Button("Delete") { removing = n }.controlSize(.small)
            }
            Text(n.text).textSelection(.enabled)
            Divider()
          }
          if c.notes.isEmpty {
            Text("Try: remember Atlas uses SQLite for offline search").foregroundStyle(.secondary)
          }
        }
      }.frame(height: 145)
      HStack {
        Text("Local preview · 0.1").foregroundStyle(.secondary)
        Spacer()
        Button("Refresh") { c.refresh() }
        Button("Quit") {
          c.halt()
          NSApp.terminate(nil)
        }
      }
    }.padding(20).frame(width: 400).onAppear { c.refresh() }.onDisappear {
      c.revealed = false
      c.reply = "What do you want to pick up again?"
    }
    .alert(
      "Permanently delete this local note?",
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      presenting: removing
    ) { note in
      Button("Cancel", role: .cancel) {}
      Button("Delete", role: .destructive) {
        do {
          try c.vault.delete(note)
          c.refresh()
        } catch { c.error = error.localizedDescription }
      }
    }
  }
}
@main struct Evie: App {
  @StateObject private var c = Companion()
  var body: some Scene {
    MenuBarExtra {
      Panel(c: c, voice: c.voice)
    } label: {
      Status(c: c, voice: c.voice)
    }.menuBarExtraStyle(.window)
  }
}
struct Status: View {
  @ObservedObject var c: Companion
  @ObservedObject var voice: Voice
  var body: some View {
    Label(
      c.review ? "Evie · Review" : c.suggestion == nil ? "Evie" : "Evie · 1",
      systemImage: voice.enabled ? "mic.fill" : "waveform")
  }
}
