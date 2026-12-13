"""Report all scheduled phrases, including missing and fragmented decodes."""
import csv
import itertools
import math
import statistics
import sys

with open(sys.argv[1], newline="") as f:
    rows = list(csv.DictReader(f))
gates = ["raw", "filtered", "fast", "patient", "adaptive"]
voices = ["Samantha", "Daniel", "Karen", "Moira"]
levels = ["clean", "6"]
positive = ["bare", "question", "hello"]
pauses = ["pause200", "pause450"]
kinds = positive + pauses + ["siri", "near", "ivy", "mention", "vehicle"]
expected = set(itertools.product(gates, voices, levels, kinds))
for row in rows:
    expected.remove(tuple(row[k] for k in ("gate", "voice", "snr", "kind")))
    n = int(row["segments"])
    ms = float(row["decode_ms"])
    if not (n >= 0 and math.isfinite(ms) and row["result"] in ("wake", "full", "reject")
            and ((n and ms > 0) or (not n and ms == 0 and row["result"] == "reject"))):
        raise ValueError(row)
if expected:
    raise ValueError(f"missing {len(expected)} phrases")

for gate, level in itertools.product(gates, levels):
    batch = [r for r in rows if r["gate"] == gate and r["snr"] == level]
    paused = [r for r in batch if r["kind"] in pauses]
    preserved = [sum(r["kind"] == k and r["segments"] == "1" and r["result"] == "full" for r in paused) for k in pauses]
    batch = [r for r in batch if r["kind"] not in pauses]
    hits = [r for r in batch if r["kind"] in positive and r["result"] != "reject"]
    full = sum(r["kind"] == "question" and r["result"] == "full" for r in hits)
    false = sum(r["kind"] not in positive and r["result"] != "reject" for r in batch)
    latency = [int(r["delay_ms"]) + float(r["decode_ms"]) for r in hits if r["segments"] == "1"]
    questions = [int(r["delay_ms"]) + float(r["decode_ms"]) for r in hits
                 if r["kind"] == "question" and r["segments"] == "1" and r["result"] == "full"]
    counts = [int(r["segments"]) for r in batch]
    print(gate, level, "hits", len(hits), "full", full, "false", false,
          "missing", counts.count(0), "split", sum(n > 1 for n in counts),
          "paused full", preserved, "question ms", round(statistics.median(questions)) if questions else "-", "median single-hit ms", round(statistics.median(latency)) if latency else "-")
