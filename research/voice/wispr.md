# Wispr Flow vs. Superwhisper: dictation and offline boundaries

Observed **2026-12-13 UTC**. Both products document dictation that turns speech into polished text in other apps. The practical difference is where that work happens: Wispr Flow documents cloud transcription; Superwhisper documents a choice of local and cloud models. Offline recognition and offline rewriting are separate capabilities.

## What the publishers document

- **Wispr Flow — Wispr AI, Inc.** The [terms](https://wisprflow.ai/terms-of-service) identify the publisher. The [product page](https://wisprflow.ai/) describes cross-app dictation, a personal dictionary, and context-aware recognition. It names Canto-2 as its current speech model; that is a publisher claim, not identification of the model used by the installed build. The [privacy page](https://wisprflow.ai/privacy) says transcription always happens in the cloud and documents separate controls for training, dictation cloud storage, context awareness, and local history. Turning off training or cloud history does not make transcription local.
- **Superwhisper — SuperUltra, Inc.** The [terms](https://superwhisper.com/terms) identify a different publisher. The [product docs](https://superwhisper.com/docs/get-started/introduction) describe built-in and custom modes, from plain transcription to formatting or rewriting. Local voice models can transcribe offline; the docs specify local S1-mini with Message or Mail for offline AI formatting. Context awareness can use selected text and clipboard content when enabled. The [privacy policy](https://superwhisper.com/privacy) says cloud models send the audio, transcript, and any prompt or context needed for processing, depending on the request. A local speech model alone is not proof that the entire selected workflow stays local.
- **OpenSuperWhisper — separate project.** The [Starmel/OpenSuperWhisper README](https://github.com/Starmel/OpenSuperWhisper) describes an MIT-licensed macOS dictation app with Whisper and Parakeet engines and a hold-to-record shortcut. Those are public project descriptions, not verified features of the installed build. OpenSuperWhisper is not Superwhisper and cannot substitute for it in an implementation comparison.

## Scope

Publisher documentation and publicly available source do not establish actual network traffic, recognition accuracy, or runtime model selection. Do not infer a product's voice engine from a framework name or the existence of a similarly named application.

## Takeaway for Evie

Separate speech recognition from optional rewriting: show provisional text without committing an action, and keep plain transcription available when formatting is unavailable. Make the processing location and context inputs explicit for each stage; never silently fall back to cloud or add clipboard or selection context. Treat these as design recommendations, not measurements or implementation claims about either product.
