# Public source scouting: memory and voice

Static source review, not runtime evidence. No upstream code, models, or dependencies imported.

## Memory

* [graph-memory-starter, MIT, WALK and recall](https://github.com/Glitch-Cat-Club/graph-memory-starter/blob/496a6e9d9b9578943ec5ed34c2780de5a0fa5510/src/recall.py#L16-L87) starts with names and aliases and traverses a SQLite graph in either direction. Proximity is useful for discovery but not proof that a relationship still holds. Evie starts from eligible direct matches, then follows only explicit shared labels, one hop. Dated originals remain the evidence. Deleting a record leaves no separate graph to scrub.
* [Mem0, Apache-2.0, _compute_entity_boosts](https://github.com/mem0ai/mem0/blob/50d6f4435b39a94fcc410fc25b45e237849d3bc5/mem0/memory/main.py#L1747-L1822) discounts popular entities and uses a strongest-link signal instead of summing boosts. Evie orders indirect candidates by the smallest matching label population among eligible indirect notes, then recency. A broad team label should not crowd out a specific dependency. This can still favor a rare but irrelevant link.

## Voice

* [OpenJarvis, Apache-2.0, record_until_silence](https://github.com/open-jarvis/OpenJarvis/blob/f433fa85515901390ea22cc4846a4bdedcffefe4/src/openjarvis/speech/voice_io.py#L12-L81) separates startup silence from trailing silence. Evie already distinguishes its seven-second armed window from settling a recognized phrase. A fixed amplitude threshold is unsuitable across input devices. Test late starts across the deadline, empty recognition and sustained noise; never let energy authorize a question.
* [Dograh, BSD-2-Clause, GreetingUserTurnStartStrategy](https://github.com/dograh-hq/dograh/blob/b78ad739c1c8929be08d00d101720734a7e3996f/api/services/pipecat/greeting.py#L38-L69) separates activity from an interruption decision using transcript word count and playback policy. [Tests](https://github.com/dograh-hq/dograh/blob/b78ad739c1c8929be08d00d101720734a7e3996f/api/tests/test_greeting_interrupt_words.py#L11-L41) illustrate why a two-word threshold can miss “stop”. Playback echo and other speakers can satisfy either threshold. Evaluate offline with cancellation and echo controls, not by quietly enabling capture during playback.
