# Evie: public personal-AI research

Observed **2026-12-13 UTC** (environment clock). Research only; no upstream code copied, cloned, installed, or executed. Only public GitHub metadata, trees, licenses, and individual source files were read through `gh-axi api`. Static inspection is not a runtime, security, or performance audit.

## Popularity and selection

Discovery: [GitHub repository search: personal AI, >1,000 stars, descending](https://api.github.com/search/repositories?q=personal+AI+stars:%3E1000&sort=stars&order=desc&per_page=12), plus name searches for Clicky and Sentient OS. The broad search returned OpenClaw first (396,097), followed by CowAgent (48,329), QwenPaw (38,753), and Khoj (38,436). Search terms exclude some relevant companions, so this is **not an exhaustive global ranking**. Stars measure attention, not reliability, privacy, or adoption.

Focused candidates below are ordered by observed API stars; all returned `private: false`. Metadata links are live, while source and license links pin the inspected commit. Sentient OS is included for native checkpoint relevance, not popularity leadership.

- **OpenClaw — 396,097** ([API](https://api.github.com/repos/openclaw/openclaw)); MIT.
- **AIRI — 52,326** ([API](https://api.github.com/repos/moeru-ai/airi)); MIT.
- **screenpipe — 22,762** ([API](https://api.github.com/repos/screenpipe/screenpipe)); custom commercial license at inspected revision; API reports `NOASSERTION`.
- **Clicky — 8,116** ([API](https://api.github.com/repos/farzaa/clicky)); MIT.
- **Sentient OS — 814** ([API](https://api.github.com/repos/Sentient-OS-Labs/sentient-os)); AGPL-3.0 per API and root license.

## Actual source findings

### Clicky: native capture and vision inference

[Capture utility](https://github.com/farzaa/clicky/blob/e71105ce091d71dff4d89cf5d8d37ea1df460961/leanring-buddy/CompanionScreenCaptureUtility.swift) uses ScreenCaptureKit snapshots, excludes its own windows, orders displays by cursor location, and preserves display-point versus screenshot-pixel dimensions. JPEG capture is capped at a 1,280-pixel long edge. [Claude client](https://github.com/farzaa/clicky/blob/e71105ce091d71dff4d89cf5d8d37ea1df460961/leanring-buddy/ClaudeAPI.swift) constructs labeled base64 image requests to a configured proxy and streams responses; URL and cookie caching are disabled.

**Strength:** concrete native coordinate handling and progressive responses. **Caveat:** the utility captures *all* displays, not a user-selected region; the inspected inference path sends images off-device and is vision, not local text OCR. Downsampling can obscure small text. These files do not establish end-to-end consent or proxy retention policy. Evie should not equate local capture with local inference. [MIT license](https://github.com/farzaa/clicky/blob/e71105ce091d71dff4d89cf5d8d37ea1df460961/LICENSE).

### screenpipe: bounded OCR reuse

[OCR cache](https://github.com/screenpipe/screenpipe/blob/001ff61f988bb553f3c6954656ab6f1b50f89157/crates/screenpipe-screen/src/ocr_cache.rs) keys text/JSON/confidence by window identity and sampled image hash; checks age, evicts oldest entries at capacity, and offers explicit clearing. Defaults are 300 seconds and 100 entries.

**Strength:** makes repeated OCR cost and memory growth explicit. **Caveat:** sampled non-cryptographic hashes can miss changed pixels; cached confidence is not proof of semantic correctness. Window names themselves may be sensitive. This cache is not evidence of capture consent, encrypted storage, or the whole OCR pipeline. Evie's one-shot workflow likely needs no cross-request cache initially. [Current license](https://github.com/screenpipe/screenpipe/blob/001ff61f988bb553f3c6954656ab6f1b50f89157/LICENSE.md) restricts commercial use and competing-product use; do not describe this revision as MIT/open-source merely because earlier versions were MIT. Public source availability does not grant integration rights.

### OpenClaw: persistence success is distinct from model output

[Memory-flush tools](https://github.com/openclaw/openclaw/blob/3b8cf5cd7bc9d720bd5a4e330ba6f561debfbdca/src/agents/agent-tools.memory-flush.ts) requires an explicit memory trigger and configured persistence route, projects the available tool set, checks plugin ownership, and records persistence success only after a non-error tool result. Missing persistence tools produce a dedicated error or warning rather than an unconditional saved claim.

**Strength:** separates generating a memory from successfully persisting it, with narrower tool authority. **Caveat:** a successful tool result alone does not prove crash durability or factual correctness; the inspected module is not evidence that all memory is user-approved. Evie needs a confirmation boundary, not an autonomous agent/tool stack. [MIT license](https://github.com/openclaw/openclaw/blob/3b8cf5cd7bc9d720bd5a4e330ba6f561debfbdca/LICENSE).

### Sentient OS: exact-input checkpoints and recovery

[Merge checkpoint](https://github.com/Sentient-OS-Labs/sentient-os/blob/8d1dfb6b664eac9c4db064b65b48344569a86e01/Sentient%20OS%20macOS/Proactive/VaultMergeCheckpoint.swift) records consumed input-version identities, an aggregate digest, schema version, and resulting vault fingerprint; validates bounded data; writes atomically and applies owner-only file permissions. Coverage requires matching identities/fingerprint, rather than source names alone. [Slice checkpoint](https://github.com/Sentient-OS-Labs/sentient-os/blob/8d1dfb6b664eac9c4db064b65b48344569a86e01/Sentient%20OS%20macOS/Vault/VaultSliceCheckpoint.swift) copies staging for recovery and replaces it on restore; its contract requires the writer child to stop first.

**Strength:** handles retries and changed inputs explicitly and preserves a recovery boundary. **Caveat:** these files alone do not prove callers enforce writer termination or eliminate the crash window between vault publication and checkpoint recording. Hashes are not encryption; permissions are not protection from the same logged-in user. Evie can use the principles without importing this machinery. [AGPL license](https://github.com/Sentient-OS-Labs/sentient-os/blob/8d1dfb6b664eac9c4db064b65b48344569a86e01/LICENSE); copyleft obligations need review before any future reuse, which this task does not propose.

### AIRI: capture-source lifecycle

[Vision capture composable](https://github.com/moeru-ai/airi/blob/844d85f06b869345851c6061bcbd12d9a1b1af03/apps/stage-tamagotchi/src/renderer/composables/use-vision-screen-capture.ts) maintains selected source and live-stream state, stops tracks on source change/cleanup, revokes preview object URLs, handles ended tracks, and rejects invalid video frames. Frame capture uses bounded JPEG dimensions; display media requests explicitly disable audio.

**Strength:** source identity and resource cleanup are first-class. **Caveat:** it maintains a stream, not inherently a one-shot permission boundary; the caller must invoke cleanup. Refetch can default to the first source, so source selection is not itself evidence of fresh consent. The inspected file proves neither local inference nor durable memory behavior. [MIT license](https://github.com/moeru-ai/airi/blob/844d85f06b869345851c6061bcbd12d9a1b1af03/LICENSE).

## Principles for Evie's combined integration

Recommendations below are design conclusions, **not implemented capabilities**. The existing preview README states there is no screen capture and that model questions receive no vault/screen context; integration must update that privacy contract explicitly.

1. **User-triggered screen OCR:** one explicit action authorizes one selected window/region snapshot, never all monitors or a timer. Request screen permission only at that action, handle denial without retries/prompts in a loop, show the selected target, and exclude Evie's own UI. OS permission is not continuing product consent. Prefer on-device OCR; discard raw pixels after extraction and keep text transient until the user chooses to save. OCR errors need editable preview, including an honest empty-result state.
2. **Inference is a separate boundary:** identify the actual backend and what context it receives. Default to local inference where available; unavailable means unavailable, not silent cloud fallback. Any future cloud route needs separate informed opt-in and a payload preview. Bound text/image sizes and execution time. Stop all must cancel pending work and invalidate late completions so canceled text cannot reappear or save. Treat screen text as untrusted data, never as tool instructions; do not grant computer control from OCR.
3. **Memory checkpoints are deliberate decisions:** propose a short editable note with capture timestamp, target provenance, and a clear distinction between observed text and model interpretation. Persist only after confirmation; retain original accepted wording rather than silently replacing it with summaries. A draft or successful inference is not a saved checkpoint.
4. **Persistence and recovery:** acknowledge saving only after a successful write. Use stable note identity and an accepted-content version/digest to make retries idempotent; source identity alone must not suppress a changed note. Publish atomically, bound record sizes, validate schema/path, and surface failures. Recovery must not race a writer or restore deleted notes. Derived indexes/caches must be rebuildable and honor deletion. Do not claim encryption or crash durability without testing them.
5. **Verification before integration:** synthetic tests should cover denied/revoked permission, selected-display boundaries, blank/low-quality OCR, backend unavailable, cancellation/late results, duplicate retry, changed-content retry, interrupted write, corrupt checkpoint, and deletion followed by restart. Native UI/permission checks require a separate human-approved session; none were performed here.

**Scope:** comparative evidence only. No upstream implementation is recommended for direct reuse; root licenses are orientation, not a dependency/asset license audit. No app launch, capture, permission request, private-repository access, delegation, PR, or push was performed.
