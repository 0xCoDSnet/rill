#!/usr/bin/env bash
set -uo pipefail

fib() {
    local n=$1
    if (( n <= 1 )); then
        REPLY=$n
        return
    fi
    fib $(( n - 1 ))
    local a=$REPLY
    fib $(( n - 2 ))
    REPLY=$(( a + REPLY ))
}

fib 36
echo "$REPLY"
