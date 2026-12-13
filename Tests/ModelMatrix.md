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

## One Mac, baseline and revised (240 total turns)

All four scored 27/30 before the bounded follow-up change. Apple got the meeting time wrong; all three LM Studio models lost the invented name on every follow-up. After:

- Apple Intelligence: 27/30; identical on 9/10 repeated prompts; median first/total 311/311 ms. Answered 16:25 instead of 15:25 three times.
- Gemma 4 E4B: 29/30; identical on 6/10; 94/94 ms. Once returned $73 instead of digits alone.
- Qwen 3.6 35B A3B: 30/30; identical on 9/10; 125/125 ms.
- Qwen 3.8 27B: 30/30; identical on 9/10; 228/373 ms.

Every model returned ZELNOR on all three revised follow-ups. LM Studio loads used a 4096 context and one parallel slot. These compare app paths including provider-specific instructions and default sampling. No seed control; loading order and concurrent local work differ. Small synthetic tests are regression signals, not general model rankings or evidence of speedups. A consistent answer can be consistently wrong.

Run `Tests/soak.sh` separately for offline state churn, cancellation and memory checks with fake providers.
