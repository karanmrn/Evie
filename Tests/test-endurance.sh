#!/bin/bash
# Synthetic only: replace the sampler before calling main.
source "$(dirname "$0")/endurance.sh"

sample() {
    printf '0,alive,1,100\n1,%s,,\n' "$reason"
    return "$expected"
}

# Delay after EOF so a premature return is visible in the output order.
aggregate() {
    local row
    while IFS= read -r row; do printf '%s\n' "$row"; done
    sleep 0.1
    printf 'aggregated\n'
}

check() {
    local reason=$1 expected=$2 output status=0
    output=$(
        main --pid 123 2>&1 || status=$?
        printf 'returned %s\n' "$status"
    )
    if [[ "$output" != "0,alive,1,100
1,$reason,,
aggregated
returned $expected" ]]; then
        printf 'Unexpected result for %s:\n%s\n' "$reason" "$output" >&2
        exit 1
    fi
}

check completed 0
check exited 1
check interrupted 130
