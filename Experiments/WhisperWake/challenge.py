"""Score complete matched replay grids, never treat missing ASR as a rejection."""
import csv
import itertools
import statistics
import sys

VOICES = ("Samantha", "Daniel", "Karen", "Moira")
POSITIVE = ("bare", "hello", "question")
NEGATIVE = ("siri", "near", "ivy", "mention", "vehicle")
HEADER = "voice,kind,snr,apple,base,small,base_ms,small_ms".split(",")


def parse(stream):
    reader = csv.reader(stream)
    if next(reader, None) != HEADER:
        raise ValueError("wrong header")
    expected = set(itertools.product(VOICES, POSITIVE + NEGATIVE, ("clean", "6")))
    rows = []
    for row in reader:
        key = tuple(row[:3])
        if len(row) != len(HEADER) or key not in expected:
            raise ValueError(f"unexpected or duplicate row: {key}")
        expected.remove(key)
        if not set(row[3:6]) <= {"wake", "full", "reject"}:
            raise ValueError(f"unscored result: {key}")
        if not all(t.isascii() and t.isdigit() and int(t) > 0 for t in row[6:]):
            raise ValueError(f"invalid elapsed time: {key}")
        rows.append(dict(zip(HEADER, row)))
    if expected:
        raise ValueError(f"missing {len(expected)} rows")
    return rows


def report(rows):
    for key in ("base_ms", "small_ms"):
        print(key, "median CLI wall time", statistics.median(int(r[key]) for r in rows))
    for name in ("apple", "base", "small", "both", "either"):
        def decision(r):
            if name == "both":
                return r["apple"] if r["small"] != "reject" else "reject"
            if name == "either":
                return r["small"] if r["apple"] == "reject" else r["apple"]
            return r[name]

        print(name)
        for snr in ("clean", "6"):
            group = [r for r in rows if r["snr"] == snr]
            hits = sum(decision(r) != "reject" for r in group if r["kind"] in POSITIVE)
            full = sum(decision(r) == "full" for r in group if r["kind"] == "question")
            false = [sum(decision(r) != "reject" for r in group if r["kind"] == k)
                     for k in NEGATIVE]
            print(snr, f"wake {hits}/12, full {full}/4, false {sum(false)}/20",
                  dict(zip(NEGATIVE, false)))


if __name__ == "__main__":
    with open(sys.argv[1], newline="", encoding="utf-8") as source:
        report(parse(source))
