#include <cstdint>
#include <iostream>
#include <vector>

int main() {
    int64_t limit = 200000;
    std::vector<int64_t> is_comp(static_cast<size_t>(limit + 1), 0);
    for (int64_t p = 2; p * p <= limit; p++) {
        if (is_comp[static_cast<size_t>(p)] == 0) {
            for (int64_t m = p * p; m <= limit; m += p) {
                is_comp[static_cast<size_t>(m)] = 1;
            }
        }
    }
    int64_t count = 0;
    for (int64_t i = 2; i <= limit; i++) {
        if (is_comp[static_cast<size_t>(i)] == 0) {
            count++;
        }
    }
    std::cout << count << '\n';
    return 0;
}
