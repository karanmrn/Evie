# Sentient OS: separate capture from sending

Reviewed public source at [8d1dfb6](https://github.com/Sentient-OS-Labs/sentient-os/tree/8d1dfb6b664eac9c4db064b65b48344569a86e01), AGPL-3.0. No upstream code imported. This complements the earlier checkpoint review in RESEARCH.md.

- [ComposerDictation](https://github.com/Sentient-OS-Labs/sentient-os/blob/8d1dfb6b664eac9c4db064b65b48344569a86e01/Sentient%20OS%20macOS/Notch%20Magic/ComposerDictation.swift#L16-L73) separates editing a draft from requesting submission. Stop is not Send.
- [VoiceCapture](https://github.com/Sentient-OS-Labs/sentient-os/blob/8d1dfb6b664eac9c4db064b65b48344569a86e01/Sentient%20OS%20macOS/Notch%20Magic/VoiceCapture.swift#L1-L51) describes ElevenLabs Scribe and invalidates late capture starts. This is not evidence for a local wake-word model.
- [MicrophoneEngine](https://github.com/Sentient-OS-Labs/sentient-os/blob/8d1dfb6b664eac9c4db064b65b48344569a86e01/Sentient%20OS%20macOS/Notch%20Magic/MicrophoneEngine.swift) discusses changes to hardware format. Device swaps during capture remain an important live test on Evie.

Evie's independent implementation uses an on-device Apple dictation request, no wake matcher, a bounded wait for final words after Finish, and no automatic submission. A synthetic file in place of the microphone produced “Hello Evie how are you” in a draft with no model task. A cancellation left no draft. Edited text sent explicitly received a Gemma response over loopback. This does not test hardware, permissions, or real speech accuracy.
