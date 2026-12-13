import SwiftUI

/// A single-use question, deliberately independent of the chat and speech pipelines.
@MainActor final class VisualInquiry: ObservableObject, Identifiable {
  typealias Ask =
    @MainActor (String, Data, String, @escaping @MainActor (String) -> Void) async throws -> String
  let model: String
  private let capture: @MainActor () async throws -> Data
  private let ask: Ask
  private var closed = false
  @Published private(set) var task: Task<Void, Never>?
  @Published private(set) var png: Data?
  @Published private(set) var answer = ""
  @Published private(set) var message = ""
  @Published private(set) var sent = false
  @Published var question = ""

  init(
    model: String,
    capture: @escaping @MainActor () async throws -> Data = {
      NSApp.hide(nil)
      defer { NSApp.unhide(nil) }
      try await Task.sleep(for: .milliseconds(200))
      return try await Region.selectedPNG()
    },
    ask: @escaping Ask = { question, data, key, partial in
      try await LMStudio.askImage(question, png: data, model: key, onText: partial)
    }
  ) {
    self.model = model
    self.capture = capture
    self.ask = ask
  }

  func select() {
    guard !closed, !sent, task == nil else { return }
    png = nil
    message = ""
    task = Task {
      defer { task = nil }
      do {
        try Task.checkCancellation()
        let data = try await capture()
        guard !closed, !Task.isCancelled else { return }
        png = data
      } catch {
        if !closed {
          message = "No selection. Drag over a region or check Screen Recording permission."
        }
      }
    }
  }

  var canSend: Bool {
    !closed && !sent && task == nil && png != nil && question.utf8.count <= 512
      && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  func send() {
    guard canSend, let data = png else { return }
    let prompt = question
    sent = true
    png = nil
    task = Task { [self] in
      defer { task = nil }
      do {
        try Task.checkCancellation()
        let result = try await ask(prompt, data, model) { [weak self] text in
          guard let self, !self.closed, self.task != nil, !Task.isCancelled else { return }
          self.answer = text
        }
        guard !closed, !Task.isCancelled else { return }
        answer = result
      } catch {
        guard !closed else { return }
        answer = ""
        message =
          (error as? LMStudio.Problem)?.errorDescription
          ?? "Could not answer. Check the local vision model."
      }
    }
  }

  func close() {
    closed = true
    task?.cancel()
    task = nil
    png = nil
    question = ""
    answer = ""
    message = ""
  }
}

private struct LineHighlights: View {
  let boxes: [CGRect]
  var body: some View {
    GeometryReader { proxy in
      ForEach(boxes.indices, id: \.self) { index in
        let frame = Region.highlight(boxes[index], in: proxy.size)
        RoundedRectangle(cornerRadius: 3).fill(.yellow.opacity(0.26))
          .overlay(RoundedRectangle(cornerRadius: 3).stroke(.orange, lineWidth: 2))
          .frame(width: frame.width, height: frame.height).position(x: frame.midX, y: frame.midY)
      }
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct VisualSheet: View {
  @State var needle = ""
  @State private var boxes = [CGRect]()
  @State private var status = ""
  @ObservedObject var session: VisualInquiry
  let close: () -> Void
  @State private var zoom = false
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack {
        Text("Ask about a region").font(.system(size: 24, weight: .medium, design: .serif))
        Spacer()
        Button(session.task == nil ? "Done" : "Cancel", action: close).keyboardShortcut(
          .cancelAction)
      }
      Label("LM Studio · " + session.model, systemImage: "cpu").font(.callout).lineLimit(1).help(
        session.model)
      if session.sent {
        Text(session.question).foregroundStyle(.orange).lineLimit(4)
        ScrollView {
          Text(session.answer).lineSpacing(4).textSelection(.enabled).frame(
            maxWidth: .infinity, alignment: .leading)
        }
        if session.task != nil { ProgressView("Reading selection…").controlSize(.small) }
      } else {
        ZStack {
          RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.055))
          if let bytes = session.png, let image = NSImage(data: bytes) {
            if zoom {
              ScrollView([.horizontal, .vertical]) {
                Image(nsImage: image).fixedSize().overlay(LineHighlights(boxes: boxes))
              }
            } else {
              Image(nsImage: image).resizable().scaledToFit().overlay(LineHighlights(boxes: boxes))
                .padding(8)
            }
          } else if session.task != nil {
            ProgressView("Select a region…")
          } else {
            VStack(spacing: 12) {
              Image(systemName: "viewfinder").font(.system(size: 34)).foregroundStyle(.orange)
              Text("Drag over a chart, image or window detail.")
              Button("Select region") { session.select() }.controlSize(.large)
            }
          }
        }.frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 14))
        if let data = session.png {
          HStack {
            TextField("Find text locally · not a redaction", text: $needle).textFieldStyle(
              .roundedBorder)
            Text(status).font(.caption).foregroundStyle(.secondary)
          }.task(id: needle) {
            boxes = []
            status = ""
            let text = needle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            guard text.utf8.count <= 128 else {
              status = "Shorten query"
              return
            }
            do {
              try await Task.sleep(for: .milliseconds(250))
              status = "Finding…"
              let found = try await Region.locate(text, in: data)
              guard !Task.isCancelled else { return }
              boxes = found
              status = found.isEmpty ? "No matches" : "Lines: \(found.count)"
            } catch { if !Task.isCancelled { status = "Unavailable" } }
          }
          HStack {
            Button(zoom ? "Fit preview" : "Inspect at full size") { zoom.toggle() }
            Spacer()
            Button("Select again") {
              zoom = false
              needle = ""
              boxes = []
              status = ""
              session.select()
            }
          }
        }
        TextField("What would you like to know?", text: $session.question, axis: .vertical)
          .lineLimit(1...3).textFieldStyle(.roundedBorder)
        HStack {
          Button("Explain") { session.question = "Explain what is shown in this selection." }
          Button("Check for issues") {
            session.question = "What looks wrong here? Separate visible evidence from guesses."
          }
          Button("Next steps") {
            session.question = "What should I try next, based on what you can see?"
          }
        }.controlSize(.small)
        if session.question.utf8.count > 512 {
          Text("Shorten the question to 512 UTF-8 bytes.").foregroundStyle(.orange)
        }
      }
      if !session.message.isEmpty { Text(session.message).foregroundStyle(.orange) }
      Spacer(minLength: 0)
      Divider()
      Text(
        session.sent
          ? "Separate from saved chat. Closing clears this answer but cannot retract a sent request."
          : "Review the entire image. Only this image and question go to the selected local model. The server may log or forward requests. Evie won’t add them to chat or notes."
      ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if !session.sent {
        HStack {
          Button("Discard", action: close)
          Spacer()
          Button("Send image once") {
            needle = ""
            boxes = []
            session.send()
          }.buttonStyle(.borderedProminent).disabled(
            !session.canSend)
        }
      }
    }.padding(22).frame(width: 460, height: 600).background(
      Color(red: 0.1, green: 0.08, blue: 0.135)
    ).environment(\.colorScheme, .dark).tint(Color(red: 1, green: 0.72, blue: 0.58))
  }
}
