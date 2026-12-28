#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

int main(void) {
    int64_t limit = 200000;
    int64_t *is_comp = (int64_t *)calloc((size_t)(limit + 1), sizeof(int64_t));
    if (!is_comp) {
        return 1;
    }
    for (int64_t p = 2; p * p <= limit; p++) {
        if (is_comp[p] == 0) {
            for (int64_t m = p * p; m <= limit; m += p) {
                is_comp[m] = 1;
            }
        }
    }
    int64_t count = 0;
    for (int64_t i = 2; i <= limit; i++) {
        if (is_comp[i] == 0) {
            count++;
        }
    }
    printf("%lld\n", (long long)count);
    free(is_comp);
    return 0;
}
