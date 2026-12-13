# Typed conversation continuity

Manual local evaluation, not a CI dependency. Start the trusted LM Studio loopback server with the chosen model already loaded. The test sends generated conversation histories, never notes or chat files. The server can log those requests.

```sh
swiftc ChatArchive.swift Ollama.swift LMStudio.swift Tests/Continuity.swift -o /tmp/evie-continuity
/tmp/evie-continuity google/gemma-4-e4b
```

Each line: repetition, case, exact-match result (trimmed), prompt bytes including the new question, elapsed request time through completion, quoted answer. Check for 24 lines. An inference failure interrupts the run; do not count partial output as a complete run.

## Development comparison

Identical eight fixtures × three repetitions × two blocks per implementation on a resident Gemma 4 E4B. Block order: revised, original, original, revised. The original used the prompt builder from 7d49d95 extracted into the same harness. Only the final question of each fixture used real inference; prior exchanges were scripted.

- Original: 30/48. It lost the older project name, its later correction after five long distractions, and the end of a long answer in all six repetitions each.
- Revised: 48/48. Both implementations answered UNKNOWN when the fact was outside the eight-pair window. Median completion was about 112 ms for both, for these very short answers only.
- An intermediate equal-share variant missed a code in the middle of the latest answer 3/3 times. The final version reserves at least 400 bytes per older pair before giving the newest pair priority.

These are development fixtures, not a general quality estimate. A reference in an omitted middle can still be lost. Excerpts are not an instruction-security boundary. The tests do not measure naturalness, physical speech, model loading or cross-session memory.
