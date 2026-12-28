#!/usr/bin/env bash
set -uo pipefail

limit=200000
declare -a is_comp=()
for (( i = 0; i <= limit; i++ )); do
    is_comp[i]=0
done

for (( p = 2; p * p <= limit; p++ )); do
    if (( is_comp[p] == 0 )); then
        for (( m = p * p; m <= limit; m += p )); do
            is_comp[m]=1
        done
    fi
done

count=0
for (( i = 2; i <= limit; i++ )); do
    if (( is_comp[i] == 0 )); then
        (( count++ ))
    fi
done
echo "$count"
