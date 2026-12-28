#include <cstdint>
#include <iostream>
#include <vector>

int main() {
    int64_t n_items = 160;
    int64_t cap = 1000;
    std::vector<int64_t> dp(static_cast<size_t>(cap + 1), 0);
    for (int64_t i = 0; i < n_items; i++) {
        int64_t w = (i * 17 + 7) % 40 + 5;
        int64_t v = (i * 31 + 13) % 100 + 10;
        for (int64_t c = cap; c >= w; c--) {
            int64_t cand = dp[static_cast<size_t>(c - w)] + v;
            if (cand > dp[static_cast<size_t>(c)]) {
                dp[static_cast<size_t>(c)] = cand;
            }
        }
    }
    std::cout << dp[static_cast<size_t>(cap)] << '\n';
    return 0;
}
