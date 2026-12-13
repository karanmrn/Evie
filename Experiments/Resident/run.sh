#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
model=${1:?Supply ggml-small.en.bin}
mode=${2:-clips}
[[ "$mode" == clips || "$mode" == frames ]] || exit 2
[[ $(shasum -a 256 < "$model" | awk '{print $1}') == c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d ]] || exit 2
tmp=$(mktemp -d /tmp/evie-resident.XXXXXXXX)
trap 'rm -rf "$tmp"' EXIT
whisper=/opt/homebrew/opt/whisper.cpp
swiftc -O -I "$whisper/include" -I /opt/homebrew/opt/ggml/include \
  -import-objc-header "$whisper/include/whisper.h" -L "$whisper/lib" -lwhisper -L /opt/homebrew/opt/ggml/lib -lggml \
  -Xlinker -rpath -Xlinker "$whisper/lib" ../../Core.swift ../WakeASR/Replay.swift \
  ../WhisperWake/Compare.swift ../../SpeechActivity.swift FrameGate.swift Stream.swift main.swift -o "$tmp/bench"
"$tmp/bench" "$model" "$tmp" "$mode"
