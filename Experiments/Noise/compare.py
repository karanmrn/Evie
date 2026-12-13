#!/usr/bin/env python3
"""Compare one FFmpeg denoiser with bypass on Evie's synthetic wake fixtures."""
import argparse
from array import array
import math
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import wave

ROOT = Path(__file__).resolve().parents[2]
PHRASES = (
    ("wake", "Hey Evie", "match"),
    ("wake-command", "Hey Evie, how are you?", "match"),
    ("siri", "Hey Siri", "no match"),
    ("evie-mention", "I spoke to Evie yesterday", "no match"),
)
CONDITIONS = (("clean", "0"), ("pink-low", "0.10"), ("pink-high", "0.55"))
DENOISE = "afftdn=nr=12:nf=-32:gs=5"


def ffmpeg(*args):
    return subprocess.check_output([
        "ffmpeg", "-nostdin", "-v", "error", "-filter_threads", "1",
        "-filter_complex_threads", "1", *args,
    ])


def pcm(data):
    samples = array("h", data)
    if sys.byteorder != "little":
        samples.byteswap()
    return samples


def read_wav(path):
    with wave.open(str(path), "rb") as wav:
        if (wav.getframerate(), wav.getnchannels(), wav.getsampwidth()) != (16000, 1, 2):
            raise ValueError("Expected 16 kHz mono PCM16")
        return pcm(wav.readframes(wav.getnframes()))


def filter_delay():
    # Locate a synthetic impulse before the comparison, independently of speech.
    samples = pcm(ffmpeg(
        "-f", "lavfi", "-i", r"aevalsrc=if(eq(n\,1600)\,0.9\,0):s=16000:d=0.3",
        "-af", DENOISE, "-c:a", "pcm_s16le", "-f", "s16le", "-",
    ))
    peak = max(range(len(samples)), key=lambda i: abs(samples[i]))
    delay = peak - 1600
    if not 0 <= delay <= 1600 or abs(samples[peak]) < 10000:
        raise ValueError("Could not calibrate denoiser delay")
    return delay


def error_dbfs(reference, samples):
    if len(samples) != len(reference) or not samples:
        raise ValueError("Comparison requires nonempty, same-length clips")
    energy = sum((a - b) ** 2 for a, b in zip(reference, samples))
    return f"{10 * math.log10(energy / (len(samples) * 32768**2)):.2f}" if energy else "-inf"


def replay(binary, path):
    result = subprocess.run(
        [binary, path], capture_output=True, text=True, timeout=20,
        env={**os.environ, "FOCUS_HEY": "0"},
    )
    output = result.stdout.strip()
    if result.returncode == 0 and output in ("1 match", "1 no match"):
        return output[2:]
    return "unavailable" if output == "On-device speech unavailable" else "incomplete"


def compare(tmp, apple):
    delay = filter_delay()
    print(subprocess.check_output(["sw_vers", "-productVersion"], text=True).strip(), flush=True)
    print(subprocess.check_output(["ffmpeg", "-version"], text=True).splitlines()[0])
    print(f"Samantha 175 wpm; speech gain 0.4; pink seed 42; {DENOISE}; delay {delay} samples")
    if apple:
        subprocess.run([
            "swiftc", "-module-cache-path", tmp / "modules", ROOT / "Core.swift",
            ROOT / "Tests/WakeReplay.swift", "-o", tmp / "replay",
        ], check=True)

    print("condition,phrase,expected,bypass_replay,denoised_replay,bypass_error_dbfs,denoised_error_dbfs")
    unscored = False
    available = apple
    for name, phrase, expected in PHRASES:
        source, clean, mixed, filtered = (tmp / file for file in ("speech.aiff", "clean.wav", "mix.wav", "filtered.wav"))
        source.unlink(missing_ok=True)
        subprocess.run(["say", "-v", "Samantha", "-r", "175", "-o", source, "--", phrase], check=True)
        ffmpeg("-y", "-i", source, "-af", "aformat=sample_rates=16000:channel_layouts=mono,volume=0.4",
               "-c:a", "pcm_s16le", clean)
        reference = read_wav(clean)
        for condition, gain in CONDITIONS:
            raw = clean if condition == "clean" else mixed
            if raw == mixed:
                ffmpeg("-y", "-i", clean, "-f", "lavfi", "-i", f"anoisesrc=r=16000:color=pink:seed=42:amplitude={gain}",
                       "-filter_complex", "[0:a][1:a]amix=inputs=2:duration=first:normalize=0", "-c:a", "pcm_s16le", raw)
            # Flush the tail, then remove algorithmic delay so clip lengths match.
            ffmpeg("-y", "-i", raw, "-af", f"apad=pad_len={delay},{DENOISE},atrim=start_sample={delay}",
                   "-c:a", "pcm_s16le", filtered)
            decisions = []
            for path in (raw, filtered):
                try:
                    decision = replay(tmp / "replay", path) if available else "not-run"
                except subprocess.TimeoutExpired:
                    decision = "incomplete"
                if decision == "unavailable":
                    available = False
                unscored |= apple and decision not in ("match", "no match")
                decisions.append(decision)
            errors = [error_dbfs(reference, read_wav(path)) for path in (raw, filtered)]
            print(",".join((condition, name, expected, *decisions, *errors)), flush=True)
    return 2 if unscored else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apple", action="store_true", help="run serial on-device wake replay; only use on an idle host")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="evie-noise-") as tmp:
        return compare(Path(tmp), args.apple)


if __name__ == "__main__":
    raise SystemExit(main())
