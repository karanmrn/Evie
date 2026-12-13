#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
TMPDIR=$(mktemp -d /tmp/whisperwake.XXXXXXXX)
export TMPDIR
trap 'rm -rf "$TMPDIR"' EXIT
model=${1:?Specify a path to ggml-base.en.bin}
[[ $(shasum -a 256 < "$model" | awk '{print $1}') == a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002 ]] || { echo "Model checksum mismatch" >&2; exit 1; }
[[ $# == 1 || ( $# == 2 && $2 == --hint ) ]] || exit 1
swiftc ../../Core.swift ../WakeASR/Replay.swift *.swift -o "$TMPDIR/probe"
"$TMPDIR/probe" --test >&2
"$TMPDIR/probe" "$@"
