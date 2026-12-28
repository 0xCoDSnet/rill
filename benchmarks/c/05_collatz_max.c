#include <stdint.h>
#include <stdio.h>

int main(void) {
    int64_t max_len = 0;
    for (int64_t n = 1; n <= 100000; n++) {
        int64_t x = n;
        int64_t steps = 1;
        while (x != 1) {
            if (x % 2 == 0) {
                x = x / 2;
            } else {
                x = 3 * x + 1;
            }
            steps = steps + 1;
        }
        if (steps > max_len) {
            max_len = steps;
        }
    }
    printf("%lld\n", (long long)max_len);
    return 0;
}
