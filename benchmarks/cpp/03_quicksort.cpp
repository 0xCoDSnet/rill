#include <cstdint>
#include <iostream>
#include <vector>

static void qsort_impl(std::vector<int64_t> &a, int64_t lo, int64_t hi) {
    if (lo >= hi) {
        return;
    }
    int64_t pivot = a[static_cast<size_t>((lo + hi) / 2)];
    int64_t i = lo;
    int64_t j = hi;
    while (i <= j) {
        while (a[static_cast<size_t>(i)] < pivot) {
            i++;
        }
        while (a[static_cast<size_t>(j)] > pivot) {
            j--;
        }
        if (i <= j) {
            int64_t tmp = a[static_cast<size_t>(i)];
            a[static_cast<size_t>(i)] = a[static_cast<size_t>(j)];
            a[static_cast<size_t>(j)] = tmp;
            i++;
            j--;
        }
    }
    if (lo < j) {
        qsort_impl(a, lo, j);
    }
    if (i < hi) {
        qsort_impl(a, i, hi);
    }
}

int main() {
    int64_t n = 20000;
    std::vector<int64_t> a;
    a.reserve(static_cast<size_t>(n));
    int64_t x = 12345;
    for (int64_t i = 0; i < n; i++) {
        x = (x * 1103515245LL + 12345LL) % 2147483648LL;
        a.push_back(x);
    }
    qsort_impl(a, 0, n - 1);

    int64_t checksum = 0;
    for (int64_t i = 0; i < n; i++) {
        checksum = (checksum + a[static_cast<size_t>(i)] * (i + 1)) % 1000000007LL;
    }
    std::cout << checksum << '\n';
    return 0;
}
