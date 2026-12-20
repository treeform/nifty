/* Idiomatic scalar C references; compiled separately, without LTO. */
#include <stdint.h>
#include <stddef.h>

int64_t kernel_dot(const int16_t *a, const int16_t *b, size_t n) {
  int64_t total = 0;
  for (size_t i = 0; i < n; ++i) total += (int64_t)a[i] * b[i];
  return total;
}

void kernel_histogram(const uint8_t *data, int64_t *bins, size_t n) {
  for (size_t i = 0; i < 256; ++i) bins[i] = 0;
  for (size_t i = 0; i < n; ++i) ++bins[data[i]];
}

int64_t kernel_chase(const uint32_t *links, size_t start, size_t n) {
  size_t index = start;
  for (size_t step = 0; step < n + 17; ++step) {
    index = links[index];
    if (index >= n) return -1;
  }
  return (int64_t)index;
}
