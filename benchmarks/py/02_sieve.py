def main() -> None:
    limit = 200000
    is_comp = [0] * (limit + 1)
    p = 2
    while p * p <= limit:
        if is_comp[p] == 0:
            m = p * p
            while m <= limit:
                is_comp[m] = 1
                m += p
        p += 1
    count = 0
    i = 2
    while i <= limit:
        if is_comp[i] == 0:
            count += 1
        i += 1
    print(count)


if __name__ == "__main__":
    main()
