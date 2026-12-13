#!/bin/bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
work=$(mktemp -d "${TMPDIR:-/tmp}/evie-speechwarm.XXXXXX")
trap 'rm -f "$work/probe"; rmdir "$work"' EXIT
swiftc -swift-version 6 -O -warnings-as-errors main.swift -o "$work/probe"
"$work/probe" self-test >&2
printf '%s\n' 'mode,pid,prewarm_first_ms,prewarm_total_ms,first_ms,first_quiet,reuse_ms,reuse_quiet,stop_call_ms,stop_accepted,buffers_at_stop,subsequent_buffers,cancel_first_terminal_ms,cancel_terminal_count,recovery_ms,uncancelled_control_buffers'
for pair in 1 2 3 4 5 6; do
  if (( pair % 2 )); then
    "$work/probe" cold
    "$work/probe" warm
  else
    "$work/probe" warm
    "$work/probe" cold
  fi
done
