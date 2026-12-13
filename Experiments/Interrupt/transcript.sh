#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
swiftc -parse-as-library Transcript.swift -o "$dir/probe"
fixtures() {
  local kind=$1 i=0 phrase
  shift
  for phrase in "$@"; do
    i=$((i + 1))
    say -v "$voice" -o "$dir/$kind-$voice-$i.aiff" "$phrase"
  done
}
for voice in Samantha Daniel Karen; do
  fixtures yes 'stop' 'cancel' 'please stop' 'stop talking'
  fixtures no 'stop by the store' 'cancel my meeting' 'please stop at the lights' \
    'stop talking about rain' 'the forecast is sunny' 'thank you'
  fixtures ambiguous 'stop'
done
"$dir/probe" "$dir"/*.aiff | tee "$dir/results"
awk -F '[- ]' '
  $4 == "incomplete" { missed[$1]++; next }
  { n[$1]++; two[$1]+=$4; instant[$1]+=$5; final[$1]+=$6 }
  END {
    print "group scored incomplete twoWords immediate exactFinal"
    for (group in n)
      print group, n[group], missed[group]+0, two[group]+0, instant[group]+0, final[group]+0
    if (NR != 33 || missed["yes"] || missed["no"] || missed["ambiguous"]) exit 2
  }
' "$dir/results"
