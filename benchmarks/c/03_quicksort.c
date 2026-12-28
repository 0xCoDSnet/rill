#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void qsort_impl(int64_t *a, int64_t lo, int64_t hi) {
    if (lo >= hi) {
        return;
    }
    int64_t pivot = a[(lo + hi) / 2];
    int64_t i = lo;
    int64_t j = hi;
    while (i <= j) {
        while (a[i] < pivot) {
            i++;
        }
        while (a[j] > pivot) {
            j--;
        }
        if (i <= j) {
            int64_t tmp = a[i];
            a[i] = a[j];
            a[j] = tmp;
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

int main(void) {
    int64_t n = 20000;
    int64_t *a = (int64_t *)malloc((size_t)n * sizeof(int64_t));
    if (!a) {
        return 1;
    }
    int64_t x = 12345;
    for (int64_t i = 0; i < n; i++) {
        x = (x * 1103515245LL + 12345LL) % 2147483648LL;
        a[i] = x;
    }
    qsort_impl(a, 0, n - 1);

    int64_t checksum = 0;
    for (int64_t i = 0; i < n; i++) {
        checksum = (checksum + a[i] * (i + 1)) % 1000000007LL;
    }
    printf("%lld\n", (long long)checksum);
    free(a);
    return 0;
}
