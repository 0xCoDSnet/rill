#!/usr/bin/env bash
set -uo pipefail

declare -a a=()

qsort() {
    local lo=$1
    local hi=$2
    if (( lo >= hi )); then
        return
    fi
    local pivot=${a[$(( (lo + hi) / 2 ))]}
    local i=$lo
    local j=$hi
    local tmp
    while (( i <= j )); do
        while (( a[i] < pivot )); do
            (( i++ ))
        done
        while (( a[j] > pivot )); do
            (( j-- ))
        done
        if (( i <= j )); then
            tmp=${a[i]}
            a[i]=${a[j]}
            a[j]=$tmp
            (( i++ ))
            (( j-- ))
        fi
    done
    if (( lo < j )); then
        qsort "$lo" "$j"
    fi
    if (( i < hi )); then
        qsort "$i" "$hi"
    fi
}

n=20000
x=12345
for (( i = 0; i < n; i++ )); do
    (( x = (x * 1103515245 + 12345) % 2147483648 ))
    a[i]=$x
done

qsort 0 $(( n - 1 ))

checksum=0
for (( i = 0; i < n; i++ )); do
    (( checksum = (checksum + a[i] * (i + 1)) % 1000000007 ))
done
echo "$checksum"
