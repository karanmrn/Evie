#!/bin/bash
# Synthetic, offline file-replay benchmark for Evie's wake matching.
set -euo pipefail
export LC_ALL=C

usage() {
  printf '%s\n' \
    'Usage: Tests/noisy-wake.sh [--help]' \
    'Requires macOS, the locally installed Samantha voice, Swift, ffmpeg, and' \
    'US English on-device Speech recognition. Nothing is downloaded.' \
    'Uses generated speech and seeded pink noise only: no mic, no real' \
    'recordings, no transcripts printed. Temporary files are removed on exit.' \
    'Noise levels are mix gains, not measured SNR. This small, single-voice' \
    'test scores WakeReplay final results only; it does not measure live wake' \
    'accuracy, latency, echo, or room noise. Results can vary by tool version.' \
    'Exit 0: all cases scored (even with misses or false wakes).' \
    'Exit 2: invalid arguments or recognition unavailable/incomplete.'
}

if (( $# == 1 )) && [[ $1 == --help || $1 == -h ]]; then usage; exit 0; fi
if (( $# )); then usage >&2; exit 2; fi

for tool in say ffmpeg swiftc; do
  command -v "$tool" >/dev/null || { printf 'Missing required tool: %s\n' "$tool" >&2; exit 1; }
done

root=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
tmp=$(mktemp -d "$root/Tests/.noisy-wake.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

swiftc -module-cache-path "$tmp/modules" "$root/Core.swift" "$root/Tests/WakeReplay.swift" -o "$tmp/replay"

# Positives first, then controls (including a mention that isn't an address).
phrases=('Hey Evie' 'Hey Evie, how are you?' 'Hey Siri' 'I spoke to Evie yesterday')
voice=Samantha
rate=175
seed=42
for i in "${!phrases[@]}"; do
  say -v "$voice" -r "$rate" -o "$tmp/$i.aiff" -- "${phrases[$i]}"
  ffmpeg -nostdin -hide_banner -loglevel error -i "$tmp/$i.aiff" \
    -af 'aformat=sample_rates=16000:channel_layouts=mono,volume=0.4' \
    -c:a pcm_s16le "$tmp/$i-clean.wav"
done

printf '%s\n' 'Synthetic file replay only; not a live microphone or real-world accuracy test.'
printf 'Voice: %s (%s words/min); 16 kHz mono PCM; speech gain: 0.4; pink noise seed: %s\n' "$voice" "$rate" "$seed"
printf 'macOS: %s; ' "$(sw_vers -productVersion)"
ffmpeg -version | awk 'NR == 1 { print }'

incomplete_total=0
for condition in clean pink-low pink-high; do
  case $condition in
    clean) gain=0 ;;
    pink-low) gain=0.10 ;;
    pink-high) gain=0.55 ;;
  esac
  printf '\n%s (noise gain %s, not SNR)\n' "$condition" "$gain"
  tp=0 fp=0 tn=0 fn=0 incomplete=0
  for i in "${!phrases[@]}"; do
    sample="$tmp/$i-$condition.wav"
    if [[ $condition != clean ]]; then
      # Use the same seeded noise at both gains; keep the speech length and gain fixed.
      ffmpeg -nostdin -hide_banner -loglevel error -i "$tmp/$i-clean.wav" \
        -f lavfi -i "anoisesrc=r=16000:color=pink:seed=$seed:amplitude=$gain" \
        -filter_complex '[0:a][1:a]amix=inputs=2:duration=first:normalize=0' \
        -c:a pcm_s16le "$sample"
    fi

    if (( i < 2 )); then expected=match; else expected='no match'; fi
    if result=$("$tmp/replay" "$sample"); then
      case $result in
        '1 match') observed=match ;;
        '1 no match') observed='no match' ;;
        *) printf 'Unexpected WakeReplay output format.\n' >&2; exit 2 ;;
      esac
      case "$expected:$observed" in
        match:match) tp=$((tp + 1)) ;;
        'match:no match') fn=$((fn + 1)) ;;
        'no match:match') fp=$((fp + 1)) ;;
        'no match:no match') tn=$((tn + 1)) ;;
      esac
    elif [[ $result == 'On-device speech unavailable' ]]; then
      printf 'On-device speech unavailable; benchmark stopped without scoring remaining cases.\n' >&2
      exit 2
    else
      observed=incomplete
      incomplete=$((incomplete + 1))
    fi
    printf '  "%s": expected %s; observed %s\n' "${phrases[$i]}" "$expected" "$observed"
  done
  printf '  Hits: %d; misses: %d; correct rejects: %d; false wakes: %d; unscored: %d\n' \
    "$tp" "$fn" "$tn" "$fp" "$incomplete"
  incomplete_total=$((incomplete_total + incomplete))
done

if (( incomplete_total > 0 )); then exit 2; fi
