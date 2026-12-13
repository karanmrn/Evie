#!/bin/bash
# Reproduce: Tests/soak.sh [cycles=2000] [pause-ms=20]
# macOS 26+ / installed Apple toolchain only. No app, downloads, or real models.
# Default run takes roughly 40–90 seconds, mostly sleeping. Hard runtime cap: 150s.
set -euo pipefail
cycles=${1:-2000}
pause_ms=${2:-20}
if [[ $# -gt 2 || ! $cycles =~ ^[0-9]{1,5}$ || ! $pause_ms =~ ^[0-9]{1,3}$ ]]; then
  echo 'usage: Tests/soak.sh [cycles:100..10000] [pause-ms:5..100]' >&2
  exit 2
fi
cycles=$((10#$cycles))
pause_ms=$((10#$pause_ms))
if (( cycles < 100 || cycles > 10000 || pause_ms < 5 || pause_ms > 100 || cycles * pause_ms > 90000 )); then
  echo 'invalid bounds: cycles=100..10000, pause=5..100ms, total sleep <=90s' >&2
  exit 2
fi
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/evie-soak-build.XXXXXX")
runner=''
watchdog=''
cleanup() {
  [[ -z $watchdog ]] || kill "$watchdog" 2>/dev/null || true
  [[ -z $runner ]] || kill "$runner" 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
cd "$root"
# Fail closed if the platform cannot enforce offline execution.
[[ $(uname -s) == Darwin && -x /usr/bin/sandbox-exec ]] || {
  echo 'requires macOS sandbox-exec for network denial' >&2; exit 2;
}
echo 'Compiling native synthetic soak (no app bundle).'
xcrun swiftc -D COMPANION_TEST -target "$(uname -m)-apple-macos26.0" \
  -module-cache-path "$tmp/modules" \
  Core.swift LocalCalculation.swift Grounding.swift NoteInquiry.swift ModelState.swift Checkpoint.swift Region.swift LMStudio.swift Ollama.swift \
  SpeechActivity.swift Voice.swift RibbonGeometry.swift ChatArchive.swift Presence.swift VisualInquiry.swift Panel.swift Evie.swift \
  Tests/Soak.swift -o "$tmp/soak"
# Network is denied even if a future regression accidentally reaches a real provider.
# No speech/capture/discovery entry points are invoked; preferences live in memory.
/usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network*)' \
  /usr/bin/nice -n 10 /usr/bin/time -l "$tmp/soak" "$cycles" "$pause_ms" &
runner=$!
(
  sleep 150 &
  sleeper=$!
  trap 'kill "$sleeper" 2>/dev/null || true' EXIT
  wait "$sleeper"
  echo 'FAIL: soak exceeded 150-second watchdog' >&2
  pkill -TERM -P "$runner" 2>/dev/null || true
  kill "$runner" 2>/dev/null || true
) &
watchdog=$!
status=0
wait "$runner" || status=$?
runner=''
exit "$status"
