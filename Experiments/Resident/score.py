"""Fail closed on partial or mismatched synthetic fixture grids."""
import csv
import itertools
import math
import statistics
import sys

axes = (("cpu", "gpu"), ("0", "256"), ("Samantha", "Daniel", "Karen", "Moira"),
        ("bare", "question", "siri", "near", "hello", "ivy", "mention", "vehicle"),
        ("clean", "6"))
expected = set(itertools.product(*axes))
with open(sys.argv[1], newline="", encoding="utf-8") as source:
    reader = csv.reader(source)
    if next(reader) != "mode,context,voice,kind,snr,result,ms".split(","):
        raise ValueError("unexpected schema")
    rows = list(reader)
for mode, context, voice, kind, snr, result, ms in rows:
    expected.remove((mode, context, voice, kind, snr))
    if result not in ("wake", "full", "reject") or not 0 < float(ms) < math.inf:
        raise ValueError("invalid result")
if expected:
    raise ValueError(f"missing {len(expected)} clips")
for mode, context in itertools.product(*axes[:2]):
    group = [r for r in rows if r[:2] == [mode, context]]
    times = sorted(float(r[-1]) for r in group)
    print(mode, context, f"median {statistics.median(times):.1f} ms, p95 {times[60]:.1f} ms")
    for snr in axes[-1]:
        hits = full = false = 0
        for _, _, _, kind, level, result, _ in group:
            if level != snr or result == "reject":
                continue
            if kind in ("bare", "question", "hello"):
                hits += 1
                full += kind == "question" and result == "full"
            else:
                false += 1
        print(snr, f"hits {hits}/12 full {full}/4 false {false}/20")
