# Realtime voice: LiveKit Agents and Pipecat

**Scope.** Read-only review of public GitHub source and official docs for endpointing, streamed text/audio and interruption. Source links below are pinned to the commits observed on 2026-12-13; no downloaded code was run. These are framework patterns, not a claim that either framework or any particular provider guarantees a latency or recognition quality.

## Findings

### LiveKit Agents

- **Endpointing is configurable and adaptive.** The voice API distinguishes `stt`, `vad`, `realtime_llm`, and `manual` turn detection. `DynamicEndpointing` tracks user pauses with an exponential filter: its learned minimum delay is bounded by a fixed maximum; long silence is treated as a separate turn rather than learned as a pause. It also models pauses relative to agent speech and interruption. This offers an alternative to one global silence timeout. [Turn detection contract](https://github.com/livekit/agents/blob/aabdd059beb9e3701d75c14737782e5827e192c2/livekit-agents/livekit/agents/voice/turn.py#L111-L120) · [Dynamic endpointing](https://github.com/livekit/agents/blob/aabdd059beb9e3701d75c14737782e5827e192c2/livekit-agents/livekit/agents/voice/endpointing.py#L49-L104) · [Endpointing tests](https://github.com/livekit/agents/blob/aabdd059beb9e3701d75c14737782e5827e192c2/tests/test_endpointing.py#L61-L104)
- **Speech cancellation has explicit lifecycle state.** `SpeechHandle` carries an `allow_interruptions` policy, interruption/done futures, and interruption source categories (`audio_activity`, `user_turn`, `programmatic`). This separates “cancel current playback” from “a committed user turn superseded the reply.” Protected/settled-handle behavior is explicitly tested. [SpeechHandle](https://github.com/livekit/agents/blob/aabdd059beb9e3701d75c14737782e5827e192c2/livekit-agents/livekit/agents/voice/speech_handle.py#L27-L53) · [Interruption tests](https://github.com/livekit/agents/blob/aabdd059beb9e3701d75c14737782e5827e192c2/tests/test_agent_interruptions.py#L88-L101)
- **Text-to-speech can bridge non-streaming synthesizers into streaming output.** The stream adapter advertises streaming/aligned-transcript capabilities around a wrapped TTS, and can pace text by sentence. This is a compatibility path, not evidence that every provider emits audio with the same latency or chunk boundaries. [TTS stream adapter](https://github.com/livekit/agents/blob/aabdd059beb9e3701d75c14737782e5827e192c2/livekit-agents/livekit/agents/tts/stream_adapter.py#L25-L50)

### Pipecat

- **Turn analysis is a pluggable audio contract.** `BaseTurnAnalyzer` receives audio plus VAD speech state, appends it, and asynchronously returns `COMPLETE` or `INCOMPLETE`; implementations can choose local, remote, or other analysis. VAD and end-of-turn are thus separable stages. [Base turn analyzer](https://github.com/pipecat-ai/pipecat/blob/86d7841f87c5c36d7a3605af8118a55b9117bea5/src/pipecat/audio/turn/base_turn_analyzer.py#L1-L80) · [Turn/voice example](https://github.com/pipecat-ai/pipecat/blob/86d7841f87c5c36d7a3605af8118a55b9117bea5/examples/voice/voice-openai-turn-detection.py)
- **Streaming text is represented as ordered frames, not an assumed complete string.** The response aggregator collects `LLMTextFrame`s between full-response start/end markers. On an `InterruptionFrame`, it emits the buffered text as incomplete, clears state, then continues forwarding frames. The simpler aggregator shows the essential contract directly. [LLM response aggregator](https://github.com/pipecat-ai/pipecat/blob/86d7841f87c5c36d7a3605af8118a55b9117bea5/src/pipecat/processors/aggregators/llm_response.py#L25-L80)
- **Interruption is both policy and transport lifecycle.** Frames carry an `interruptible` flag (e.g. text defaults interruptible, terminal frames do not); `InterruptibleTTSService` tracks when synthesis has started versus when audio is confirmed as playing, reconnecting its websocket after interruption when required. This handles the narrow race where cancellation arrives before first audio reaches the output transport. [Frame interruptibility tests](https://github.com/pipecat-ai/pipecat/blob/86d7841f87c5c36d7a3605af8118a55b9117bea5/tests/test_frames_interruptible.py#L22-L45) · [Interruptible TTS tests](https://github.com/pipecat-ai/pipecat/blob/86d7841f87c5c36d7a3605af8118a55b9117bea5/tests/test_tts_interruptible_service.py#L7-L20)

## Independent implementation ideas (not copied code)

1. Keep endpoint detection distinct from VAD speech-start detection. Start listening quickly; decide turn completion using a configurable/adaptive silence window, bounded by an explicit cap.
2. Model each assistant utterance as a cancellable generation/playout unit with a monotonically increasing turn ID. On barge-in, invalidate queued text and audio for the old ID, cancel generation, stop playback, and discard late provider frames from stale IDs.
3. Preserve partial transcript/text separately from committed conversation history. Mark an interrupted response incomplete; only commit what was actually spoken (or apply a documented policy for generated-but-unplayed text).
4. Measure first-token, first-audio, VAD start, endpoint decision, cancellation-to-silence, and stale-frame drops separately. Tune endpointing against conversational pause distributions, not only a single “response latency” number.

## Concrete tests for an independent implementation

- **Pause boundary:** feed voiced segments separated by pauses just below/above the chosen endpoint threshold; assert no premature commit below it and one commit above it. Include a long pause to verify it does not inflate adaptive delay without bound.
- **Barge-in:** while assistant audio is playing, inject user speech; assert playback stops within the cancellation budget, the next user turn is accepted, and the old generation cannot resume output.
- **Pre-first-audio race:** interrupt after synthesis starts but before first audio confirmation; assert no deadlock, stale audio, or stuck “speaking” state.
- **Partial response integrity:** stream multiple text chunks, interrupt mid-response, then complete a new turn; assert prior partial content is marked incomplete and never appended to the new answer.
- **Policy/ordering:** with interruptions disabled, verify user audio does not cancel protected speech; with interruptions enabled, verify terminal/cleanup frames still propagate exactly once.
- **Jitter/reordering:** delay and reorder provider chunks around cancellation; assert turn IDs prevent any old chunk from playing after the new turn begins.

## Sources, docs, licenses, limitations

- Official docs: [LiveKit Agents — turn handling](https://docs.livekit.io/agents/logic/turns/) and [Pipecat — user turns](https://docs.pipecat.ai/guides/learn/turns). Docs are live; the source permalinks above are the reproducible evidence anchors.
- LiveKit source repository declares **Apache-2.0**: [LICENSE](https://github.com/livekit/agents/blob/aabdd059beb9e3701d75c14737782e5827e192c2/LICENSE). Pipecat declares **BSD-2-Clause**: [LICENSE](https://github.com/pipecat-ai/pipecat/blob/86d7841f87c5c36d7a3605af8118a55b9117bea5/LICENSE). This note summarizes behavior and does not reproduce source code.
- **Limits:** source establishes contracts and implementation paths, not end-to-end timing, audio quality, provider behavior, or how a deployment is configured. Provider-side turn detection and websocket cancellation can differ. Endpoint thresholds should be validated with target microphones, noise, languages, and user pause patterns. Tests listed above are proposals for an independent implementation, not a claim that either upstream suite already covers them all.
