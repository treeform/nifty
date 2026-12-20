#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <inttypes.h>
#include <stddef.h>
#include <stdio.h>
#include <time.h>
#ifdef _WIN32
#include <windows.h>
#endif
#ifndef KERNEL_SIZE
#define KERNEL_SIZE 16777216
#endif
#ifndef REPETITIONS
#define REPETITIONS 1
#endif
#ifndef WORKLOAD
#define WORKLOAD 0
#endif
#ifndef CLOCK_ID
#define CLOCK_ID CLOCK_MONOTONIC
#endif

int64_t kernel_dot(const int16_t *, const int16_t *, size_t);
void kernel_histogram(const uint8_t *, int64_t *, size_t);
int64_t kernel_chase(const uint32_t *, size_t, size_t);
typedef struct { int64_t sec, nsec; } Stamp;

static int benchmark_clock(Stamp *value) {
#ifdef _WIN32
  LARGE_INTEGER frequency, counter;
  if (!QueryPerformanceFrequency(&frequency) || frequency.QuadPart <= 0 ||
      !QueryPerformanceCounter(&counter) || counter.QuadPart < 0) return -1;
  int64_t remainder = counter.QuadPart % frequency.QuadPart;
  if (remainder > 9223372036LL) return -1;
  value->sec = counter.QuadPart / frequency.QuadPart;
  value->nsec = remainder * 1000000000LL / frequency.QuadPart;
  return 0;
#else
  struct timespec stamp;
  int status = clock_gettime(CLOCK_ID, &stamp);
  if (!status) { value->sec = stamp.tv_sec; value->nsec = stamp.tv_nsec; }
  return status;
#endif
}

int main(void) {
#if WORKLOAD == 0
  static int16_t a[KERNEL_SIZE], b[KERNEL_SIZE];
  static int64_t results[REPETITIONS][1];
  for (size_t i = 0; i < KERNEL_SIZE; ++i) {
    a[i] = (int)((i * 17 + 3) % 63) - 31;
    b[i] = (int)((i * 29 + 11) % 63) - 31;
  }
#elif WORKLOAD == 1
  static uint8_t data[KERNEL_SIZE];
  static int64_t results[REPETITIONS][256];
  uint32_t state = 12345;
  for (size_t i = 0; i < KERNEL_SIZE; ++i) {
    state = state * 1664525u + 1013904223u;
    data[i] = state >> 24;
  }
#else
  static uint32_t order[KERNEL_SIZE], links[KERNEL_SIZE];
  static int64_t results[REPETITIONS][1];
  for (size_t i = 0; i < KERNEL_SIZE; ++i) order[i] = (uint32_t)i;
  uint32_t state = 12345;
  for (size_t i = 0; i < KERNEL_SIZE; ++i) {
    state = state * 1664525u + 1013904223u;
    size_t j = state % (i + 1);
    uint32_t saved = order[i]; order[i] = order[j]; order[j] = saved;
  }
  for (size_t i = 0; i < KERNEL_SIZE; ++i) links[order[i]] = order[(i + 1) % KERNEL_SIZE];
#endif
  /* First-touch result storage before timing, as Nifty does at declaration. */
  for (size_t r = 0; r < REPETITIONS; ++r) {
    volatile int64_t *touch = results[r];
    for (size_t i = 0; i < sizeof(results[0]) / sizeof(int64_t); ++i) touch[i] = 0;
  }
  Stamp started = {0}, finished = {0};
  int start_status = benchmark_clock(&started);
  for (size_t r = 0; r < REPETITIONS; ++r) {
#if WORKLOAD == 0
    a[0] = (int)(r % 63) - 31;
    results[r][0] = kernel_dot(a, b, KERNEL_SIZE);
#elif WORKLOAD == 1
    data[0] = r % 256;
    kernel_histogram(data, results[r], KERNEL_SIZE);
#else
    results[r][0] = kernel_chase(links, r % KERNEL_SIZE, KERNEL_SIZE);
#endif
  }
  int finish_status = benchmark_clock(&finished);
  printf("NIFTY_KERNELS_V1\nworkload %d\nsize %d\nrepeat %d\n", WORKLOAD, KERNEL_SIZE, REPETITIONS);
  printf("start_sec %" PRId64 "\nstart_nsec %" PRId64 "\nend_sec %" PRId64 "\nend_nsec %" PRId64 "\n",
         started.sec, started.nsec, finished.sec, finished.nsec);
  printf("clock_status %d %d\n", start_status, finish_status);
  for (size_t r = 0; r < REPETITIONS; ++r)
    for (size_t i = 0; i < sizeof(results[0]) / sizeof(int64_t); ++i)
      printf("result %zu %zu %" PRId64 "\n", r, i, results[r][i]);
  return 0;
}
