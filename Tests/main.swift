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
// Exact calendar periods include their start and exclude their end.
func checkPeriod(_ query: String, now: Date, start: Date, end: Date, calendar: Calendar) {
  let dates = [start.addingTimeInterval(-1), start, end.addingTimeInterval(-1), end]
  let samples = dates.map { Note(id: UUID(), date: $0, app: nil, text: "Atlas decision") }
  precondition(
    search(query, samples, now: now, calendar: calendar).map(\.id)
      == [samples[2].id, samples[1].id], query)
}
let march = calendar.date(from: DateComponents(year: 2024, month: 3, day: 1, hour: 12))!
let leapDay = calendar.date(from: DateComponents(year: 2024, month: 2, day: 29))!
let marchStart = calendar.startOfDay(for: march)
checkPeriod(
  "recall Atlas yesterday", now: march, start: leapDay, end: marchStart, calendar: calendar)
checkPeriod(
  "recall Atlas today", now: march, start: marchStart,
  end: calendar.date(byAdding: .day, value: 1, to: marchStart)!, calendar: calendar)
checkPeriod(
  "recall Atlas 1 day ago", now: march, start: leapDay, end: marchStart, calendar: calendar)
checkPeriod(
  "recall Atlas one day ago", now: march, start: leapDay, end: marchStart, calendar: calendar)
checkPeriod(
  "recall Atlas 0 days ago", now: march, start: marchStart,
  end: calendar.date(byAdding: .day, value: 1, to: marchStart)!, calendar: calendar)
checkPeriod(
  "recall Atlas last month", now: march,
  start: calendar.date(from: DateComponents(year: 2024, month: 2, day: 1))!,
  end: marchStart, calendar: calendar)
var localCalendar = calendar
localCalendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
localCalendar.firstWeekday = 2
localCalendar.minimumDaysInFirstWeek = 4
let afterDST = localCalendar.date(from: DateComponents(year: 2024, month: 3, day: 11, hour: 12))!
let dstDay = localCalendar.date(from: DateComponents(year: 2024, month: 3, day: 10))!
let afterDSTStart = localCalendar.startOfDay(for: afterDST)
checkPeriod(
  "recall Atlas yesterday", now: afterDST, start: dstDay, end: afterDSTStart,
  calendar: localCalendar)
checkPeriod(
  "recall Atlas two days ago", now: afterDST,
  start: localCalendar.date(byAdding: .day, value: -1, to: dstDay)!, end: dstDay,
  calendar: localCalendar)
checkPeriod(
  "recall Atlas last week", now: afterDST,
  start: localCalendar.date(from: DateComponents(year: 2024, month: 3, day: 4))!,
  end: afterDSTStart, calendar: localCalendar)
let january = calendar.date(from: DateComponents(year: 2025, month: 1, day: 1, hour: 12))!
checkPeriod(
  "recall Atlas last month", now: january,
  start: calendar.date(from: DateComponents(year: 2024, month: 12, day: 1))!,
  end: calendar.startOfDay(for: january), calendar: calendar)
let sunday = calendar.date(from: DateComponents(year: 2024, month: 3, day: 10, hour: 12))!
var sundayCalendar = calendar
sundayCalendar.firstWeekday = 1
checkPeriod(
  "recall Atlas last week", now: sunday,
  start: calendar.date(from: DateComponents(year: 2024, month: 3, day: 3))!,
  end: calendar.startOfDay(for: sunday), calendar: sundayCalendar)
let parsedYesterday = parseRecallQuery("Recall Atlas YESTERDAY?", now: march, calendar: calendar)!
precondition(parsedYesterday.terms == ["atlas"])
precondition(parsedYesterday.window == leapDay..<marchStart)
precondition(parseRecallQuery("recall today", now: march, calendar: calendar)!.terms.isEmpty)
precondition(parseRecallQuery("recall Atlas", now: march, calendar: calendar)!.window == nil)
precondition(parseRecallQuery("Atlas many days ago", now: march, calendar: calendar) == nil)
precondition(
  parseRecallQuery(
    "Atlas 999999999999999999999 days ago", now: march,
    calendar: calendar) == nil)
precondition(parseRecallQuery("Atlas zero months ago", now: march, calendar: calendar) == nil)
precondition(parseRecallQuery("Atlas 1201 months ago", now: march, calendar: calendar) == nil)
for modifier in ["around", "roughly", "approximately"] {
  precondition(recall("Atlas \(modifier) six months ago") == [revision.id, original.id])
}
precondition(
  search("recall yesterday", history, now: august, calendar: calendar).map(\.id)
    == [correction.id])
precondition(search("recall Orion yesterday", history, now: august, calendar: calendar).isEmpty)
print("PASS: exact calendar recall, DST, leap-day boundaries and existing month recall")
let relatedSamples = ["car", "automobile", "motor", "garden", "automobile"].enumerated().map {
  i, word in
  Note(id: UUID(), date: i == 4 ? marchStart : leapDay, app: nil, text: word)
}
let matches = relatedNotes("recall car yesterday", relatedSamples, now: march, calendar: calendar) {
  a, b in
  b == "automobile" ? 0.85 : b == "motor" ? 0.92 : 1.14
}
precondition(matches == [relatedSamples[1].id, relatedSamples[2].id])
precondition(relatedNotes("car 42", relatedSamples) { _, _ in 0.8 }.isEmpty)
precondition(relatedNotes("yesterday", relatedSamples) { _, _ in 0.8 }.isEmpty)
precondition(relatedNotes("car", relatedSamples) { _, _ in .infinity }.isEmpty)
print("PASS: dated related results exclude exact matches, numbers and distant words")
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
for revision in ["Hey—Siri, play music", "Hey – Siri", "Hey… Siri"] {
  let match = wakeCommand([revision, "Hey Evie"], previousGreeting: true)
  precondition(match == nil)
  precondition(voiceTurn(revision, match: match, armed: true) == nil, revision)
}
precondition(voiceTurn("How does Siri work?", match: nil, armed: true) == "How does Siri work?")
precondition(!addressedToSiri("Hey—Sirius"))
precondition(voiceTurn("hey Evie", match: "", armed: true) == "")
precondition(voiceTurn("Read the words Hey Siri", match: nil, armed: false) == nil)
precondition(address("Hey, Eevee!") == "")
precondition(address("OK Evie") == "")
precondition(address("Hey E.V.!") == "")
precondition(address("Hey, EV what time is it") == "what time is it")
precondition(address("EV charger") == nil && address("Hey Harvey") == nil)
for phrase in [
  "Hey EV chargers are expensive", "Hey, EV charging takes time",
  "Okay E.V. batteries last years", "Hello EV sales are up",
] {
  precondition(wakeCommand([phrase, "Hey Evie"]) == nil, phrase)
}
for greeting in ["Hey—Evie", "Hey… Evie", "Hello – Evie", "Okay,  Evie"] {
  precondition(address(greeting) == "")
  precondition(address(greeting + ", how are you?") == "how are you?")
}
precondition(address("Hey—Eva") == nil && address("Hey—EV") == nil)
precondition(address("Hey Evie, EV chargers are expensive") == "EV chargers are expensive")
precondition(address("Hey EV what is a battery?") == "what is a battery?")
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
