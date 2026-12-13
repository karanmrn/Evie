# Evie · local 0.1 preview

Evie is a macOS menu-bar preview for saving and finding short decision notes. It also has optional app reminders, speech recognition, and local model answers. Apple Silicon · macOS 26+. This is a local preview, not a notarized distribution.

## Install and try it

Quit any previous Evie. Build locally with `bash ci/verify.sh && bash ci/package.sh`, open `.build/Evie.dmg`, drag Evie into Applications, and launch it. Evie opens in a centered window with a Dock icon. Use the waveform menu → Show Evie to bring it back. Closing the window is not the same as Stop all or Quit.

1. Choose Apple Intelligence if available. For LM Studio, start its local server on 127.0.0.1:1234, click Find LM Studio models, then select a model. This uses the native v1 API with `store: false`. Model loading can take time. Use only trusted local models; server logs are outside Evie’s control. Alternatively start a trusted local Ollama server with a downloaded model, click Find Ollama models and select it. Use Speaking speed to adjust the voice rate from 0.5× to 1.5×. Preview plays a sample even if Speak is off. Reset returns to 1×. Evie remembers the setting. Click Done. Reopen settings with the sliders at top right.
2. Type `checkpoint Atlas: test offline sync next` and press Return. Restart, type `resume Atlas` and see up to three dated checkpoints. No AI required. Voice saves are drafts; private resume requires typing.
3. Click the viewfinder on the left of the text field to read a screen region. This stops listening, speech and reminders. Drag over text, then reopen the panel. Review the OCR excerpt (first 3,000 characters) before clicking Explain, or discard it. May require Screen Recording permission. Capture uses a temporary image with best-effort cleanup, not continuous screen access. Avoid sensitive content.

See [research notes](RESEARCH.md) for prior art and licenses.

## Developer setup

Requirements: Apple Silicon, macOS 26 or later, and Xcode or Command Line Tools with Swift and the macOS 26 SDK or later. Select the developer tools with `xcode-select` if needed. From the repository root:

```sh
make test                                      # Core tests with temporary synthetic data
xcrun swift-format lint --strict *.swift Tests/*.swift
make build                                     # Builds .build/Evie.app
```

The build compiles for arm64 and applies a local ad-hoc signature. Quit any existing Evie instance before rebuilding; permissions may reset after a rebuild. `make run` builds and opens the app; to reopen an existing build without rebuilding, run `open .build/Evie.app`. CI also checks `Info.plist` with `plutil -lint Info.plist` and verifies the signature with `codesign --verify --strict .build/Evie.app`.

## Privacy-first quick start

Type `voices` in chat to list installed English system voices and their locales (excluding Personal Voice). Type `voice Daniel` if listed, or include the locale as shown, e.g. `voice Daniel (en-GB)`. Evie remembers the choice on this Mac for replies, acknowledgements and Settings → Preview. Type `voice default` to reset. The default prefers Samantha (US English) and also applies if the chosen voice is unavailable. These commands only work when typed, not in speech, dictated drafts or screen excerpts.

Use synthetic examples only in this preview. Start with typing; do not enable the microphone or app reminders unless you want those features.

1. Run `make run` and use the Evie window. Type `remember Atlas uses SQLite because search must work offline` and press Return. This path does not require a microphone, account, or model.
2. Quit using Evie's Quit button, reopen with `open .build/Evie.app`, and type `recall Atlas` or `What did we decide about Atlas?`. Results are dated original notes, newest first. Use Show notes to browse, click a date to open its Markdown file in the default handler, or use Delete and confirm to remove a note.
3. Use Stop all to cancel the current local model request, silence speech, and turn off listening and app reminders. Quit exits the process.

Notes are plaintext in `~/Library/Application Support/Evie/Notes/`, outside the repository. Keep generated headers intact. Delete removes the local note permanently; there is no backup or cross-device deletion. Other users of the same unlocked session are not prevented from accessing the notes.

Type `evie help` in either composer for a local command guide.

## Review a memory change

In either composer, try **Ada owns Atlas.**, **Atlas’s priority is reliability.**, **Change Atlas’s status to ready** or **Let's focus on voice recognition for Evie.** Evie shows a local review card with the proposed value and any current value. Use **Save on Mac** to append a revision or **Discard**. Sending something else cancels the proposal. If the saved value changes before confirmation, start over. Expanding quick chat preserves the card; dismissing it cancels.

A recognized spoken update stops listening and puts the transcript in the composer. Check the text and press Send to open the review; this does **not** save the fact. Regular Dictate drafts cannot update facts. Type **Who owns Atlas?** or **What's Atlas’s priority?** for local lookup. No spoken readback.

These are narrow, English phrase patterns, not general understanding. Use an explicit subject and one field: owner, status, deadline or priority. These patterns are reserved for local memory, even for a missing fact. Other wording can go to the selected model as ordinary chat. Use the explicit commands below for sensitive updates. Plaintext notes are not a secrets vault.

## Typed local facts

- `set fact Project / owner = Ada` saves a dated revision. Use `set fact Ada / project = Project` for the reverse relationship; links are explicit, not inferred.
- `fact Project / owner` shows the latest surviving value. Keys ignore case and extra spaces.
- `facts about Project` lists the latest surviving value for each field of that exact subject. This phrase is reserved for local lookup; use “Tell me about …” for a model question.
- `fact history Project / owner` shows dated revisions newest first. Delete individual revisions in Notes; removing the latest restores the previous value.

Type these commands directly, not through voice, dictation or screen input. They bypass chat, model requests and spoken replies. Revisions are plaintext Markdown notes marked `Typed fact:` with a sequence number. They remain visible in Notes and exact searches, but are excluded from suggestions, related search and Ask notes. Do not store passwords or other secrets.

## Voice preparation

After you start Talk with spoken replies enabled and local speech access succeeds, Evie prepares the speech engine once per app process. It renders the fixed word “Ready” into discarded buffers, not the speaker. It uses no microphone samples or personal text. This does not run when starting Dictate or starting with spoken replies muted.

## Question timing

In **Ask now** and armed follow-ups, a partial question of at least five words can settle after 525 ms without transcription changes if the mic also measured speech ending and at least 500 ms of quiet. Short phrases, suspected unfinished endings, ordinary wake listening and sustained noise keep the longer timing. A final Apple result can still end a turn immediately. If you pause mid-sentence, set **Extra end-of-speech pause** above zero to disable this shortcut and extend the usual timer. Dictate still waits for review.

## Local calculations

Self-contained arithmetic such as `What is 47 plus 36?`, proposed answers like `Grade the claim: 15 + 17 = 31`, and 24-hour clock sums like `14:35 plus 50 minutes` can be answered without waking the selected language model. This also works offline. Clock sums wrap at midnight; they do not schedule anything. The calculator accepts digits and a limited English grammar, not general word problems, dates or time zones. Unsupported questions still go to the selected model and can be wrong. Screen excerpts never trigger this shortcut.

## Quiet desktop companion

Select the cursor icon in the header or **Show cursor companion** from the menu bar. A small star stays near your pointer across displays and Spaces. Click it to type in a small, quiet panel near the pointer. Return sends and expands the panel for the reply. Use the diagonal arrows to continue in the full window with the same draft, model, conversation and saved-chat setting. Escape, closing or clicking away dismisses the panel and cancels its unfinished reply, not an expanded one. Unsent text stays in the shared composer. Opening turns off the microphone and spoken replies. When another task or review needs attention, the star brings the main window forward instead. Right-click or Control-click the star to hide it. **Stop all** disables it too. This is a session switch, off by default. It uses pointer coordinates, not a recording of your desktop. It neither reads other apps nor asks a model what you are doing.

For help with visible text, use the viewfinder in the composer to select a region. Review the recognized text before sending. Checkpoint and Resume shortcuts are in **…**. See [Clicky source and product observations](research/voice/clicky-presence.md).

## Ask about one image

With an LM Studio model selected, choose the **photo** icon from quick chat or the main composer. This is different from the **viewfinder**, which extracts editable text locally. For images, choose **Select region** and drag a rectangle. macOS may ask for Screen Recording permission. Escape cancels selection. Opening the review stops voice. The cursor companion hides during review.

Inspect the preview, including the full size view, and type a question or choose a suggested question. **Send image once** sends the displayed PNG and question to the named LM Studio model on 127.0.0.1:1234. It must advertise vision support. No retry, fallback, microphone, notes or conversation history. The selected model can misread details. Treat its answer as advice, not an action. Close to clear the answer. The local server can log or forward requests; cancelling cannot retract sent data.

The original region is captured to a private temporary directory with best-effort cleanup. Evie re-renders just pixels in sRGB, limited to 1,440 pixels on the longer edge and 4 MiB. It does not watch the screen in the background or save the image or answer to the chat archive. For a manual smoke test with only synthetic shapes and a loaded Gemma model, see `Tests/VisionProbe.swift`.

## Find in chat and in selected images

From the clock menu, choose **Find in chat** while idle with a typed LM Studio conversation open. Search covers only its last 30 completed pairs, including an explicitly reopened saved thread. It does not open other archives. Case-insensitive phrase matches appear newest first. For one to four words, local English word vectors (if available) can suggest up to five related turns using the first 1,200 characters per pair. Date words are literal. Queries are limited to 256 UTF-8 bytes, not saved or added to model context.

In **Ask about a region**, select a region yourself and enter text in **Find text locally** (128 UTF-8 bytes). On-device Vision highlights matching lines in the preview, including at full size. It cannot click or inspect another window. OCR may miss text. Highlights do not redact anything: **Send image once** sends the original prepared pixels and question without the search term or overlays. No model request is needed to find text.

## Control Centre

Use the sliders icon to open Models, Voice or Privacy. Choose a typed reply style or an installed English voice without a command. **Find LM Studio models** can point out the smallest loaded model reporting a positive file size at most half of physical memory. This is a snapshot from the local server, not a free-memory measurement, quality ranking or promise that loading will succeed. Evie never changes models based on that suggestion. Selecting a model manually stops active work.

## Typed response style

Type `style brief` for shorter answers, `style detailed` for fuller explanations, or `style natural` to restore the default. Type `style` to check the setting. Evie handles these commands locally, outside chat history, and remembers the choice on this Mac across launches and model changes.

The preference guides typed conversation with LM Studio, Ollama and Apple Foundation Models. Changing it starts a fresh Apple session. It does not change voice requests, reviewed dictation, screen or image questions, private note answers, or local tools such as calculations.

## LM Studio chat

Type a message with LM Studio selected. Typed answers can use more detail than spoken ones. Temporary threads keep up to 30 turns in memory; up to eight recent pairs (5,000 UTF-8 bytes including history labels, excluding your new question) are supplied as quoted context, not server-managed sessions. Evie reserves room for each pair, prioritizes the latest one, and marks omitted middles with […]. The model is asked to prefer later corrections. Excerpts can miss details; they do not change the saved conversation. See [continuity checks](Tests/Continuity.md). Large models or small context limits can still cause load delays or errors. Evie is not a mirror of LM Studio’s own history or sampling settings.

Use the clock menu → **Open saved chat** → **Open and save** to replace the temporary thread with this model’s saved one. This explicitly authorizes saving future completed typed turns, including local calculations, and reusing recent turns in later typed questions. One rolling thread per LM Studio model key is stored as **unencrypted JSON** inside a hidden `.chat-…` directory in the notes folder (30 pairs maximum, 1 MiB file cap). It is not indexed as Markdown. Other software with access to your files, including backups, can read it. The model server can log requests.

**New chat**, closing the window, changing models or **Stop all** ends the thread without removing the archive. Reopen it explicitly to continue. Use **Delete saved chat** to remove it. Your Markdown notes are separate. Speech, dictated drafts, note commands, Ask notes and selected screen text do not enter this archive or receive its history. A new temporary conversation does not overwrite the saved one.

## Calibrate voice

Choose **Settings → Calibrate voice**. Opening the sheet stops ordinary listening. Choose a phrase, press **Start test**, wait for the listening indicator, speak once and press **Finish**. Each test stops capture after six seconds at most and allows up to two more seconds for a final transcript. **Cancel test** discards the trial. No test runs automatically.

Try “Hey Evie” five times with **Prioritize “Hey Evie”** off and five times on in the same room. Compare the exact-match counts, then try “Hello Evie” and “Evie” before choosing a setting. The narrower Apple recognition hint may help with Siri substitutions but hurt bare-name recognition. **Question** checks a fixed dictation sentence without wake hints. A trial without a final transcript counts as a miss; cancelled trials do not count. This checks final words, not the timing of live wake detection or who is speaking.

Only the hint switch persists. Closing clears results; the app saves no audio, sends no questions and creates no voiceprint. The optional file replay in `Tests/DraftReplay.swift` checks that trials cannot become drafts or commands.

## Optional note suggestions

In Settings, enable **Suggest notes for typed questions this session**. For example, type `When does the Aurora migration begin?`. If at least two specific words overlap with a note, a **Related (N)** button replaces Notes. Open it to read up to three dated originals, or choose All notes to search normally. Only the count appears automatically. Suggestions never go to the model automatically. The original chat answer is independent of them.

This runs locally on a snapshot of the latest 250 notes, skipping oversized entries and some credential-like patterns (not a guarantee of secrecy). Refresh notes after external edits. It does not run for microphone turns, dictated drafts or screen excerpts. Closing the window, switching models or pressing Stop all turns it off.

### Connect updates across notes

Save `remember Aurora migration depends on [[Atlas auth]]` and later `remember [[Atlas auth]] passed on Friday`. With suggestions enabled, type `What changed for the Aurora migration?` with Notes closed. Open **Related** to see both records. To use them for a new answer, choose **Ask notes** and review them first.

Direct matches keep their slots. Remaining slots can include notes sharing an explicit double-bracket topic with a direct match, one step only. Rarer shared topics come first for selection, with newer records breaking ties. The list displays newest first. Use two or more space-separated words (letters, numbers or hyphens; case insensitive; up to 64 UTF-8 bytes). Only the first eight matching labels per note are considered. Labels are plain text, not files, actions or proof a fact is current. No relationship database is saved.

## Ask notes

Open **Notes** or **Related**, optionally filter the list, then choose **Ask notes**. The microphone stops. Enter a question (up to 512 UTF-8 bytes) and select 1–3 distinct notes of up to 2 KiB each. **Review** shows the destination, exact question and full dated notes. Expand **Show exact prompt** to see the instructions and JSON. **Send selected notes** authorizes this request only. Changed or deleted records require a new review. For manual questions, start here rather than sending your question through chat first.

The answer appears separately, never spoken, saved, or passed into the next conversation. Source numbers refer to the displayed notes, newest first. Evie checks citation format and range, not whether the model interpreted the evidence correctly. Check originals, especially for historical questions or conflicting dates. The selected local server can log or forward data and cancelling cannot retract an already sent request. Use only trusted servers. Close the sheet to discard the answer.

## Finding older notes

Try `recall yesterday`, `recall Atlas two days ago`, `recall last week`, or `recall Atlas last month`. Put dates last. These match local calendar periods, not rolling 24-hour windows. “Six months ago” still uses the approximate anniversary window.

Exact matches come first. In the open Notes view, **Possibly related** shows up to five suggestions using Apple's local English word vectors when available. For example, “car” may find “automobile”. This is approximate word matching, not factual verification. It looks at the first 1,200 characters of up to 250 recent notes in the requested period for queries of up to four meaningful terms. Suggestions are never sent to a model, spoken or used for reminders. No persistent vector database.

## Limitations

- Recall uses case-insensitive word matching, not semantic search. It is not a guarantee of relevance or current validity.
- App reminders are off at launch. If enabled, they use the active app's bundle identifier, not project or screen content. Select Link next save to associate a note; after 90 days, activating that app can show a quiet hint. At most one new hint is shown per hour per process. Evie checks the loaded note list before reading files again, and revalidates candidates before showing them. After adding or relinking notes outside Evie, choose **… → Refresh notes**. Don't suggest again writes a muted marker; Read here displays the note. Reminders do not capture your screen.
- **Checkpoint badges** are a separate session opt-in. Show the cursor companion, then turn on **App reminders** and **Show checkpoint badges by the cursor** in Settings. Activate the app, open Evie, select **Link next save**, and save a typed `checkpoint Atlas: retry offline sync`. On a later return from another external app, Evie waits three seconds and checks for the newest linked checkpoint (30 minutes to 30 days old, up to 2,048 UTF-8 bytes). This uses only the app ID, not a document or project match. No popup, notification, screen capture, sound or automatic model call.
- A small bookmark appears for up to one minute, sharing the hourly reminder limit. Click the star, then **Read here** to recheck and display the note locally. It does not enter chat history or model context. **Not now** snoozes that checkpoint for four hours; a second dismissal skips it until reminders restart. A newly saved checkpoint is still eligible. Closing a read card or ignoring a badge does not count. Feedback stays in memory as IDs and deadlines only. **Mute app** skips checkpoint badges for that app until reminders are restarted. Hiding the companion, disabling reminders or Stop all turns off badges. Edited or removed notes can leave a stale badge until review or expiry, but fail the read check.
- Optional voice requires Speech and Microphone permission and available US English on-device recognition. While enabled it transcribes ambient speech locally; it is not a dedicated wake-word detector or speaker authentication. Click **Talk to Evie** to start local listening, or **Dictate** directly from the home screen to create a draft. **Mic off** stops listening. The **Speak replies** switch controls playback, not microphone access. Open the **…** menu beside it for Check wake and hands-free follow-ups while listening. Speak defaults on for voice activation unless explicitly turned off. Say “Hey Evie” alone for a spoken acknowledgement, then ask a question after it finishes. The waveform reflects microphone and playback levels. Settings and Check wake show the Mac’s default input. **Sound settings** stops active listening before opening macOS Sound; choose Input there and explicitly restart voice. If the waveform stays flat, check the selected device and its input level. With the mic active, **Check wake** shows a temporary local recognition preview for 12 seconds without submitting questions. During that check only, Apple SoundAnalysis reports speech in recent audio windows alongside the transcript. The label can lag behind a phrase; it never activates Evie, identifies a speaker, or blocks recognition. End the check before asking a question. If Check wake reports Siri, Evie ignores the address and focuses subsequent wake requests on “Hey Evie” until mute. “Hello Evie” is also accepted. **Dictate** records one local turn into an editable draft (up to 30 seconds). Use **Finish** to stop, review and edit the text, then press Send. No wake phrase is required and nothing sends automatically. Mute, Stop all, closing the panel or entering settings during dictation cancels the recording. **Ask now** skips the wake phrase for one request and sends it automatically. While answering, **Stop reply** (⌘K in the Evie window) stops generation and playback, leaves the mic off, and preserves unsent text. When voice is enabled and no draft is pending, **Ask instead** interrupts and listens for a new question for seven seconds. The microphone stays paused during playback; speaking over Evie alone will not interrupt her. With Speak on, complete sentences can play before the full answer is available, so revisions cannot retract words already heard. Enable **Listen for 7 seconds after spoken answers** for hands-free follow-ups. In this window nearby speech can be sent to the selected local model without a wake phrase. Mic off or Stop all clears this option. Settings → Extra end-of-speech pause adds up to 1.5 seconds to partial-result settling; sustained microphone energy can extend an addressed partial turn by up to another 400 ms. Final recognition results still commit immediately. See [the experimental keyword baseline](Experiments/Wake/README.md) and run `bash Tests/noisy-wake.sh` on macOS with FFmpeg for synthetic recognition checks. Confirm Speak is enabled for audio. Say “Hey Evie, recall Atlas” in a fresh utterance, or say “Evie” then speak within seven seconds. Open the panel and use Show notes for spoken recall results. Spoken saves are drafts requiring explicit confirmation. Recognition can mishear, miss speech during restarts, or stop on errors; check its status and type instead if unavailable. There is no automatic audio archive.
- Apple Foundation Models supports bounded typed follow-ups when available. LM Studio typed context is described above. Ollama (127.0.0.1:11434) can reuse the previous typed model exchange for up to three minutes (600 question characters, 900 answer characters). Stop all or change models to clear it. The optional spoken follow-up window can use the previous spoken exchange after playback; nearby speakers may hear or elicit that context. Typed history is not passed to voice. Sending a reviewed dictation starts a standalone answer; it resets the short-lived Apple or Ollama typed context and leaves LM Studio threads untouched. Screen explanations do not use or enter this context. Evie filters known cloud models but cannot control server-side forwarding or logs. Models receive prompts, approved OCR text, approved image regions or explicitly reviewed notes, not automatic vault access. Use Stop all before switching speakers or sharing your Mac. Optional spoken answers pause listening rather than providing full duplex. There is no cloud connector, unattended action, or remote worker in this preview.

## Manual launch smoke tests

These require a person at a Mac; the automated Core tests do not launch the app or verify its UI. Use synthetic notes, and leave the microphone disabled for the basic checks.

1. Quit any existing instance, run `make run`, and confirm the Evie window opens setup on first use. With one copy running, run `swift ci/visible.swift` to check window geometry on the main display. Click Done and check for **Mic off** and app reminders off.
2. Save the synthetic Atlas note from the quick start. Confirm **Saved on this Mac.** Quit, reopen the built app, and recall Atlas. Confirm the original text appears; type `recall bananas` and confirm no match.
3. Use Hide notes and Show notes, then delete the synthetic note and confirm deletion. Quit and reopen; confirm the note no longer appears. Check that Stop all returns the panel to its paused state and turns off app reminders.
4. Optional reminder check: enable app reminders, activate an app, confirm its identifier in Evie and select Link next save. Save a synthetic note. Backdate only that test note's ISO timestamp by six months, use Refresh, then reactivate the app and check the hint. Choose Don't suggest again, restart, re-enable reminders and verify the hint stays dismissed. Never change system time.
5. Optional voice and model checks: separately test denied permissions and unavailable on-device speech, a podcast saying Evie, wake after unrelated speech, repeated 45-second renewals, wake-only delay, self-echo, stop during speech, permission changes and sleep/wake. Check Apple Intelligence on and off and verify menu icon and hint visibility on real screens. These scenarios remain interactive checks, not guarantees of reliability.
