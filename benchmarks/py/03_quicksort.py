def qsort(a: list[int], lo: int, hi: int) -> None:
    if lo >= hi:
        return
    pivot = a[(lo + hi) // 2]
    i = lo
    j = hi
    while i <= j:
        while a[i] < pivot:
            i += 1
        while a[j] > pivot:
            j -= 1
        if i <= j:
            tmp = a[i]
            a[i] = a[j]
            a[j] = tmp
            i += 1
            j -= 1
    if lo < j:
        qsort(a, lo, j)
    if i < hi:
        qsort(a, i, hi)


def main() -> None:
    n = 20000
    a: list[int] = []
    x = 12345
    i = 0
    while i < n:
        x = (x * 1103515245 + 12345) % 2147483648
        a.append(x)
        i += 1
    qsort(a, 0, n - 1)
    checksum = 0
    i = 0
    while i < n:
        checksum = (checksum + a[i] * (i + 1)) % 1000000007
        i += 1
    print(checksum)


if __name__ == "__main__":
    main()
