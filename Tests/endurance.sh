#!/bin/bash
# Passive, target-PID-only sampler. Compatible with macOS Bash 3.2.
set -euo pipefail
export LC_ALL=C

usage() {
    printf '%s\n' 'Usage: bash Tests/endurance.sh --pid PID [--interval SECONDS] [--duration SECONDS]' \
        'Defaults: interval 60, duration 3600. Both are whole seconds, range 1..28800.' \
        'CSV goes to stdout; aggregate summary goes to stderr. Never launches Evie.'
}

fail() { printf 'endurance: %s\n' "$*" >&2; exit 2; }

# No process enumeration, arguments, environment, windows, or application APIs.
read_target() {
    /bin/ps -p "$pid" -o pid= -o lstart= -o %cpu= -o rss= -o stat= -o comm= 2>/dev/null
}

sample() {
    local initial_identity='' identity row observed weekday month day clock year cpu rss state executable
    local elapsed remaining delay
    SECONDS=0
    trap 'printf "%s,interrupted,,\n" "$SECONDS"; exit 130' INT TERM HUP
    while :; do
        elapsed=$SECONDS
        if (( elapsed >= duration )); then
            printf '%s,completed,,\n' "$elapsed"
            return 0
        fi
        if ! row=$(read_target) || [[ -z "$row" ]]; then
            printf '%s,exited,,\n' "$elapsed"
            return 1
        fi
        read -r observed weekday month day clock year cpu rss state executable <<< "$row"
        identity="$observed $weekday $month $day $clock $year $executable"
        if [[ -n "$initial_identity" && "$identity" != "$initial_identity" ]]; then
            printf '%s,identity_changed,,\n' "$elapsed"
            return 1
        fi
        case "$state" in
            Z*|X*) printf '%s,exited,,\n' "$elapsed"; return 1 ;;
        esac
        if [[ "$observed" != "$pid" || "$executable" != /Applications/Evie.app/Contents/MacOS/Evie ]]; then
            printf '%s,not_installed_evie,,\n' "$elapsed"
            return 1
        fi
        if [[ ! "$cpu" =~ ^[0-9]+([.][0-9]+)?$ || ! "$rss" =~ ^[0-9]+$ ]]; then
            printf '%s,invalid_metrics,,\n' "$elapsed"
            return 1
        fi
        initial_identity=$identity
        printf '%s,alive,%s,%s\n' "$elapsed" "$cpu" "$rss"
        remaining=$((duration - SECONDS))
        (( remaining > 0 )) || continue
        delay=$interval
        (( delay <= remaining )) || delay=$remaining
        sleep "$delay"
    done
}

aggregate() {
    awk -F, '
        BEGIN { print "elapsed_seconds,status,cpu_percent,rss_kib" }
        {
            print; fflush(); reason=$2; elapsed=$1
            if ($2 != "alive") next
            n++; cpu+=$3; rss+=$4
            if (n == 1) { first=$4; low=$4 }
            if ($3 > peak_cpu) peak_cpu=$3
            if ($4 > peak_rss) peak_rss=$4
            if ($4 < low) low=$4
            last=$4
        }
        END {
            printf "endurance: reason=%s elapsed_seconds=%d samples=%d", reason, elapsed, n > "/dev/stderr"
            if (n) printf " cpu_mean_percent=%.3f cpu_peak_percent=%.3f rss_mean_kib=%.1f rss_min_kib=%d rss_peak_kib=%d rss_first_kib=%d rss_last_kib=%d rss_delta_kib=%d", cpu/n, peak_cpu, rss/n, low, peak_rss, first, last, last-first > "/dev/stderr"
            printf "\n" > "/dev/stderr"
        }'
}

main() {
    local pid='' interval=60 duration=3600 key value
    while (( $# )); do
        key=$1
        case "$key" in
            --help|-h) usage; return 0 ;;
            --pid|--interval|--duration)
                (( $# >= 2 )) || fail "missing value for $key"
                value=$2
                [[ "$value" =~ ^[1-9][0-9]*$ && ${#value} -le 8 ]] || fail "invalid value for $key"
                case "$key" in
                    --pid) pid=$value ;;
                    --interval) interval=$value ;;
                    --duration) duration=$value ;;
                esac
                shift 2 ;;
            *) fail "unknown option: $key" ;;
        esac
    done
    [[ -n "$pid" ]] || fail '--pid is required; select the installed Evie PID yourself'
    (( interval <= 28800 && duration <= 28800 )) || fail 'interval and duration must not exceed 28800 seconds'
    # Bash 3.2 cannot reliably wait on process substitution. A foreground
    # pipeline waits for both stages; capture PIPESTATUS before it changes.
    local -a statuses
    sample | aggregate || {
        statuses=("${PIPESTATUS[@]}")
        if (( statuses[0] != 0 )); then
            return "${statuses[0]}"
        fi
        return 1
    }
}

# Sourcing exposes functions for synthetic tests without running any sampler.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
