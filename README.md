# Evie · local 0.1 preview

Pick up a decision you made months ago. Apple Silicon, macOS 26+, Xcode command line tools with Swift and macOS 26 SDK or later. From this directory run `make test` then `make run`. Quit an existing instance before rebuilding. Local ad-hoc signature only; permissions may reset after rebuild. No installer or public release.

1. Open Evie in the menu bar. Type `remember Atlas uses SQLite because search must work offline` and press Return. No microphone, account or model required.
2. Quit, reopen with `open .build/Evie.app`, and ask `What did we decide about Atlas?` or `recall Atlas`. Dated results are original notes, newest first. Search is word-based, not semantic. Show notes to browse; dates open Markdown in your default handler. Use Delete to remove a local file permanently. There is no backup or cross-device deletion.
3. For app reminders, enable the toggle, activate an app and check its identifier in Evie. Select Link next save before saving. After 90 days an activation can cause a quiet menu hint. Read here shows the text; Don't suggest again creates a muted marker. This is app-level, not project matching or proof that the decision is still valid. At most one new hint per hour per process. No screen capture. Reminders reset to off at launch.
4. Optional: enable mic and grant Speech and Microphone access. Requires US English on-device recognition. Say “Hey Evie, recall Atlas” in a fresh utterance, or say “Evie” then speak within seven seconds. Open the panel for results; voice recall requires Show notes. Voice saves are drafts awaiting explicit confirmation. This transcribes ambient speech locally while enabled, not a dedicated wake-word detector. It can mishear, miss speech during recognition restarts or stop on errors. Check status; type instead if unavailable. Never use as speaker authentication.
5. Other questions go to Apple's on-device Foundation Models when available. Each question stands alone. The model receives no vault or screen context. Optional spoken answers pause listening, not full duplex. Stop all cancels the local request, silences speech, turns off listening and app awareness. Quit exits the process.

Local notes are **plaintext** under `~/Library/Application Support/Evie/Notes/`, not in Git. Use synthetic examples only in this preview. Keep generated headers intact. No automatic audio archive, cloud connector, unattended actions or remote worker. No protection from other users of the same unlocked session.

## Interactive checks still needed

Test mic denial and local speech model unavailability, a podcast saying Evie, wake after unrelated speech, repeated 45-second renewals, wake-only delay, self-echo, stop during speech, permission changes and sleep/wake. Verify menu icon and hint visibility on real screens. Test Apple Intelligence on/off. With synthetic data only, backdate a linked test note's ISO timestamp by six months, Refresh, reactivate that app and dismiss the hint. Restart and verify it stays dismissed. Never change system time.

See PLAN.md and research/ for evidence, scope and proposed acceptance tests.