# Passive installed-Evie endurance sampler

`endurance.sh` observes **one operator-supplied PID** for the installed executable
`/Applications/Evie.app/Contents/MacOS/Evie`. It does not find, start, restart,
activate, configure, or send commands to Evie. Start it only after a human has
prepared an authorized session and supplied the PID. No autostart is installed.
An app installed elsewhere is deliberately rejected.

## Run manually

Requires macOS, its built-in Bash, `ps`, `sleep`, and `awk`; no installation or
build is needed. Replace `12345` with the supplied PID. These commands are
examples, **not instructions to start a run automatically**:

```bash
# Short sanity sample, if explicitly authorized:
bash Tests/endurance.sh --pid 12345 --interval 2 --duration 6

# Optional endurance run, only when a human explicitly chooses to start it:
# Use a new output directory; keep generated files out of git.
mkdir -m 700 /tmp/evie-endurance-run
(umask 077; set -C
 bash Tests/endurance.sh --pid 12345 --interval 60 --duration 28800 \
   > /tmp/evie-endurance-run/samples.csv \
   2> /tmp/evie-endurance-run/summary.txt)
```

Defaults are 60-second intervals and a one-hour duration. Both options accept
whole seconds from 1 through 28800 (eight hours); PID is required. No suffixes,
fractions, zero, or negative values are accepted. `--help` performs no sampling.
Ctrl-C stops sampling without stopping Evie. TERM/HUP also stop the sampler.

The first sample is immediate. Subsequent samples sleep for the interval after
the previous query; the last sleep is capped at the remaining duration. Query
and scheduling overhead can cause drift. Sleep/suspension prevents observations;
the duration is not a guarantee of eight hours of awake coverage. There is no
catch-up burst or background scheduling. A blocked OS command cannot be given
a strict real-time deadline by this shell script.

## Privacy boundary and overhead

Each tick runs one `ps -p PID` query with an explicit field allowlist: PID,
process start time, CPU percentage, resident memory, process state, executable
path. Only the selected PID is queried. The script never enumerates other apps,
reads arguments/environment, queries window titles/text, reads app logs or
notes, or accesses audio, microphones, screens, network, model servers, or
private user content. Output contains elapsed times and resource/liveness
metrics, not executable paths or process start times. Normal runs add a sleeping
shell, a streaming `awk` aggregator, and short-lived `ps`/`sleep` processes;
there is no polling between ticks and no growing in-memory sample collection.
The sampler does not change Evie's existing settings or disable behavior Evie
already has enabled: a human must separately arrange any desired quiet/offline
app state before a run.

## Output and interpretation

Stdout is CSV with `elapsed_seconds,status,cpu_percent,rss_kib`. Alive rows
contain numeric CPU and RSS; a terminal row has empty metric columns. Stderr
has a single aggregate line (or an argument error). It reports terminal reason,
elapsed seconds, valid sample count, CPU mean/peak, and RSS mean/min/peak/first/
last/delta. Means are arithmetic means of samples, not time-weighted integrals.
RSS is KiB, not bytes; CPU is the macOS `ps` process CPU estimate, not a precise
interval CPU measurement, and can exceed 100% for multithreaded work. Children
are not included. Missing/dead samples are excluded, not counted as zero.

Exit status is 0 for duration completion, 1 for target loss/identity change or
invalid target/metrics, 2 for invalid arguments, and 130 for interruption.
`exited` includes zombies. `identity_changed` means the original PID/start time/
executable tuple changed; the sampler never follows a replacement PID. If Evie
relaunches, this run ends on the next tick and a new run requires an explicit
command. Start time has the second-level resolution provided by `ps`; it is a
best-effort PID-reuse guard, not a kernel process handle. No samples after a
detected identity change contribute to the aggregate.

`alive` means the process exists and is not a zombie, **not** that its UI is
responsive. Flat memory does not prove absence of leaks; RSS growth does not
alone prove a leak. This is passive trend evidence, not an audio, wake-word,
UI responsiveness, correctness, or power benchmark.

## Short synthetic verification (no Evie launch)

Syntax/style checks use Bash and an already available ShellCheck (optional):

```bash
bash -n Tests/endurance.sh
shellcheck Tests/endurance.sh  # only if already installed
```

This fixture overrides only the target reader, feeds synthetic process metadata,
and completes in about three seconds. It neither queries a real PID nor starts
Evie. Temporary outputs are removed on exit. It checks CSV format, aggregates,
deadline completion, and stopping on a changed PID without counting it:

```bash
bash <<'TEST'
set -euo pipefail
source Tests/endurance.sh
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
read_target() {
    local target=4242
    if [[ ${change:-0} == 1 && $SECONDS -ge 1 ]]; then target=4243; fi
    printf '%s Mon Dec 1 00:00:00 2025 2.0 100 S /Applications/Evie.app/Contents/MacOS/Evie\n' "$target"
}
main --pid 4242 --interval 1 --duration 2 > "$out/ok.csv" 2> "$out/ok.txt"
grep -qx 'elapsed_seconds,status,cpu_percent,rss_kib' "$out/ok.csv"
grep -q ',completed,,$' "$out/ok.csv"
grep -q 'cpu_mean_percent=2.000.*rss_delta_kib=0' "$out/ok.txt"
awk -F, 'NF != 4 { exit 1 }' "$out/ok.csv"
change=1
if main --pid 4242 --interval 1 --duration 2 > "$out/change.csv" 2> "$out/change.txt"; then
    echo 'FAIL: replacement accepted'; exit 1
fi
grep -q ',identity_changed,,$' "$out/change.csv"
grep -q 'samples=1 ' "$out/change.txt"
for args in '--duration 28801' '--interval 0' '--duration -1' '--pid nope'; do
    if (main --pid 4242 $args) > /dev/null 2>&1; then exit 1; fi
done
echo 'PASS: synthetic endurance checks'
TEST
```

Argument errors intentionally exit the shell; each invalid-input check above
therefore uses a subshell.
No long run is required for script verification. Preserve evidence only with
operator approval, and delete generated CSV/summary files when no longer needed.
