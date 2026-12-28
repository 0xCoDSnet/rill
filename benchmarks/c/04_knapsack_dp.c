#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

int main(void) {
    int64_t n_items = 160;
    int64_t cap = 1000;
    int64_t *dp = (int64_t *)calloc((size_t)(cap + 1), sizeof(int64_t));
    if (!dp) {
        return 1;
    }
    for (int64_t i = 0; i < n_items; i++) {
        int64_t w = (i * 17 + 7) % 40 + 5;
        int64_t v = (i * 31 + 13) % 100 + 10;
        for (int64_t c = cap; c >= w; c--) {
            int64_t cand = dp[c - w] + v;
            if (cand > dp[c]) {
                dp[c] = cand;
            }
        }
    }
    printf("%lld\n", (long long)dp[cap]);
    free(dp);
    return 0;
}
