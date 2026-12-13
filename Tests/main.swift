import Foundation

let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: root) }
let vault = Vault(root: root)
let now = Date(timeIntervalSince1970: 1_800_000_000)
let old = now.addingTimeInterval(-183 * 86400)
let first = try vault.save(
  "Use SQLite for Atlas because we need offline search", app: "editor", date: old)
let notes = try Vault(root: root).load()
precondition(notes.count == 1 && notes.first?.text.contains("offline") == true)
precondition(search("What did we decide about atlas?", notes).first?.id == first.id)
precondition(search("bananas", notes).isEmpty)

let question = "What did we decide about Atlas six months ago?"
precondition(search(question, notes, now: now).first?.id == first.id)

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = .gmt
let august = calendar.date(from: DateComponents(year: 2024, month: 8, day: 31))!
func fixture(_ text: String, _ month: Int, _ day: Int) -> Note {
  let date = calendar.date(from: DateComponents(year: 2024, month: month, day: day))!
  return Note(id: UUID(), date: date, app: nil, text: text)
}
let original = fixture("Atlas uses SQLite", 2, 14)
let revision = fixture("Atlas uses SQLite with backups", 3, 15)
let correction = fixture("Correction: Atlas now uses Postgres", 8, 30)
let history = [
  original, correction, fixture("Atlas launch", 3, 16), fixture("Atlas draft", 2, 13),
  fixture("AtlasPro uses SQLite", 2, 29), revision,
]
func recall(_ query: String) -> [UUID] {
  search(query, history, now: august, calendar: calendar).map(\.id)
}
precondition(search("recall Atlas", history).first?.id == correction.id)
precondition(recall(question) == [revision.id, original.id])
precondition(recall("Atlas backups 6 months ago") == [revision.id])
precondition(recall("Recall Atlas around six months ago") == [revision.id, original.id])
precondition(recall("Atlas Postgres six months ago").isEmpty)
precondition(recall("Orion six months ago").isEmpty)
precondition(recall("Atlas one month ago").isEmpty)
precondition(search("", history).count == history.count)
print("PASS: calendar-month recall, leap-day boundaries, corrections, topic and date misses")
precondition(hint("editor", notes, now) != nil)
precondition(hint("browser", notes, now) == nil)
precondition(hint("editor", notes, old) == nil)
try vault.dismiss(first)
let after = try vault.load()
precondition(hint("editor", after, now) == nil && after.count == 1)
let nowForContext = ContinuousClock.now
let context = RecentExchange(model: "m", question: "private", answer: "answer", now: nowForContext)
precondition(context.prompt("next", model: "m", now: nowForContext).contains("private"))
precondition(context.prompt("next", model: "other", now: nowForContext) == "next")
precondition(
  context.prompt("next", model: "m", now: nowForContext.advanced(by: .seconds(180))) == "next")
precondition(address("Hey Evie, recall Atlas") == "recall Atlas")
precondition(address("Evie") == "")
precondition(address("Hey Evie?") == "")
precondition(wakeHints(focused: true) == ["Hey Evie"])
precondition(wakeHints(focused: false).contains("Okay Evie"))
precondition(address("Hello Evie") == "")
precondition(address("Hello, Evie, what time is it?") == "what time is it?")
precondition(address("Hello Siri") == nil && address("They said hello Evie") == nil)
for phrase in ["Hey Siri", "Hey, Siri play music", "Siri.", "Okay Siri", "Hello Siri"] {
  precondition(voiceTurn(phrase, match: nil, armed: true) == nil)
  precondition(voiceTurn(phrase, match: nil, armed: false) == nil)
}
precondition(voiceTurn("How does Siri work?", match: nil, armed: true) == "How does Siri work?")
precondition(voiceTurn("hey Evie", match: "", armed: true) == "")
precondition(voiceTurn("Read the words Hey Siri", match: nil, armed: false) == nil)
precondition(address("Hey, Eevee!") == "")
precondition(address("OK Evie") == "")
precondition(address("Hey E.V.!") == "")
precondition(address("Hey, EV what time is it") == "what time is it")
precondition(address("EV charger") == nil && address("Hey Harvey") == nil)
precondition(address("Play Evie") == nil && address("they said hey Evie") == nil)
precondition(address("Hey Evie…") == "")
precondition(wakeCommand(["Hey EV", "Hey Evie"]) == "")
precondition(wakeCommand(["Hey Ivy", "Hey Evie"]) == "")
precondition(wakeCommand(["Play Evie", "Hey Evie"]) == nil)
precondition(wakeCommand(["Hey Siri", "Hey Evie"]) == nil)
precondition(wakeCommand(["Hey Harvey", "Hey Evie"]) == nil)
precondition(wakeCommand(["Hey", "Hey Evie"], previousGreeting: true) == "")
precondition(wakeCommand(["Hey"], previousGreeting: true) == nil)
precondition(wakeCommand(["Hey", "Hey Evie"]) == nil)
precondition(wakeCommand(["Hey Siri"], previousGreeting: true) == nil)
precondition(address("Hey Evie, how are you?") == "how are you?")
precondition(address("Eviest") == nil && address("I said Evie") == nil)
try vault.delete(first)
let empty = try vault.load()
precondition(empty.isEmpty)
var conversation = ModelConversationState(maximumTurns: 3)
let firstRequest = conversation.beginRequest()
precondition(!firstRequest.resetSession && conversation.isCurrent(firstRequest.id))
_ = conversation.beginRequest()
let thirdRequest = conversation.beginRequest()
precondition(!thirdRequest.resetSession)
let fourthRequest = conversation.beginRequest()
precondition(fourthRequest.resetSession && conversation.isCurrent(fourthRequest.id))
precondition(!conversation.isCurrent(thirdRequest.id))
conversation.clear()
precondition(!conversation.isCurrent(fourthRequest.id))
let afterClear = conversation.beginRequest()
precondition(!afterClear.resetSession && conversation.isCurrent(afterClear.id))

print(
  "PASS: wake boundary, persisted six-month recall, topic miss, app scope, age, dismissal, delete, "
    + "bounded in-session turns and stale request invalidation")
