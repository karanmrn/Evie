# Offline routing experiment

Run from the repository root with the installed Swift toolchain:

```sh
cd Experiments/Routing
swiftc Policy.swift Demo.swift -o .demo && ./.demo && rm .demo
swiftc Policy.swift Tests.swift -o .tests && ./.tests && rm .tests
```

`Demo.swift` uses fixed synthetic labels and inventory snapshots. There is no production integration, provider discovery, model loading, inference, or prompt input. `Decision.destination` is nil for every refusal; the model named in a blocked reason is the rejected target, not a fallback.

**Findings:** With explicit per-request opt-in, simple questions of 1–12 words selected compact; longer questions and complex tasks selected capable. Unsafe, unknown, private-context and existing-chat cases produced no route. For both targets, only the local + approved + already-loaded combination passed, even with the other model ready. Missing targets also failed closed.

The 12-word cutoff is illustrative. The simulator trusts fixture labels and flags; it does not detect unsafe content, verify a real backend, or measure answer quality or speed.
