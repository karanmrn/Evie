import FoundationModels
import SwiftUI

struct Panel: View {
  @ObservedObject var c: Companion
  @ObservedObject var voice: Voice
  @State private var removing: Note?
  var model: String { c.backend.isEmpty ? "Apple Intelligence" : c.backend }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Image(systemName: "waveform.circle.fill").font(.largeTitle).foregroundStyle(.teal)
        VStack(alignment: .leading) {
          Text("Evie").font(.title2.bold())
          Text(voice.state).font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Button("Stop all") { c.halt() }.keyboardShortcut(".")
        Button {
          c.setup.toggle()
        } label: {
          Image(systemName: c.setup ? "xmark" : "gearshape")
        }.accessibilityLabel(c.setup ? "Close setup" : "Setup")
      }
      Divider()
      if c.setup {
        Text("Make yourself at home").font(.title3.bold())
        Text("Start with a checkpoint. Notes stay as plain text on this Mac, even without a model.")
        Text("1   Choose an intelligence model").bold()
        Picker("Model", selection: Binding(get: { c.backend }, set: { c.choose($0) })) {
          Text("Apple Intelligence").tag("")
          ForEach(Array(Set(c.options + [c.backend])).filter { !$0.isEmpty }.sorted(), id: \.self) {
            Text($0).tag($0)
          }
        }.labelsHidden()
        if c.backend.isEmpty {
          Text(
            SystemLanguageModel.default.isAvailable
              ? "Apple Intelligence is ready."
              : "Apple Intelligence unavailable. Enable it in System Settings or use Ollama.")
        }
        Button("Find Ollama models") { c.discover() }
        Text(
          "Only use an Ollama server you trust at 127.0.0.1:11434. It receives your prompts. Changing models stops active tasks."
        ).font(.caption).foregroundStyle(.secondary)
        Text("2   Choose when to listen").bold()
        Text(
          "Mic off by default. Enable it in the main panel for on-device US English recognition. Say “Hey Evie” before each request."
        ).font(.callout)
        Toggle("Speak answers aloud", isOn: $c.audible)
        Toggle(
          "App reminders · use active app ID",
          isOn: Binding(get: { c.watching }, set: { c.watch($0) }))
        Text(c.reply).font(.callout).lineLimit(3)
        Button("Open Evie") {
          UserDefaults.standard.set(true, forKey: "started")
          c.setup = false
        }.buttonStyle(.borderedProminent)
      } else {
        HStack {
          Button(voice.enabled ? "Mute" : "Enable mic") {
            if voice.enabled { voice.stop() } else { voice.start() }
          }.disabled(c.scanning || !c.screenText.isEmpty)
          Toggle("Speak", isOn: $c.audible)
          Spacer()
          Button("Read region") { c.scan() }.disabled(c.scanning || !c.input.isEmpty)
        }
        if c.scanning || !c.screenText.isEmpty {
          Text(c.reply)
          if !c.screenText.isEmpty {
            TextEditor(text: $c.screenText).frame(height: 180)
            Text("Up to 3,000 characters. Review before sending to \(model).").font(.caption)
            Button("Explain with \(model)") { c.explain() }
          }
          Button("Discard") { c.halt() }
        } else {
          if let app = c.currentApp { Toggle("Link next save to \(app)", isOn: $c.bindApp) }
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

          Text(model).font(.caption.bold()).foregroundStyle(.secondary)
          ScrollView {
            Text(c.reply).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
          }.frame(height: 105)
          HStack {
            TextField("Ask, remember … or recall …", text: $c.input).onSubmit { c.submit(c.input) }
            Button(c.review ? "Save" : "Go") { c.submit(c.input) }.buttonStyle(.borderedProminent)
          }
          HStack {
            Button("Checkpoint") { c.input = "checkpoint " + c.input }
            Button("Resume") { c.submit("resume " + c.input) }
            Spacer()
            Button(c.revealed ? "Hide notes" : "Show notes") { c.revealed.toggle() }
          }
          if !c.revealed {
            Text(
              "Write where you left off, click Checkpoint, then Go. To pick up again, enter a topic and click Resume."
            ).font(.callout).foregroundStyle(.secondary)
            Text(
              "Read region pauses listening and reminders. Select text on screen, then reopen Evie to review it."
            ).font(.caption).foregroundStyle(.secondary)
          } else {
            TextField("Search notes", text: $c.topic)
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
                  Text("Try: remember Atlas uses SQLite for offline search").foregroundStyle(
                    .secondary)
                }
              }
            }.frame(height: 145)
          }
        }
      }
      if !c.error.isEmpty { Text(c.error).foregroundStyle(.red) }
      Divider()
      HStack {
        Text("Local preview · 0.1").foregroundStyle(.secondary)
        Spacer()
        Button("Refresh") { c.refresh() }
        Button("Quit") {
          c.halt()
          NSApp.terminate(nil)
        }
      }
    }.padding(20).frame(width: 420).onAppear { c.refresh() }.onDisappear {
      c.revealed = false
      if !c.scanning && c.screenText.isEmpty { c.reply = "What do you want to pick up again?" }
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
