def main() -> None:
    max_len = 0
    n = 1
    while n <= 100000:
        x = n
        steps = 1
        while x != 1:
            if x % 2 == 0:
                x = x // 2
            else:
                x = 3 * x + 1
            steps += 1
        if steps > max_len:
            max_len = steps
        n += 1
    print(max_len)


if __name__ == "__main__":
    main()
