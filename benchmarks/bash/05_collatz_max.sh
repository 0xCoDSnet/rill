#!/usr/bin/env bash
set -uo pipefail

max_len=0
n=1
while (( n <= 100000 )); do
    x=$n
    steps=1
    while (( x != 1 )); do
        if (( x % 2 == 0 )); then
            (( x = x / 2 ))
        else
            (( x = 3 * x + 1 ))
        fi
        (( steps++ ))
    done
    if (( steps > max_len )); then
        max_len=$steps
    fi
    (( n++ ))
done
echo "$max_len"
