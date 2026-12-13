# Local model checks

Run one **trusted installed** model at a time. Start LM Studio locally for non-Apple runs. Use an empty temporary output directory. This executable uses the app's Companion and provider implementations with a disposable vault, private preferences suite, no audio, no screen capture and fixed synthetic prompts. Do not substitute personal data. LM Studio controls its own logs and model loading.

```sh
out=$(mktemp -d)
swiftc -O -D COMPANION_TEST -target arm64-apple-macos26.0 *.swift Tests/ModelMatrix.swift -o "$out/matrix"
"$out/matrix" apple > "$out/apple.jsonl"
"$out/matrix" google/gemma-4-e4b > "$out/gemma.jsonl"
python3 Tests/score_matrix.py "$out"/*.jsonl
```

Replace the model key and output filename for other models. Scorer rejects incomplete files. Each of three rounds runs ten prompts including an answer verification, a correction, an unknown fact, time arithmetic, extraction, a capability question, a rewrite and a two-turn fictional lighthouse exchange. All other prompts start fresh. Short targets ignore case and trailing periods/exclamation marks. Rewrite checks day and time only, not tone or fidelity beyond those facts. Exact repeatability compares raw output. Timing is wall time to first nonblank reply publication and final task completion, not voice or display latency. Keep raw JSONL outside Git.

The default bypasses Evie’s calculator so scores still describe the provider. Add `--routed` to measure the app including deterministic answers (reported separately as “Evie + model”). Do not compare those scores as if they were raw model outputs.

## Selected-note checks

Build `swiftc -O -target arm64-apple-macos26.0 Core.swift Grounding.swift LMStudio.swift Ollama.swift Tests/GroundedMatrix.swift -o /tmp/evie-grounded`. From the repo root run `/tmp/evie-grounded apple` or pass a trusted LM Studio key in place of apple. Only use the synthetic fixture. Three rounds of eight prompts measure required facts, forbidden strings, expected source numbers and explicit abstention. The tests do not prove factual support, robust instruction isolation or general intelligence.

On one Mac, initial Apple and Gemma 4 E4B scores were 18/24 and 15/24. After clarifying effective dates, brevity and abstention, the same cases scored 24/24 and 23/24. Gemma missed one abstention check. This is an in-sample development comparison: correct answers with extra context can fail strict checks.

## Regression checks and voice timings

Compare two matching suites with `python3 -B Tests/compare_matrix.py baseline.jsonl candidate.jsonl`. Use the same provider and settings to measure a code change, or different providers for a head-to-head comparison. Do not mix provider-only and routed files. The comparator requires route-aware results. It exits 2 for invalid input, 1 for regressions, 0 otherwise. By default any previously correct trial that fails or previously stable task that varies triggers review, even if overall accuracy improves. Variation is a reason to investigate, not proof of a code bug. Use `--help` for thresholds, including optional first and total text p50/p95 limits. Local CI runs the comparator fixtures only, never provider requests.

`bash Tests/voice-latency.sh` generates one synthetic question with Samantha, feeds on-device English recognition at real-time speed in the armed state, and renders the response silently. The default backend is a fixture. To measure a trusted running local server instead, append `--lm-studio google/gemma-4-e4b`. Output times are cumulative milliseconds from the final clip frame (including any trailing silence) to the recognition decision, first visible text and first synthesized buffer. Check `transcript_matches` before interpreting a latency sample. A mismatched recognition can produce fast audio for the wrong question. This does not test the wake word, physical microphone, actual speaker latency or room noise. Each invocation launches a fresh process; it does not measure a warmed conversation.

## Extended run (336 additional turns)

Append `--extended` to the runner invocation for 28 prompts × three rounds per model. Use the same scorer. The additional tasks have constrained outputs. Spaces around commas in the sorting task are immaterial (we corrected this after inspecting failures: strict byte matching scored the two Qwens 80 and 77). Invalid JSONL, missing task-round pairs, duplicate trials and mixed model names are errors.

One Mac, synthetic inputs, local providers, Dec 13 2026. Checks passed out of 84; exact answer stability across all three rounds out of 28; median first visible text:

- Qwen 3.6 35B A3B: 83, 26, 123 ms. Missed a vowel count.
- Qwen 3.8 27B: 80, 24, 388.5 ms. Missed two vowel counts, a deduction and a false-claim grade.
- Gemma 4 E4B: 78, 22, 82.5 ms. Graded 15 + 17 = 31 as correct twice.
- Apple: 69, 23, 303 ms. Consistently wrong on time addition and sometimes rejected 9 × 8 = 72.

These are small output checks, not a general model ranking. A stable response can still be false; do not rely on an LLM judge for arithmetic. Short outputs often arrive in a single chunk. The providers ran under varying load; do not interpret these times as controlled performance comparisons.

## One Mac, baseline and revised (240 total turns)

All four scored 27/30 before the bounded follow-up change. Apple got the meeting time wrong; all three LM Studio models lost the invented name on every follow-up. After:

- Apple Intelligence: 27/30; identical on 9/10 repeated prompts; median first/total 311/311 ms. Answered 16:25 instead of 15:25 three times.
- Gemma 4 E4B: 29/30; identical on 6/10; 94/94 ms. Once returned $73 instead of digits alone.
- Qwen 3.6 35B A3B: 30/30; identical on 9/10; 125/125 ms.
- Qwen 3.8 27B: 30/30; identical on 9/10; 228/373 ms.

Every model returned ZELNOR on all three revised follow-ups. LM Studio loads used a 4096 context and one parallel slot. These compare app paths including provider-specific instructions and default sampling. No seed control; loading order and concurrent local work differ. Small synthetic tests are regression signals, not general model rankings or evidence of speedups. A consistent answer can be consistently wrong.

Run `Tests/soak.sh` separately for offline state churn, cancellation and memory checks with fake providers.
