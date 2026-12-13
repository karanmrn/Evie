import FoundationModels
import NaturalLanguage
import SwiftUI

struct InquirySheet: View {
  @ObservedObject var session: NoteInquiry
  let close: () -> Void
  @State private var showPrompt = false
  private var destination: String { session.model.isEmpty ? "Apple Intelligence" : session.model }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(
          session.answer != nil
            ? "Answer from notes" : session.request == nil ? "Ask notes" : "Review sources"
        )
        .font(.system(size: 24, weight: .medium, design: .serif))
        Spacer()
        Button(session.task == nil ? "Close" : "Stop & close", action: close).keyboardShortcut(
          .cancelAction)
      }
      if let request = session.request {
        Text(request.question).font(.headline).textSelection(.enabled)
        if let answer = session.answer {
          ScrollView {
            Text(answer).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
          }.frame(maxHeight: 130)
          Text("Check the numbered sources. Citations can be wrong.").font(.callout)
            .foregroundStyle(peach)
        } else {
          Text(destination).foregroundStyle(peach).textSelection(.enabled)
          Text(
            session.model.isEmpty
              ? "Only this question and the selected dated notes go to the on-device model."
              : "Your local server receives the question and full selected notes, including dates. It may keep logs."
          ).font(.callout)
          Toggle("Show exact prompt", isOn: $showPrompt).toggleStyle(.checkbox)
        }
        ScrollView {
          if showPrompt && session.answer == nil {
            Text(request.prompt).textSelection(.enabled).font(
              .system(.callout, design: .monospaced))
          } else {
            VStack(alignment: .leading, spacing: 12) {
              ForEach(Array(request.sources.enumerated()), id: \.offset) { index, note in
                Text("[\(index+1)]  " + note.date.ISO8601Format()).font(.callout).foregroundStyle(
                  peach)
                Text(note.text).textSelection(.enabled).frame(
                  maxWidth: .infinity, alignment: .leading)
                Divider()
              }
            }
          }
        }
      } else {
        TextField("What do you want to know?", text: $session.question, axis: .vertical).lineLimit(
          1...3
        )
        .textFieldStyle(.roundedBorder)
        Text("Choose up to three notes. Nothing is sent until you confirm.").font(.callout)
          .foregroundStyle(.secondary)
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(session.notes) { note in
              let picked = session.selected.contains(note.id)
              let oversized = note.text.utf8.count > 2048
              Toggle(
                isOn: Binding(
                  get: { picked },
                  set: { value in
                    if value {
                      session.selected.insert(note.id)
                    } else {
                      session.selected.remove(note.id)
                    }
                  })
              ) {
                VStack(alignment: .leading, spacing: 5) {
                  Text(note.date.formatted() + (oversized ? " · Over 2 KB" : "")).foregroundStyle(
                    peach
                  ).font(.callout)
                  Text(note.text).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                }
              }.toggleStyle(.checkbox).disabled(
                oversized || (!picked && session.selected.count >= 3))
              Divider()
            }
          }
        }
      }
      if !session.error.isEmpty { Text(session.error).foregroundStyle(peach) }
      HStack {
        if session.task != nil {
          ProgressView().controlSize(.small)
          Text("Waiting for a cited answer…")
          Spacer()
          Button("Stop") { session.edit() }.keyboardShortcut(".")
        } else if session.request == nil {
          Text("\(session.selected.count) of 3 selected").foregroundStyle(.secondary)
          Spacer()
          Button("Review") { session.review() }.buttonStyle(.borderedProminent)
            .disabled(
              session.selected.isEmpty
                || session.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } else {
          Button("Edit selection") {
            showPrompt = false
            session.edit()
          }
          Spacer()
          if session.answer == nil && session.error.isEmpty {
            Button("Send selected notes") { session.send() }.buttonStyle(.borderedProminent)
          }
        }
      }
    }.padding(22).frame(width: 430, height: 520).background(dusk).tint(peach)
      .environment(\.colorScheme, .dark)
      .onDisappear { session.close() }
  }
}

private struct RelatedRequest: Equatable {
  let query: String
  let notes: [Note]
}

private actor RelatedIndex {
  static let shared = RelatedIndex()
  private lazy var embedding = NLEmbedding.wordEmbedding(for: .english)
  func results(_ request: RelatedRequest) -> [UUID]? {
    guard !Task.isCancelled, let embedding else { return nil }
    // Only query keys (at most four); no note data survives this request.
    var knownKeys: [String: Bool] = [:]
    return relatedNotes(request.query, request.notes) { key, word in
      let known: Bool
      if let cached = knownKeys[key] {
        known = cached
      } else {
        known = embedding.contains(key)
        knownKeys[key] = known
      }
      guard known, embedding.contains(word) else { return .infinity }
      return embedding.distance(between: key, and: word)
    }
  }
}

private struct RelatedResults: View {
  let request: RelatedRequest
  let open: (Note) -> Void
  @State private var result: (RelatedRequest, [UUID]?)?
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if !request.query.isEmpty && !request.notes.isEmpty && result?.0 != request {
        Text("Checking related notes…").foregroundStyle(.secondary)
      }
      if let result, result.0 == request {
        if let ids = result.1 {
          if !ids.isEmpty {
            Text("Possibly related").font(.headline).foregroundStyle(peach)
            ForEach(ids, id: \.self) { id in
              if let note = request.notes.first(where: { $0.id == id }) {
                Button(note.date.formatted()) { open(note) }.buttonStyle(.link)
                Text(note.text).textSelection(.enabled)
                Divider()
              }
            }
          }
        } else {
          Text("Related search unavailable. Exact search still works.").foregroundStyle(.secondary)
        }
      }
    }.task(id: request) {
      result = nil
      guard !request.query.isEmpty, !request.notes.isEmpty else { return }
      do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
      let ids = await RelatedIndex.shared.results(request)
      if !Task.isCancelled { result = (request, ids) }
    }
  }
}

private struct MicrophoneRow: View {
  let revision: UUID
  let openSettings: () -> Void
  @State private var name = "Checking input…"

  var body: some View {
    HStack {
      Label(name, systemImage: "mic").lineLimit(1).truncationMode(.middle)
        .help(name).accessibilityLabel("System microphone: " + name)
      Spacer()
      Button("Sound settings", action: openSettings)
        .help("Stop listening and choose your input in macOS Sound settings.")
    }
    .task(id: revision) {
      let current = await InputSource.current()
      if !Task.isCancelled { name = current }
    }
  }
}

private let peach = Color(red: 1, green: 0.72, blue: 0.58)
private let dusk = Color(red: 0.09, green: 0.075, blue: 0.13)

private struct MeteredRibbon: View {
  @ObservedObject var meter: VoiceMeter
  let active: Bool
  var body: some View {
    Ribbon(active: active, level: meter.level).equatable()
  }
}

// Layered contours give the voice a recognizable shape even without motion.
private struct Ribbon: View, Equatable {
  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.active == rhs.active && lhs.level == rhs.level
  }
  let active: Bool
  let level: Double
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    Canvas { context, size in
      let width = size.width
      let tint = Gradient(colors: [.clear, .purple, .pink, peach, .orange, .clear])
      RibbonGeometry.contours(size: size, active: active, level: level, reduceMotion: reduceMotion)
      {
        points, t in
        var p = Path()
        p.addLines(points)
        context.opacity = 0.26 + t * 0.46
        context.stroke(
          p, with: .linearGradient(tint, startPoint: .zero, endPoint: CGPoint(x: width, y: 0)),
          lineWidth: 0.8)
      }
    }.frame(height: 114).background(
      RadialGradient(
        colors: [.pink.opacity(active ? 0.19 : 0.09), .clear], center: .center, startRadius: 4,
        endRadius: 62)
    ).accessibilityHidden(true)
  }
}

struct CalibrationSheet: View {
  @ObservedObject var voice: Voice
  let revision: UUID
  @Environment(\.dismiss) private var dismiss
  @State private var input = "Checking input…"
  @State private var prompt = VoiceTrial.hey
  @State private var heard = ""
  private struct Score {
    var attempts = 0
    var matches = 0
  }
  @State private var scores: [String: Score] = [:]

  private var key: String {
    prompt.rawValue + (voice.preferHey && prompt != .question ? " focused" : "")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack {
        Text("Calibrate voice").font(.system(size: 26, weight: .medium, design: .serif))
        Spacer()
        Button("Done") {
          voice.stop()
          dismiss()
        }.keyboardShortcut(.cancelAction)
      }
      Label(input, systemImage: "mic").foregroundStyle(.secondary).lineLimit(1)
      Picker("Test phrase", selection: $prompt) {
        ForEach(VoiceTrial.allCases, id: \.self) { item in
          Text(item == .question ? "Question" : item.rawValue).tag(item)
        }
      }.pickerStyle(.segmented).labelsHidden().disabled(voice.enabled)
      VStack(spacing: 8) {
        Text("“" + prompt.rawValue + "”").font(.title2.weight(.medium))
        MeteredRibbon(meter: voice.waveform, active: voice.enabled).frame(height: 58)
        Text(
          voice.enabled
            ? voice.state
            : heard.isEmpty
              ? voice.state
              : (prompt.matches([heard]) ? "Matched" : "Heard instead") + " · " + heard
        )
        .lineLimit(2).frame(height: 38).foregroundStyle(peach)
        HStack {
          if voice.enabled {
            Button("Cancel test") { voice.stop() }
            Button("Finish") { voice.finishDraft() }.buttonStyle(.borderedProminent)
              .disabled(!voice.state.hasPrefix("Listening"))
          } else {
            Button("Start test") {
              heard = ""
              let id = key
              voice.calibrate(prompt) { words in
                heard = words
                scores[id, default: Score()].attempts += 1
                if prompt.matches([words]) { scores[id, default: Score()].matches += 1 }
              }
            }.buttonStyle(.borderedProminent)
          }
        }.controlSize(.large)
      }.frame(maxWidth: .infinity).padding().background(
        .white.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
      HStack {
        let score = scores[key] ?? Score()
        Text("Exact matches: \(score.matches) of \(score.attempts)").monospacedDigit()
        Spacer()
        Button("Clear results") {
          scores = [:]
          heard = ""
        }.disabled(voice.enabled)
      }
      Toggle("Prioritize “Hey Evie”", isOn: $voice.preferHey).disabled(
        voice.enabled || prompt == .question)
      Text(
        "Saves a narrower recognition hint on this Mac. Try both settings. It may make “Evie” alone less reliable."
      )
      .foregroundStyle(.secondary)
      Divider()
      Text(
        "Start listens for up to 6 seconds. Speak once, then tap Finish. On-device only. No audio saved or commands sent. Closing clears results."
      )
      .font(.callout).foregroundStyle(.secondary)
    }.padding(24).frame(width: 430).background(dusk).preferredColorScheme(.dark).tint(peach)
      .task(id: revision) { input = await InputSource.current() }
      .onChange(of: revision) {
        scores = [:]
        heard = ""
      }
      .onChange(of: key) { heard = "" }
      .onDisappear { voice.stop() }
  }
}

struct Panel: View {
  @State private var calibrating = false
  @ObservedObject var c: Companion
  @ObservedObject var voice: Voice
  @State private var removing: Note?
  var model: String { c.backend.isEmpty ? "Apple Intelligence" : c.backend }
  private var voiceBusy: Bool { voice.isSpeaking || c.job != nil }
  private var hasDraft: Bool { !c.input.isEmpty || c.review }
  private var canStopReply: Bool { voice.isSpeaking || (!c.scanning && c.job != nil) }
  private var stopShortcut: KeyboardShortcut {
    KeyboardShortcut("k", modifiers: .command)
  }

  func stopReply() {
    guard canStopReply else { return }
    // An enabled mic doesn't identify a spoken turn. Stop first: interrupt() can
    // otherwise arm recognition, including after a typed reply with voice enabled.
    voice.stop()
    c.interrupt()
  }

  private var microphoneRow: some View {
    MicrophoneRow(revision: c.inputRevision) {
      if voice.enabled { voice.stop() }
      guard let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension"),
        NSWorkspace.shared.open(url)
      else {
        c.error = "Open System Settings → Sound → Input to change microphones."
        return
      }
    }
  }

  private var voiceControls: some View {
    VStack(spacing: 10) {
      HStack(spacing: 12) {
        Button {
          if canStopReply {
            stopReply()
          } else if voice.dictating {
            voice.finishDraft()
          } else if voice.enabled {
            c.interrupt()
          } else {
            c.startTalking()
          }
        } label: {
          Label(
            canStopReply
              ? "Stop reply"
              : voice.dictating ? "Finish draft" : voice.enabled ? "Ask now" : "Talk to Evie",
            systemImage: voice.dictating || voiceBusy ? "stop.fill" : "waveform"
          )
          .font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 46)
          .foregroundStyle(dusk).background(peach, in: Capsule())
        }.disabled(
          !canStopReply && (voice.state == "Requesting access…" || (!voice.dictating && hasDraft))
        )
        .keyboardShortcut(canStopReply ? stopShortcut : nil)
        .accessibilityHint(canStopReply ? "Cancels the reply and leaves the microphone off." : "")
        if voice.enabled && canStopReply && !hasDraft {
          Button {
            c.interrupt()
          } label: {
            Label("Ask instead", systemImage: "mic.fill")
              .frame(minWidth: 126, minHeight: 46).background(.white.opacity(0.09), in: Capsule())
          }
          .help("Stop and listen for a new question for seven seconds.")
        } else if voice.enabled {
          Button {
            voice.stop()
          } label: {
            Label(
              voice.dictating ? "Cancel" : "Mic off",
              systemImage: voice.dictating ? "xmark" : "mic.slash.fill"
            )
            .frame(minWidth: 96, minHeight: 46).background(.white.opacity(0.09), in: Capsule())
          }
        }
        if !voice.dictating && !voiceBusy {
          Button {
            voice.dictate()
          } label: {
            Label("Dictate", systemImage: "mic.fill").frame(minWidth: 110, minHeight: 46)
              .background(.white.opacity(0.09), in: Capsule())
          }.disabled(!voice.canDictate || hasDraft)
            .help("Speak for up to 30 seconds. Review your words before sending.")
        }
      }.buttonStyle(.plain).foregroundStyle(.primary)
      if voice.wakeCheck != nil {
        HStack {
          Text("Local check · No questions sent").padding(.vertical, 2)
          Spacer()
          Button("End check") { voice.endCheck() }.buttonStyle(.plain).foregroundStyle(peach)
        }
      } else if voice.dictating {
        Text("Finish to review your words. Nothing sends automatically.")
      } else if voice.isSpeaking {
        Text("Mic paused · ⌘K stops the reply.")
      } else if voiceBusy {
        Text("Preparing a reply… · ⌘K to stop")
      } else {
        Text(
          hasDraft
            ? "Send or clear your draft to use voice."
            : voice.enabled
              ? (voice.state.hasPrefix("Listening for")
                ? "Speak now. Your question sends automatically."
                : "Say “Hey Evie” or “Hello Evie”, or tap Ask now.")
              : "Talk listens for “Hey Evie”. Dictate creates a draft.")
      }
    }.font(.callout).foregroundStyle(.white.opacity(0.82))
  }

  private var toolsMenu: some View {
    Menu {
      if voice.enabled && !voice.dictating {
        Button(voice.wakeCheck == nil ? "Check wake" : "End check") {
          if voice.wakeCheck == nil { voice.checkWake() } else { voice.endCheck() }
        }.disabled(voiceBusy)
        Toggle("Listen for 7 seconds after spoken answers", isOn: $voice.followUp)
        Divider()
      }
      Button("Refresh notes") { c.refresh() }
      Button("Quit Evie") {
        c.halt()
        NSApp.terminate(nil)
      }
    } label: {
      Image(systemName: "ellipsis.circle").font(.title3)
    }
    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    .accessibilityLabel("More options").help("Voice options, refresh notes and quit")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 12) {
        Text("Evie").font(.system(size: 27, weight: .medium, design: .serif))
        Circle().fill(voice.enabled ? .mint : peach.opacity(0.6)).frame(width: 6, height: 6)
        Text(voice.state).font(.callout).foregroundStyle(.secondary).lineLimit(2).fixedSize(
          horizontal: false, vertical: true)
        Spacer()
        if canStopReply && (c.setup || c.scanning || !c.screenText.isEmpty) {
          Button("Stop reply", action: stopReply)
            .keyboardShortcut(stopShortcut)
            .buttonStyle(.plain).foregroundStyle(peach)
            .fixedSize()
            .help("Stop the reply without starting the microphone (⌘K)")
            .accessibilityHint("Cancels the reply and leaves the microphone off.")
        }
        Button("Stop all") { c.halt() }.keyboardShortcut(".").buttonStyle(.plain).foregroundStyle(
          .secondary)
        Button {
          if voice.dictating { voice.stop() }
          voice.endCheck()
          c.setup.toggle()
        } label: {
          Image(systemName: c.setup ? "xmark" : "slider.horizontal.3").frame(width: 30, height: 30)
            .background(.white.opacity(0.08), in: Circle())
        }.buttonStyle(.plain).accessibilityLabel(c.setup ? "Close settings" : "Settings")
      }
      if c.setup {
        HStack {
          Text("Settings").font(.system(size: 25, weight: .medium, design: .serif))
          Spacer()
          Button("Calibrate voice") {
            voice.stop()
            calibrating = true
          }.disabled(voiceBusy || voice.dictating || c.scanning)
        }
        Text("Intelligence").bold().foregroundStyle(peach)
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
        HStack {
          Button("Find LM Studio models") { c.discover(studio: true) }
          Button("Find Ollama models") { c.discover() }
        }
        Text(
          "Start LM Studio on port 1234 or Ollama on 11434. Only use trusted local servers. Switching stops active tasks."
        ).font(.caption).foregroundStyle(.secondary)
        Divider()
        microphoneRow
        HStack {
          Text("Speaking speed").bold().foregroundStyle(peach)
          Spacer()
          Text(String(format: "%.1f×", voice.speed)).monospacedDigit()
          Button("Reset") { voice.speed = 1 }.disabled(abs(voice.speed - 1) < 0.001)
        }
        HStack {
          Image(systemName: "tortoise")
          Slider(value: $voice.speed, in: 0.5...1.5, step: 0.1).accessibilityLabel("Speaking speed")
            .accessibilityValue(String(format: "%.1f times", voice.speed))
          Image(systemName: "hare")
          Button("Preview") { voice.speak("Hi, I'm Evie. How does this pace sound to you?") }
        }
        HStack {
          Text("Extra end-of-speech pause").bold().foregroundStyle(peach)
          Spacer()
          Text(String(format: "+%.1f s", voice.extraEndOfSpeechPause)).monospacedDigit()
          Button("Reset") { voice.extraEndOfSpeechPause = 0 }
            .disabled(voice.extraEndOfSpeechPause < 0.001)
        }
        Slider(value: $voice.extraEndOfSpeechPause, in: 0...1.5, step: 0.1)
          .accessibilityLabel("Extra end-of-speech pause")
          .accessibilityValue(String(format: "%.1f seconds", voice.extraEndOfSpeechPause))
        Toggle(
          "App reminders · use active app ID",
          isOn: Binding(get: { c.watching }, set: { c.watch($0) }))
        Toggle("Suggest notes for typed questions this session", isOn: $c.suggestNotes)
          .help("Only a count appears. Notes stay on this Mac and are not sent to the model.")
        if c.reply != "What do you want to pick up again?" {
          Text(c.reply).font(.callout).lineLimit(3)
        }
        Button("Done") {
          UserDefaults.standard.set(true, forKey: "started")
          c.setup = false
        }.buttonStyle(.borderedProminent)
      } else {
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

          if !c.revealed && c.suggestion == nil {
            MeteredRibbon(meter: voice.waveform, active: voice.enabled || voice.isSpeaking)
          }
          ZStack {
            if let check = voice.wakeCheck {
              VStack(alignment: .leading, spacing: 8) {
                microphoneRow
                Text(check).font(.callout).foregroundStyle(peach).lineLimit(4).help(check)
              }
            } else if !voice.caption.isEmpty {
              Text(voice.caption).font(.title3).foregroundStyle(peach).lineLimit(3)
                .truncationMode(.head).frame(maxWidth: .infinity, alignment: .leading)
            } else if c.reply == "What do you want to pick up again?" && !c.revealed {
              Text("What’s on your mind?").font(.system(size: 28, weight: .regular, design: .serif))
                .frame(maxWidth: .infinity)
            } else {
              ScrollView {
                Text(c.reply).font(.body).lineSpacing(4).textSelection(.enabled).frame(
                  maxWidth: .infinity, alignment: .leading)
              }
            }
          }.frame(height: c.revealed && voice.wakeCheck == nil ? 50 : 96)
          voiceControls
          HStack {
            Button {
              c.scan()
            } label: {
              Image(systemName: "viewfinder").font(.title3).frame(width: 28, height: 32)
            }.buttonStyle(.plain).accessibilityLabel("Read region").help(
              "Select a screen region to read"
            )
            .disabled(hasDraft || voiceBusy)
            TextField("Ask Evie or type a note…", text: $c.input).textFieldStyle(.plain).font(
              .system(size: 15)
            ).onSubmit { c.submit(c.input) }
            Button {
              c.submit(c.input)
            } label: {
              Image(systemName: c.review ? "checkmark" : "arrow.up").font(.headline)
                .foregroundStyle(dusk).frame(width: 32, height: 32).background(peach, in: Circle())
            }.buttonStyle(.plain).accessibilityLabel(c.review ? "Save" : "Send")
              .disabled(c.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }.disabled(voice.dictating).padding(12).background(
            .white.opacity(0.07), in: RoundedRectangle(cornerRadius: 17)
          )
          .overlay(RoundedRectangle(cornerRadius: 17).stroke(.white.opacity(0.15)))
          HStack {
            Button {
              c.input = "checkpoint " + c.input
            } label: {
              Label("Checkpoint", systemImage: "bookmark")
                .contentShape(Rectangle())
            }.disabled(voice.dictating).help("Add a checkpoint prefix, then press Return to save.")
            Spacer()
            Button {
              c.submit("resume " + c.input)
            } label: {
              Label("Resume", systemImage: "clock.arrow.circlepath")
                .contentShape(Rectangle())
            }.help("Resume the latest checkpoints for this topic.")
            Spacer()
            Button {
              c.revealed.toggle()
            } label: {
              Label(
                c.revealed
                  ? "Hide notes"
                  : (c.questionMatches.isEmpty ? "Notes" : "Related (\(c.questionMatches.count))"),
                systemImage: "note.text"
              )
              .contentShape(Rectangle())
            }
          }.buttonStyle(.plain).foregroundStyle(peach)
          if c.revealed {
            HStack {
              if c.questionMatches.isEmpty {
                TextField("Search notes", text: $c.topic)
              } else {
                Text("Related · Not sent").font(.callout)
                Spacer()
                Button("All notes") { c.clearMatches(showAll: true) }
              }
              Button("Ask notes") { c.openInquiry() }
                .disabled(
                  voiceBusy || voice.dictating
                    || (c.questionMatches.isEmpty && c.matchingNotes.isEmpty)
                )
                .help("Turn off the mic and choose up to three notes to review.")
            }
            ScrollView {
              LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(c.questionMatches.isEmpty ? c.matchingNotes : c.questionMatches) { n in
                  HStack {
                    Button(n.date.formatted()) { NSWorkspace.shared.open(c.vault.path(n.id)) }
                      .buttonStyle(.link)
                    Spacer()
                    Button("Delete") { removing = n }.controlSize(.small)
                  }
                  Text(n.text).textSelection(.enabled)
                  Divider()
                }
                RelatedResults(request: RelatedRequest(query: c.topic, notes: c.notes)) { note in
                  NSWorkspace.shared.open(c.vault.path(note.id))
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
      HStack(spacing: 12) {
        Label(String(model.split(separator: "/").last ?? Substring(model)), systemImage: "cpu")
          .foregroundStyle(.secondary).lineLimit(1).help(model).accessibilityLabel(model)
        Spacer()
        Toggle("Speak replies", isOn: Binding(get: { c.audible }, set: c.setSpeech))
          .toggleStyle(.switch).controlSize(.small).fixedSize()
        toolsMenu
      }
    }.padding(24).frame(width: 454).background(
      LinearGradient(
        colors: [Color(red: 0.15, green: 0.11, blue: 0.18), dusk], startPoint: .topLeading,
        endPoint: .bottomTrailing)
    ).preferredColorScheme(.dark).environment(\.colorScheme, .dark).tint(peach).onAppear {
      c.refresh()
    }.sheet(isPresented: $calibrating) {
      CalibrationSheet(voice: voice, revision: c.inputRevision)
    }.sheet(item: $c.inquiry) { session in
      InquirySheet(session: session) { c.inquiry = nil }
    }.onDisappear {
      calibrating = false
      c.inquiry = nil
      if voice.dictating { voice.stop() }
      voice.endCheck()
      c.revealed = false
      c.suggestNotes = false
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
