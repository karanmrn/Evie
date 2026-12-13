#!/bin/bash
# macOS 26, Xcode, offline en-US recognition and Samantha required.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# != 0 && ( $# != 2 || ${1:-} != --lm-studio || -z ${2:-} ) ]]; then
  echo 'Usage: Tests/voice-latency.sh [--lm-studio MODEL_KEY]' >&2
  exit 2
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
xcrun swiftc -O -D COMPANION_TEST -D DRAFT_REPLAY -target arm64-apple-macos26.0 \
  Core.swift LocalCalculation.swift Grounding.swift NoteInquiry.swift ModelState.swift Checkpoint.swift Region.swift \
  LMStudio.swift Ollama.swift SpeechActivity.swift Voice.swift RibbonGeometry.swift \
  ChatArchive.swift Presence.swift VisualInquiry.swift Panel.swift Evie.swift Tests/VoiceLatency.swift -o "$work/probe"
(
  cd "$work"
  /usr/bin/say -o question.aiff -v Samantha -r 165 'Explain how rain forms in one sentence.'
  ./probe "$@"
)
