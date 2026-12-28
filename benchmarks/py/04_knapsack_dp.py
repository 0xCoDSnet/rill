def main() -> None:
    n_items = 160
    cap = 1000
    dp = [0] * (cap + 1)
    i = 0
    while i < n_items:
        w = (i * 17 + 7) % 40 + 5
        v = (i * 31 + 13) % 100 + 10
        c = cap
        while c >= w:
            cand = dp[c - w] + v
            if cand > dp[c]:
                dp[c] = cand
            c -= 1
        i += 1
    print(dp[cap])


if __name__ == "__main__":
    main()
