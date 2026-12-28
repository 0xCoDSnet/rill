#!/usr/bin/env bash
set -uo pipefail

n_items=160
cap=1000
declare -a dp=()
for (( c = 0; c <= cap; c++ )); do
    dp[c]=0
done

for (( i = 0; i < n_items; i++ )); do
    (( w = (i * 17 + 7) % 40 + 5 ))
    (( v = (i * 31 + 13) % 100 + 10 ))
    for (( c = cap; c >= w; c-- )); do
        (( cand = dp[c - w] + v ))
        if (( cand > dp[c] )); then
            dp[c]=$cand
        fi
    done
done
echo "${dp[cap]}"
